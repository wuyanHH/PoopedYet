package com.poopedyet.app.widget

import android.appwidget.AppWidgetManager
import android.content.Context
import android.graphics.Color
import android.view.View
import android.widget.RemoteViews
import com.poopedyet.app.R
import org.json.JSONObject

/**
 * 屙了么 · 本周热力条桌面小组件 (4×1) —— 成员头像 + 7 格热力强度条。
 *
 * 每格按该成员当天打卡次数分 4 档（0 / 1 / 2 / 3+）以品牌色透明度着色，
 * 点击任意一格通过 `poopedyet://history?date=yyyy-MM-dd` 跳转历史页定位对应日期。
 */
class WeekHeatWidgetProvider : BasePoopWidgetProvider() {

    override fun refreshWidgets(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        updateWidgets(context, appWidgetManager, appWidgetIds)
    }

    companion object {
        fun updateWidgets(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
            val snapshot = WidgetDataProvider.getSnapshot(context)
            for (widgetId in appWidgetIds) {
                val views = buildRemoteViews(context, snapshot, widgetId)
                appWidgetManager.updateAppWidget(widgetId, views)
            }
        }

        internal fun buildRemoteViews(
            context: Context,
            snapshot: JSONObject?,
            widgetId: Int,
            previewMode: Boolean = false,
            overridePooperId: String? = null,
            overrideSkinId: String? = null,
        ): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_week_heat)

            val rawSkinId = if (previewMode && overrideSkinId != null) {
                overrideSkinId
            } else {
                WidgetDataProvider.getWidgetSkin(context, widgetId)
            }
            val skinId = PoopWidgetStyler.normalizeSkinId(rawSkinId)
            val useClassic = skinId == "classic"
            val (lightPalette, darkPalette) = PoopWidgetStyler.resolvePair(context, snapshot, skinId)
            val isCurrentlyDark = PoopWidgetStyler.isNightMode(context, snapshot?.optJSONObject("appTheme"))

            val defaultPooper = snapshot?.optJSONObject("defaultPooper")
            val familyMembers = snapshot?.optJSONArray("familyMembers")
            val boundPooperId = if (previewMode) overridePooperId else WidgetDataProvider.getWidgetPooperId(context, widgetId)
            val targetMember = WidgetRenderHelper.findMember(familyMembers, boundPooperId) ?: defaultPooper
            val targetId = targetMember?.optString("id", "") ?: ""
            val targetName = targetMember?.optString("name", "我") ?: "我"
            val memberData = WidgetRenderHelper.findMember(familyMembers, targetId)
            val memberBristol = memberData?.takeIf { !it.isNull("lastBristolType") }?.optInt("lastBristolType")
            val memberStreak = memberData?.optInt("streakDays", 0) ?: 0

            views.setImageViewBitmap(
                R.id.iv_h_avatar,
                WidgetAvatarHelper.createAvatarBitmap(context, targetMember, 32),
            )
            views.setTextViewText(R.id.tv_h_name, targetName)

            if (useClassic) {
                views.setViewVisibility(R.id.iv_h_skin_bg, View.GONE)
                views.setViewVisibility(R.id.iv_h_skin_stroke, View.GONE)
                views.setInt(R.id.widget_heat_root, "setBackgroundResource", R.drawable.bg_widget_paper)
                // 经典模式保留 XML @color/widget_* 动态资源绑定
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_h_name, R.color.widget_ink, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_h_total, R.color.widget_ink_3, context)
            } else {
                views.setInt(R.id.widget_heat_root, "setBackgroundColor", Color.TRANSPARENT)
                // 跨天保护：快照日期非今日时卷纸皮肤撕痕归零，防止沿用昨日打卡次数
                val heatSnapDate = snapshot?.optJSONObject("todaySummary")?.optString("dateStr", "") ?: ""
                val heatIsSameDay = heatSnapDate.isEmpty() || heatSnapDate == WidgetRenderHelper.todayDateKey()
                val heatTodayCount = if (heatIsSameDay) (memberData?.optInt("todayCount", 0) ?: 0) else 0
                PoopWidgetStyler.applyCardBackground(
                    views = views,
                    bgViewId = R.id.iv_h_skin_bg,
                    strokeViewId = R.id.iv_h_skin_stroke,
                    lightPalette = lightPalette,
                    darkPalette = darkPalette,
                    isCurrentlyDark = isCurrentlyDark,
                    isLive = false,
                    lastBristolType = memberBristol,
                    streakDays = memberStreak,
                    aspectW = 320,
                    aspectH = 80,
                    todayCount = heatTodayCount,
                )
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_h_name, lightPalette.ink, darkPalette.ink, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_h_total, lightPalette.ink3, darkPalette.ink3, isCurrentlyDark)
            }

            val cellIds = intArrayOf(
                R.id.hcell_0, R.id.hcell_1, R.id.hcell_2,
                R.id.hcell_3, R.id.hcell_4, R.id.hcell_5, R.id.hcell_6,
            )
            val bgIds = intArrayOf(
                R.id.iv_hbg_0, R.id.iv_hbg_1, R.id.iv_hbg_2,
                R.id.iv_hbg_3, R.id.iv_hbg_4, R.id.iv_hbg_5, R.id.iv_hbg_6,
            )
            val lblIds = intArrayOf(
                R.id.tv_hlbl_0, R.id.tv_hlbl_1, R.id.tv_hlbl_2,
                R.id.tv_hlbl_3, R.id.tv_hlbl_4, R.id.tv_hlbl_5, R.id.tv_hlbl_6,
            )

            val weekDays = snapshot?.optJSONArray("weekDays")
            val weekCountsArr = memberData?.optJSONArray("weekCounts")
            val fallbackLabels = arrayOf("一", "二", "三", "四", "五", "六", "日")
            // 跨周校验：若快照 7 天不包含今天，说明已进入新一周且用户尚未打开 App，
            // 按当前周空数据渲染并重建今天所在周的日期，绝不把上周热力条标为「本周」。
            val todayDateKey = WidgetRenderHelper.todayDateKey()
            var containsToday = false
            if (weekDays != null) {
                for (i in 0 until weekDays.length()) {
                    if (weekDays.optJSONObject(i)?.optString("dateStr", "") == todayDateKey) {
                        containsToday = true
                        break
                    }
                }
            }
            val weekStartsOnSunday = snapshot?.optBoolean("weekStartsOnSunday", false) ?: false
            val activeWeekDates = if (containsToday && weekDays != null && weekDays.length() >= 7) {
                null
            } else {
                val cal = java.util.Calendar.getInstance()
                val dow = cal.get(java.util.Calendar.DAY_OF_WEEK)
                val backDays = if (weekStartsOnSunday) {
                    dow - java.util.Calendar.SUNDAY
                } else {
                    (dow - java.util.Calendar.MONDAY + 7) % 7
                }
                cal.add(java.util.Calendar.DAY_OF_YEAR, -backDays)
                val dateFmt = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US)
                val wkLabels = arrayOf("日", "一", "二", "三", "四", "五", "六")
                List(7) {
                    val ds = dateFmt.format(cal.time)
                    val wl = wkLabels[(cal.get(java.util.Calendar.DAY_OF_WEEK) - 1) % 7]
                    cal.add(java.util.Calendar.DAY_OF_YEAR, 1)
                    ds to wl
                }
            }
            var totalWeek = 0

            // 4 档热力着色：按浅色/深色双调色板分别合成不透明背景色并自动匹配高对比度文字色
            fun heatCellStyle(p: PoopWidgetPalette, count: Int): Pair<Int, Int> {
                val baseFill = p.brandFill
                fun mixOver(bg: Int, fg: Int, alpha: Float): Int {
                    val r = (Color.red(bg) * (1f - alpha) + Color.red(fg) * alpha).toInt().coerceIn(0, 255)
                    val g = (Color.green(bg) * (1f - alpha) + Color.green(fg) * alpha).toInt().coerceIn(0, 255)
                    val b = (Color.blue(bg) * (1f - alpha) + Color.blue(fg) * alpha).toInt().coerceIn(0, 255)
                    return Color.rgb(r, g, b)
                }
                return when {
                    count <= 0 -> p.surface2 to PoopWidgetStyler.ensureMinContrast(p.ink3, p.surface2, 4.5, preferLight = p.isDark)
                    count == 1 -> {
                        val bg = mixOver(p.cardBg, baseFill, 0.28f)
                        bg to PoopWidgetStyler.pickHighContrastOnColor(bg)
                    }
                    count == 2 -> {
                        val bg = mixOver(p.cardBg, baseFill, 0.62f)
                        bg to PoopWidgetStyler.pickHighContrastOnColor(bg)
                    }
                    else -> baseFill to PoopWidgetStyler.pickHighContrastOnColor(baseFill)
                }
            }

            for (i in 0 until 7) {
                val dayObj = if (containsToday) weekDays?.optJSONObject(i) else null
                val dateStr = activeWeekDates?.get(i)?.first ?: dayObj?.optString("dateStr", "").orEmpty()
                val label = activeWeekDates?.get(i)?.second
                    ?: dayObj?.optString("weekdayLabel", "")?.takeIf { it.isNotEmpty() }
                    ?: fallbackLabels[i]
                val count = if (!containsToday) {
                    0
                } else {
                    when {
                        weekCountsArr != null && i < weekCountsArr.length() -> weekCountsArr.optInt(i, 0)
                        dayObj != null && targetId.isNotEmpty() ->
                            dayObj.optJSONObject("pooperCounts")?.optInt(targetId, 0) ?: 0
                        else -> dayObj?.optInt("count", 0) ?: 0
                    }
                }
                totalWeek += count

                val (lightBg, lightText) = heatCellStyle(lightPalette, count)
                val (darkBg, darkText) = heatCellStyle(darkPalette, count)
                PoopWidgetStyler.setDynamicColorFilter(views, bgIds[i], lightBg, darkBg, isCurrentlyDark)
                views.setTextViewText(lblIds[i], if (count > 0) "$label$count" else label)
                PoopWidgetStyler.setDynamicTextColor(views, lblIds[i], lightText, darkText, isCurrentlyDark)
                views.setContentDescription(cellIds[i], "$targetName $dateStr 共 $count 次，点击查看当天记录")

                if (!previewMode && dateStr.isNotEmpty()) {
                    views.setOnClickPendingIntent(
                        cellIds[i],
                        WidgetRenderHelper.buildOpenAppPendingIntent(
                            context,
                            "poopedyet://history?date=$dateStr",
                            WidgetRenderHelper.widgetRequestCode(widgetId, 70 + i),
                        ),
                    )
                }
            }
            views.setTextViewText(R.id.tv_h_total, "本周 $totalWeek 次")

            if (!previewMode) {
                views.setOnClickPendingIntent(
                    R.id.btn_h_switch_pooper,
                    WidgetRenderHelper.buildConfigPendingIntent(context, widgetId, 1),
                )
                views.setOnClickPendingIntent(
                    R.id.widget_heat_root,
                    WidgetRenderHelper.buildOpenAppPendingIntent(
                        context,
                        "poopedyet://main",
                        WidgetRenderHelper.widgetRequestCode(widgetId, 0),
                    ),
                )
            }
            return views
        }
    }
}
