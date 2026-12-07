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
import androidx.core.content.ContextCompat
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
 * 1. 采用折叠态 + 展开态双自定义视图（DecoratedCustomViewStyle），
 *    在默认收缩态右侧直接外露「完成打卡 / 放空达成」绿色胶囊按钮，无需先展开即可一键结束；
 * 2. 展示当前成员真实头像、呼吸绿点、实时跳秒 Chronometer 与开始时间，
 *    整体视觉与主 App 及桌面小组件卡片体系保持同源；
 * 3. 点击通知内的完成按钮直接走后台广播（WidgetActionReceiver），不强行拽起主 App，
 *    锁屏界面亦可一触即成；
 * 4. 完整保留标准语义字段、CATEGORY_STOPWATCH 与厂商 extras，
 *    持续兼容小米 HyperOS / vivo OriginOS / OPPO ColorOS / 华为实况窗胶囊识别。
 */
class PoopLiveService : Service {

    constructor() : super()

    companion object {
        // 使用 v7 静默常驻渠道：彻底杜绝顶部悬浮弹窗与提示音，同时保留状态栏图标、锁屏实时计时与下拉通知常驻
        const val CHANNEL_ID = "poop_live_capsule_v7"
        const val NOTIFICATION_ID = 9527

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

        private fun computeSignature(
            context: Context,
            recordId: String,
            pooperId: String,
            pooperName: String,
            startedAtMillis: Long,
            isIncognito: Boolean
        ): String {
            val snapshot = WidgetDataProvider.getSnapshot(context)
            val memberJson = companionResolveMemberJson(snapshot, pooperId)
            val todayCount = memberJson?.optInt("todayCount", 0) ?: 0
            val notifStyle = WidgetDataProvider.getLiveNotificationStyle(context)
            return "$recordId|$pooperId|$pooperName|$startedAtMillis|$isIncognito|$todayCount|$notifStyle"
        }

        fun start(
            context: Context,
            recordId: String,
            pooperName: String,
            startedAtMillis: Long,
            isIncognito: Boolean,
            pooperId: String = ""
        ) {
            // 幂等去重：若前台服务已运行且展示签名完全一致，直接跳过，避免重复 startForeground 导致闪烁或惊扰
            val signature = computeSignature(
                context = context,
                recordId = recordId,
                pooperId = pooperId,
                pooperName = pooperName,
                startedAtMillis = startedAtMillis,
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
            isServiceRunning = false
            lastNotificationSignature = null
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }

        if (intent.action == ACTION_START_LIVE) {
            val recordId = intent.getStringExtra(EXTRA_RECORD_ID) ?: ""
            val pooperId = intent.getStringExtra(EXTRA_POOPER_ID) ?: ""
            val pooperName = intent.getStringExtra(EXTRA_POOPER_NAME) ?: "我"
            val startedAt = intent.getLongExtra(EXTRA_STARTED_AT, System.currentTimeMillis())
            val isIncognito = intent.getBooleanExtra(EXTRA_IS_INCOGNITO, false)

            val notification = buildLiveNotification(
                recordId = recordId,
                pooperId = pooperId,
                pooperName = pooperName,
                startedAtMillis = startedAt,
                isIncognito = isIncognito,
            )

            try {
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
                isServiceRunning = true
                lastNotificationSignature = computeSignature(
                    context = this,
                    recordId = recordId,
                    pooperId = pooperId,
                    pooperName = pooperName,
                    startedAtMillis = startedAt,
                    isIncognito = isIncognito,
                )
            } catch (e: Exception) {
                // 若系统限制未能进入前台，记录异常并立即 stopSelf 防止触发 ForegroundServiceDidNotStartInTimeException 崩溃
                isServiceRunning = false
                lastNotificationSignature = null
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
        isServiceRunning = false
        lastNotificationSignature = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        isServiceRunning = false
        lastNotificationSignature = null
        super.onDestroy()
    }

    private fun buildLiveNotification(
        recordId: String,
        pooperId: String,
        pooperName: String,
        startedAtMillis: Long,
        isIncognito: Boolean
    ): Notification {
        // 挂钟开始时间（毫秒级 Epoch 时间戳），Notification.when 基于真实挂钟时间
        val validStartedAt = if (startedAtMillis > 0L) startedAtMillis else System.currentTimeMillis()
        val startClockText = SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(validStartedAt))

        // 从最新快照查找当前成员信息，用于渲染真实圆角头像与今日次数
        val snapshot = WidgetDataProvider.getSnapshot(this)
        val memberJson = resolveMemberJson(snapshot, pooperId)
        val avatarBitmap = if (memberJson != null) {
            WidgetAvatarHelper.createAvatarBitmap(this, memberJson, 48)
        } else {
            getLiveLargeIcon(this)
        }
        val todayCount = memberJson?.optInt("todayCount", 0) ?: 0

        // 点击通知卡片主体：打开主 App（清栈复用唯一 MainActivity 实例）
        val openIntent = Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            data = Uri.parse("poopedyet://main")
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val openPendingIntent = PendingIntent.getActivity(
            this, -5001, openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        // 点击通知右侧「完成打卡 / 放空达成」按钮：
        // 优先走后台广播（WidgetActionReceiver）直接写库并关闭通知，不打断用户当前界面或锁屏；
        // 仅当 recordId 意外缺失时兜底拉起 MainActivity 统一结束挂起记录。
        val finishPendingIntent = if (recordId.isNotEmpty()) {
            val finishBroadcastIntent = Intent(this, WidgetActionReceiver::class.java).apply {
                action = WidgetActionReceiver.ACTION_FINISH
                putExtra(WidgetActionReceiver.EXTRA_RECORD_ID, recordId)
            }
            PendingIntent.getBroadcast(
                this, -5002, finishBroadcastIntent,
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

        val stateLabel = if (isIncognito) "正在放空" else "正在如厕"
        val finishBtnText = if (isIncognito) "放空达成" else "完成打卡"
        val title = "$pooperName · $stateLabel"
        val startTimeLabel = "$startClockText 开始"
        val metaText = if (todayCount > 0) {
            "$startTimeLabel · 今日第 $todayCount 次"
        } else {
            "$startTimeLabel · 实时计时"
        }
        val notifStyle = WidgetDataProvider.getLiveNotificationStyle(this)

        val extras = Bundle().apply {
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

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_live_notification)
            .setContentIntent(openPendingIntent)

        if (notifStyle == WidgetDataProvider.STYLE_CUSTOM) {
            // 自定义视图模式：
            // 1. 通过 setSubText(stateLabel) 将「正在如厕/正在放空」放到系统通知标题栏，与系统计时并排展示；
            // 2. 内部自定义视图去掉重复的计时器和状态标签，仅保留成员头像、姓名、开始时间/次数与绿色「完成打卡」按钮。
            val customView = RemoteViews(packageName, R.layout.notification_live_collapsed).apply {
                setImageViewBitmap(R.id.iv_notif_avatar, avatarBitmap)
                setTextViewText(R.id.tv_notif_name, pooperName)
                setTextViewText(R.id.tv_notif_subtitle, metaText)
                setTextViewText(R.id.tv_notif_btn_text, finishBtnText)
                setOnClickPendingIntent(R.id.btn_notif_finish, finishPendingIntent)
            }
            builder
                .setContentTitle(pooperName)
                .setContentText(metaText)
                .setSubText(stateLabel)
                .setStyle(NotificationCompat.DecoratedCustomViewStyle())
                .setCustomContentView(customView)
        } else {
            // 默认标准计时卡片样式：
            // 1. 标题精简为「成员名 · 正在如厕/放空」，与顶栏 Chronometer 实时跳秒并排；
            // 2. 正文精简为「HH:mm 开始 · 今日第 X 次」，折叠态一行完整呈现不截断；
            // 3. 大图标展示成员圆角头像，底部提供「完成打卡」一键操作按钮。
            builder
                .setLargeIcon(avatarBitmap)
                .setContentTitle(title)
                .setContentText(metaText)
                .addAction(
                    R.drawable.ic_notif_check,
                    finishBtnText,
                    finishPendingIntent
                )
        }

        builder
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setAutoCancel(false)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            // Android 12+ 立即展示前台通知，杜绝 10 秒延迟展示
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            // 使用默认优先级避免触发 Heads-Up 顶部悬浮横幅，同时保留状态栏与锁屏常驻
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            // 保留系统级秒表计时语义（供各厂商状态栏灵动胶囊读取并跳秒）
            .setUsesChronometer(true)
            .setChronometerCountDown(false)
            .setWhen(validStartedAt)
            // CATEGORY_STOPWATCH 是厂商灵动胶囊识别的核心标记
            .setCategory(NotificationCompat.CATEGORY_STOPWATCH)
            .setColor(0xFFA85F29.toInt()) // 焦糖品牌色
            // 彻底关闭桌面应用图标角标与数字（进行中计时是前台服务，不是未读消息）
            .setBadgeIconType(NotificationCompat.BADGE_ICON_NONE)
            .setNumber(0)
            .setExtras(extras)

        val notification = builder.build()
        // 显式标记 ONGOING 状态
        notification.flags = notification.flags or Notification.FLAG_ONGOING_EVENT
        return notification
    }

    /** 从小组件缓存快照中解析当前正在如厕的成员 JSON（查不到则回退 defaultPooper）。 */
    private fun resolveMemberJson(snapshot: JSONObject?, pooperId: String): JSONObject? {
        return companionResolveMemberJson(snapshot, pooperId)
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
