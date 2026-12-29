package com.poopedyet.app.widget

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * 时光手帐小组件内部跨零点闹钟接收器（`android:exported="false"`，防止外部进程伪造刷新广播）。
 */
class TimeWidgetAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        WidgetDataProvider.triggerUpdateAll(context)
        TimeWidgetMidnightReceiver.scheduleNextMidnightRefresh(context)
    }
}
