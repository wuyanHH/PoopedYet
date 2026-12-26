package com.poopedyet.app.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context

/**
 * 桌面小组件统一基类。
 *
 * 集中处理 `onUpdate` 分发与 `onDeleted` 成员绑定清理，
 * 消除 Small / Medium / Large 三个 Provider 的重复生命周期样板。
 */
abstract class BasePoopWidgetProvider : AppWidgetProvider() {

    /** 由各尺寸子类实现自身的 RemoteViews 刷新逻辑。 */
    protected abstract fun refreshWidgets(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    )

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        refreshWidgets(context, appWidgetManager, appWidgetIds)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        for (id in appWidgetIds) {
            WidgetDataProvider.clearWidgetPooperId(context, id)
        }
    }
}
