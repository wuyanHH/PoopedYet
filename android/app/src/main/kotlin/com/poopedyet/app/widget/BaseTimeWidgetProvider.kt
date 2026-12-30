package com.poopedyet.app.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import com.poopedyet.app.MainActivity
import com.poopedyet.app.R
import java.io.File

/**
 * 4 款时光主题可缩放桌面小组件统一基类。
 *
 * 集中接管 `onUpdate`、`onAppWidgetOptionsChanged`（用户拖动边框即时按真实 dp 重绘）、
 * `onDeleted`（清理绑定配置与缓存 PNG）以及跨零点刷新调度。
 */
abstract class BaseTimeWidgetProvider : AppWidgetProvider() {

    /** 模板标识：`love` | `journal` | `milestone` | `ticket`。 */
    abstract val templateId: String

    /** 固定布局方向：`true`=仅宽卡(4×2)、`false`=仅方卡(2×2)、`null`=兼容老实例的响应式双布局。 */
    open val fixedIsWide: Boolean? = null

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        TimeWidgetMidnightReceiver.scheduleNextMidnightRefresh(context)
        val snapshot = WidgetDataProvider.getSnapshot(context)
        for (widgetId in appWidgetIds) {
            updateOne(context, appWidgetManager, widgetId, templateId, snapshot, fixedIsWide)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        val snapshot = WidgetDataProvider.getSnapshot(context)
        updateOne(context, appWidgetManager, appWidgetId, templateId, snapshot, fixedIsWide)
    }

    override fun onRestored(
        context: Context,
        oldWidgetIds: IntArray,
        newWidgetIds: IntArray,
    ) {
        super.onRestored(context, oldWidgetIds, newWidgetIds)
        // 换机/桌面备份恢复时迁移各时光小组件实例的条目与皮肤配置
        for (i in oldWidgetIds.indices) {
            val oldId = oldWidgetIds[i]
            val newId = newWidgetIds.getOrNull(i) ?: continue
            if (oldId == newId || newId == AppWidgetManager.INVALID_APPWIDGET_ID) continue
            val cfg = WidgetDataProvider.getTimeWidgetConfig(context, oldId)
            if (cfg != null) {
                WidgetDataProvider.setTimeWidgetConfig(context, newId, cfg)
                WidgetDataProvider.clearTimeWidgetConfig(context, oldId)
            }
        }
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        val dir = File(context.cacheDir, "time_widgets")
        for (id in appWidgetIds) {
            WidgetDataProvider.clearTimeWidgetConfig(context, id)
            dir.listFiles()?.forEach { f ->
                if (f.name.startsWith("w_${id}_") ||
                    f.name.startsWith("paper_${id}_") ||
                    f.name.startsWith("bg_${id}_") ||
                    f.name.startsWith("art_${id}_")
                ) {
                    runCatching { f.delete() }
                }
            }
        }
    }

    companion object {
        fun updateOne(
            context: Context,
            appWidgetManager: AppWidgetManager,
            widgetId: Int,
            defaultTemplate: String,
            snapshot: org.json.JSONObject?,
            fixedIsWide: Boolean? = null,
        ) {
            // 若新放置的组件尚未绑定配置，尝试消费装扮台一键钉选时预存的待绑定配置
            if (WidgetDataProvider.getTimeWidgetConfig(context, widgetId) == null) {
                WidgetDataProvider.consumePendingTimePinConfig(context, defaultTemplate)?.let { pending ->
                    WidgetDataProvider.setTimeWidgetConfig(context, widgetId, pending)
                }
            }

            // 渲染失败（位图超限、数据脏等）绝不能让组件添加/刷新整体崩溃，
            // 否则桌面会提示「无法加载小组件」；降级为空白占位，待下次刷新再重试。
            try {
                val views = TimeWidgetRenderer.buildResponsiveRemoteViews(
                    context,
                    appWidgetManager,
                    widgetId,
                    defaultTemplate,
                    snapshot,
                    fixedIsWide,
                )
                appWidgetManager.updateAppWidget(widgetId, views)
            } catch (e: Throwable) {
                android.util.Log.e("TimeWidget", "渲染时光小组件失败 id=$widgetId template=$defaultTemplate", e)
                runCatching {
                    val fallbackLayout = if (fixedIsWide == true) R.layout.widget_time_wide else R.layout.widget_time_square
                    appWidgetManager.updateAppWidget(
                        widgetId,
                        RemoteViews(context.packageName, fallbackLayout),
                    )
                }
            }
        }
    }
}
