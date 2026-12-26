package com.poopedyet.app.service

import android.app.Notification
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.os.Bundle
import android.os.SystemClock
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import com.poopedyet.app.MainActivity
import com.poopedyet.app.R
import com.poopedyet.app.widget.WidgetActionReceiver
import com.poopedyet.app.widget.WidgetAvatarHelper
import com.poopedyet.app.widget.WidgetDataProvider
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * 实时计时通知构建工厂。
 *
 * 集中封装单人卡片（标准 Conversation / 自定义快捷卡片）、多人组汇总、
 * Android 12+ 后台 FGS 受限时的降级普通通知以及各厂商灵动岛/流体云扩展字段。
 */
internal object LiveNotificationFactory {

    fun createOpenAppPendingIntent(context: Context): PendingIntent {
        val openIntent = Intent(context, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            data = Uri.parse("poopedyet://main")
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(
            context,
            -5001,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun createFinishPendingIntent(context: Context, recordId: String): PendingIntent {
        // 使用按 recordId 隔离的 requestCode，防止多人并发时后发送的通知覆盖前一个人的结束动作
        return if (recordId.isNotEmpty()) {
            val requestCode = 0x40000000 or (recordId.hashCode() and 0x1FFFFFFF)
            val finishBroadcastIntent = Intent(context, WidgetActionReceiver::class.java).apply {
                action = WidgetActionReceiver.ACTION_FINISH
                putExtra(WidgetActionReceiver.EXTRA_RECORD_ID, recordId)
            }
            PendingIntent.getBroadcast(
                context,
                requestCode,
                finishBroadcastIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        } else {
            val fallbackIntent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = Uri.parse("poopedyet://action/finish")
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            PendingIntent.getActivity(
                context,
                -5002,
                fallbackIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }

    fun buildLiveExtras(validStartedAt: Long): Bundle = Bundle().apply {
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

    fun buildMemberNotification(
        context: Context,
        channelId: String,
        groupKey: String,
        item: LiveSessionItem,
        isIncognito: Boolean,
        notifStyle: String,
        inGroup: Boolean,
        sortIndex: Int,
        fallbackLargeIcon: Bitmap,
    ): Notification {
        val validStartedAt = if (item.startedAtMillis > 0L) item.startedAtMillis else System.currentTimeMillis()
        val startClockText = SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(validStartedAt))

        val memberJson = item.memberJson ?: LiveSessionResolver.resolveMemberJson(
            WidgetDataProvider.getSnapshot(context),
            item.pooperId,
        )
        val avatarBitmap = if (memberJson != null) {
            WidgetAvatarHelper.createAvatarBitmap(context, memberJson, 64, circleCrop = true)
        } else {
            fallbackLargeIcon
        }

        val openPendingIntent = createOpenAppPendingIntent(context)
        val finishPendingIntent = createFinishPendingIntent(context, item.recordId)

        val stateLabel = if (isIncognito) "正在放空" else "正在如厕"
        val finishBtnText = if (isIncognito) "放空达成" else "完成打卡"
        val title = "${item.pooperName} · $stateLabel"
        val startTimeLabel = "$startClockText 开始"
        val metaText = if (item.todayCount > 0) {
            "$startTimeLabel · 今日第 ${item.todayCount} 次"
        } else {
            "$startTimeLabel · 实时计时"
        }

        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.drawable.ic_live_notification)
            .setContentIntent(openPendingIntent)

        if (notifStyle == WidgetDataProvider.STYLE_CUSTOM) {
            // 自定义高密度快捷卡片（保留用户原有首行右对齐秒表与 DecoratedCustomViewStyle 布局意图）
            val elapsedMs = (System.currentTimeMillis() - validStartedAt).coerceAtLeast(0L)
            val chronometerBase = SystemClock.elapsedRealtime() - elapsedMs
            val compactBtnText = if (isIncognito) "达成" else "完成"
            val customView = RemoteViews(context.packageName, R.layout.notification_live_collapsed).apply {
                setImageViewBitmap(R.id.iv_notif_avatar, avatarBitmap)
                setTextViewText(R.id.tv_notif_name, title)
                setChronometer(R.id.chr_notif_timer, chronometerBase, "%s", true)
                setTextViewText(R.id.tv_notif_subtitle, metaText)
                setTextViewText(R.id.tv_notif_btn_text, compactBtnText)
                setOnClickPendingIntent(R.id.btn_notif_finish, finishPendingIntent)
            }
            builder
                .setContentTitle(title)
                .setContentText(metaText)
                .setShowWhen(false)
                .setUsesChronometer(false)
                .setStyle(NotificationCompat.DecoratedCustomViewStyle())
                .setCustomContentView(customView)
                .setCustomBigContentView(customView)
        } else {
            // 默认头像计时样式（Conversation MessagingStyle + ShortcutInfo）
            val shortcutId = LiveSessionResolver.shortcutIdFor(item)
            val avatarIcon = IconCompat.createWithBitmap(avatarBitmap)
            val safeName = item.pooperName.ifBlank { "成员" }
            val shortcutTitle = "$safeName · $stateLabel"
            // 将「成员名 · 正在如厕/正在放空」同时写入 Shortcut shortLabel 与 pooperPerson.name；
            // 在单人会话下系统会将非空 sender.name 提升为主标题，防止多人成组子通知回退显示应用名
            val pooperPerson = Person.Builder()
                .setName(shortcutTitle)
                .setKey(shortcutId)
                .setIcon(avatarIcon)
                .build()
            val openIntent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = Uri.parse("poopedyet://main")
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            val shortcut = ShortcutInfoCompat.Builder(context, shortcutId)
                .setShortLabel(shortcutTitle)
                .setLongLived(true)
                .setPerson(pooperPerson)
                .setIcon(avatarIcon)
                .setIntent(openIntent)
                .build()
            runCatching {
                ShortcutManagerCompat.pushDynamicShortcut(context, shortcut)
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
                    finishPendingIntent,
                )
        }

        if (inGroup) {
            builder
                .setGroup(groupKey)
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

    /** 多人同时如厕时的组汇总通知（挂载在前台服务槽位 NOTIFICATION_ID 上）。 */
    fun buildGroupSummaryNotification(
        context: Context,
        channelId: String,
        groupKey: String,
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

        val notification = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.drawable.ic_live_notification)
            .setContentTitle(summaryTitle)
            .setContentText(namesLine)
            .setStyle(inboxStyle)
            .setContentIntent(createOpenAppPendingIntent(context))
            .setGroup(groupKey)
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

    /** Android 12+ 后台受限无法拉起前台服务时的降级静默常驻通知。 */
    fun buildFallbackMemberNotification(
        context: Context,
        channelId: String,
        groupKey: String,
        item: LiveSessionItem,
        isIncognito: Boolean,
        inGroup: Boolean,
        sortIndex: Int,
        openPi: PendingIntent,
        finishPi: PendingIntent,
    ): Notification {
        val stateLabel = if (isIncognito) "正在放空" else "正在如厕"
        val btnText = if (isIncognito) "完成放空" else "完成打卡"
        return NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.drawable.ic_live_notification)
            .setContentTitle("${item.pooperName.ifBlank { "我" }} · $stateLabel")
            .setContentText("点击打开或直接完成")
            .setContentIntent(openPi)
            .addAction(R.drawable.ic_widget_action_finish, btnText, finishPi)
            .setOngoing(true)
            .setSilent(true)
            .setOnlyAlertOnce(true)
            .setWhen(item.startedAtMillis.takeIf { it > 0L } ?: System.currentTimeMillis())
            .setShowWhen(true)
            .setUsesChronometer(true)
            .apply {
                if (inGroup) {
                    setGroup(groupKey)
                    setSortKey(String.format(Locale.US, "%04d", sortIndex))
                }
            }
            .build()
    }
}
