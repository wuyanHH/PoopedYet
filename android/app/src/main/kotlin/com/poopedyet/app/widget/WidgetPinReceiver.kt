package com.poopedyet.app.widget

import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * 桌面小组件「一键添加（requestPinAppWidget）」的系统成功回执接收器。
 *
 * 职责：
 * 1. 系统将新小组件成功放置到桌面后，立即按最新快照刷新该实例，避免停留在静态初始布局；
 * 2. 向本包内前台 `MainActivity` 转发显式广播，使「桌面小组件」设置页能够精确感知添加成功并刷新列表。
 */
class WidgetPinReceiver : BroadcastReceiver() {

    companion object {
        /** 供系统 requestPinAppWidget 回填结果时触发的广播 Action。 */
        const val ACTION_SYSTEM_PIN_SUCCESS = "com.poopedyet.app.action.SYSTEM_WIDGET_PINNED"

        /** 转发给前台 MainActivity / Flutter UI 的显式广播 Action。 */
        const val ACTION_WIDGET_PINNED = "com.poopedyet.app.action.WIDGET_PINNED_UI"

        /** 附加参数：小组件尺寸类型（small / medium / large）。 */
        const val EXTRA_WIDGET_TYPE = "widgetType"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val appWidgetId = intent.getIntExtra(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        )
        val type = intent.getStringExtra(EXTRA_WIDGET_TYPE).orEmpty()

        // 新组件刚上桌时立即用最新快照重绘，避免短暂显示静态默认文案
        if (appWidgetId != AppWidgetManager.INVALID_APPWIDGET_ID) {
            WidgetDataProvider.triggerUpdateWidget(context, appWidgetId)
        } else {
            WidgetDataProvider.triggerUpdateAll(context)
        }

        // 发送包内显式广播通知前台 Flutter 设置页刷新绑定列表并弹出成功提示
        context.sendBroadcast(
            Intent(ACTION_WIDGET_PINNED).apply {
                setPackage(context.packageName)
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
                putExtra(EXTRA_WIDGET_TYPE, type)
            },
        )
    }
}
