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
        // 即使桌面上仅放置打卡小组件，也确保跨零点自动刷新闹钟被调度
        TimeWidgetMidnightReceiver.scheduleNextMidnightRefresh(context)
        refreshWidgets(context, appWidgetManager, appWidgetIds)
    }

    override fun onRestored(
        context: Context,
        oldWidgetIds: IntArray,
        newWidgetIds: IntArray,
    ) {
        super.onRestored(context, oldWidgetIds, newWidgetIds)
        // 换机/桌面备份恢复时迁移各实例的成员绑定与外观皮肤，避免重启后丢失配置（B4）
        for (i in oldWidgetIds.indices) {
            val oldId = oldWidgetIds[i]
            val newId = newWidgetIds.getOrNull(i) ?: continue
            if (oldId == newId || newId == AppWidgetManager.INVALID_APPWIDGET_ID) continue
            val boundPooper = WidgetDataProvider.getWidgetPooperId(context, oldId)
            if (boundPooper != null) {
                WidgetDataProvider.setWidgetPooperId(context, newId, boundPooper)
                WidgetDataProvider.clearWidgetPooperId(context, oldId)
            }
            val savedSkin = WidgetDataProvider.getWidgetSkin(context, oldId)
            if (savedSkin != "classic") {
                WidgetDataProvider.setWidgetSkin(context, newId, savedSkin)
            }
            WidgetDataProvider.clearWidgetSkin(context, oldId)
        }
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        for (id in appWidgetIds) {
            WidgetDataProvider.clearWidgetPooperId(context, id)
            WidgetDataProvider.clearWidgetSkin(context, id)
        }
    }
}
