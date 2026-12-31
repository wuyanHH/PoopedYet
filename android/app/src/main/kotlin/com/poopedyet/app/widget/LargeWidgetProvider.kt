package com.poopedyet.app.widget

import android.appwidget.AppWidgetManager
import android.content.Context
import android.graphics.Color
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import com.poopedyet.app.R
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * 屙了么 · 桌面大号组件 (4×4) —— 现代卡片风「家庭健康看板」。
 *
 * ## 多人组件的分工（这块最容易做乱）
 *
 * 4×4 同时显示好几个人，所以「进行中」不能只有一个全局状态：
 *
 * | 位置 | 反映谁的状态 | 点它做什么 |
 * |---|---|---|
 * | 每一行 | **该行那一位**自己的计时 | 在屙 → 结束 TA 的计时；否则 → 为 TA 开屙 |
 * | 顶部成员胶囊 | 本组件绑定的那一位 | 拉起成员选择浮层 |
 * | 底部主按钮 | **绑定那一位**（胶囊上的人） | 在屙 → 结束；否则 → 开屙 |
 *
 * 这样「谁在屙」是逐行呈现的：xiaojie 开着计时，haohao 那一行照样是常态，
 * 底部按钮也只看绑定成员 —— 不会出现「随便谁在屙，整块卡都变成完成」。
 *
 * ## 其他
 *
 * - 已归档成员不占看板位置；
 * - 所有开屙 / 完成都在后台写库（[WidgetActionReceiver]），不打开 App；
 * - 便签卡是弹性区，成员多、便签长时自动让位，底部按钮永远贴底。
 */
class LargeWidgetProvider : BasePoopWidgetProvider() {

    override fun refreshWidgets(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        updateWidgets(context, appWidgetManager, appWidgetIds)
    }

    companion object {

        /** 大号组件最多直排展示的成员数，超出部分在第 3 行汇总。 */
        private const val MAX_ROWS = 3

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
            val views = RemoteViews(context.packageName, R.layout.widget_large)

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
            val familyMembers = snapshot?.optJSONArray("familyMembers")
            val now = Date()
            val todayDateStr = WidgetRenderHelper.todayDateKey(now)
            val snapDateStr = todaySummary?.optString("dateStr", "") ?: ""
            val isSameDay = snapDateStr.isEmpty() || snapDateStr == todayDateStr
            val weekdayName = if (isSameDay) {
                todaySummary?.optString("weekdayName", "")?.takeIf { it.isNotEmpty() }
                    ?: SimpleDateFormat("EEE", Locale.CHINA).format(now)
            } else {
                SimpleDateFormat("EEE", Locale.CHINA).format(now)
            }
            val dateLabel = "${SimpleDateFormat("M月d日", Locale.CHINA).format(now)} $weekdayName"

            // ① 当前实例绑定的成员（预览模式优先使用外部指定成员）；没有绑定则跟随 App 的默认成员
            val boundPooperId = if (previewMode) overridePooperId else WidgetDataProvider.getWidgetPooperId(context, widgetId)
            val members = collectActiveMembers(snapshot, boundPooperId)
            val capsuleMember = members.firstOrNull { it.optString("id", "") == boundPooperId }
                ?: snapshot?.optJSONObject("defaultPooper")

            val primaryId = capsuleMember?.optString("id", "") ?: ""
            val primaryLive = WidgetRenderHelper.liveStateOf(familyMembers, primaryId)

            // 统一应用皮肤底色、描边与基础文字色
            val rowBgIds = intArrayOf(R.id.iv_f_row_bg_0, R.id.iv_f_row_bg_1, R.id.iv_f_row_bg_2)
            val rowBtnBgIds = intArrayOf(R.id.iv_f_btn_bg_0, R.id.iv_f_btn_bg_1, R.id.iv_f_btn_bg_2)
            if (useClassic) {
                views.setViewVisibility(R.id.iv_large_skin_bg, View.GONE)
                views.setViewVisibility(R.id.iv_large_skin_stroke, View.GONE)
                views.setViewVisibility(R.id.iv_large_switch_bg, View.GONE)
                views.setViewVisibility(R.id.iv_summary_card_bg, View.GONE)
                views.setViewVisibility(R.id.iv_btn_large_start_bg, View.GONE)
                views.setViewVisibility(R.id.iv_btn_large_backfill_bg, View.GONE)
                views.setViewVisibility(R.id.iv_btn_large_calendar_bg, View.GONE)
                views.setInt(R.id.widget_large_root, "setBackgroundResource", R.drawable.bg_widget_paper)
                views.setInt(R.id.btn_large_switch_pooper, "setBackgroundResource", R.drawable.bg_stat_pill)
                views.setInt(R.id.layout_summary_card, "setBackgroundResource", R.drawable.bg_member_row)
                views.setInt(R.id.btn_large_backfill, "setBackgroundResource", R.drawable.bg_btn_ghost)
                views.setInt(R.id.btn_large_calendar, "setBackgroundResource", R.drawable.bg_btn_ghost)
                // 经典模式使用动态 @color/widget_* 资源绑定，杜绝系统深浅切换撕裂
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_large_title, R.color.widget_ink, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_large_pooper_name, R.color.widget_ink, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_large_date, R.color.widget_ink_3, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_week_summary, R.color.widget_ink, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_note_content, R.color.widget_ink_2, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_note_tag, R.color.widget_brand_ink, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_btn_large_start_text, R.color.widget_on_brand, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_btn_large_backfill_text, R.color.widget_ink, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_btn_large_calendar_text, R.color.widget_ink, context)
                views.setInt(R.id.iv_large_chevron, "setColorFilter", Color.TRANSPARENT)
                views.setInt(R.id.iv_btn_large_start_icon, "setColorFilter", Color.TRANSPARENT)
            } else {
                views.setInt(R.id.widget_large_root, "setBackgroundColor", Color.TRANSPARENT)
                views.setInt(R.id.btn_large_switch_pooper, "setBackgroundColor", Color.TRANSPARENT)
                views.setInt(R.id.layout_summary_card, "setBackgroundColor", Color.TRANSPARENT)
                views.setInt(R.id.btn_large_start, "setBackgroundColor", Color.TRANSPARENT)
                views.setInt(R.id.btn_large_backfill, "setBackgroundColor", Color.TRANSPARENT)
                views.setInt(R.id.btn_large_calendar, "setBackgroundColor", Color.TRANSPARENT)
                val lgBristol = capsuleMember?.takeIf { !it.isNull("lastBristolType") }?.optInt("lastBristolType")
                val lgStreak = capsuleMember?.optInt("streakDays", 0) ?: 0
                val lgTodayCount = if (isSameDay) (capsuleMember?.optInt("todayCount", 0) ?: 0) else 0
                PoopWidgetStyler.applyCardBackground(
                    views = views,
                    bgViewId = R.id.iv_large_skin_bg,
                    strokeViewId = R.id.iv_large_skin_stroke,
                    lightPalette = lightPalette,
                    darkPalette = darkPalette,
                    isCurrentlyDark = isCurrentlyDark,
                    isLive = primaryLive.isLive,
                    lastBristolType = lgBristol,
                    streakDays = lgStreak,
                    aspectW = 320,
                    aspectH = 320,
                    todayCount = lgTodayCount,
                )
                PoopWidgetStyler.applyTintedDrawable(views, R.id.iv_large_switch_bg, R.drawable.bg_widget_pill_tintable, lightPalette.surface2, darkPalette.surface2, isCurrentlyDark)
                PoopWidgetStyler.applyTintedDrawable(views, R.id.iv_summary_card_bg, R.drawable.bg_widget_row_tintable, lightPalette.surface2, darkPalette.surface2, isCurrentlyDark)
                PoopWidgetStyler.applyActionPill(
                    views = views,
                    pillBgViewId = R.id.iv_btn_large_start_bg,
                    lightPalette = lightPalette,
                    darkPalette = darkPalette,
                    isCurrentlyDark = isCurrentlyDark,
                    isLive = primaryLive.isLive,
                )
                PoopWidgetStyler.applyTintedDrawable(views, R.id.iv_btn_large_backfill_bg, R.drawable.bg_widget_cell_tintable, lightPalette.surface2, darkPalette.surface2, isCurrentlyDark)
                PoopWidgetStyler.applyTintedDrawable(views, R.id.iv_btn_large_calendar_bg, R.drawable.bg_widget_cell_tintable, lightPalette.surface2, darkPalette.surface2, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_large_title, lightPalette.ink, darkPalette.ink, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_large_pooper_name, lightPalette.ink, darkPalette.ink, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_large_date, lightPalette.ink3, darkPalette.ink3, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_week_summary, lightPalette.ink, darkPalette.ink, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_note_content, lightPalette.ink2, darkPalette.ink2, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_note_tag, lightPalette.brandInk, darkPalette.brandInk, isCurrentlyDark)
                val btnLightFg = if (primaryLive.isLive) lightPalette.onLiveFill else lightPalette.onBrand
                val btnDarkFg = if (primaryLive.isLive) darkPalette.onLiveFill else darkPalette.onBrand
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_btn_large_start_text, btnLightFg, btnDarkFg, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_btn_large_backfill_text, lightPalette.ink, darkPalette.ink, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_btn_large_calendar_text, lightPalette.ink, darkPalette.ink, isCurrentlyDark)
                PoopWidgetStyler.setDynamicColorFilter(views, R.id.iv_large_chevron, lightPalette.ink3, darkPalette.ink3, isCurrentlyDark)
                PoopWidgetStyler.setDynamicColorFilter(views, R.id.iv_btn_large_start_icon, btnLightFg, btnDarkFg, isCurrentlyDark)
            }

            // ② 顶部标题 + 成员胶囊 + 日期
            views.setTextViewText(
                R.id.tv_large_title,
                if (isIncognito) "PoopedYet · 日常轻体" else "屙了么 · 家庭看板",
            )
            views.setTextViewText(R.id.tv_large_date, dateLabel)

            // 头像由 WidgetAvatarHelper.bitmapCache 共享管理，严禁外部回收
            views.setImageViewBitmap(
                R.id.iv_large_avatar,
                WidgetAvatarHelper.createAvatarBitmap(context, capsuleMember, 20),
            )
            views.setTextViewText(
                R.id.tv_large_pooper_name,
                capsuleMember?.optString("name", "我") ?: "我",
            )

            if (!previewMode) {
                val switchPendingIntent = WidgetRenderHelper.buildConfigPendingIntent(context, widgetId, 1)
                views.setOnClickPendingIntent(R.id.btn_large_switch_pooper, switchPendingIntent)
                views.setOnClickPendingIntent(R.id.iv_large_chevron, switchPendingIntent)

                // ③ 卡片整体点击（打开主页）—— 只有这一处是有意进 App 的
                views.setOnClickPendingIntent(
                    R.id.widget_large_root,
                    WidgetRenderHelper.buildOpenAppPendingIntent(
                        context,
                        "poopedyet://main",
                        WidgetRenderHelper.widgetRequestCode(widgetId, 0),
                    ),
                )
            }

            // ④ 家庭成员行（绑定的那位已置顶）
            val memberCount = members.size
            val rowIds = intArrayOf(R.id.row_f_0, R.id.row_f_1, R.id.row_f_2)
            val avatarIds = intArrayOf(R.id.iv_f_avatar_0, R.id.iv_f_avatar_1, R.id.iv_f_avatar_2)
            val nameIds = intArrayOf(R.id.tv_f_name_0, R.id.tv_f_name_1, R.id.tv_f_name_2)
            val statusIds = intArrayOf(R.id.tv_f_time_0, R.id.tv_f_time_1, R.id.tv_f_time_2)
            val chronoIds = intArrayOf(R.id.tv_f_chrono_0, R.id.tv_f_chrono_1, R.id.tv_f_chrono_2)
            val buttonIds = intArrayOf(R.id.btn_f_0, R.id.btn_f_1, R.id.btn_f_2)

            for (i in 0 until MAX_ROWS) {
                // 前 MAX_ROWS 位正常展示；如果还有更多人，最后一行变成「还有 N 位」入口。
                val isOverflowRow = i == MAX_ROWS - 1 && memberCount > MAX_ROWS
                val member = if (!isOverflowRow && i < memberCount) members.getOrNull(i) else null

                if (member == null && !isOverflowRow) {
                    views.setChronometer(chronoIds[i], SystemClock.elapsedRealtime(), null, false)
                    views.setViewVisibility(chronoIds[i], View.GONE)
                    views.setViewVisibility(rowIds[i], View.GONE)
                    continue
                }

                views.setViewVisibility(rowIds[i], View.VISIBLE)
                if (useClassic) {
                    views.setViewVisibility(rowBgIds[i], View.GONE)
                    views.setViewVisibility(rowBtnBgIds[i], View.GONE)
                    views.setInt(rowIds[i], "setBackgroundResource", R.drawable.bg_member_row)
                    views.setInt(buttonIds[i], "setBackgroundResource", R.drawable.bg_badge_soft)
                    PoopWidgetStyler.setClassicTextColorRes(views, nameIds[i], R.color.widget_ink, context)
                    PoopWidgetStyler.setClassicTextColorRes(views, buttonIds[i], R.color.widget_brand_ink, context)
                } else {
                    views.setInt(rowIds[i], "setBackgroundColor", Color.TRANSPARENT)
                    views.setInt(buttonIds[i], "setBackgroundColor", Color.TRANSPARENT)
                    PoopWidgetStyler.applyTintedDrawable(views, rowBgIds[i], R.drawable.bg_widget_row_tintable, lightPalette.surface2, darkPalette.surface2, isCurrentlyDark)
                    PoopWidgetStyler.applyTintedDrawable(views, rowBtnBgIds[i], R.drawable.bg_widget_pill_tintable, lightPalette.brandSoft, darkPalette.brandSoft, isCurrentlyDark)
                    PoopWidgetStyler.setDynamicTextColor(views, nameIds[i], lightPalette.ink, darkPalette.ink, isCurrentlyDark)
                    PoopWidgetStyler.setDynamicTextColor(views, buttonIds[i], lightPalette.brandInk, darkPalette.brandInk, isCurrentlyDark)
                }

                if (isOverflowRow) {
                    val more = memberCount - (MAX_ROWS - 1)
                    views.setImageViewResource(avatarIds[i], R.drawable.ic_widget_avatar_placeholder)
                    views.setTextViewText(nameIds[i], "还有 $more 位家庭成员")
                    views.setChronometer(chronoIds[i], SystemClock.elapsedRealtime(), null, false)
                    views.setViewVisibility(chronoIds[i], View.GONE)
                    views.setViewVisibility(statusIds[i], View.VISIBLE)
                    if (useClassic) {
                        PoopWidgetStyler.setClassicTextColorRes(views, statusIds[i], R.color.widget_ink_3, context)
                    } else {
                        PoopWidgetStyler.setDynamicTextColor(views, statusIds[i], lightPalette.ink3, darkPalette.ink3, isCurrentlyDark)
                    }
                    views.setTextViewText(
                        statusIds[i],
                        if (isIncognito) "打开屙了么查看全员" else "打开屙了么查看全员记录",
                    )
                    views.setTextViewText(buttonIds[i], "查看全部")
                    if (!previewMode) {
                        views.setOnClickPendingIntent(
                            rowIds[i],
                            WidgetRenderHelper.buildOpenAppPendingIntent(
                                context,
                                "poopedyet://main",
                                WidgetRenderHelper.widgetRequestCode(widgetId, 50 + i),
                            ),
                        )
                        views.setOnClickPendingIntent(
                            buttonIds[i],
                            WidgetRenderHelper.buildOpenAppPendingIntent(
                                context,
                                "poopedyet://main",
                                WidgetRenderHelper.widgetRequestCode(widgetId, 60 + i),
                            ),
                        )
                    }
                    continue
                }

                val id = member!!.optString("id", "")
                val name = member.optString("name", "我")
                val todayCount = if (isSameDay) member.optInt("todayCount", 0) else 0
                val lastTimeDesc = WidgetDataProvider.optNullableString(member, "lastTimeDesc")
                val lastTimeStr = WidgetDataProvider.optNullableString(member, "lastTimeStr")

                // 这一位**自己**在不在屙 —— 逐行独立判断，互不影响
                val memberLive = WidgetRenderHelper.liveStateOf(familyMembers, id)

                views.setImageViewBitmap(
                    avatarIds[i],
                    WidgetAvatarHelper.createAvatarBitmap(context, member, 32),
                )
                views.setTextViewText(nameIds[i], name)

                if (memberLive.isLive) {
                    // 使用原生 Chronometer 实现秒级实时跳动；离屏预览模式直接填静态经过时间避免 00:00
                    val elapsedMs = (System.currentTimeMillis() - memberLive.startedAtMillis).coerceAtLeast(0L)
                    views.setViewVisibility(statusIds[i], View.GONE)
                    views.setViewVisibility(chronoIds[i], View.VISIBLE)
                    if (useClassic) {
                        PoopWidgetStyler.setClassicTextColorRes(views, chronoIds[i], R.color.widget_live, context)
                    } else {
                        PoopWidgetStyler.setDynamicTextColor(views, chronoIds[i], lightPalette.live, darkPalette.live, isCurrentlyDark)
                    }
                    if (previewMode) {
                        val prefix = if (isIncognito) "放空中 · " else "已进行 · "
                        views.setChronometer(chronoIds[i], SystemClock.elapsedRealtime(), null, false)
                        views.setTextViewText(chronoIds[i], "$prefix${WidgetRenderHelper.formatElapsedForPreview(elapsedMs)}")
                    } else {
                        val chronoBase = SystemClock.elapsedRealtime() - elapsedMs
                        val chronoFormat = if (isIncognito) "放空中 · %s" else "已进行 · %s"
                        views.setChronometer(chronoIds[i], chronoBase, chronoFormat, true)
                    }
                    val isRowStarting = memberLive.recordId.isEmpty()
                    views.setTextViewText(
                        buttonIds[i],
                        when {
                            isRowStarting -> "开启中"
                            isIncognito -> "结束"
                            else -> "完成"
                        },
                    )

                    if (!previewMode) {
                        val rowActionIntent = if (isRowStarting) {
                            WidgetRenderHelper.buildFinishPendingIntent(context, "", widgetId, 10 + i, id)
                        } else {
                            WidgetRenderHelper.buildFinishPendingIntent(
                                context, memberLive.recordId, widgetId, 10 + i,
                            )
                        }
                        views.setOnClickPendingIntent(rowIds[i], rowActionIntent)
                        views.setOnClickPendingIntent(buttonIds[i], rowActionIntent)
                    }
                } else {
                    views.setChronometer(chronoIds[i], SystemClock.elapsedRealtime(), null, false)
                    views.setViewVisibility(chronoIds[i], View.GONE)
                    views.setViewVisibility(statusIds[i], View.VISIBLE)
                    views.setTextViewText(
                        statusIds[i],
                        buildStatusText(todayCount, lastTimeDesc, lastTimeStr, isIncognito),
                    )
                    if (useClassic) {
                        PoopWidgetStyler.setClassicTextColorRes(views, statusIds[i], R.color.widget_ink_3, context)
                    } else {
                        PoopWidgetStyler.setDynamicTextColor(views, statusIds[i], lightPalette.ink3, darkPalette.ink3, isCurrentlyDark)
                    }
                    views.setTextViewText(
                        buttonIds[i],
                        if (isIncognito) "放空" else if (i == 0) "记一次" else "帮记",
                    )

                    // 行点击与按钮点击都落到「为这位成员开屙」，一次点击即达。
                    if (!previewMode) {
                        val startIntent = WidgetRenderHelper.buildStartPendingIntent(
                            context, id, widgetId, 20 + i,
                        )
                        views.setOnClickPendingIntent(rowIds[i], startIntent)
                        views.setOnClickPendingIntent(buttonIds[i], startIntent)
                    }
                }
            }

            // ⑤ 本周小结 + 本周节律 + 最近一条便签
            //
            // 这块原来是「最新便签速记」，占着整卡最贵的位置却常年空白。
            // 便签本身没问题，问题在于它是低频内容、还只读 —— 不该占近四成高度。
            // 现在主信息换成真正有参考价值的本周统计与节律，便签退成一行。
            val weekDaysJson = snapshot?.optJSONArray("weekDays")
            // 跨周校验：若快照 7 天不包含今天，说明已进入新一周且用户尚未打开 App，
            // 此时本周统计归零并按当前系统日期重建本周 7 天，避免继续高亮昨天或展示上周总次数。
            var weekContainsToday = false
            if (weekDaysJson != null) {
                for (i in 0 until weekDaysJson.length()) {
                    if (weekDaysJson.optJSONObject(i)?.optString("dateStr", "") == todayDateStr) {
                        weekContainsToday = true
                        break
                    }
                }
            }
            val weekly = if (weekContainsToday) snapshot?.optJSONObject("weeklySummary") else null
            val weeklyTotal = weekly?.optInt("totalCount", 0) ?: 0
            val weeklyActiveDays = weekly?.optInt("activeDays", 0) ?: 0
            val topName = WidgetDataProvider.optNullableString(weekly, "mostActiveName")

            views.setTextViewText(
                R.id.tv_week_summary,
                when {
                    weeklyTotal <= 0 ->
                        if (isIncognito) "本周还没有轻体记录" else "本周还没有记录"
                    topName != null ->
                        "本周 ${if (isIncognito) "轻体 " else ""}$weeklyTotal 次 · $weeklyActiveDays 天有记录 · 最勤 $topName"
                    else -> "本周 $weeklyTotal 次 · $weeklyActiveDays 天有记录"
                },
            )

            // 本周节律：一格一天，「一3」= 周一 3 次；没记录显示成「一·」，今天那格高亮。
            val weekCellIds = intArrayOf(
                R.id.tv_wd_0, R.id.tv_wd_1, R.id.tv_wd_2, R.id.tv_wd_3,
                R.id.tv_wd_4, R.id.tv_wd_5, R.id.tv_wd_6,
            )
            val fallbackWeek = if (!weekContainsToday) {
                val weekStartsOnSunday = snapshot?.optBoolean("weekStartsOnSunday", false) ?: false
                val cal = java.util.Calendar.getInstance()
                val dow = cal.get(java.util.Calendar.DAY_OF_WEEK)
                val backDays = if (weekStartsOnSunday) {
                    dow - java.util.Calendar.SUNDAY
                } else {
                    (dow - java.util.Calendar.MONDAY + 7) % 7
                }
                cal.add(java.util.Calendar.DAY_OF_YEAR, -backDays)
                val dateFmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
                val wkLabels = arrayOf("日", "一", "二", "三", "四", "五", "六")
                List(7) {
                    val ds = dateFmt.format(cal.time)
                    val wl = wkLabels[(cal.get(java.util.Calendar.DAY_OF_WEEK) - 1) % 7]
                    cal.add(java.util.Calendar.DAY_OF_YEAR, 1)
                    ds to wl
                }
            } else {
                null
            }
            for (i in weekCellIds.indices) {
                val day = if (weekContainsToday) weekDaysJson?.optJSONObject(i) else null
                val dateStr = fallbackWeek?.get(i)?.first ?: day?.optString("dateStr", "").orEmpty()
                val label = fallbackWeek?.get(i)?.second ?: day?.optString("weekdayLabel", "").orEmpty()
                val count = if (weekContainsToday) (day?.optInt("count", 0) ?: 0) else 0
                val isToday = dateStr == todayDateStr

                views.setTextViewText(
                    weekCellIds[i],
                    if (count > 0) "$label$count" else "$label·",
                )
                if (useClassic) {
                    PoopWidgetStyler.setClassicTextColorRes(
                        views,
                        weekCellIds[i],
                        if (count > 0 || isToday) R.color.widget_brand_ink else R.color.widget_ink_3,
                        context,
                    )
                    views.setInt(
                        weekCellIds[i],
                        "setBackgroundResource",
                        if (isToday) R.drawable.bg_cell_today else R.drawable.bg_cell_normal,
                    )
                } else {
                    PoopWidgetStyler.setDynamicTextColor(
                        views,
                        weekCellIds[i],
                        if (count > 0 || isToday) lightPalette.brandInk else lightPalette.ink3,
                        if (count > 0 || isToday) darkPalette.brandInk else darkPalette.ink3,
                        isCurrentlyDark,
                    )
                    PoopWidgetStyler.setDynamicBackgroundColor(
                        views,
                        weekCellIds[i],
                        if (isToday) lightPalette.brandSoft else lightPalette.cardBg,
                        if (isToday) darkPalette.brandSoft else darkPalette.cardBg,
                        isCurrentlyDark,
                    )
                }
            }

            val recentNote = snapshot?.optJSONObject("recentNote")
            if (recentNote != null) {
                val pooperName = recentNote.optString("pooperName", "我")
                val timeStr = recentNote.optString("timeStr", "")
                val text = recentNote.optString("text", "")

                views.setViewVisibility(R.id.layout_recent_note, View.VISIBLE)
                views.setTextViewText(R.id.tv_note_content, "$pooperName · $timeStr · $text")
                views.setTextViewText(R.id.tv_note_tag, if (isIncognito) "#轻松" else "#顺畅")
            } else {
                // 没便签就把整行收起来，不再留一句「暂无便签」占地方
                views.setViewVisibility(R.id.layout_recent_note, View.GONE)
            }

            // ⑥ 底部主按钮：跟随**胶囊上这一位**
            //
            // 其余成员各自的进度已经显示在各自那一行上；大按钮不该被
            // 「随便谁在屙」牵着走，否则用户点「完成打卡」结束的是别人的计时。
            if (primaryLive.isLive) {
                val isPrimaryStarting = primaryLive.recordId.isEmpty()
                views.setTextViewText(
                    R.id.tv_btn_large_start_text,
                    when {
                        isPrimaryStarting -> "开启中…"
                        isIncognito -> "放空达成"
                        else -> "完成打卡"
                    },
                )
                views.setImageViewResource(R.id.iv_btn_large_start_icon, R.drawable.ic_widget_action_finish)
                if (useClassic) {
                    views.setInt(R.id.btn_large_start, "setBackgroundResource", R.drawable.bg_btn_live)
                }

                if (!previewMode) {
                    if (isPrimaryStarting) {
                        views.setOnClickPendingIntent(
                            R.id.btn_large_start,
                            WidgetRenderHelper.buildFinishPendingIntent(context, "", widgetId, 2, primaryId),
                        )
                    } else {
                        views.setOnClickPendingIntent(
                            R.id.btn_large_start,
                            WidgetRenderHelper.buildFinishPendingIntent(
                                context, primaryLive.recordId, widgetId, 2,
                            ),
                        )
                    }
                }
            } else {
                views.setTextViewText(
                    R.id.tv_btn_large_start_text,
                    if (isIncognito) "减负放空" else "极速开屙",
                )
                views.setImageViewResource(R.id.iv_btn_large_start_icon, R.drawable.ic_widget_action_start)
                if (useClassic) {
                    views.setInt(R.id.btn_large_start, "setBackgroundResource", R.drawable.bg_btn_brand)
                }

                if (!previewMode) {
                    views.setOnClickPendingIntent(
                        R.id.btn_large_start,
                        WidgetRenderHelper.buildStartPendingIntent(context, primaryId, widgetId, 3),
                    )
                }
            }

            // 补录便签与打开月历都需要见到完整界面，这两处保留进 App。
            if (!previewMode) {
                views.setOnClickPendingIntent(
                    R.id.btn_large_backfill,
                    WidgetRenderHelper.buildOpenAppPendingIntent(
                        context,
                        "poopedyet://action/create_manual",
                        WidgetRenderHelper.widgetRequestCode(widgetId, 40),
                    ),
                )
                views.setOnClickPendingIntent(
                    R.id.btn_large_calendar,
                    WidgetRenderHelper.buildOpenAppPendingIntent(
                        context,
                        "poopedyet://calendar",
                        WidgetRenderHelper.widgetRequestCode(widgetId, 41),
                    ),
                )
            }

            return views
        }

        /**
         * 取出可以上「家庭看板」的成员：**归档的不算**，绑定的那位**置顶**。
         *
         * 置顶而不是加高亮边框，是因为 4×4 的每一行都已经被填满，
         * 再加边框会和「记一次」按钮抢注意力；顺序本身就是最好的强调。
         */
        private fun collectActiveMembers(snapshot: JSONObject?, boundPooperId: String?): List<JSONObject> {
            val familyMembers = snapshot?.optJSONArray("familyMembers") ?: return emptyList()

            val active = mutableListOf<JSONObject>()
            for (i in 0 until familyMembers.length()) {
                val member = familyMembers.optJSONObject(i) ?: continue
                if (member.optBoolean("isArchived", false)) continue
                active.add(member)
            }

            if (boundPooperId != null) {
                val index = active.indexOfFirst { it.optString("id", "") == boundPooperId }
                if (index > 0) {
                    active.add(0, active.removeAt(index))
                }
            }
            return active
        }

        /** 成员状态行：「今日 2 次 · 上次 14:15」/「昨天 19:40」/「还没有记录」。 */
        private fun buildStatusText(
            todayCount: Int,
            lastTimeDesc: String?,
            lastTimeStr: String?,
            isIncognito: Boolean,
        ): String {
            val verb = if (isIncognito) "放空" else "记录"
            return when {
                todayCount > 0 && lastTimeStr != null ->
                    "今日 $todayCount 次 · 上次 $lastTimeStr"
                todayCount > 0 -> "今日 $todayCount 次"
                lastTimeDesc != null && lastTimeStr != null -> "$lastTimeDesc $lastTimeStr"
                lastTimeDesc != null -> lastTimeDesc
                else -> "还没有$verb"
            }
        }
    }
}
