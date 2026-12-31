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
 * 屙了么 · 桌面小号组件 (2×2) —— 现代卡片风「成员打卡卡」。
 *
 * 交互设计：
 * 1. 顶部成员区（40dp 真实头像 + 15sp 姓名）整块可点，原地拉起成员选择浮层，
 *    每个组件实例独立绑定自己的屙屎人，互不干扰；
 * 2. **整张卡只反映绑定这一位的状态**：TA 没在屙，哪怕别人正开着计时，
 *    这张卡也依然是常态 —— 否则点「完成打卡」会结束别人的记录；
 * 3. 点「现在开屙 / 完成打卡」在后台直接写库，**不把用户拽进 App**
 *    （见 [WidgetActionReceiver]）；
 * 4. 进行中状态由系统级原生 Chronometer 驱动跳秒，静态快照不会导致计时停摆。
 */
class SmallWidgetProvider : BasePoopWidgetProvider() {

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
            val views = RemoteViews(context.packageName, R.layout.widget_small)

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

            // ① 读取当前实例独立绑定的成员（预览模式优先使用外部指定成员）；未绑定则回退到 App 的默认成员
            val boundPooperId = if (previewMode) overridePooperId else WidgetDataProvider.getWidgetPooperId(context, widgetId)
            val currentMember = WidgetRenderHelper.findMember(familyMembers, boundPooperId)
            val targetMember = currentMember ?: defaultPooper
            val targetId = targetMember?.optString("id", "") ?: ""
            val targetName = targetMember?.optString("name", "我") ?: "我"

            // ② 只看「当前这位」在不在屙。
            //
            // 以前读的是顶层 liveSession（全家最新的一条进行中记录），于是家里
            // 任何一个人开屙，这张只显示我自己的卡片也会切成「完成打卡」——
            // 点下去结束的是别人的计时。
            val live = WidgetRenderHelper.liveStateOf(familyMembers, targetId)
            val isLive = live.isLive
            val recordId = live.recordId
            val startedAtMillis = live.startedAtMillis

            // ③ 成员头像（由 WidgetAvatarHelper.bitmapCache 共享管理，严禁外部回收）
            views.setImageViewBitmap(
                R.id.iv_small_avatar,
                WidgetAvatarHelper.createAvatarBitmap(context, targetMember, 40),
            )
            views.setTextViewText(R.id.tv_pooper_name, targetName)

            // ④ 成员区整块点击 → 原地换人（无需删掉再重新添加）。
            //    三款组件统一成「点成员区 + 右侧一条下拉线」这一套暗示，
            //    不能有的能点、有的连提示都没有。
            if (!previewMode) {
                val switchPendingIntent = WidgetRenderHelper.buildConfigPendingIntent(context, widgetId, 1)
                views.setOnClickPendingIntent(R.id.btn_switch_pooper, switchPendingIntent)
                views.setOnClickPendingIntent(R.id.iv_small_chevron, switchPendingIntent)

                // ⑤ 卡片整体点击（打开主页）—— 只有这一处是有意进 App 的
                views.setOnClickPendingIntent(
                    R.id.widget_root,
                    WidgetRenderHelper.buildOpenAppPendingIntent(
                        context,
                        "poopedyet://main",
                        WidgetRenderHelper.widgetRequestCode(widgetId, 0),
                    ),
                )
            }

            val memberData = WidgetRenderHelper.findMember(familyMembers, targetId)
            val memberBristol = memberData?.takeIf { !it.isNull("lastBristolType") }?.optInt("lastBristolType")
            val memberStreak = memberData?.optInt("streakDays", 0) ?: 0
            val snapshotDateStr = todaySummary?.optString("dateStr", "") ?: ""
            val memberIsSameDay = snapshotDateStr.isEmpty() || snapshotDateStr == WidgetRenderHelper.todayDateKey()
            val memberTodayCount = if (memberIsSameDay) (memberData?.optInt("todayCount", 0) ?: 0) else 0
            if (isLive) {
                // ── 进行中态 ──
                if (useClassic) {
                    views.setViewVisibility(R.id.iv_small_skin_bg, View.GONE)
                    views.setViewVisibility(R.id.iv_small_skin_stroke, View.GONE)
                    views.setViewVisibility(R.id.iv_btn_action_bg, View.GONE)
                    views.setInt(R.id.widget_root, "setBackgroundResource", R.drawable.bg_widget_live)
                    views.setInt(R.id.btn_action, "setBackgroundResource", R.drawable.bg_btn_live)
                } else {
                    views.setInt(R.id.widget_root, "setBackgroundColor", Color.TRANSPARENT)
                    views.setInt(R.id.btn_action, "setBackgroundColor", Color.TRANSPARENT)
                    PoopWidgetStyler.applyCardBackground(
                        views = views,
                        bgViewId = R.id.iv_small_skin_bg,
                        strokeViewId = R.id.iv_small_skin_stroke,
                        lightPalette = lightPalette,
                        darkPalette = darkPalette,
                        isCurrentlyDark = isCurrentlyDark,
                        isLive = true,
                        lastBristolType = memberBristol,
                        streakDays = memberStreak,
                        aspectW = 180,
                        aspectH = 180,
                        todayCount = memberTodayCount,
                    )
                    PoopWidgetStyler.applyActionPill(
                        views = views,
                        pillBgViewId = R.id.iv_btn_action_bg,
                        lightPalette = lightPalette,
                        darkPalette = darkPalette,
                        isCurrentlyDark = isCurrentlyDark,
                        isLive = true,
                    )
                }
                views.setViewVisibility(R.id.layout_normal, View.GONE)
                views.setViewVisibility(R.id.layout_live, View.VISIBLE)

                views.setTextViewText(
                    R.id.tv_live_title,
                    if (isIncognito) "正在深度放空中…" else "正在屙…",
                )

                val elapsed = (System.currentTimeMillis() - startedAtMillis).coerceAtLeast(0)
                if (previewMode) {
                    // 离屏预览无法驱动 Chronometer 跳秒，直接写入真实已过时长避免显示 00:00
                    views.setChronometer(R.id.chrono_timer, SystemClock.elapsedRealtime(), "%s", false)
                    views.setTextViewText(R.id.chrono_timer, WidgetRenderHelper.formatElapsedForPreview(elapsed))
                } else {
                    views.setChronometer(
                        R.id.chrono_timer,
                        SystemClock.elapsedRealtime() - elapsed,
                        "%s",
                        true,
                    )
                }
                views.setTextViewText(
                    R.id.tv_elapsed,
                    if (isIncognito) "深度放空中" else "如厕实时计时中",
                )

                val isStarting = recordId.isEmpty()
                views.setTextViewText(
                    R.id.tv_btn_action_text,
                    when {
                        isStarting -> "开启中…"
                        isIncognito -> "放空达成"
                        else -> "完成打卡"
                    },
                )
                views.setImageViewResource(R.id.iv_btn_action_icon, R.drawable.ic_widget_action_finish)

                if (!previewMode) {
                    if (isStarting) {
                        // 乐观启动中尚未拿到 recordId：改按 pooperId 排队结束（队列保证先开始后结束），无需等待回推
                        views.setOnClickPendingIntent(
                            R.id.btn_action,
                            WidgetRenderHelper.buildFinishPendingIntent(context, "", widgetId, 2, targetId),
                        )
                    } else {
                        views.setOnClickPendingIntent(
                            R.id.btn_action,
                            WidgetRenderHelper.buildFinishPendingIntent(context, recordId, widgetId, 2),
                        )
                    }
                }
            } else {
                // ── 常态 ──
                views.setChronometer(R.id.chrono_timer, SystemClock.elapsedRealtime(), "%s", false)
                if (useClassic) {
                    views.setViewVisibility(R.id.iv_small_skin_bg, View.GONE)
                    views.setViewVisibility(R.id.iv_small_skin_stroke, View.GONE)
                    views.setViewVisibility(R.id.iv_btn_action_bg, View.GONE)
                    views.setInt(R.id.widget_root, "setBackgroundResource", R.drawable.bg_widget_paper)
                    views.setInt(R.id.btn_action, "setBackgroundResource", R.drawable.bg_btn_brand)
                } else {
                    views.setInt(R.id.widget_root, "setBackgroundColor", Color.TRANSPARENT)
                    views.setInt(R.id.btn_action, "setBackgroundColor", Color.TRANSPARENT)
                    PoopWidgetStyler.applyCardBackground(
                        views = views,
                        bgViewId = R.id.iv_small_skin_bg,
                        strokeViewId = R.id.iv_small_skin_stroke,
                        lightPalette = lightPalette,
                        darkPalette = darkPalette,
                        isCurrentlyDark = isCurrentlyDark,
                        isLive = false,
                        lastBristolType = memberBristol,
                        streakDays = memberStreak,
                        aspectW = 180,
                        aspectH = 180,
                        todayCount = memberTodayCount,
                    )
                    PoopWidgetStyler.applyActionPill(
                        views = views,
                        pillBgViewId = R.id.iv_btn_action_bg,
                        lightPalette = lightPalette,
                        darkPalette = darkPalette,
                        isCurrentlyDark = isCurrentlyDark,
                        isLive = false,
                    )
                }
                views.setViewVisibility(R.id.layout_normal, View.VISIBLE)
                views.setViewVisibility(R.id.layout_live, View.GONE)

                val now = Date()
                val todayDateStr = WidgetRenderHelper.todayDateKey(now)
                val snapDateStr = todaySummary?.optString("dateStr", "") ?: ""
                val isSameDay = snapDateStr.isEmpty() || snapDateStr == todayDateStr

                val dayNum = if (isSameDay) {
                    todaySummary?.optInt("dayNum", SimpleDateFormat("d", Locale.CHINA).format(now).toInt())
                        ?: SimpleDateFormat("d", Locale.CHINA).format(now).toInt()
                } else {
                    SimpleDateFormat("d", Locale.CHINA).format(now).toInt()
                }
                val weekdayName = if (isSameDay) {
                    todaySummary?.optString("weekdayName", "")?.takeIf { it.isNotEmpty() }
                        ?: SimpleDateFormat("EEE", Locale.CHINA).format(now)
                } else {
                    SimpleDateFormat("EEE", Locale.CHINA).format(now)
                }
                val monthLabel = SimpleDateFormat("M月", Locale.CHINA).format(now)

                views.setTextViewText(R.id.tv_day_num, dayNum.toString())
                views.setTextViewText(R.id.tv_weekday, "$monthLabel · $weekdayName")

                // 统计一律取**这位成员自己的**。
                val memberData = WidgetRenderHelper.findMember(familyMembers, targetId)
                val totalCount = if (isSameDay) (memberData?.optInt("todayCount", 0) ?: 0) else 0
                val hoursSinceLast = WidgetRenderHelper.resolveHoursSinceLast(memberData)

                // 成员区副行：2×2 宽度只有 127dp，放不下「姓名 + 次数胶囊 +
                // 切换箭头」三件套，所以把次数与「多久之前」合并成一行。
                val lastText = if (totalCount > 0) {
                    val base = if (isIncognito) "今日放空 $totalCount 次" else "今日 $totalCount 次"
                    val ago = WidgetRenderHelper.relativeHoursText(hoursSinceLast)
                    if (ago != null) "$base · $ago" else base
                } else {
                    if (isIncognito) "今天待放空" else "今天还没记录"
                }
                views.setTextViewText(R.id.tv_last_time, lastText)

                views.setTextViewText(
                    R.id.tv_btn_action_text,
                    if (isIncognito) "减负放空" else "现在开屙",
                )
                views.setImageViewResource(R.id.iv_btn_action_icon, R.drawable.ic_widget_action_start)

                if (!previewMode) {
                    views.setOnClickPendingIntent(
                        R.id.btn_action,
                        WidgetRenderHelper.buildStartPendingIntent(context, targetId, widgetId, 3),
                    )
                }
            }

            // 统一着色文本与箭头：classic 保留 XML 动态资源引用，非 classic 使用双模式原子着色
            if (!useClassic) {
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_pooper_name, lightPalette.ink, darkPalette.ink, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_last_time, lightPalette.ink3, darkPalette.ink3, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_day_num, lightPalette.ink, darkPalette.ink, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_weekday, lightPalette.ink2, darkPalette.ink2, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_live_title, lightPalette.live, darkPalette.live, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.chrono_timer, lightPalette.ink, darkPalette.ink, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_elapsed, lightPalette.ink3, darkPalette.ink3, isCurrentlyDark)
                val btnLightFg = if (isLive) lightPalette.onLiveFill else lightPalette.onBrand
                val btnDarkFg = if (isLive) darkPalette.onLiveFill else darkPalette.onBrand
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_btn_action_text, btnLightFg, btnDarkFg, isCurrentlyDark)
                PoopWidgetStyler.setDynamicColorFilter(views, R.id.iv_small_chevron, lightPalette.ink3, darkPalette.ink3, isCurrentlyDark)
                PoopWidgetStyler.setDynamicColorFilter(views, R.id.iv_small_live_dot, lightPalette.live, darkPalette.live, isCurrentlyDark)
                PoopWidgetStyler.setDynamicColorFilter(views, R.id.iv_btn_action_icon, btnLightFg, btnDarkFg, isCurrentlyDark)
            } else {
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_pooper_name, R.color.widget_ink, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_last_time, R.color.widget_ink_3, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_day_num, R.color.widget_ink, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_weekday, R.color.widget_ink_2, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_live_title, R.color.widget_live, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.chrono_timer, R.color.widget_ink, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_elapsed, R.color.widget_ink_3, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_btn_action_text, R.color.widget_on_brand, context)
                views.setInt(R.id.iv_small_chevron, "setColorFilter", Color.TRANSPARENT)
                views.setInt(R.id.iv_small_live_dot, "setColorFilter", Color.TRANSPARENT)
                views.setInt(R.id.iv_btn_action_icon, "setColorFilter", Color.TRANSPARENT)
            }

            return views
        }
    }
}
