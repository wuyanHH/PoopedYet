package com.poopedyet.app.widget

import org.json.JSONArray
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * 节日与季节限定自动换肤解析器（纯 JVM，零 Android 依赖，可直接跑本地单测）。
 *
 * 规则：
 * - 数据源为 Dart 侧预计算的 `seasonCalendar` JSON 数组（未来 400 天窗口，含农历春节/中秋与公历圣诞/樱花季）；
 * - 仅当用户显式开启 `extras.seasonalAuto == true` 时在窗口内临时覆盖显示皮肤；
 * - 跨午夜离开窗口后自动回落用户原本选择的 [baseSkinId]，零副作用不改写本地配置。
 */
internal object SeasonResolver {

    data class SeasonWindow(
        val skinId: String,
        val label: String,
        val startIso: String,
        val endIso: String,
    )

    fun parseCalendar(array: JSONArray?): List<SeasonWindow> {
        if (array == null || array.length() == 0) return emptyList()
        val out = mutableListOf<SeasonWindow>()
        for (i in 0 until array.length()) {
            val obj = array.optJSONObject(i) ?: continue
            val skinId = obj.optString("skinId", "").trim()
            val start = obj.optString("start", "").trim()
            val end = obj.optString("end", "").trim()
            if (skinId.isNotEmpty() && start.length == 10 && end.length == 10 && start <= end) {
                out.add(
                    SeasonWindow(
                        skinId = skinId,
                        label = obj.optString("label", skinId),
                        startIso = start,
                        endIso = end,
                    ),
                )
            }
        }
        return out
    }

    /** 查找 [todayIso]（`yyyy-MM-dd`）命中的首个节日窗口，未命中返回 null。 */
    fun activeWindow(todayIso: String, calendar: JSONArray?): SeasonWindow? {
        if (todayIso.length != 10) return null
        return parseCalendar(calendar).firstOrNull { todayIso >= it.startIso && todayIso <= it.endIso }
    }

    /** 解析最终生效的皮肤 ID（仅在 [seasonalAuto] 开启且命中窗口时覆盖）。 */
    fun resolveEffectiveSkinId(
        baseSkinId: String,
        seasonalAuto: Boolean,
        todayIso: String = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date()),
        seasonCalendar: JSONArray? = null,
    ): String {
        if (!seasonalAuto) return baseSkinId
        if (baseSkinId.startsWith("season_")) return baseSkinId
        val active = activeWindow(todayIso, seasonCalendar) ?: return baseSkinId
        return active.skinId
    }
}
