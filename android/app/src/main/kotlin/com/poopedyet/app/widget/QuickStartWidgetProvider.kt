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
 * 屙了么 · 快捷胶囊桌面小组件 (2×1) —— 极简「头像 + 状态/实时计时 + 一键开屙/完成」。
 *
 * 与 2×2 / 4×2 / 4×4 共用同一套成员独立绑定、后台队列动作（[WidgetActionReceiver]）
 * 与全套皮肤着色器（[PoopWidgetStyler]）。
 */
class QuickStartWidgetProvider : BasePoopWidgetProvider() {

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
            val views = RemoteViews(context.packageName, R.layout.widget_quick)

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
            val defaultPooper = snapshot?.optJSONObject("defaultPooper")
            val familyMembers = snapshot?.optJSONArray("familyMembers")
            val todaySummary = snapshot?.optJSONObject("todaySummary")
            val snapDateStr = todaySummary?.optString("dateStr", "") ?: ""
            val isSameDay = snapDateStr.isEmpty() || snapDateStr == WidgetRenderHelper.todayDateKey()

            val boundPooperId = if (previewMode) overridePooperId else WidgetDataProvider.getWidgetPooperId(context, widgetId)
            val targetMember = WidgetRenderHelper.findMember(familyMembers, boundPooperId) ?: defaultPooper
            val targetId = targetMember?.optString("id", "") ?: ""
            val targetName = targetMember?.optString("name", "我") ?: "我"

            val live = WidgetRenderHelper.liveStateOf(familyMembers, targetId)
            val isLive = live.isLive
            val memberData = WidgetRenderHelper.findMember(familyMembers, targetId)
            val todayCount = if (isSameDay) (memberData?.optInt("todayCount", 0) ?: 0) else 0
            val memberBristol = memberData?.takeIf { !it.isNull("lastBristolType") }?.optInt("lastBristolType")
            val memberStreak = memberData?.optInt("streakDays", 0) ?: 0

            views.setImageViewBitmap(
                R.id.iv_q_avatar,
                WidgetAvatarHelper.createAvatarBitmap(context, targetMember, 32),
            )
            views.setTextViewText(R.id.tv_q_name, targetName)

            if (useClassic) {
                views.setViewVisibility(R.id.iv_q_skin_bg, View.GONE)
                views.setViewVisibility(R.id.iv_q_skin_stroke, View.GONE)
                views.setViewVisibility(R.id.iv_q_btn_bg, View.GONE)
                views.setInt(
                    R.id.widget_quick_root,
                    "setBackgroundResource",
                    if (isLive) R.drawable.bg_widget_live else R.drawable.bg_widget_paper,
                )
                views.setInt(
                    R.id.btn_q_action,
                    "setBackgroundResource",
                    if (isLive) R.drawable.bg_btn_live else R.drawable.bg_btn_brand,
                )
                // 经典模式使用动态 @color/widget_* 资源绑定，避免写死 ARGB 整数导致系统深浅切换撕裂
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_q_name, R.color.widget_ink, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_q_status, R.color.widget_ink_3, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.chrono_q_timer, R.color.widget_live, context)
                PoopWidgetStyler.setClassicTextColorRes(views, R.id.tv_q_btn_text, R.color.widget_on_brand, context)
            } else {
                views.setInt(R.id.widget_quick_root, "setBackgroundColor", Color.TRANSPARENT)
                views.setInt(R.id.btn_q_action, "setBackgroundColor", Color.TRANSPARENT)
                PoopWidgetStyler.applyCardBackground(
                    views = views,
                    bgViewId = R.id.iv_q_skin_bg,
                    strokeViewId = R.id.iv_q_skin_stroke,
                    lightPalette = lightPalette,
                    darkPalette = darkPalette,
                    isCurrentlyDark = isCurrentlyDark,
                    isLive = isLive,
                    lastBristolType = memberBristol,
                    streakDays = memberStreak,
                    aspectW = 240,
                    aspectH = 100,
                    todayCount = todayCount,
                )
                PoopWidgetStyler.applyActionPill(
                    views = views,
                    pillBgViewId = R.id.iv_q_btn_bg,
                    lightPalette = lightPalette,
                    darkPalette = darkPalette,
                    isCurrentlyDark = isCurrentlyDark,
                    isLive = isLive,
                )
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_q_name, lightPalette.ink, darkPalette.ink, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.tv_q_status, lightPalette.ink3, darkPalette.ink3, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(views, R.id.chrono_q_timer, lightPalette.live, darkPalette.live, isCurrentlyDark)
                PoopWidgetStyler.setDynamicTextColor(
                    views,
                    R.id.tv_q_btn_text,
                    if (isLive) lightPalette.onLiveFill else lightPalette.onBrand,
                    if (isLive) darkPalette.onLiveFill else darkPalette.onBrand,
                    isCurrentlyDark,
                )
            }

            if (isLive) {
                views.setViewVisibility(R.id.tv_q_status, View.GONE)
                views.setViewVisibility(R.id.chrono_q_timer, View.VISIBLE)
                val elapsed = (System.currentTimeMillis() - live.startedAtMillis).coerceAtLeast(0L)
                if (previewMode) {
                    views.setChronometer(R.id.chrono_q_timer, SystemClock.elapsedRealtime(), "%s", false)
                    views.setTextViewText(R.id.chrono_q_timer, WidgetRenderHelper.formatElapsedForPreview(elapsed))
                } else {
                    views.setChronometer(R.id.chrono_q_timer, SystemClock.elapsedRealtime() - elapsed, "%s", true)
                }
                val isStarting = live.recordId.isEmpty()
                views.setTextViewText(
                    R.id.tv_q_btn_text,
                    when {
                        isStarting -> "开启中"
                        isIncognito -> "达成"
                        else -> "完成"
                    },
                )
                if (!previewMode) {
                    val finishIntent = if (isStarting) {
                        WidgetRenderHelper.buildFinishPendingIntent(context, "", widgetId, 2, targetId)
                    } else {
                        WidgetRenderHelper.buildFinishPendingIntent(context, live.recordId, widgetId, 2)
                    }
                    views.setOnClickPendingIntent(R.id.btn_q_action, finishIntent)
                }
            } else {
                views.setChronometer(R.id.chrono_q_timer, SystemClock.elapsedRealtime(), "%s", false)
                views.setViewVisibility(R.id.chrono_q_timer, View.GONE)
                views.setViewVisibility(R.id.tv_q_status, View.VISIBLE)
                views.setTextViewText(
                    R.id.tv_q_status,
                    if (isIncognito) "今日放空 $todayCount 次" else "今日 $todayCount 次",
                )
                views.setTextViewText(R.id.tv_q_btn_text, if (isIncognito) "放空" else "开屙")
                if (!previewMode) {
                    views.setOnClickPendingIntent(
                        R.id.btn_q_action,
                        WidgetRenderHelper.buildStartPendingIntent(context, targetId, widgetId, 3),
                    )
                }
            }

            if (!previewMode) {
                views.setOnClickPendingIntent(
                    R.id.btn_q_switch_pooper,
                    WidgetRenderHelper.buildConfigPendingIntent(context, widgetId, 1),
                )
                views.setOnClickPendingIntent(
                    R.id.widget_quick_root,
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
