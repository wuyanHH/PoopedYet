package com.poopedyet.app.service

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import androidx.core.content.ContextCompat
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import com.poopedyet.app.MainActivity
import com.poopedyet.app.R
import com.poopedyet.app.widget.WidgetActionReceiver
import com.poopedyet.app.widget.WidgetAvatarHelper
import com.poopedyet.app.widget.WidgetDataProvider
import com.poopedyet.app.widget.findMember
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * 屙了么 · 如厕实时灵动胶囊 & 前台计时通知服务
 *
 * 特点：
 * 1. 同时支持单人与多人并发如厕：
 *    - 1 人如厕时直接呈现单张卡片，零分组冗余；
 *    - >= 2 人同时如厕时，在「标准计时卡片」与「自定义快捷卡片」两种样式下均会为每位成员
 *      创建带独立头像、独立跳秒 Chronometer 与独立「完成打卡」按钮的子通知，并由
 *      GroupSummary 统一成组折叠/展开，结束某一位后无缝退回或清理；
 * 2. 「标准计时卡片」绑定动态 ShortcutInfoCompat 激活系统 Conversation 布局，
 *    将成员正圆头像直接渲染在最左侧主位，彻底消除双圆冲突；
 * 3. 「自定义快捷卡片」采用 DecoratedCustomViewStyle，右侧常驻抹茶绿「完成打卡」胶囊，
 *    折叠态下无需展开即可一触完成；
 * 4. 点击任意通知内的完成按钮均走后台广播（WidgetActionReceiver）直接写库，不强行拉起主界面。
 */
class PoopLiveService : Service {

    constructor() : super()

    private data class LiveSessionItem(
        val recordId: String,
        val pooperId: String,
        val pooperName: String,
        val startedAtMillis: Long,
        val todayCount: Int,
        val memberJson: JSONObject?,
    )

    companion object {
        // 使用 v7 静默常驻渠道：彻底杜绝顶部悬浮弹窗与提示音，同时保留状态栏图标、锁屏实时计时与下拉通知常驻
        const val CHANNEL_ID = "poop_live_capsule_v7"
        const val NOTIFICATION_ID = 9527
        const val LIVE_GROUP_KEY = "com.poopedyet.app.LIVE_GROUP"
        private const val MEMBER_NOTIF_BASE = 20000

        const val ACTION_START_LIVE = "com.poopedyet.app.START_LIVE"
        const val ACTION_STOP_LIVE = "com.poopedyet.app.STOP_LIVE"

        const val EXTRA_RECORD_ID = "extra_record_id"
        const val EXTRA_POOPER_ID = "extra_pooper_id"
        const val EXTRA_POOPER_NAME = "extra_pooper_name"
        const val EXTRA_STARTED_AT = "extra_started_at"
        const val EXTRA_IS_INCOGNITO = "extra_is_incognito"

        @Volatile
        private var isServiceRunning = false

        @Volatile
        private var lastNotificationSignature: String? = null

        private val activeMemberNotifIds = mutableSetOf<Int>()
        private val activeShortcutIds = mutableSetOf<String>()

        private fun resolveLiveSessionsFromSnapshot(
            context: Context,
            fallbackRecordId: String,
            fallbackPooperId: String,
            fallbackPooperName: String,
            fallbackStartedAt: Long,
        ): List<LiveSessionItem> {
            val snapshot = WidgetDataProvider.getSnapshot(context)
            val liveSessionObj = snapshot?.optJSONObject("liveSession")
            // 当快照显式声明关闭实时通知（如总开关关闭或全部记录已结束）时，直接返回空列表
            if (snapshot != null && liveSessionObj != null && !liveSessionObj.optBoolean("isLive", false)) {
                return emptyList()
            }

            val items = mutableListOf<LiveSessionItem>()
            val familyMembers = snapshot?.optJSONArray("familyMembers")
            if (familyMembers != null) {
                for (i in 0 until familyMembers.length()) {
                    val m = familyMembers.optJSONObject(i) ?: continue
                    if (!m.optBoolean("isLive", false)) continue
                    val recordId = WidgetDataProvider.optNullableString(m, "liveRecordId") ?: continue
                    val pooperId = WidgetDataProvider.optNullableString(m, "id") ?: ""
                    val pooperName = WidgetDataProvider.optNullableString(m, "name") ?: "我"
                    val startedAt = m.optLong("liveStartedAtMillis", 0L)
                        .let { if (it > 0L) it else fallbackStartedAt }
                    val todayCount = m.optInt("todayCount", 0)
                    items.add(
                        LiveSessionItem(
                            recordId = recordId,
                            pooperId = pooperId,
                            pooperName = pooperName,
                            startedAtMillis = startedAt,
                            todayCount = todayCount,
                            memberJson = m,
                        )
                    )
                }
            }

            // 按开始时间倒序，确保最新开始如厕的成员始终排在首位
            items.sortByDescending { it.startedAtMillis }

            if (items.isEmpty() && fallbackRecordId.isNotEmpty()) {
                val memberJson = companionResolveMemberJson(snapshot, fallbackPooperId)
                items.add(
                    LiveSessionItem(
                        recordId = fallbackRecordId,
                        pooperId = fallbackPooperId,
                        pooperName = fallbackPooperName,
                        startedAtMillis = fallbackStartedAt,
                        todayCount = memberJson?.optInt("todayCount", 0) ?: 0,
                        memberJson = memberJson,
                    )
                )
            }

            return items
        }

        private fun computeSignature(
            context: Context,
            sessions: List<LiveSessionItem>,
            isIncognito: Boolean,
        ): String {
            val notifStyle = WidgetDataProvider.getLiveNotificationStyle(context)
            return buildString {
                append(notifStyle).append('|').append(isIncognito)
                for (item in sessions) {
                    append('|')
                    append(item.recordId).append(':')
                    append(item.pooperId).append(':')
                    append(item.pooperName).append(':')
                    append(item.startedAtMillis).append(':')
                    append(item.todayCount)
                }
            }
        }

        private fun clearAllTrackedState(context: Context) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val idsToCancel = synchronized(activeMemberNotifIds) {
                activeMemberNotifIds.toList().also { activeMemberNotifIds.clear() }
            }
            for (id in idsToCancel) {
                runCatching { nm.cancel(id) }
            }

            val shortcutsToRemove = synchronized(activeShortcutIds) {
                activeShortcutIds.toList().also { activeShortcutIds.clear() }
            }
            if (shortcutsToRemove.isNotEmpty()) {
                runCatching {
                    ShortcutManagerCompat.removeDynamicShortcuts(context, shortcutsToRemove)
                }
            }
        }

        fun start(
            context: Context,
            recordId: String,
            pooperName: String,
            startedAtMillis: Long,
            isIncognito: Boolean,
            pooperId: String = ""
        ) {
            val sessions = resolveLiveSessionsFromSnapshot(
                context = context,
                fallbackRecordId = recordId,
                fallbackPooperId = pooperId,
                fallbackPooperName = pooperName,
                fallbackStartedAt = startedAtMillis,
            )
            if (sessions.isEmpty()) {
                stop(context)
                return
            }

            // 幂等去重：若前台服务已运行且所有进行中成员展示签名完全一致，直接跳过避免闪烁
            val signature = computeSignature(
                context = context,
                sessions = sessions,
                isIncognito = isIncognito,
            )
            if (isServiceRunning && lastNotificationSignature == signature) {
                return
            }

            val intent = Intent(context, PoopLiveService::class.java).apply {
                action = ACTION_START_LIVE
                putExtra(EXTRA_RECORD_ID, recordId)
                putExtra(EXTRA_POOPER_ID, pooperId)
                putExtra(EXTRA_POOPER_NAME, pooperName)
                putExtra(EXTRA_STARTED_AT, startedAtMillis)
                putExtra(EXTRA_IS_INCOGNITO, isIncognito)
            }
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (e: Exception) {
                android.util.Log.w("PoopLiveService", "无法启动前台通知服务: ${e.message}")
            }
        }

        fun stop(context: Context) {
            isServiceRunning = false
            lastNotificationSignature = null
            clearAllTrackedState(context)
            // 使用 stopService 直接停止：服务未运行时为空操作，且在 Android 8+ 后台环境下不会抛出 startService 限制异常
            runCatching {
                context.stopService(Intent(context, PoopLiveService::class.java))
            }
        }

        fun createNotificationChannel(context: Context) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                // 清理历史旧渠道（含 v6 高优先级弹窗渠道），确保全新 v7 静默常驻渠道配置立即生效
                try {
                    manager.deleteNotificationChannel("poop_live_island_v3")
                    manager.deleteNotificationChannel("poop_live_island_v4")
                    manager.deleteNotificationChannel("poop_live_capsule_v5")
                    manager.deleteNotificationChannel("poop_live_capsule_v6")
                } catch (_: Exception) {}

                val name = "如厕实时活动与状态栏胶囊"
                val desc = "在进行排便时静默常驻展示实时秒表与一键完成快捷操作"
                // 使用 IMPORTANCE_DEFAULT 并彻底禁用声音/震动/角标：既不在屏幕顶部弹出打扰横幅，又能保留状态栏图标与锁屏常驻
                val channel = NotificationChannel(CHANNEL_ID, name, NotificationManager.IMPORTANCE_DEFAULT).apply {
                    description = desc
                    setSound(null, null)
                    setShowBadge(false)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    enableLights(false)
                    enableVibration(false)
                }
                manager.createNotificationChannel(channel)
            }
        }

        /**
         * 兜底生成品牌「落叶黄表盘卷纸时钟」圆形图标，
         * 当快照尚未包含成员头像数据时作为视觉保底。
         */
        private fun getLiveLargeIcon(context: Context): Bitmap {
            val density = context.resources.displayMetrics.density
            val size = (48 * density).toInt().coerceAtLeast(96)
            val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)

            // 绘制温润暖纸圆形底盘（#FAF5EC 配合细微手帐描边 #E9DDCA）
            val radius = size / 2f
            val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = 0xFFFAF5EC.toInt()
                style = Paint.Style.FILL
            }
            val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = 0xFFE9DDCA.toInt()
                style = Paint.Style.STROKE
                strokeWidth = 1.5f * density
            }
            canvas.drawCircle(radius, radius, radius - borderPaint.strokeWidth, bgPaint)
            canvas.drawCircle(radius, radius, radius - borderPaint.strokeWidth / 2f, borderPaint)

            // 在中央居中绘制全工程统一的「落叶黄表盘卷纸时钟」矢量图标
            val drawable = ContextCompat.getDrawable(context, R.drawable.vector_widget_action_start)
            if (drawable != null) {
                val pad = (size * 0.16f).toInt()
                drawable.setBounds(pad, pad, size - pad, size - pad)
                drawable.draw(canvas)
            }

            return bitmap
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null || intent.action == ACTION_STOP_LIVE) {
            shutdownService()
            return START_NOT_STICKY
        }

        if (intent.action == ACTION_START_LIVE) {
            val recordId = intent.getStringExtra(EXTRA_RECORD_ID) ?: ""
            val pooperId = intent.getStringExtra(EXTRA_POOPER_ID) ?: ""
            val pooperName = intent.getStringExtra(EXTRA_POOPER_NAME) ?: "我"
            val startedAt = intent.getLongExtra(EXTRA_STARTED_AT, System.currentTimeMillis())
            val isIncognito = intent.getBooleanExtra(EXTRA_IS_INCOGNITO, false)

            val sessions = resolveLiveSessionsFromSnapshot(
                context = this,
                fallbackRecordId = recordId,
                fallbackPooperId = pooperId,
                fallbackPooperName = pooperName,
                fallbackStartedAt = startedAt,
            )
            if (sessions.isEmpty()) {
                shutdownService()
                return START_NOT_STICKY
            }

            val notifStyle = WidgetDataProvider.getLiveNotificationStyle(this)
            try {
                syncNotifications(
                    sessions = sessions,
                    isIncognito = isIncognito,
                    notifStyle = notifStyle,
                )
                isServiceRunning = true
                lastNotificationSignature = computeSignature(
                    context = this,
                    sessions = sessions,
                    isIncognito = isIncognito,
                )
            } catch (e: Exception) {
                // 若系统限制未能进入前台，记录异常并立即 stopSelf 防止触发 ForegroundServiceDidNotStartInTimeException 崩溃
                isServiceRunning = false
                lastNotificationSignature = null
                clearAllTrackedState(this)
                android.util.Log.e("PoopLiveService", "启动前台实时服务失败", e)
                stopSelf()
                return START_NOT_STICKY
            }
        }

        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        // 当用户从系统多任务列表中彻底划掉应用时，优雅注销前台计时服务与常驻通知
        shutdownService()
    }

    override fun onDestroy() {
        isServiceRunning = false
        lastNotificationSignature = null
        clearAllTrackedState(this)
        super.onDestroy()
    }

    private fun shutdownService() {
        isServiceRunning = false
        lastNotificationSignature = null
        clearAllTrackedState(this)
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun startForegroundCompat(notification: Notification) {
        // 兼容 Android 14+ 必须显式声明前台服务类型的要求，防止抛出 MissingForegroundServiceTypeException 崩溃
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    /**
     * 统一同步当前正在如厕的 1 名或多名成员通知：
     * - 1 人时：直接用主槽位 NOTIFICATION_ID 展示单卡（不套分组）；
     * - >=2 人时：主槽位 NOTIFICATION_ID 挂 GroupSummary 承接前台服务，每位成员各占一条独立子通知。
     */
    private fun syncNotifications(
        sessions: List<LiveSessionItem>,
        isIncognito: Boolean,
        notifStyle: String,
    ) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        if (sessions.size == 1) {
            val only = sessions.first()
            val shortcutId = shortcutIdFor(only)
            val usedShortcuts = if (notifStyle == WidgetDataProvider.STYLE_CUSTOM) emptySet() else setOf(shortcutId)

            val notification = buildMemberNotification(
                item = only,
                isIncognito = isIncognito,
                notifStyle = notifStyle,
                inGroup = false,
                sortIndex = 0,
            )
            startForegroundCompat(notification)

            // 若刚从多人退回单人，立即撤除残留的子通知与失效捷径
            val staleIds = synchronized(activeMemberNotifIds) {
                activeMemberNotifIds.toList().also { activeMemberNotifIds.clear() }
            }
            for (id in staleIds) {
                runCatching { nm.cancel(id) }
            }
            cleanupStaleShortcuts(usedShortcuts)
            return
        }

        // 多人同时如厕：分配互不冲突的稳定成员通知 ID，并用 GroupSummary 聚合展示
        val assignedIds = mutableSetOf<Int>()
        val usedShortcuts = mutableSetOf<String>()
        val memberPairs = mutableListOf<Pair<Int, Notification>>()

        for ((index, item) in sessions.withIndex()) {
            var notifId = MEMBER_NOTIF_BASE + ((item.pooperId.ifEmpty { item.recordId }).hashCode() and 0x7FFF)
            while (notifId == NOTIFICATION_ID || assignedIds.contains(notifId)) {
                notifId++
            }
            assignedIds.add(notifId)
            if (notifStyle != WidgetDataProvider.STYLE_CUSTOM) {
                usedShortcuts.add(shortcutIdFor(item))
            }
            val memberNotif = buildMemberNotification(
                item = item,
                isIncognito = isIncognito,
                notifStyle = notifStyle,
                inGroup = true,
                sortIndex = index,
            )
            memberPairs.add(notifId to memberNotif)
        }

        val summaryNotif = buildGroupSummaryNotification(
            sessions = sessions,
            isIncognito = isIncognito,
        )
        startForegroundCompat(summaryNotif)

        for ((notifId, notif) in memberPairs) {
            runCatching { nm.notify(notifId, notif) }
        }

        val staleIds = synchronized(activeMemberNotifIds) {
            val prev = activeMemberNotifIds.toSet()
            activeMemberNotifIds.clear()
            activeMemberNotifIds.addAll(assignedIds)
            prev - assignedIds
        }
        for (staleId in staleIds) {
            runCatching { nm.cancel(staleId) }
        }
        cleanupStaleShortcuts(usedShortcuts)
    }

    private fun cleanupStaleShortcuts(keepShortcuts: Set<String>) {
        val staleShortcuts = synchronized(activeShortcutIds) {
            val prev = activeShortcutIds.toSet()
            activeShortcutIds.clear()
            activeShortcutIds.addAll(keepShortcuts)
            prev - keepShortcuts
        }
        if (staleShortcuts.isNotEmpty()) {
            runCatching {
                ShortcutManagerCompat.removeDynamicShortcuts(this, staleShortcuts.toList())
            }
        }
    }

    private fun shortcutIdFor(item: LiveSessionItem): String =
        "pooper_live_${item.pooperId.ifEmpty { item.recordId }}"

    private fun createOpenAppPendingIntent(): PendingIntent {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            data = Uri.parse("poopedyet://main")
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(
            this, -5001, openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun createFinishPendingIntent(recordId: String): PendingIntent {
        // 使用按 recordId 隔离的 requestCode，防止多人并发时后发送的通知覆盖前一个人的结束动作
        return if (recordId.isNotEmpty()) {
            val requestCode = 0x40000000 or (recordId.hashCode() and 0x1FFFFFFF)
            val finishBroadcastIntent = Intent(this, WidgetActionReceiver::class.java).apply {
                action = WidgetActionReceiver.ACTION_FINISH
                putExtra(WidgetActionReceiver.EXTRA_RECORD_ID, recordId)
            }
            PendingIntent.getBroadcast(
                this, requestCode, finishBroadcastIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        } else {
            val fallbackIntent = Intent(this, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = Uri.parse("poopedyet://action/finish")
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            PendingIntent.getActivity(
                this, -5002, fallbackIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }
    }

    private fun buildLiveExtras(validStartedAt: Long): Bundle = Bundle().apply {
        // vivo OriginOS 原子岛与锁屏显示（显式关闭悬浮横幅，仅在状态栏与通知面板静默常驻）
        putBoolean("vivo.summaryNotification", false)
        putBoolean("vivo.enableFloat", false)
        putBoolean("vivo.enableKeyguard", true)
        putString("vivo.notification.type", "capsule")

        // 小米 HyperOS / MIUI 焦点通知与锁屏显示（关闭顶部悬浮弹窗，并禁用桌面图标数字角标）
        putString("android.substName", "屙了么")
        putBoolean("miui.enableFloat", false)
        putBoolean("miui.enableKeyguard", true)
        putBoolean("show_when_locked", true)
        putBoolean("miui.enableBadge", false)
        putInt("miui.message_count", 0)

        // OPPO / 一加 / realme (ColorOS 14+) 流体云胶囊识别
        putBoolean("com.coloros.notification.capsule", true)
        putString("com.coloros.notification.capsule_type", "stopwatch")
        putLong("com.coloros.notification.capsule_start_time", validStartedAt)

        // 华为实况窗模拟
        putString("hw_live_window_type", "stopwatch")
    }

    private fun buildMemberNotification(
        item: LiveSessionItem,
        isIncognito: Boolean,
        notifStyle: String,
        inGroup: Boolean,
        sortIndex: Int,
    ): Notification {
        val validStartedAt = if (item.startedAtMillis > 0L) item.startedAtMillis else System.currentTimeMillis()
        val startClockText = SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(validStartedAt))

        val memberJson = item.memberJson ?: companionResolveMemberJson(
            WidgetDataProvider.getSnapshot(this),
            item.pooperId,
        )
        val avatarBitmap = if (memberJson != null) {
            WidgetAvatarHelper.createAvatarBitmap(this, memberJson, 64, circleCrop = true)
        } else {
            getLiveLargeIcon(this)
        }

        val openPendingIntent = createOpenAppPendingIntent()
        val finishPendingIntent = createFinishPendingIntent(item.recordId)

        val stateLabel = if (isIncognito) "正在放空" else "正在如厕"
        val finishBtnText = if (isIncognito) "放空达成" else "完成打卡"
        val title = "${item.pooperName} · $stateLabel"
        val startTimeLabel = "$startClockText 开始"
        val metaText = if (item.todayCount > 0) {
            "$startTimeLabel · 今日第 ${item.todayCount} 次"
        } else {
            "$startTimeLabel · 实时计时"
        }

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_live_notification)
            .setContentIntent(openPendingIntent)

        if (notifStyle == WidgetDataProvider.STYLE_CUSTOM) {
            // 自定义高密度快捷卡片：
            // 1. 通知主标题/顶栏关闭时间与计时（setShowWhen(false) + setUsesChronometer(false)），避免与卡片内计时重复；
            // 2. 首行专供「成员名 · 状态」，次行左对齐放置「绿点 + 实时秒表 · 开始时间 · 今日次数」，不再靠右飘着；
            // 3. 右侧完成按钮使用全工程统一的卷纸绿勾图标（ic_widget_action_finish）。
            val elapsedMs = (System.currentTimeMillis() - validStartedAt).coerceAtLeast(0L)
            val chronometerBase = android.os.SystemClock.elapsedRealtime() - elapsedMs
            val compactMeta = if (item.todayCount > 0) {
                "· $startClockText 起 · 第${item.todayCount}次"
            } else {
                "· $startClockText 起"
            }
            val compactBtnText = if (isIncognito) "达成" else "完成"
            val customView = RemoteViews(packageName, R.layout.notification_live_collapsed).apply {
                setImageViewBitmap(R.id.iv_notif_avatar, avatarBitmap)
                setTextViewText(R.id.tv_notif_name, title)
                setChronometer(R.id.chr_notif_timer, chronometerBase, "%s", true)
                setTextViewText(R.id.tv_notif_subtitle, compactMeta)
                setTextViewText(R.id.tv_notif_btn_text, compactBtnText)
                setOnClickPendingIntent(R.id.btn_notif_finish, finishPendingIntent)
            }
            builder
                .setContentTitle(title)
                .setContentText(metaText)
                .setSubText(stateLabel)
                .setShowWhen(false)
                .setUsesChronometer(false)
                .setStyle(NotificationCompat.DecoratedCustomViewStyle())
                .setCustomContentView(customView)
                .setCustomBigContentView(customView)
        } else {
            // 默认头像计时样式（Conversation MessagingStyle + ShortcutInfo）：
            // 1. 绑定成员独立 ShortcutInfoCompat 激活系统单人会话布局，将成员头像放在最左侧主位；
            // 2. 不设置 setLargeIcon，彻底消除右侧或竖向双圆图标；
            // 3. 顶栏保留系统实时跳秒，折叠态直接展示「头像 + 成员名 · 正在如厕 · 秒表」，展开后可一键完成打卡。
            val shortcutId = shortcutIdFor(item)
            val avatarIcon = IconCompat.createWithBitmap(avatarBitmap)
            val safeName = item.pooperName.ifBlank { "成员" }
            val shortcutTitle = "$safeName · $stateLabel"
            // 将「正在如厕/正在放空」直接拼在成员名后写入 Shortcut shortLabel，使折叠态首行展示「小浩. · 正在如厕 · 17:44」；
            // 同时将 MessagingStyle 消息发送者名称置空，避免次行出现「正在如厕: ...」前缀，保持次行纯净为「11:18 开始 · 今日第 2 次」。
            val pooperPerson = Person.Builder()
                .setName("")
                .setKey(shortcutId)
                .setIcon(avatarIcon)
                .build()
            val openIntent = Intent(this, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = Uri.parse("poopedyet://main")
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            val shortcut = ShortcutInfoCompat.Builder(this, shortcutId)
                .setShortLabel(shortcutTitle)
                .setLongLived(true)
                .setPerson(pooperPerson)
                .setIcon(avatarIcon)
                .setIntent(openIntent)
                .build()
            runCatching {
                ShortcutManagerCompat.pushDynamicShortcut(this, shortcut)
            }

            val appPerson = Person.Builder()
                .setName("屙了么")
                .setKey("poopedyet_live_host")
                .build()
            val messagingStyle = NotificationCompat.MessagingStyle(appPerson)
                .setGroupConversation(false)
                .setConversationTitle(null)
                .addMessage(metaText, validStartedAt, pooperPerson)

            builder
                .setShortcutInfo(shortcut)
                .setStyle(messagingStyle)
                .setContentTitle(title)
                .setContentText(metaText)
                .setShowWhen(true)
                .setUsesChronometer(true)
                .setChronometerCountDown(false)
                .addAction(
                    R.drawable.ic_widget_action_finish,
                    finishBtnText,
                    finishPendingIntent
                )
        }

        if (inGroup) {
            builder
                .setGroup(LIVE_GROUP_KEY)
                .setGroupAlertBehavior(NotificationCompat.GROUP_ALERT_SUMMARY)
                .setSortKey(String.format(Locale.US, "%04d", sortIndex))
        }

        builder
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setAutoCancel(false)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setWhen(validStartedAt)
            .setCategory(NotificationCompat.CATEGORY_STOPWATCH)
            .setColor(0xFFA85F29.toInt())
            .setBadgeIconType(NotificationCompat.BADGE_ICON_NONE)
            .setNumber(0)
            .setExtras(buildLiveExtras(validStartedAt))

        val notification = builder.build()
        notification.flags = notification.flags or Notification.FLAG_ONGOING_EVENT
        return notification
    }

    /**
     * 多人同时如厕时的组汇总通知（挂载在前台服务槽位 NOTIFICATION_ID 上）：
     * 系统通知栏折叠态显示人数与名单摘要，展开组后即呈现每位成员各自的独立卡片。
     */
    private fun buildGroupSummaryNotification(
        sessions: List<LiveSessionItem>,
        isIncognito: Boolean,
    ): Notification {
        val stateLabel = if (isIncognito) "正在放空" else "正在如厕"
        val summaryTitle = "${sessions.size} 位成员$stateLabel"
        val namesLine = sessions.joinToString("、") { it.pooperName }
        val latestStartedAt = sessions.firstOrNull()?.startedAtMillis ?: System.currentTimeMillis()
        val timeFmt = SimpleDateFormat("HH:mm", Locale.getDefault())

        val inboxStyle = NotificationCompat.InboxStyle()
            .setBigContentTitle(summaryTitle)
        for (item in sessions) {
            val clock = timeFmt.format(Date(if (item.startedAtMillis > 0L) item.startedAtMillis else latestStartedAt))
            val line = if (item.todayCount > 0) {
                "${item.pooperName} · $clock 开始 · 今日第 ${item.todayCount} 次"
            } else {
                "${item.pooperName} · $clock 开始 · 实时计时"
            }
            inboxStyle.addLine(line)
        }

        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_live_notification)
            .setContentTitle(summaryTitle)
            .setContentText(namesLine)
            .setStyle(inboxStyle)
            .setContentIntent(createOpenAppPendingIntent())
            .setGroup(LIVE_GROUP_KEY)
            .setGroupSummary(true)
            .setGroupAlertBehavior(NotificationCompat.GROUP_ALERT_SUMMARY)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setAutoCancel(false)
            .setShowWhen(true)
            .setWhen(latestStartedAt)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setCategory(NotificationCompat.CATEGORY_STOPWATCH)
            .setColor(0xFFA85F29.toInt())
            .setBadgeIconType(NotificationCompat.BADGE_ICON_NONE)
            .setNumber(0)
            .build()

        notification.flags = notification.flags or Notification.FLAG_ONGOING_EVENT
        return notification
    }
}

private fun companionResolveMemberJson(snapshot: JSONObject?, pooperId: String): JSONObject? {
    if (snapshot == null) return null
    val familyMembers = snapshot.optJSONArray("familyMembers")
    if (pooperId.isNotEmpty()) {
        findMember(familyMembers, pooperId)?.let { return it }
    }
    val defaultPooper = snapshot.optJSONObject("defaultPooper")
    val defaultId = defaultPooper?.optString("id", "").orEmpty()
    if (defaultId.isNotEmpty()) {
        findMember(familyMembers, defaultId)?.let { return it }
    }
    return defaultPooper
}
