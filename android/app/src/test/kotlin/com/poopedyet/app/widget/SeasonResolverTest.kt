package com.poopedyet.app.widget

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * [SeasonResolver] 纯 JVM 单元测试：校验节日窗口边界、跨午夜退出与开关门控。
 */
class SeasonResolverTest {

    private fun sampleCalendar(): JSONArray = JSONArray().apply {
        put(JSONObject().apply {
            put("skinId", "season_spring_festival")
            put("label", "春节红金")
            put("start", "2027-02-03")
            put("end", "2027-02-20")
        })
        put(JSONObject().apply {
            put("skinId", "season_sakura")
            put("label", "樱花季")
            put("start", "2027-03-20")
            put("end", "2027-04-15")
        })
        put(JSONObject().apply {
            put("skinId", "season_mid_autumn")
            put("label", "中秋月夜")
            put("start", "2027-09-13")
            put("end", "2027-09-17")
        })
        put(JSONObject().apply {
            put("skinId", "season_christmas")
            put("label", "圣诞松红")
            put("start", "2026-12-20")
            put("end", "2026-12-26")
        })
    }

    @Test
    fun `disabled seasonalAuto keeps original skin`() {
        val result = SeasonResolver.resolveEffectiveSkinId(
            baseSkinId = "paper",
            seasonalAuto = false,
            todayIso = "2026-12-25",
            seasonCalendar = sampleCalendar(),
        )
        assertEquals("paper", result)
    }

    @Test
    fun `window boundaries inclusive and reverts next day`() {
        val cal = sampleCalendar()
        assertEquals("season_christmas", SeasonResolver.resolveEffectiveSkinId("paper", true, "2026-12-20", cal))
        assertEquals("season_christmas", SeasonResolver.resolveEffectiveSkinId("paper", true, "2026-12-26", cal))
        // 跨午夜退出节日窗口后自动恢复原皮肤
        assertEquals("paper", SeasonResolver.resolveEffectiveSkinId("paper", true, "2026-12-27", cal))
        assertEquals("love_letter", SeasonResolver.resolveEffectiveSkinId("love_letter", true, "2027-02-02", cal))
        assertEquals("season_spring_festival", SeasonResolver.resolveEffectiveSkinId("love_letter", true, "2027-02-03", cal))
        assertEquals("season_sakura", SeasonResolver.resolveEffectiveSkinId("matcha", true, "2027-04-01", cal))
        assertEquals("season_mid_autumn", SeasonResolver.resolveEffectiveSkinId("starry", true, "2027-09-15", cal))
        assertNull(SeasonResolver.activeWindow("2027-06-15", cal))
    }

    @Test
    fun `explicit seasonal skin is never overridden`() {
        val cal = sampleCalendar()
        assertEquals(
            "season_sakura",
            SeasonResolver.resolveEffectiveSkinId("season_sakura", true, "2026-12-25", cal),
        )
    }
}
