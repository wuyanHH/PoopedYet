package com.poopedyet.app.widget

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.math.abs

/**
 * 跨端 Golden 向量契约单测（纯 JVM 运行，不依赖 Android 设备）。
 *
 * 读取与 Dart 侧完全相同的 `test/fixtures/time_metrics_golden.json`，
 * 验证 `TimeLiveMetrics.computeLiveMetrics` 与 `time_entry_calculator.dart` 口径 100% 一致。
 */
class TimeLiveMetricsTest {

    private fun loadFixtureFile(): File {
        val candidates = listOf(
            File("../test/fixtures/time_metrics_golden.json"),
            File("../../test/fixtures/time_metrics_golden.json"),
            File("test/fixtures/time_metrics_golden.json"),
        )
        return candidates.firstOrNull { it.exists() }
            ?: error("未找到 test/fixtures/time_metrics_golden.json，当前工作目录=${File(".").absolutePath}")
    }

    @Test
    fun goldenVectorsMatchDartCalculator() {
        val root = JSONObject(loadFixtureFile().readText(Charsets.UTF_8))
        val cases = root.getJSONArray("cases")
        assertTrue(cases.length() > 0)

        for (i in 0 until cases.length()) {
            val c = cases.getJSONObject(i)
            val name = c.getString("name")
            val today = c.getString("today")
            val slotTemplate = c.getString("slotTemplate")
            val override = c.optInt("targetDaysOverride", 0)
            val entry = c.getJSONObject("entry")
            val exp = c.getJSONObject("expect")

            val actual = TimeLiveMetrics.computeLiveMetrics(
                entry = entry,
                comp = null,
                slotTemplate = slotTemplate,
                targetDaysOverride = override,
                todayStrOverride = today,
            )

            assertEquals("$name.primaryDays", exp.getInt("primaryDays"), actual.primaryDays)
            assertEquals("$name.directionLabel", exp.getString("directionLabel"), actual.directionLabel)

            if (exp.has("ymdText")) {
                assertEquals("$name.ymdText", exp.getString("ymdText"), actual.ymdText)
            }
            if (exp.has("targetDate")) {
                assertEquals("$name.targetDate", exp.getString("targetDate"), actual.targetDate)
            }
            if (exp.has("nextMilestoneTarget")) {
                assertEquals(
                    "$name.nextMilestoneTarget",
                    exp.getInt("nextMilestoneTarget"),
                    actual.nextMilestoneTarget,
                )
            }
            if (exp.has("nextMilestoneLeft")) {
                assertEquals(
                    "$name.nextMilestoneLeft",
                    exp.getInt("nextMilestoneLeft"),
                    actual.nextMilestoneLeft,
                )
            }
            if (exp.has("nextMilestoneDate")) {
                assertEquals(
                    "$name.nextMilestoneDate",
                    exp.getString("nextMilestoneDate"),
                    actual.nextMilestoneDate,
                )
            }
            if (exp.has("nextMilestoneProgress")) {
                val expectedProg = exp.getDouble("nextMilestoneProgress").toFloat()
                assertTrue(
                    "$name.nextMilestoneProgress expected=$expectedProg actual=${actual.nextMilestoneProgress}",
                    abs(actual.nextMilestoneProgress - expectedProg) <= 0.001f,
                )
            }
            if (exp.has("lastMetDaysAgo")) {
                assertEquals(
                    "$name.lastMetDaysAgo",
                    exp.getInt("lastMetDaysAgo"),
                    actual.lastMetDaysAgo,
                )
            }
        }
    }

    @Test
    fun recurringMonthlyClampsEndOfMonth() {
        assertEquals(
            "2026-02-28",
            TimeLiveMetrics.nextRecurringSolarIso("2026-02-01", "2026-01-31", "monthly"),
        )
        assertEquals(
            "2024-02-29",
            TimeLiveMetrics.nextRecurringSolarIso("2024-02-01", "2024-01-31", "monthly"),
        )
    }

    @Test
    fun recurringYearlyClampsFeb29() {
        assertEquals(
            "2027-02-28",
            TimeLiveMetrics.nextRecurringSolarIso("2026-03-01", "2024-02-29", "yearly"),
        )
    }

    @Test
    fun computeExactDhCrossDayBorrowsProperly() {
        // 固定测试时区，避免在 DST 切换日运行时因本地时区 23h/25h 产生 ±1 小时抖动
        val prevTz = java.util.TimeZone.getDefault()
        java.util.TimeZone.setDefault(java.util.TimeZone.getTimeZone("Asia/Shanghai"))
        try {
            val cal = java.util.Calendar.getInstance().apply {
                set(2026, java.util.Calendar.DECEMBER, 29, 10, 30, 0)
                set(java.util.Calendar.MILLISECOND, 0)
            }
            // 目标是昨天 22:30 -> 严格相差 12 小时（0 天 12 小时，绝非 1 天 12 小时）
            val dh = TimeLiveMetrics.computeExactDh("2026-12-28", "22:30", cal.timeInMillis)
            assertEquals(0 to 12, dh)
            // 目标是前天 09:00 -> 严格相差 2 天 1 小时
            val dh2 = TimeLiveMetrics.computeExactDh("2026-12-27", "09:00", cal.timeInMillis)
            assertEquals(2 to 1, dh2)
        } finally {
            java.util.TimeZone.setDefault(prevTz)
        }
    }

    @Test
    fun dualAvatarsAndLightConfigIconContract() {
        // A2：四款相恋专属皮肤必须全部声明需要双人头像（与 TimeSkins.loveExclusiveSkins 单一来源对齐）
        val allLove = TimeSkins.loveExclusiveSkins.toSet()
        assertEquals(
            allLove,
            TimeSkins.specialArtSkinIds.filter { TimeSpecialThemeExtrasRenderer.usesDualAvatars(it) }.toSet(),
        )
        // A3：深青地铁卡与深色节日皮肤必须使用浅色配置图标
        assertTrue(TimeSpecialThemeExtrasRenderer.usesLightConfigIcon("ticket_metro"))
        assertTrue(TimeSpecialThemeExtrasRenderer.usesLightConfigIcon("season_spring_festival"))
        assertTrue(TimeSpecialThemeExtrasRenderer.usesLightConfigIcon("season_mid_autumn"))
        assertTrue(TimeSpecialThemeExtrasRenderer.usesLightConfigIcon("season_christmas"))
        assertTrue(!TimeSpecialThemeExtrasRenderer.usesLightConfigIcon("season_sakura"))
    }

    @Test
    fun nonLatinLocaleAndInvalidDateDoNotBreakMetrics() {
        val prevLocale = java.util.Locale.getDefault()
        java.util.Locale.setDefault(java.util.Locale.forLanguageTag("th-TH"))
        try {
            val invalid = JSONObject().apply {
                put("kind", "event")
                put("anchorDate", "2026-02-30")
                put("includeStartDay", false)
            }
            val m = TimeLiveMetrics.computeLiveMetrics(invalid, null)
            // 非法日期被 isLenient=false 安全拦截回退 todayMs，includeStartDay=false 时应为 0 天（就是今天）
            assertEquals(0, m.primaryDays)
            assertEquals("就是今天", m.directionLabel)
        } finally {
            java.util.Locale.setDefault(prevLocale)
        }
    }
}
