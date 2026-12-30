package com.poopedyet.app.widget

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import com.poopedyet.app.service.SyncRetryJobService
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * 后台执行小组件动作：临时拉一个**没有界面**的 FlutterEngine，
 * 跑 `widgetActionMain` 入口（见 `lib/src/widget/widget_action_entry.dart`），
 * 用它复用主 App 完全相同的 drift 数据访问代码写库，写完刷新桌面并销毁引擎。
 *
 * ## 为什么不图省事让原生直接写 SQLite
 *
 * 那样要复刻一整套业务契约：drift 的 DateTime 编码、`ux_active_record`
 * 唯一索引（一个人同时只能挂一条进行中记录）、外键约束，以及各种边界
 * （重复开屙、记录已被别处结束……）。在 Kotlin 里复刻一份，迟早会在某次
 * schema 变更后**悄悄写坏用户数据**。这个 App 的全部价值就是那些记录。
 *
 * ## ⚠ 为什么整个启动过程都必须在主线程（v1.1.2 修）
 *
 * 这里曾经把「加载 native 库 + 初始化 Dart 快照」放在后台线程，
 * 只在最后 `post` 一下去创建引擎。结果是：
 *
 * ```
 * App 进程还活着  → FlutterLoader.settings != null / initialized == true
 *                  → 两个初始化方法都提前 return，侥幸不报错，动作正常
 * App 进程被回收  → initialized == false → 走到线程断言
 *                  → IllegalStateException("ensureInitializationComplete
 *                     must be called on the main thread")
 *                  → 被 catch 吞掉 → 动作直接丢弃
 * ```
 *
 * 表现就是「App 没在后台时，点小组件的开屙/完成毫无反应」——
 * 而 App 只要还活着就一切正常，所以极难复现。
 *
 * Flutter 引擎的 `FlutterLoader.startInitialization` / `ensureInitializationComplete`
 * 都带 `@UiThread` 断言（见 engine 源码），`FlutterJNI` 的初始化同样只能在主线程。
 * 既然 `FlutterActivity` 内部也是这么做的，这里就照办：**全部放主线程**。
 *
 * ## 引擎生命周期
 *
 * 用完即毁：小组件点击是低频操作，没必要为它常驻十几 MB 内存。
 * 代价是每次约 0.5~1.5s 的准备时间。期间连点会排队，一个接一个执行。
 */
object WidgetActionRunner {

    private const val TAG = "WidgetAction"
    private const val CHANNEL = "com.poopedyet.app/widget_action"
    private const val ENTRYPOINT = "widgetActionMain"

    /** 后台引擎写库完成后发出的应用内数据变更通知（用于前台主界面无感刷新）。 */
    const val ACTION_WIDGET_DATA_CHANGED = "com.poopedyet.app.ACTION_WIDGET_DATA_CHANGED"

    /**
     * 单次动作的兜底超时。
     *
     * Dart 侧无论成败都会回报 `finished`，但万一引擎起来了、入口却没解析成功
     * （比如 AOT 瘦身把 `widgetActionMain` 摇掉），就会一直没人回报，
     * 而 receiver 那边还攥着 `goAsync()` 的 PendingResult 等我们 ——
     * 拖过系统给的广播时限就是一次 ANR。这里主动收尾，宁可丢一次动作也不卡用户。
     */
    // 收紧常规动作看门狗至 9s（低于 Android 10s 前台广播 ANR 红线），防止弱网同步拖垮广播接收器；
    // JobScheduler 纯后台补推无广播时限限制，给予更充裕的 18s 窗口。
    private const val WATCHDOG_MS = 9_000L
    private const val JOB_WATCHDOG_MS = 18_000L

    /** 同一动作的防连点冷却窗口（毫秒），防止桌面连续点击重复入队。 */
    private const val DEBOUNCE_MS = 3_000L

    private val lock = Any()
    private val queue = ArrayDeque<QueuedAction>()
    private val recentAcceptedAt = HashMap<String, Long>()
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var engine: FlutterEngine? = null

    /** 是否已有一轮「启动引擎 → 执行 → 销毁」在进行中。 */
    private var running = false

    /**
     * 轮次令牌。
     *
     * 用来丢弃「迟到」的回调：超时兜底先收尾、Dart 随后才回报 `finished`
     * 是完全可能的，没有这个令牌的话，那次迟到回报会把**下一个**动作
     * 当成已完成而悄悄吞掉。
     */
    private var roundToken = 0
    private var roundStartSnapshotVersion = 0L

    /** 当前队首动作是否已被 Dart 确认完成（actionDone）；用于区分「正常收尾」与「超时/异常收尾」。 */
    private var currentAcked = false

    private var watchdog: Runnable? = null

    /** 当前后台引擎的动作通道；用于在引擎忙碌时通知 Dart「又来新点击了，别再等云同步」。 */
    @Volatile
    private var actionChannel: MethodChannel? = null

    /** 生成动作唯一签名键，将默认成员空 ID 归一化为快照真实 UUID，防止绕过去重。 */
    private fun actionKeyOf(context: Context, action: PendingWidgetAction): String = when (action) {
        is PendingWidgetAction.Start -> {
            val resolvedId = action.pooperId.ifEmpty {
                WidgetDataProvider.getSnapshot(context)
                    ?.optJSONObject("defaultPooper")
                    ?.optString("id", "")
                    .orEmpty()
            }
            "start:$resolvedId"
        }
        is PendingWidgetAction.Finish ->
            "finish:${action.recordId.ifEmpty { "p:" + action.pooperId }}"
        PendingWidgetAction.SyncOnly -> "sync_only"
    }

    /** 当前队列中是否还有尚未执行的后续动作（用于避免旧动作的云同步快照覆盖新动作的乐观 UI）。 */
    fun hasQueuedFollowUpAction(): Boolean =
        synchronized(lock) { queue.size > (if (currentAcked) 0 else 1) }

    /** 队列里的一格：动作本身 + 执行完毕后要通知的回调（receiver 用它结束 goAsync，JobService 接收 syncSucceeded）。 */
    private class QueuedAction(
        val action: PendingWidgetAction,
        val key: String,
        val onDone: ((Boolean) -> Unit)?,
    )

    /** 供 [SyncRetryJobService] 复用的纯后台排便增量补推入口（串行进入同一引擎队列，绝不双开引擎）。 */
    fun enqueueSyncOnly(context: Context, onDone: (Boolean) -> Unit) {
        val appContext = context.applicationContext
        val key = "sync_only"
        val shouldBoot: Boolean
        synchronized(lock) {
            if (queue.any { it.key == key }) {
                mainHandler.post { runCatching { onDone(false) } }
                return
            }
            queue.addLast(QueuedAction(PendingWidgetAction.SyncOnly, key, onDone))
            shouldBoot = !running
            if (shouldBoot) running = true
        }
        if (!shouldBoot) return
        mainHandler.post { bootEngine(appContext) }
    }

    /**
     * 入队一个动作；如果当前没有引擎在跑，顺手拉起一个。
     *
     * 内置队列去重与 3 秒冷却防抖：同一成员的重复点击直接忽略并释放 PendingResult；
     * 通过校验的动作会先应用内存乐观状态立即刷新桌面，消除等待 Dart 引擎期间的延迟感。
     *
     * [onDone] 会在这一格动作**确定收尾**（成功、失败或超时）后于主线程回调一次，
     * [WidgetActionReceiver] 用它来 `PendingResult.finish()`。
     */
    fun enqueue(context: Context, action: PendingWidgetAction, onDone: (() -> Unit)? = null) {
        val appContext = context.applicationContext
        val key = actionKeyOf(appContext, action)
        val now = SystemClock.elapsedRealtime()
        val shouldBoot: Boolean
        val wrappedDone: ((Boolean) -> Unit)? = onDone?.let { cb -> { _ -> cb() } }
        synchronized(lock) {
            val duplicateInQueue = queue.any { it.key == key }
            val lastAt = recentAcceptedAt[key]
            if (duplicateInQueue || (lastAt != null && now - lastAt < DEBOUNCE_MS)) {
                Log.i(TAG, "忽略重复或过快的小组件动作: $key")
                mainHandler.post { runCatching { wrappedDone?.invoke(true) } }
                return
            }
            // 清理过期条目避免 map 只增不减；结束动作被接受意味着该成员的上一轮开屙已闭环，
            // 此时放行紧随其后的新一次「开屙」，不再被 3 秒冷却吞掉（否则表现为点了没反应）。
            recentAcceptedAt.entries.removeAll { now - it.value > DEBOUNCE_MS }
            if (action is PendingWidgetAction.Finish) {
                recentAcceptedAt.keys.removeAll { it.startsWith("start:") }
            }
            recentAcceptedAt[key] = now
            queue.addLast(QueuedAction(action, key, wrappedDone))
            shouldBoot = !running
            if (shouldBoot) running = true
        }
        // 立即应用乐观 UI 状态刷新桌面，避免用户误以为没点到而连续点击
        runCatching { WidgetDataProvider.applyOptimisticAction(appContext, action) }
        if (!shouldBoot) {
            // 引擎正忙（常见于正在等慢云同步）：通知 Dart 侧立刻让出引擎，后续动作不必干等。
            mainHandler.post {
                runCatching { actionChannel?.invokeMethod("followUpArrived", null) }
            }
            return
        }
        // 让出约 1 帧（16ms）给桌面 Binder 与乐观刷新线程先发出更新，避免主线程立刻冷启动引擎把即时反馈堵住
        mainHandler.postDelayed({ bootEngine(appContext) }, 16L)
    }

    /**
     * 起引擎。**调用方必须已经在主线程**（目前只有 `mainHandler.post` 一条路径）。
     */
    private fun bootEngine(context: Context) {
        val token = ++roundToken
        synchronized(lock) { currentAcked = false }
        roundStartSnapshotVersion = WidgetDataProvider.snapshotVersion()
        try {
            // 顺序不能颠倒：先 startInitialization 拿到 ApplicationInfo，
            // 再 ensureInitializationComplete 才能真正把 native 库与 Dart 快照挂上去。
            // 两者都是幂等的，App 自己已经打开过时这里等于空转。
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(context)
            loader.ensureInitializationComplete(context, null)
            val bundlePath = loader.findAppBundlePath()

            val flutterEngine = FlutterEngine(context)
            engine = flutterEngine
            registerChannels(context, flutterEngine, token)
            flutterEngine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(bundlePath, ENTRYPOINT),
            )

            armWatchdog(context, token)
        } catch (e: Exception) {
            Log.e(TAG, "后台引擎启动失败", e)
            finish(context, token)
        }
    }

    private fun registerChannels(context: Context, flutterEngine: FlutterEngine, token: Int) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .also { actionChannel = it }
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Dart 侧主动来取要干什么（拉取式握手，避开时序问题）。
                    // 取走新动作 = 进入「处理中」，重置看门狗，并清除上一个动作的「已确认」标记。
                    "getPendingAction" -> {
                        if (token != roundToken) {
                            result.success(null)
                        } else {
                            synchronized(lock) { currentAcked = false }
                            armWatchdog(context, token)
                            result.success(nextAction())
                        }
                    }
                    // 队列里是否还有尚未处理的后续动作
                    "hasPendingAction" ->
                        result.success(token == roundToken && hasQueuedFollowUpAction())
                    // 当前动作已写库、推回快照并完成（或打断）极速云同步：
                    // 出队、释放 goAsync、统一停掉已完成会话的前台服务，失败时排入 JobScheduler 补推。
                    "actionDone" -> {
                        val syncSucceeded = call.argument<Boolean>("syncSucceeded") ?: false
                        result.success(completeAction(context, token, syncSucceeded))
                    }
                    // Dart 侧已无事可做：销毁引擎（若恰好又有新动作入队，会立刻重启）。
                    "finished" -> {
                        result.success(true)
                        finish(context, token)
                    }
                    else -> result.notImplemented()
                }
            }

        // Dart 侧写完库会把新快照推回主通道，这里必须接得住
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WidgetChannelHandler.CHANNEL)
            .setMethodCallHandler { call, result ->
                if (!WidgetChannelHandler.handle(context, call, result)) {
                    result.notImplemented()
                }
            }
    }

    private fun nextAction(): Map<String, Any?>? {
        val action = synchronized(lock) { queue.firstOrNull() } ?: return null
        return when (val pending = action.action) {
            is PendingWidgetAction.Start -> mapOf(
                "action" to "start",
                "pooperId" to pending.pooperId,
            )
            is PendingWidgetAction.Finish -> mapOf(
                "action" to "finish",
                "recordId" to pending.recordId,
                "pooperId" to pending.pooperId,
            )
            PendingWidgetAction.SyncOnly -> mapOf("action" to "sync_only")
        }
    }

    /**
     * 一个动作已落库并完成极速同步尝试（不销毁引擎）：出队、通知接收端、统一收敛前台服务并调度失败补推。
     *
     * @return 队列里是否还有后续动作
     */
    private fun completeAction(
        context: Context,
        token: Int,
        syncSucceeded: Boolean,
    ): Boolean {
        if (token != roundToken) return false

        val completedItem: QueuedAction?
        val hasMore: Boolean
        synchronized(lock) {
            completedItem = if (currentAcked) null else queue.removeFirstOrNull()
            currentAcked = true
            hasMore = queue.isNotEmpty()
        }
        armWatchdog(context, token)

        // 先放接收端走：它攥着 goAsync 的 PendingResult，系统广播时限不会等我们。
        runCatching { completedItem?.onDone?.invoke(syncSucceeded) }

        val isSyncOnly = completedItem?.action is PendingWidgetAction.SyncOnly
        val version = WidgetDataProvider.snapshotVersion()
        if (!isSyncOnly && !hasMore && version <= roundStartSnapshotVersion) {
            runCatching { WidgetDataProvider.rollbackOptimisticSnapshot(context) }
        }
        roundStartSnapshotVersion = version

        // 无后续点击时：
        //  1. 统一对齐前台计时服务状态（此前 deferStopLiveService=true 暂缓停止的在此干净停掉）；
        //  2. 若本次云同步未成功，排入 JobScheduler 联网后台补推；若成功则取消遗留补推任务。
        if (!hasMore) {
            runCatching { WidgetChannelHandler.syncLiveServiceFromSnapshot(context) }
            if (syncSucceeded) {
                runCatching { SyncRetryJobService.cancel(context) }
            } else if (!isSyncOnly) {
                runCatching { SyncRetryJobService.schedule(context) }
            }
        }

        if (!isSyncOnly) {
            runCatching {
                context.sendBroadcast(
                    Intent(ACTION_WIDGET_DATA_CHANGED).setPackage(context.packageName),
                )
            }
        }
        return hasMore
    }

    /** 引擎收尾（Dart 报告 finished、超时或启动失败）：销毁引擎；若还有排队动作就再起一轮。 */
    private fun finish(context: Context, token: Int) {
        if (token != roundToken) {
            // 上一轮的迟到回调，本轮已经不由它负责了。
            Log.i(TAG, "忽略过期的动作回调 (token=$token, current=$roundToken)")
            return
        }
        // 立即使当前 token 失效，防止超时收尾后旧引擎迟到回调误删后续入队动作
        roundToken++
        cancelWatchdog()
        actionChannel = null

        val completedItem: QueuedAction?
        val hasMore: Boolean
        val wasAcked: Boolean
        synchronized(lock) {
            wasAcked = currentAcked
            // 正常路径下队首早已在 completeAction 出队；仍未确认说明是超时/异常收尾，在此补出队。
            completedItem = if (wasAcked) null else queue.removeFirstOrNull()
            currentAcked = false
            hasMore = queue.isNotEmpty()
            if (!hasMore) running = false
        }

        val dying = engine
        engine = null
        if (dying != null) {
            mainHandler.post { runCatching { dying.destroy() } }
        }

        runCatching { completedItem?.onDone?.invoke(false) }

        val isSyncOnly = completedItem?.action is PendingWidgetAction.SyncOnly
        if (!isSyncOnly && !wasAcked && !hasMore &&
            WidgetDataProvider.snapshotVersion() <= roundStartSnapshotVersion
        ) {
            runCatching { WidgetDataProvider.rollbackOptimisticSnapshot(context) }
        }

        // 兜底保障：无论正常收尾、异常还是看门狗超时，只要无后续动作，
        // 必须确保前台服务与快照一致且未确认的变更已排入后台补推。
        if (!hasMore) {
            runCatching { WidgetChannelHandler.syncLiveServiceFromSnapshot(context) }
            if (!wasAcked && !isSyncOnly) {
                runCatching { SyncRetryJobService.schedule(context) }
            }
        }

        if (!isSyncOnly) {
            runCatching {
                context.sendBroadcast(
                    Intent(ACTION_WIDGET_DATA_CHANGED).setPackage(context.packageName),
                )
            }
        }

        if (hasMore) {
            mainHandler.post { bootEngine(context) }
        }
    }

    private fun armWatchdog(context: Context, token: Int) {
        cancelWatchdog()
        val isSyncOnly = synchronized(lock) {
            queue.firstOrNull()?.action is PendingWidgetAction.SyncOnly
        }
        val timeoutMs = if (isSyncOnly) JOB_WATCHDOG_MS else WATCHDOG_MS
        val runnable = Runnable {
            watchdog = null
            Log.w(TAG, "后台动作超时未回报，强制收尾 (token=$token, timeoutMs=$timeoutMs)")
            finish(context, token)
        }
        watchdog = runnable
        mainHandler.postDelayed(runnable, timeoutMs)
    }

    private fun cancelWatchdog() {
        watchdog?.let { mainHandler.removeCallbacks(it) }
        watchdog = null
    }
}
