package com.poopedyet.app.service

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.pm.ShortcutManagerCompat
import com.poopedyet.app.R
import com.poopedyet.app.widget.WidgetDataProvider
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * 屙了么 · 如厕实时灵动胶囊 & 前台计时通知服务。
 *
 * 会话解析与幂等签名已抽至 [LiveSessionResolver]，通知构建与厂商扩展已抽至
 * [LiveNotificationFactory]；本类专注于前台服务生命周期、降级启动与多成员通知对账。
 */
class PoopLiveService : Service() {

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

        /**
         * 是否可能还残留实时通知/动态捷径。初始为 true（进程重启后可能有遗留，需清一次）；
         * stop 后置 false，重复的 stop 因此不再重复做 Binder 对账。
         */
        private val liveMayBeActive = AtomicBoolean(true)

        /** 通知/捷径对账走独立后台线程：getDynamicShortcuts 等 Binder 调用在部分 ROM 上可达数百毫秒，不能占主线程。 */
        private val cleanupExecutor = Executors.newSingleThreadExecutor()

        /** 幂等地异步清理残留通知与捷径；期间若又启动了新会话则放弃，避免误删刚发出的通知。 */
        private fun requestCleanup(context: Context) {
            if (!liveMayBeActive.getAndSet(false)) return
            val app = context.applicationContext
            cleanupExecutor.execute {
                if (!liveMayBeActive.get()) {
                    runCatching { clearAllTrackedState(app) }
                }
            }
        }

        private fun clearAllTrackedState(context: Context) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val idsToCancel = synchronized(activeMemberNotifIds) {
                activeMemberNotifIds.toMutableSet().also { activeMemberNotifIds.clear() }
            }
            // 与系统活跃通知对账：即使上一进程被强杀重启、内存集合已空，也能清理遗留的多人子通知
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                runCatching {
                    for (sbn in nm.activeNotifications) {
                        val isMemberSlot = sbn.id in MEMBER_NOTIF_BASE until (MEMBER_NOTIF_BASE + 0x8000)
                        if (isMemberSlot || sbn.id == NOTIFICATION_ID ||
                            sbn.notification.group == LIVE_GROUP_KEY
                        ) {
                            idsToCancel.add(sbn.id)
                        }
                    }
                }
            }
            for (id in idsToCancel) {
                runCatching { nm.cancel(id) }
            }

            val shortcutsToRemove = synchronized(activeShortcutIds) {
                activeShortcutIds.toMutableSet().also { activeShortcutIds.clear() }
            }
            runCatching {
                for (sc in ShortcutManagerCompat.getDynamicShortcuts(context)) {
                    if (sc.id.startsWith(LiveSessionResolver.SHORTCUT_PREFIX)) {
                        shortcutsToRemove.add(sc.id)
                    }
                }
            }
            if (shortcutsToRemove.isNotEmpty()) {
                runCatching {
                    ShortcutManagerCompat.removeDynamicShortcuts(context, shortcutsToRemove.toList())
                }
            }
        }

        fun start(
            context: Context,
            recordId: String,
            pooperName: String,
            startedAtMillis: Long,
            isIncognito: Boolean,
            pooperId: String = "",
        ) {
            val sessions = LiveSessionResolver.resolveFromSnapshot(
                snapshot = WidgetDataProvider.getSnapshot(context),
                fallbackRecordId = recordId,
                fallbackPooperId = pooperId,
                fallbackPooperName = pooperName,
                fallbackStartedAt = startedAtMillis,
            )
            if (sessions.isEmpty()) {
                stop(context)
                return
            }
            liveMayBeActive.set(true)

            val signature = LiveSessionResolver.computeSignature(
                notifStyle = WidgetDataProvider.getLiveNotificationStyle(context),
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
                android.util.Log.w("PoopLiveService", "无法启动前台通知服务，尝试降级普通通知: ${e.message}")
                postFallbackNotifications(context, sessions, isIncognito)
            }
        }

        private fun postFallbackNotifications(
            context: Context,
            sessions: List<LiveSessionItem>,
            isIncognito: Boolean,
        ) {
            runCatching {
                createNotificationChannel(context)
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                val openPi = LiveNotificationFactory.createOpenAppPendingIntent(context)
                val assignedIds = mutableSetOf<Int>()
                val inGroup = sessions.size > 1
                if (inGroup) {
                    // 多人降级同样先发出 GroupSummary，避免国产 ROM 分组折叠异常
                    val summaryNotif = LiveNotificationFactory.buildGroupSummaryNotification(
                        context = context,
                        channelId = CHANNEL_ID,
                        groupKey = LIVE_GROUP_KEY,
                        sessions = sessions,
                        isIncognito = isIncognito,
                    )
                    nm.notify(NOTIFICATION_ID, summaryNotif)
                }
                for ((index, item) in sessions.withIndex()) {
                    val notifId = if (!inGroup) {
                        NOTIFICATION_ID
                    } else {
                        LiveSessionResolver.assignMemberNotifId(
                            item = item,
                            summaryNotifId = NOTIFICATION_ID,
                            memberNotifBase = MEMBER_NOTIF_BASE,
                            usedIds = assignedIds,
                        )
                    }
                    assignedIds.add(notifId)
                    val finishPi = if (item.recordId.isNotEmpty()) {
                        LiveNotificationFactory.createFinishPendingIntent(context, item.recordId)
                    } else {
                        openPi
                    }
                    val fallbackNotif = LiveNotificationFactory.buildFallbackMemberNotification(
                        context = context,
                        channelId = CHANNEL_ID,
                        groupKey = LIVE_GROUP_KEY,
                        item = item,
                        isIncognito = isIncognito,
                        inGroup = inGroup,
                        sortIndex = index,
                        openPi = openPi,
                        finishPi = finishPi,
                    )
                    nm.notify(notifId, fallbackNotif)
                }
                val newMemberIds = assignedIds.filter { it != NOTIFICATION_ID }.toSet()
                val staleIds = synchronized(activeMemberNotifIds) {
                    val prev = activeMemberNotifIds.toSet()
                    activeMemberNotifIds.clear()
                    activeMemberNotifIds.addAll(newMemberIds)
                    prev - newMemberIds
                }
                for (staleId in staleIds) {
                    runCatching { nm.cancel(staleId) }
                }
                // 降级普通通知不使用动态捷径，顺手清理可能遗留的捷径
                val staleShortcuts = synchronized(activeShortcutIds) {
                    activeShortcutIds.toList().also { activeShortcutIds.clear() }
                }
                if (staleShortcuts.isNotEmpty()) {
                    runCatching {
                        ShortcutManagerCompat.removeDynamicShortcuts(context, staleShortcuts)
                    }
                }
            }.onFailure { err ->
                android.util.Log.w("PoopLiveService", "降级普通通知投递失败: ${err.message}", err)
            }
        }

        fun stop(context: Context) {
            isServiceRunning = false
            lastNotificationSignature = null
            // 先停服务（主通知随之消失），再把耗时的通知/捷径对账丢到后台
            runCatching {
                context.stopService(Intent(context, PoopLiveService::class.java))
            }
            requestCleanup(context)
        }

        fun createNotificationChannel(context: Context) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                // 清理历史旧渠道（含 v6 高优先级弹窗渠道），确保全新 v7 静默常驻渠道配置生效
                try {
                    manager.deleteNotificationChannel("poop_live_island_v3")
                    manager.deleteNotificationChannel("poop_live_island_v4")
                    manager.deleteNotificationChannel("poop_live_capsule_v5")
                    manager.deleteNotificationChannel("poop_live_capsule_v6")
                } catch (_: Exception) {}

                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "如厕实时活动与状态栏胶囊",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ).apply {
                    description = "在进行排便时静默常驻展示实时秒表与一键完成快捷操作"
                    setSound(null, null)
                    setShowBadge(false)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    enableLights(false)
                    enableVibration(false)
                }
                manager.createNotificationChannel(channel)
            }
        }

        private fun getLiveLargeIcon(context: Context): Bitmap {
            val density = context.resources.displayMetrics.density
            val size = (48 * density).toInt().coerceAtLeast(96)
            val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)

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
            // 若服务尚未进入前台，先挂轻量前景通知再立即退出，避免 Android 8~16 抛超时异常
            if (!isServiceRunning) {
                ensureForegroundBeforeStop()
            }
            shutdownService()
            return START_NOT_STICKY
        }

        if (intent.action == ACTION_START_LIVE) {
            val recordId = intent.getStringExtra(EXTRA_RECORD_ID) ?: ""
            val pooperId = intent.getStringExtra(EXTRA_POOPER_ID) ?: ""
            val pooperName = intent.getStringExtra(EXTRA_POOPER_NAME) ?: "我"
            val startedAt = intent.getLongExtra(EXTRA_STARTED_AT, System.currentTimeMillis())
            val isIncognito = intent.getBooleanExtra(EXTRA_IS_INCOGNITO, false)

            val sessions = LiveSessionResolver.resolveFromSnapshot(
                snapshot = WidgetDataProvider.getSnapshot(this),
                fallbackRecordId = recordId,
                fallbackPooperId = pooperId,
                fallbackPooperName = pooperName,
                fallbackStartedAt = startedAt,
            )
            if (sessions.isEmpty()) {
                ensureForegroundBeforeStop()
                shutdownService()
                return START_NOT_STICKY
            }

            val notifStyle = WidgetDataProvider.getLiveNotificationStyle(this)
            try {
                syncNotifications(sessions, isIncognito, notifStyle)
                isServiceRunning = true
                lastNotificationSignature = LiveSessionResolver.computeSignature(
                    notifStyle = notifStyle,
                    sessions = sessions,
                    isIncognito = isIncognito,
                )
            } catch (e: Exception) {
                isServiceRunning = false
                lastNotificationSignature = null
                ensureForegroundBeforeStop()
                clearAllTrackedState(this)
                android.util.Log.e("PoopLiveService", "启动前台实时服务失败", e)
                runCatching { stopForeground(STOP_FOREGROUND_REMOVE) }
                stopSelf()
                return START_NOT_STICKY
            }
        }

        return START_NOT_STICKY
    }

    private fun ensureForegroundBeforeStop() {
        runCatching {
            val notif = NotificationCompat.Builder(this, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_live_notification)
                .setContentTitle("正在同步状态")
                .setSilent(true)
                .setOngoing(false)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .build()
            startForegroundCompat(notif)
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        shutdownService()
    }

    override fun onDestroy() {
        isServiceRunning = false
        lastNotificationSignature = null
        requestCleanup(this)
        super.onDestroy()
    }

    private fun shutdownService() {
        isServiceRunning = false
        lastNotificationSignature = null
        requestCleanup(this)
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun startForegroundCompat(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun syncNotifications(
        sessions: List<LiveSessionItem>,
        isIncognito: Boolean,
        notifStyle: String,
    ) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val fallbackLargeIcon = getLiveLargeIcon(this)

        if (sessions.size == 1) {
            val only = sessions.first()
            val shortcutId = LiveSessionResolver.shortcutIdFor(only)
            val usedShortcuts = if (notifStyle == WidgetDataProvider.STYLE_CUSTOM) emptySet() else setOf(shortcutId)

            val notification = LiveNotificationFactory.buildMemberNotification(
                context = this,
                channelId = CHANNEL_ID,
                groupKey = LIVE_GROUP_KEY,
                item = only,
                isIncognito = isIncognito,
                notifStyle = notifStyle,
                inGroup = false,
                sortIndex = 0,
                fallbackLargeIcon = fallbackLargeIcon,
            )
            startForegroundCompat(notification)

            val staleIds = synchronized(activeMemberNotifIds) {
                activeMemberNotifIds.toList().also { activeMemberNotifIds.clear() }
            }
            for (id in staleIds) {
                runCatching { nm.cancel(id) }
            }
            cleanupStaleShortcuts(usedShortcuts)
            return
        }

        val assignedIds = mutableSetOf<Int>()
        val usedShortcuts = mutableSetOf<String>()
        val memberPairs = mutableListOf<Pair<Int, Notification>>()

        for ((index, item) in sessions.withIndex()) {
            val notifId = LiveSessionResolver.assignMemberNotifId(
                item = item,
                summaryNotifId = NOTIFICATION_ID,
                memberNotifBase = MEMBER_NOTIF_BASE,
                usedIds = assignedIds,
            )
            assignedIds.add(notifId)
            if (notifStyle != WidgetDataProvider.STYLE_CUSTOM) {
                usedShortcuts.add(LiveSessionResolver.shortcutIdFor(item))
            }
            val memberNotif = LiveNotificationFactory.buildMemberNotification(
                context = this,
                channelId = CHANNEL_ID,
                groupKey = LIVE_GROUP_KEY,
                item = item,
                isIncognito = isIncognito,
                notifStyle = notifStyle,
                inGroup = true,
                sortIndex = index,
                fallbackLargeIcon = fallbackLargeIcon,
            )
            memberPairs.add(notifId to memberNotif)
        }

        val summaryNotif = LiveNotificationFactory.buildGroupSummaryNotification(
            context = this,
            channelId = CHANNEL_ID,
            groupKey = LIVE_GROUP_KEY,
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
}
