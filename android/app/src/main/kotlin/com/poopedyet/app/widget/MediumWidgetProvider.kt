package com.poopedyet.app.widget

import android.appwidget.AppWidgetManager
import android.content.Context
import android.graphics.Color
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import com.poopedyet.app.R
import org.json.JSONObject

/**
 * 屙了么 · 桌面中号组件 (4×2) —— 现代卡片风「行动舱 + 7 天周历」。
 *
 * 交互设计：
 * 1. 顶部成员通栏（40dp 头像 + 15sp 姓名 + 一行状态）整块可点，原地换人；
 * 2. 左侧行动舱只承担「距上次多久 / 实时计时 + 主按钮」，避免与顶部信息重复；
 * 3. 右侧周历高亮的是**当前绑定成员**本周的打卡，而不是全家汇总。
 */
class MediumWidgetProvider : BasePoopWidgetProvider() {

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
            val views = RemoteViews(context.packageName, R.layout.widget_medium)

            val rawSkinId = if (previewMode && overrideSkinId != null) {
                overrideSkinId
            } else {
                WidgetDataProvider.getWidgetSkin(context, widgetId)
            }
            val skinId = PoopWidgetStyler.normalizeSkinId(rawSkinId)
            val useClassic = skinId == "classic"
            val (lightPalette, darkPalette) = PoopWidgetStyler.resolvePair(context, snapshot, skinId)
            val isCurrentlyDark = PoopWidgetStyler.isNightMode(context, snapshot?.optJSONObject("appTheme"))

            val isIncognito = snapshot?.optBoolean("isIncognito", false) ?: false
            val todaySummary = snapshot?.optJSONObject("todaySummary")
            val defaultPooper = snapshot?.optJSONObject("defaultPooper")
            val familyMembers = snapshot?.optJSONArray("familyMembers")

            // ① 当前实例绑定的成员（预览模式优先使用外部指定成员；未绑定 → 回退 App 默认成员）
            val boundPooperId = if (previewMode) overridePooperId else WidgetDataProvider.getWidgetPooperId(context, widgetId)
            val currentMember = WidgetRenderHelper.findMember(familyMembers, boundPooperId)
            val targetMember = currentMember ?: defaultPooper
            val targetId = targetMember?.optString("id", "") ?: ""
            val targetName = targetMember?.optString("name", "我") ?: "我"

            // 只看**绑定的这一位**在不在屙。以前读顶层 liveSession（全家最新一条），
            // 于是别人开屙时，这张只显示自己的卡也会切成「完成打卡」。
            val live = WidgetRenderHelper.liveStateOf(familyMembers, targetId)
            val isLive = live.isLive
            val recordId = live.recordId
            val startedAtMillis = live.startedAtMillis

            // 统计一律取**这位成员自己的**，并做跨日判定：快照日期与当前日期不一致时今日次数自动归零，
            // 避免次日凌晨系统定时刷新时仍显示昨日次数。
            val todayDateKey = WidgetRenderHelper.todayDateKey()
            val snapshotDateStr = todaySummary?.optString("dateStr", "") ?: ""
            val isSnapshotToday = snapshotDateStr.isNotEmpty() && snapshotDateStr == todayDateKey
            val memberData = WidgetRenderHelper.findMember(familyMembers, targetId)
            val totalToday = if (isSnapshotToday) (memberData?.optInt("todayCount", 0) ?: 0) else 0
            val hoursSinceLast = WidgetRenderHelper.resolveHoursSinceLast(memberData)
            val lastTimeStr = WidgetDataProvider.optNullableString(memberData, "lastTimeStr")
            val lastRemark = WidgetDataProvider.optNullableString(memberData, "lastRemark")

            // ② 顶部成员通栏（头像由 WidgetAvatarHelper.bitmapCache 共享管理，严禁外部回收）
            views.setImageViewBitmap(
                R.id.iv_m_avatar,
                WidgetAvatarHelper.createAvatarBitmap(context, targetMember, 36),
            )
            views.setTextViewText(R.id.tv_m_name, targetName)

            val statusParts = mutableListOf<String>()
            statusParts += if (totalToday > 0) {
                if (isIncognito) "今日放空 $totalToday 次" else "今日 $totalToday 次"
            } else {
                if (isIncognito) "今天还没放空" else "今天还没记录"
            }
            if (lastTimeStr != null) {
                statusParts += if (isIncognito) "上次放空 $lastTimeStr" else "上次 $lastTimeStr"
            }
            if (!lastRemark.isNullOrBlank()) {
                statusParts += lastRemark
            }
            views.setTextViewText(R.id.tv_m_status, statusParts.joinToString(" · "))

            if (!previewMode) {
                val switchPendingIntent = WidgetRenderHelper.buildConfigPendingIntent(context, widgetId, 1)
                views.setOnClickPendingIntent(R.id.btn_m_switch_pooper, switchPendingIntent)
                views.setOnClickPendingIntent(R.id.iv_m_chevron, switchPendingIntent)
            }

            // 连续天数取**绑定这位**自己的。顶层的 weekStreakDays 是全家口径 ——
            // 一个人天天记、另一个人从没记过，两个人的组件却会显示同一个数字。
            val streak = memberData?.optInt("streakDays", 0) ?: 0
            views.setTextViewText(
                R.id.tv_medium_streak,
                if (isIncognito) "身心轻盈 $streak 天" else "连续顺畅 $streak 天",
            )
            // 0 天时整颗胶囊没什么信息量，收起来让顶部更干净
            views.setViewVisibility(
                R.id.tv_medium_streak,
                if (streak > 0) View.VISIBLE else View.GONE,
            )

            // ③ 卡片整体点击（打开主页）
            if (!previewMode) {
                views.setOnClickPendingIntent(
                    R.id.widget_medium_root,
                    WidgetRenderHelper.buildOpenAppPendingIntent(
                        context,
                        "poopedyet://main",
                        WidgetRenderHelper.widgetRequestCode(widgetId, 0),
                    ),
                )
            }

            // ④ 左侧行动舱：距上次多久 / 实时计时
            if (useClassic) {
                views.setViewVisibility(R.id.iv_m_skin_bg, View.GONE)
                views.setViewVisibility(R.id.iv_m_skin_stroke, View.GONE)
                views.setViewVisibility(R.id.iv_btn_m_action_bg, View.GONE)
                views.setViewVisibility(R.id.iv_m_streak_bg, View.GONE)
                views.setInt(R.id.widget_medium_root, "setBackgroundResource", R.drawable.bg_widget_paper)
                views.setInt(R.id.tv_medium_streak, "setBackgroundResource", R.drawable.bg_badge_soft)
                // 经典模式保留 XML @color/widget_* 动态资源引用（API 31+ 随系统深浅色自动切换）
                views.setInt(R.id.div_m_h, "setBackgroundResource", R.color.widget_line)
                views.setInt(R.id.div_m_v, "setBackgroundResource", R.color.widget_line)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_m_name, R.color.widget_ink, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_m_status, R.color.widget_ink_3, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_medium_streak, R.color.widget_brand_ink, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_m_big_num, R.color.widget_ink, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_m_big_label, R.color.widget_ink_3, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.chrono_m_timer, R.color.widget_live, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_m_elapsed, R.color.widget_live, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_btn_m_action_text, R.color.widget_on_brand, context)
                views.setInt(R.id.iv_m_chevron, "setColorFilter", Color.TRANSPARENT)
                views.setInt(R.id.iv_m_live_dot, "setColorFilter", Color.TRANSPARENT)
                views.setInt(R.id.iv_btn_m_action_icon, "setColorFilter", Color.TRANSPARENT)
            } else {
                views.setInt(R.id.widget_medium_root, "setBackgroundColor", Color.TRANSPARENT)
                views.setInt(R.id.btn_m_action, "setBackgroundColor", Color.TRANSPARENT)
                views.setInt(R.id.tv_medium_streak, "setBackgroundColor", Color.TRANSPARENT)
                val mBristol = memberData?.takeIf { !it.isNull("lastBristolType") }?.optInt("lastBristolType")
                PoopWidgetStyler.applyCardBackground(
                    views = views,
                    bgViewId = R.id.iv_m_skin_bg,
                    strokeViewId = R.id.iv_m_skin_stroke,
                    lightPalette = lightPalette,
                    darkPalette = darkPalette,
                    isCurrentlyDark = isCurrentlyDark,
                    isLive = isLive,
                    lastBristolType = mBristol,
                    streakDays = streak,
                    aspectW = 320,
                    aspectH = 160,
                    todayCount = totalToday,
                )
                PoopWidgetStyler.applyActionPill(
                    views = views,
                    pillBgViewId = R.id.iv_btn_m_action_bg,
                    lightPalette = lightPalette,
                    darkPalette = darkPalette,
                    isCurrentlyDark = isCurrentlyDark,
                    isLive = isLive,
                )
                PoopWidgetStyler.applyTintedDrawable(
                    views,
                    R.id.iv_m_streak_bg,
                    R.drawable.bg_widget_pill_tintable,
                    lightPalette.brandSoft,
                    darkPalette.brandSoft,
                    isCurrentlyDark,
                )
                PoopWidgetStyler.setDynamicBackgroundColor(views, R.id.div_m_h, lightPalette.line, darkPalette.line, isCurrentlyDark)
                PoopWidgetStyler.setDynamicBackgroundColor(views, R.id.div_m_v, lightPalette.line, darkPalette.line, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_m_name, lightPalette.ink, darkPalette.ink, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_m_status, lightPalette.ink3, darkPalette.ink3, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_medium_streak, lightPalette.brandInk, darkPalette.brandInk, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_m_big_num, lightPalette.ink, darkPalette.ink, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_m_big_label, lightPalette.ink3, darkPalette.ink3, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.chrono_m_timer, lightPalette.live, darkPalette.live, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_m_elapsed, lightPalette.live, darkPalette.live, isCurrentlyDark)
                val btnLightFg = if (isLive) lightPalette.onLiveFill else lightPalette.onBrand
                val btnDarkFg = if (isLive) darkPalette.onLiveFill else darkPalette.onBrand
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_btn_m_action_text, btnLightFg, btnDarkFg, isCurrentlyDark)
                PoopWidgetStyler.setDynamicColorFilter(views, R.id.iv_m_chevron, lightPalette.ink3, darkPalette.ink3, isCurrentlyDark)
                PoopWidgetStyler.setDynamicColorFilter(views, R.id.iv_m_live_dot, lightPalette.live, darkPalette.live, isCurrentlyDark)
                PoopWidgetStyler.setDynamicColorFilter(views, R.id.iv_btn_m_action_icon, btnLightFg, btnDarkFg, isCurrentlyDark)
            }

            if (isLive) {
                views.setViewVisibility(R.id.layout_m_normal, View.GONE)
                views.setViewVisibility(R.id.layout_m_live, View.VISIBLE)

                val elapsed = (System.currentTimeMillis() - startedAtMillis).coerceAtLeast(0)
                if (previewMode) {
                    // 离屏预览无法驱动 Chronometer 跳秒，直接写入真实已过时长避免显示 00:00
                    views.setChronometer(R.id.chrono_m_timer, SystemClock.elapsedRealtime(), "%s", false)
                    views.setTextViewText(R.id.chrono_m_timer, WidgetRenderHelper.formatElapsedForPreview(elapsed))
                } else {
                    views.setChronometer(
                        R.id.chrono_m_timer,
                        SystemClock.elapsedRealtime() - elapsed,
                        "%s",
                        true,
                    )
                }
                views.setTextViewText(
                    R.id.tv_m_elapsed,
                    if (isIncognito) "放空中" else "正在屙…",
                )

                val isStarting = recordId.isEmpty()
                views.setTextViewText(
                    R.id.tv_btn_m_action_text,
                    when {
                        isStarting -> "开启中…"
                        isIncognito -> "放空达成"
                        else -> "完成打卡"
                    },
                )
                views.setImageViewResource(R.id.iv_btn_m_action_icon, R.drawable.ic_widget_action_finish)
                if (useClassic) {
                    views.setInt(R.id.btn_m_action, "setBackgroundResource", R.drawable.bg_btn_live)
                }

                if (!previewMode) {
                    if (isStarting) {
                        // 乐观启动中尚未拿到 recordId：改按 pooperId 排队结束（队列保证先开始后结束），无需等待回推
                        views.setOnClickPendingIntent(
                            R.id.btn_m_action,
                            WidgetRenderHelper.buildFinishPendingIntent(context, "", widgetId, 2, targetId),
                        )
                    } else {
                        views.setOnClickPendingIntent(
                            R.id.btn_m_action,
                            WidgetRenderHelper.buildFinishPendingIntent(context, recordId, widgetId, 2),
                        )
                    }
                }
            } else {
                views.setChronometer(R.id.chrono_m_timer, SystemClock.elapsedRealtime(), "%s", false)
                views.setViewVisibility(R.id.layout_m_normal, View.VISIBLE)
                views.setViewVisibility(R.id.layout_m_live, View.GONE)

                val bigNum: String
                val bigLabel: String
                when {
                    hoursSinceLast < 0 -> {
                        bigNum = "—"
                        bigLabel = if (isIncognito) "还没记录" else "暂无记录"
                    }
                    hoursSinceLast < 24 -> {
                        bigNum = "${hoursSinceLast}h"
                        bigLabel = if (isIncognito) "距上次放空" else "距上次"
                    }
                    else -> {
                        bigNum = "${hoursSinceLast / 24}天"
                        bigLabel = if (isIncognito) "距上次放空" else "距上次"
                    }
                }
                views.setTextViewText(R.id.tv_m_big_num, bigNum)
                views.setTextViewText(R.id.tv_m_big_label, bigLabel)

                views.setTextViewText(
                    R.id.tv_btn_m_action_text,
                    if (isIncognito) "减负放空" else "现在开屙",
                )
                views.setImageViewResource(R.id.iv_btn_m_action_icon, R.drawable.ic_widget_action_start)
                if (useClassic) {
                    views.setInt(R.id.btn_m_action, "setBackgroundResource", R.drawable.bg_btn_brand)
                }

                if (!previewMode) {
                    views.setOnClickPendingIntent(
                        R.id.btn_m_action,
                        WidgetRenderHelper.buildStartPendingIntent(context, targetId, widgetId, 3),
                    )
                }
            }

            // ⑤ 右侧 7 天周历（只点亮当前成员自己的打卡）
            renderWeekStrip(views, context, snapshot, widgetId, targetId, isIncognito, targetName, previewMode, useClassic, lightPalette, darkPalette, isCurrentlyDark)

            return views
        }

        private fun renderWeekStrip(
            views: RemoteViews,
            context: Context,
            snapshot: JSONObject?,
            widgetId: Int,
            targetPooperId: String,
            isIncognito: Boolean,
            targetName: String,
            previewMode: Boolean = false,
            useClassic: Boolean = true,
            lightPalette: PoopWidgetPalette? = null,
            darkPalette: PoopWidgetPalette? = null,
            isCurrentlyDark: Boolean = false,
        ) {
            val weekDays = snapshot?.optJSONArray("weekDays") ?: return

            val numViewIds = intArrayOf(
                R.id.tv_cell_num_0, R.id.tv_cell_num_1, R.id.tv_cell_num_2,
                R.id.tv_cell_num_3, R.id.tv_cell_num_4, R.id.tv_cell_num_5,
                R.id.tv_cell_num_6,
            )
            val wkViewIds = intArrayOf(
                R.id.tv_cell_wk_0, R.id.tv_cell_wk_1, R.id.tv_cell_wk_2,
                R.id.tv_cell_wk_3, R.id.tv_cell_wk_4, R.id.tv_cell_wk_5,
                R.id.tv_cell_wk_6,
            )
            val dotViewIds = intArrayOf(
                R.id.dot_cell_0, R.id.dot_cell_1, R.id.dot_cell_2,
                R.id.dot_cell_3, R.id.dot_cell_4, R.id.dot_cell_5,
                R.id.dot_cell_6,
            )
            val cellViewIds = intArrayOf(
                R.id.cell_0, R.id.cell_1, R.id.cell_2,
                R.id.cell_3, R.id.cell_4, R.id.cell_5,
                R.id.cell_6,
            )
            val cellBgViewIds = intArrayOf(
                R.id.iv_cell_bg_0, R.id.iv_cell_bg_1, R.id.iv_cell_bg_2,
                R.id.iv_cell_bg_3, R.id.iv_cell_bg_4, R.id.iv_cell_bg_5,
                R.id.iv_cell_bg_6,
            )
            val cellStrokeViewIds = intArrayOf(
                R.id.iv_cell_stroke_0, R.id.iv_cell_stroke_1, R.id.iv_cell_stroke_2,
                R.id.iv_cell_stroke_3, R.id.iv_cell_stroke_4, R.id.iv_cell_stroke_5,
                R.id.iv_cell_stroke_6,
            )
            val todayDateKey = WidgetRenderHelper.todayDateKey()

            // 检查快照的 7 天是否包含今天；若已跨入新一周且用户尚未打开 App，
            // 按当前系统日期与 weekStartsOnSunday 实时重建本周 7 天，避免一直显示上周周历。
            val snapshotByDate = HashMap<String, JSONObject>(weekDays.length())
            var containsToday = false
            for (i in 0 until weekDays.length()) {
                val obj = weekDays.optJSONObject(i) ?: continue
                val ds = obj.optString("dateStr", "")
                if (ds.isNotEmpty()) {
                    snapshotByDate[ds] = obj
                    if (ds == todayDateKey) containsToday = true
                }
            }
            val weekStartsOnSunday = snapshot.optBoolean("weekStartsOnSunday", false)
            val fallbackWeek = if (!containsToday) {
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
                    val dn = cal.get(java.util.Calendar.DAY_OF_MONTH)
                    val wl = wkLabels[(cal.get(java.util.Calendar.DAY_OF_WEEK) - 1) % 7]
                    cal.add(java.util.Calendar.DAY_OF_YEAR, 1)
                    Triple(ds, dn, wl)
                }
            } else {
                null
            }

            for (i in 0 until 7) {
                val dayObj: JSONObject?
                val dayNum: Int
                val dateStr: String
                val wkLabel: String?
                if (fallbackWeek != null) {
                    val (ds, dn, wl) = fallbackWeek[i]
                    dateStr = ds
                    dayNum = dn
                    wkLabel = wl
                    dayObj = snapshotByDate[ds]
                } else {
                    if (i >= weekDays.length()) break
                    dayObj = weekDays.optJSONObject(i) ?: continue
                    dayNum = dayObj.optInt("dayNum", i + 1)
                    dateStr = dayObj.optString("dateStr", "")
                    wkLabel = dayObj.optString("weekdayLabel", "").takeIf { it.isNotEmpty() }
                }
                // 与今日次数保持一致：以实时设备日期判定「今天」，跨日定时刷新后昨天的格子不再保持橙色高亮
                val isToday = if (dateStr.isNotEmpty()) {
                    dateStr == todayDateKey
                } else {
                    dayObj?.optBoolean("isToday", false) ?: false
                }

                // 优先用「该成员在这一天的次数」；快照缺失时退回全家汇总计数。
                val pooperCounts = dayObj?.optJSONObject("pooperCounts")
                val ownCount = if (dayObj == null) {
                    0
                } else if (targetPooperId.isNotEmpty()) {
                    pooperCounts?.optInt(targetPooperId, 0) ?: 0
                } else {
                    dayObj.optInt("count", 0)
                }

                if (wkLabel != null) {
                    views.setTextViewText(wkViewIds[i], wkLabel)
                }
                views.setTextViewText(numViewIds[i], dayNum.toString())
                views.setViewVisibility(dotViewIds[i], if (ownCount > 0) View.VISIBLE else View.INVISIBLE)
                if (useClassic || lightPalette == null || darkPalette == null) {
                    PoopWidgetStyler.setClassicTextColorRes(
                        views,
                        wkViewIds[i],
                        if (isToday) R.color.widget_brand_ink else R.color.widget_ink_3,
                        context,
                    )
                    PoopWidgetStyler.setClassicTextColorRes(
                        views,
                        numViewIds[i],
                        if (isToday) R.color.widget_brand_ink else R.color.widget_ink,
                        context,
                    )
                    views.setViewVisibility(cellBgViewIds[i], View.GONE)
                    views.setViewVisibility(cellStrokeViewIds[i], View.GONE)
                    views.setInt(dotViewIds[i], "setColorFilter", Color.TRANSPARENT)
                    views.setInt(
                        cellViewIds[i],
                        "setBackgroundResource",
                        if (isToday) R.drawable.bg_cell_today else R.drawable.bg_cell_normal,
                    )
                } else {
                    PoopWidgetStyler.setDynamicTextColor(
                        views,
                        wkViewIds[i],
                        if (isToday) lightPalette.brandInk else lightPalette.ink3,
                        if (isToday) darkPalette.brandInk else darkPalette.ink3,
                        isCurrentlyDark,
                    )
                    PoopWidgetStyler.setDynamicTextColor(
                        views,
                        numViewIds[i],
                        if (isToday) lightPalette.brandInk else lightPalette.ink,
                        if (isToday) darkPalette.brandInk else darkPalette.ink,
                        isCurrentlyDark,
                    )
                    views.setInt(cellViewIds[i], "setBackgroundColor", Color.TRANSPARENT)
                    PoopWidgetStyler.applyTintedDrawable(
                        views,
                        cellBgViewIds[i],
                        R.drawable.bg_widget_cell_tintable,
                        if (isToday) lightPalette.brandSoft else lightPalette.surface2,
                        if (isToday) darkPalette.brandSoft else darkPalette.surface2,
                        isCurrentlyDark,
                    )
                    if (isToday) {
                        PoopWidgetStyler.applyTintedDrawable(
                            views,
                            cellStrokeViewIds[i],
                            R.drawable.bg_widget_cell_stroke_tintable,
                            lightPalette.brandFill,
                            darkPalette.brandFill,
                            isCurrentlyDark,
                        )
                    } else {
                        views.setViewVisibility(cellStrokeViewIds[i], View.GONE)
                    }
                    PoopWidgetStyler.setDynamicColorFilter(
                        views,
                        dotViewIds[i],
                        lightPalette.brandFill,
                        darkPalette.brandFill,
                        isCurrentlyDark,
                    )
                }

                val label = if (isIncognito) {
                    "$targetName $dateStr 放空 $ownCount 次，点击查看当天详情"
                } else {
                    "$targetName $dateStr 打卡 $ownCount 次，点击查看当天详情"
                }
                views.setContentDescription(cellViewIds[i], label)

                if (!previewMode && dateStr.isNotEmpty()) {
                    views.setOnClickPendingIntent(
                        cellViewIds[i],
                        WidgetRenderHelper.buildOpenAppPendingIntent(
                            context,
                            "poopedyet://calendar?date=$dateStr",
                            WidgetRenderHelper.widgetRequestCode(widgetId, 30 + i),
                        ),
                    )
                }
            }
        }
    }
}
