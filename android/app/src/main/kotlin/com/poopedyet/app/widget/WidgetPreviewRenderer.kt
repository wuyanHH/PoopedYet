package com.poopedyet.app.widget

import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Path
import android.graphics.RectF
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.ContextThemeWrapper
import android.view.View
import android.widget.FrameLayout
import android.widget.RemoteViews
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.roundToInt

/**
 * 桌面小组件「真·单引擎」纯内存离屏预览调度器。
 *
 * 设计防线：
 * 1. **槽位级请求合并淘汰（Coalescing）**：同 `slotKey` 连续到达新请求时递增序号，
 *    在后台开跑前、切主线程光栅化前、位图编码前三次检查是否过期，自动丢弃旧帧防止积压；
 * 2. **严格零磁盘副作用**：全链路纯内存 `Bitmap` 运算与编码，绝不触碰 `cacheDir/time_widgets`；
 * 3. **主线程极小化切分**：JSON 解析、原图裁剪解码、专属艺术主题直绘、位图编码均在后台线程完成，
 *    仅 `RemoteViews.apply + measure + layout + draw` 切至主线程执行（且带 3 秒超时防死锁）；
 * 4. **软件 Canvas 圆角补齐**：普通模板在软件 `Canvas` 上手动 `clipPath(roundRect)`，
 *    票根等自带透明撕口模板传 `clipRoundCornerDp = 0f` 以保留 Alpha 透明边缘；
 * 5. **全流程 Bitmap 回收**：所有中间与输出 `Bitmap` 均在 `try/finally` 中第一时间 `recycle()`，
 *    避免低端机频繁切皮肤触发 GC 抖动或 OOM。
 */
internal object WidgetPreviewRenderer {

    private val mainHandler = Handler(Looper.getMainLooper())

    private val workerPool = Executors.newFixedThreadPool(2) { runnable ->
        Thread(runnable, "widget-preview-worker").apply { isDaemon = true }
    }

    /** 每个预览槽位的最新请求版本号，用于丢弃已被新请求取代的过期任务。 */
    private val slotVersions = ConcurrentHashMap<String, AtomicLong>()

    private fun nextSlotSeq(slotKey: String): Pair<AtomicLong, Long> {
        val counter = slotVersions.computeIfAbsent(slotKey) { AtomicLong(0L) }
        return counter to counter.incrementAndGet()
    }

    private fun isStale(counter: AtomicLong, mySeq: Long): Boolean = counter.get() != mySeq

    /** 保证每次 MethodChannel 调用有且仅回复一次，且严格在主线程回调。 */
    private class OnceResult(private val delegate: MethodChannel.Result) {
        private val replied = AtomicBoolean(false)

        fun success(value: Any?) {
            if (!replied.compareAndSet(false, true)) return
            if (Looper.myLooper() == Looper.getMainLooper()) {
                runCatching { delegate.success(value) }
            } else {
                mainHandler.post { runCatching { delegate.success(value) } }
            }
        }

        fun error(code: String, message: String?) {
            if (!replied.compareAndSet(false, true)) return
            if (Looper.myLooper() == Looper.getMainLooper()) {
                runCatching { delegate.error(code, message, null) }
            } else {
                mainHandler.post { runCatching { delegate.error(code, message, null) } }
            }
        }
    }

    /**
     * 渲染时光手帐桌面小组件预览图（返回 WEBP_LOSSLESS / PNG 字节数组）。
     */
    fun renderTimeWidgetPreview(
        context: Context,
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val appCtx = context.applicationContext
        val reply = OnceResult(result)
        val slotKey = call.argument<String>("slotKey")?.takeIf { it.isNotBlank() } ?: "default_time"
        val (counter, mySeq) = nextSlotSeq(slotKey)

        val entryJson = call.argument<String>("entryJson")
        val styleJson = call.argument<String>("styleJson")
        val sizeMode = call.argument<String>("sizeMode") ?: "wide"
        val bgLocalPath = call.argument<String>("bgLocalPath")
        val targetDaysOverride = (call.argument<Number>("targetDaysOverride")?.toInt() ?: 0).coerceAtLeast(0)
        val showConfigButton = call.argument<Boolean>("showConfigButton") ?: true
        val requestedScale = (call.argument<Number>("scale")?.toFloat() ?: 2.0f).coerceIn(1.25f, 3.0f)
        val familyMembersJson = call.argument<String>("familyMembersJson")
        val appThemeJson = call.argument<String>("appThemeJson")

        workerPool.execute {
            if (isStale(counter, mySeq)) {
                reply.success(null)
                return@execute
            }

            var outBitmap: Bitmap? = null
            var ownedBitmaps: List<Bitmap> = emptyList()
            var ownershipTransferredToMain = false
            try {
                val entry = entryJson?.takeIf { it.isNotBlank() }?.let { JSONObject(it) }
                val styleOverride = styleJson?.takeIf { it.isNotBlank() }?.let { JSONObject(it) }
                val snapshot = if (familyMembersJson.isNullOrBlank() || appThemeJson.isNullOrBlank()) {
                    WidgetDataProvider.getSnapshot(appCtx)
                } else {
                    null
                }
                val familyMembers = familyMembersJson?.takeIf { it.isNotBlank() }
                    ?.let { JSONArray(it) }
                    ?: snapshot?.optJSONArray("familyMembers")
                val appTheme = appThemeJson?.takeIf { it.isNotBlank() }
                    ?.let { JSONObject(it) }
                    ?: snapshot?.optJSONObject("appTheme")

                val target = TimeWidgetRenderer.buildPreviewTarget(
                    context = appCtx,
                    entry = entry,
                    styleOverride = styleOverride,
                    sizeMode = sizeMode,
                    bgLocalPathOverride = bgLocalPath ?: "",
                    targetDaysOverride = targetDaysOverride,
                    showConfigButton = showConfigButton,
                    familyMembers = familyMembers,
                    appTheme = appTheme,
                )

                when (target) {
                    is TimeWidgetRenderer.PreviewRenderTarget.DirectBitmap -> {
                        outBitmap = target.bitmap
                    }
                    is TimeWidgetRenderer.PreviewRenderTarget.OffscreenRemoteViews -> {
                        ownedBitmaps = target.ownedBitmaps
                        if (isStale(counter, mySeq)) {
                            reply.success(null)
                            return@execute
                        }
                        // 将 ownedBitmaps 所有权移交主线程光栅化流程，彻底杜绝超时后跨线程回收正在 draw 的位图
                        ownershipTransferredToMain = true
                        outBitmap = rasterizeRemoteViewsOnMain(
                            appCtx = appCtx,
                            views = target.views,
                            dpWidth = target.dpWidth,
                            dpHeight = target.dpHeight,
                            clipRoundCornerDp = target.clipRoundCornerDp,
                            requestedScale = requestedScale,
                            ownedBitmaps = ownedBitmaps,
                            isStaleCheck = { isStale(counter, mySeq) },
                        )
                    }
                }

                val finalBmp = outBitmap
                if (finalBmp == null || isStale(counter, mySeq)) {
                    reply.success(null)
                    return@execute
                }
                val bytes = encodeBitmapLossless(finalBmp)
                reply.success(bytes)
            } catch (e: Throwable) {
                android.util.Log.w("WidgetPreviewRenderer", "渲染时光组件预览失败: slot=$slotKey", e)
                reply.error("PREVIEW_RENDER_FAILED", e.message)
            } finally {
                outBitmap?.let { if (!it.isRecycled) it.recycle() }
                if (!ownershipTransferredToMain) {
                    for (bmp in ownedBitmaps) {
                        if (!bmp.isRecycled) bmp.recycle()
                    }
                }
            }
        }
    }

    /**
     * 渲染噗噗打卡 5 款桌面小组件（small / medium / large / quick / week_heat）实时预览图。
     */
    fun renderPoopWidgetPreview(
        context: Context,
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val appCtx = context.applicationContext
        val reply = OnceResult(result)
        val slotKey = call.argument<String>("slotKey")?.takeIf { it.isNotBlank() } ?: "default_poop"
        val (counter, mySeq) = nextSlotSeq(slotKey)

        val type = call.argument<String>("type") ?: "small"
        val pooperId = call.argument<String>("pooperId")?.takeIf { it.isNotBlank() }
        val skinId = call.argument<String>("skinId")?.takeIf { it.isNotBlank() }
        val requestedScale = (call.argument<Number>("scale")?.toFloat() ?: 2.0f).coerceIn(1.25f, 3.0f)

        workerPool.execute {
            if (isStale(counter, mySeq)) {
                reply.success(null)
                return@execute
            }

            var outBitmap: Bitmap? = null
            try {
                val snapshot = WidgetDataProvider.getSnapshot(appCtx)
                val (views, dpW, dpH) = when (type) {
                    "medium" -> Triple(
                        MediumWidgetProvider.buildRemoteViews(
                            context = appCtx,
                            snapshot = snapshot,
                            widgetId = 0,
                            previewMode = true,
                            overridePooperId = pooperId,
                            overrideSkinId = skinId,
                        ),
                        316,
                        152,
                    )
                    "large" -> Triple(
                        LargeWidgetProvider.buildRemoteViews(
                            context = appCtx,
                            snapshot = snapshot,
                            widgetId = 0,
                            previewMode = true,
                            overridePooperId = pooperId,
                            overrideSkinId = skinId,
                        ),
                        316,
                        316,
                    )
                    "quick" -> Triple(
                        QuickStartWidgetProvider.buildRemoteViews(
                            context = appCtx,
                            snapshot = snapshot,
                            widgetId = 0,
                            previewMode = true,
                            overridePooperId = pooperId,
                            overrideSkinId = skinId,
                        ),
                        168,
                        72,
                    )
                    "week_heat" -> Triple(
                        WeekHeatWidgetProvider.buildRemoteViews(
                            context = appCtx,
                            snapshot = snapshot,
                            widgetId = 0,
                            previewMode = true,
                            overridePooperId = pooperId,
                            overrideSkinId = skinId,
                        ),
                        316,
                        72,
                    )
                    else -> Triple(
                        SmallWidgetProvider.buildRemoteViews(
                            context = appCtx,
                            snapshot = snapshot,
                            widgetId = 0,
                            previewMode = true,
                            overridePooperId = pooperId,
                            overrideSkinId = skinId,
                        ),
                        168,
                        168,
                    )
                }

                if (isStale(counter, mySeq)) {
                    reply.success(null)
                    return@execute
                }

                // 打卡组件仅使用 WidgetAvatarHelper 全局共享缓存头像，不产生需外部回收的独占位图
                outBitmap = rasterizeRemoteViewsOnMain(
                    appCtx = appCtx,
                    views = views,
                    dpWidth = dpW,
                    dpHeight = dpH,
                    clipRoundCornerDp = 24f,
                    requestedScale = requestedScale,
                    ownedBitmaps = emptyList(),
                    isStaleCheck = { isStale(counter, mySeq) },
                )

                val finalBmp = outBitmap
                if (finalBmp == null || isStale(counter, mySeq)) {
                    reply.success(null)
                    return@execute
                }
                val bytes = encodeBitmapLossless(finalBmp)
                reply.success(bytes)
            } catch (e: Throwable) {
                android.util.Log.w("WidgetPreviewRenderer", "渲染打卡组件预览失败: slot=$slotKey type=$type", e)
                reply.error("PREVIEW_RENDER_FAILED", e.message)
            } finally {
                outBitmap?.let { if (!it.isRecycled) it.recycle() }
            }
        }
    }

    /**
     * 在主线程执行最小化 `RemoteViews` inflate + measure + layout + 软件 Canvas 绘制。
     *
     * 并发与内存安全防线：
     * 1. 通过 `cancelled` 与 `bitmapsRecycled` 两个原子标志确保 [ownedBitmaps] 绝不在主线程 `draw()`
     *    期间被后台线程提前 `recycle()`（杜绝 `Canvas: trying to use a recycled bitmap` 崩溃）；
     * 2. 若 `latch.await(3s)` 超时，仅标记 `cancelled` 并安全返回 `null`，由稍后运行的主线程任务
     *    在开头命中取消分支并在自己的 `finally` 中回收位图；
     * 3. 主题随系统日夜间模式切换，与真实桌面渲染环境保持一致。
     */
    private fun rasterizeRemoteViewsOnMain(
        appCtx: Context,
        views: RemoteViews,
        dpWidth: Int,
        dpHeight: Int,
        clipRoundCornerDp: Float,
        requestedScale: Float,
        ownedBitmaps: List<Bitmap>,
        isStaleCheck: () -> Boolean,
    ): Bitmap? {
        var resultBmp: Bitmap? = null
        var failure: Throwable? = null
        val latch = CountDownLatch(1)
        val cancelled = AtomicBoolean(false)
        val bitmapsRecycled = AtomicBoolean(false)

        fun recycleOwnedOnce() {
            if (!bitmapsRecycled.compareAndSet(false, true)) return
            for (bmp in ownedBitmaps) {
                if (!bmp.isRecycled) bmp.recycle()
            }
        }

        val task = Runnable {
            var localBmp: Bitmap? = null
            try {
                if (cancelled.get() || isStaleCheck()) return@Runnable
                val isNight = (appCtx.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
                    Configuration.UI_MODE_NIGHT_YES
                val themeRes = if (isNight) {
                    android.R.style.Theme_Material_NoActionBar
                } else {
                    android.R.style.Theme_Material_Light_NoActionBar
                }
                val themedCtx = ContextThemeWrapper(appCtx, themeRes)
                val density = appCtx.resources.displayMetrics.density.coerceIn(1.5f, 3.5f)
                val pxW = (dpWidth * density).roundToInt().coerceAtLeast(1)
                val pxH = (dpHeight * density).roundToInt().coerceAtLeast(1)

                val container = FrameLayout(themedCtx)
                val inflated = views.apply(themedCtx, container)
                val wSpec = View.MeasureSpec.makeMeasureSpec(pxW, View.MeasureSpec.EXACTLY)
                val hSpec = View.MeasureSpec.makeMeasureSpec(pxH, View.MeasureSpec.EXACTLY)
                inflated.measure(wSpec, hSpec)
                inflated.layout(0, 0, pxW, pxH)

                val outScale = requestedScale.coerceIn(1.25f, 3.0f)
                val outW = (dpWidth * outScale).roundToInt().coerceAtLeast(1)
                val outH = (dpHeight * outScale).roundToInt().coerceAtLeast(1)
                val bmp = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
                localBmp = bmp
                val canvas = Canvas(bmp)
                canvas.save()
                val s = outScale / density
                canvas.scale(s, s)
                // 软件 Canvas 不支持 android:clipToOutline，普通圆角卡片需显式 clipPath
                if (clipRoundCornerDp > 0f) {
                    val rPx = clipRoundCornerDp * density
                    val clipPath = Path().apply {
                        addRoundRect(
                            RectF(0f, 0f, pxW.toFloat(), pxH.toFloat()),
                            rPx,
                            rPx,
                            Path.Direction.CW,
                        )
                    }
                    canvas.clipPath(clipPath)
                }
                inflated.draw(canvas)
                canvas.restore()

                if (cancelled.get() || isStaleCheck()) {
                    bmp.recycle()
                    localBmp = null
                } else {
                    resultBmp = bmp
                    localBmp = null
                }
            } catch (e: Throwable) {
                localBmp?.let { if (!it.isRecycled) it.recycle() }
                failure = e
            } finally {
                // 所有位图严格在主线程 draw() 完全结束后才释放，杜绝并发回收崩溃
                recycleOwnedOnce()
                latch.countDown()
            }
        }

        if (Looper.myLooper() == Looper.getMainLooper()) {
            task.run()
        } else {
            val posted = mainHandler.post(task)
            if (!posted) {
                recycleOwnedOnce()
                return null
            }
            val ok = latch.await(3, TimeUnit.SECONDS)
            if (!ok) {
                cancelled.set(true)
                // 若主线程 task 在超时瞬间刚好完成了 resultBmp 赋值，仅在 latch 确认归零后才回收
                if (latch.count == 0L) {
                    resultBmp?.let { if (!it.isRecycled) it.recycle() }
                }
                return null
            }
        }

        failure?.let { throw it }
        return resultBmp
    }

    /** 将位图无损编码为保留完整透明通道的字节流（API 30+ 优先 WEBP_LOSSLESS）。 */
    private fun encodeBitmapLossless(bmp: Bitmap): ByteArray {
        val stream = ByteArrayOutputStream(64 * 1024)
        val format = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Bitmap.CompressFormat.WEBP_LOSSLESS
        } else {
            Bitmap.CompressFormat.PNG
        }
        bmp.compress(format, 100, stream)
        return stream.toByteArray()
    }
}
