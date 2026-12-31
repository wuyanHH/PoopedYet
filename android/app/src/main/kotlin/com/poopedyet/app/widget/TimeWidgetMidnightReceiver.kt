package com.poopedyet.app.widget

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.util.Calendar

/**
 * 时光手帐小组件跨零点 / 改时间 / 改时区自动刷新接收器。
 *
 * 使用非精确 `AlarmManager.set(...)`，无需任何敏感精确闹钟权限。
 */
class TimeWidgetMidnightReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent?) {
        // 严格校验系统广播 Action 白名单，防止第三方应用发显式广播触发高频全量重绘
        val action = intent?.action ?: return
        if (action !in ALLOWED_ACTIONS) return
        WidgetDataProvider.triggerUpdateAll(context)
        scheduleNextMidnightRefresh(context)
        // 开机、升级或修改系统时间/时区后自动恢复本地精准提醒
        TimeReminderScheduler.restoreFromStorage(context)
    }

    companion object {
        const val ACTION_MIDNIGHT_REFRESH = "com.poopedyet.app.ACTION_TIME_WIDGET_MIDNIGHT_REFRESH"

        private val ALLOWED_ACTIONS = setOf(
            Intent.ACTION_DATE_CHANGED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
        )

        fun scheduleNextMidnightRefresh(context: Context) {
            val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val cal = Calendar.getInstance().apply {
                add(Calendar.DAY_OF_YEAR, 1)
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 5)
                set(Calendar.MILLISECOND, 0)
            }
            val intent = Intent(context, TimeWidgetAlarmReceiver::class.java).apply {
                action = ACTION_MIDNIGHT_REFRESH
            }
            val pi = PendingIntent.getBroadcast(
                context,
                // 使用与打卡组件（widgetId*100+slot）完全隔离的高位段，杜绝极大量增删后的碰撞（B16）
                191_000_001,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            runCatching { am.set(AlarmManager.RTC, cal.timeInMillis, pi) }
        }
    }
}
