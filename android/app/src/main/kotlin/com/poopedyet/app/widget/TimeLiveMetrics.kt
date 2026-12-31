package com.poopedyet.app.widget

import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlin.math.abs
import kotlin.math.max

/**
 * 时光手帐小组件纯 JVM 指标计算引擎（零 Android SDK 依赖，便于跨端 Golden 单测）。
 *
 * 与 Flutter 侧 `lib/src/domain/time_entry_calculator.dart` 保持 100% 同构，
 * 公共断言向量见 `test/fixtures/time_metrics_golden.json`。
 */
internal object TimeLiveMetrics {

    internal data class LiveMetrics(
        val primaryDays: Int,
        val dhDays: Int,
        val hours: Int,
        val directionLabel: String,
        val ymdText: String,
        val targetDate: String,
        val progressRatio: Double?,
        val nextMilestoneLabel: String,
        val nextMilestoneTarget: Int,
        val nextMilestoneLeft: Int,
        val nextMilestoneDate: String,
        val nextMilestoneProgress: Float,
        val lastMetDaysAgo: Int,
        val milestoneTargetDays: Int = 0,
        val milestoneElapsedDays: Int = 0,
    )

    fun computeLiveMetrics(
        entry: JSONObject,
        comp: JSONObject?,
        slotTemplate: String = "journal",
        targetDaysOverride: Int = 0,
        todayStrOverride: String? = null,
        nowMillisOverride: Long? = null,
    ): LiveMetrics {
        val kind = entry.optString("kind", "event")
        val includeStart = entry.optBoolean("includeStartDay", true)
        val sdf = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
            // 严禁宽松解析把 2026-02-30 静默滚成 2026-03-02（B8）
            isLenient = false
        }
        // 固定 Locale.US 避免非拉丁/佛历区域产出与 sdf 不匹配的日期串
        val todayStr = todayStrOverride
            ?: SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val todayMs = runCatching { sdf.parse(todayStr)?.time }.getOrNull()
        val fallbackTarget = comp?.optString("targetDate", "").orEmpty()
        val anchorTimeStr = entry.optString("anchorTime", "")

        if (todayMs == null) {
            val fallbackDh = computeExactDh(fallbackTarget, anchorTimeStr, nowMillisOverride)
            return LiveMetrics(
                primaryDays = comp?.optInt("primaryDays", 0) ?: 0,
                dhDays = fallbackDh?.first ?: (comp?.optInt("primaryDays", 0) ?: 0),
                hours = fallbackDh?.second ?: -1,
                directionLabel = comp?.optString("directionLabel", "已经") ?: "已经",
                ymdText = comp?.optString("ymdText", "").orEmpty(),
                targetDate = fallbackTarget,
                progressRatio = comp?.optDouble("progressRatio", Double.NaN)?.takeIf { !it.isNaN() },
                nextMilestoneLabel = comp?.optString("nextMilestoneLabel", "").orEmpty(),
                nextMilestoneTarget = 0,
                nextMilestoneLeft = 0,
                nextMilestoneDate = "",
                nextMilestoneProgress = 0f,
                lastMetDaysAgo = comp?.optInt("lastMetDaysAgo", -1) ?: -1,
            )
        }

        if (kind == "meeting") {
            val lastStr = entry.optString("lastMetDate", "")
            val lastMs = runCatching { sdf.parse(lastStr)?.time }.getOrNull()
            val rawAgo = if (lastMs != null) ((todayMs - lastMs) / 86_400_000L).toInt() else -1
            val lastAgo = if (rawAgo >= 0) rawAgo else -1
            val nextStr = entry.optString("nextMeetDate", "")
            val nextMs = runCatching { sdf.parse(nextStr)?.time }.getOrNull()
            if (nextMs != null && nextMs >= todayMs) {
                val diff = ((nextMs - todayMs) / 86_400_000L).toInt()
                return LiveMetrics(
                    primaryDays = diff,
                    dhDays = diff,
                    hours = -1,
                    directionLabel = if (diff == 0) "就是今天" else "距离重逢",
                    ymdText = formatYmd(todayStr, nextStr),
                    targetDate = nextStr,
                    progressRatio = null,
                    nextMilestoneLabel = "",
                    nextMilestoneTarget = 0,
                    nextMilestoneLeft = 0,
                    nextMilestoneDate = "",
                    nextMilestoneProgress = 0f,
                    lastMetDaysAgo = lastAgo,
                )
            }
            val baseStr = lastStr.ifEmpty { entry.optString("anchorDate", todayStr) }
            val baseMs = runCatching { sdf.parse(baseStr)?.time }.getOrNull() ?: todayMs
            val passed = ((todayMs - baseMs) / 86_400_000L).toInt()
            return LiveMetrics(
                primaryDays = abs(passed),
                dhDays = abs(passed),
                hours = -1,
                directionLabel = if (passed >= 0) "上次见面已" else "还有",
                ymdText = formatYmd(baseStr, todayStr),
                targetDate = nextStr,
                progressRatio = null,
                nextMilestoneLabel = "",
                nextMilestoneTarget = 0,
                nextMilestoneLeft = 0,
                nextMilestoneDate = "",
                nextMilestoneProgress = 0f,
                lastMetDaysAgo = lastAgo,
            )
        }

        // 里程碑进度视角：优先小组件独立目标天数 > 条目 targetDays > 自动阶梯
        if (slotTemplate == "milestone" || kind == "milestone") {
            val anchorStr = entry.optString("anchorDate", todayStr)
            val anchorMs = runCatching { sdf.parse(anchorStr)?.time }.getOrNull() ?: todayMs
            val elapsedRaw = ((todayMs - anchorMs) / 86_400_000L).toInt() + (if (includeStart) 1 else 0)
            val entryTarget = entry.optInt("targetDays", 0)
            val targetDays = when {
                targetDaysOverride > 0 -> targetDaysOverride.coerceIn(1, 365000)
                entryTarget > 0 -> entryTarget.coerceIn(1, 365000)
                else -> {
                    val posPresets = parseMilestonePresets(entry.optString("autoMilestonesJson", ""))
                        .filter { it > 0 }
                    val nextPreset = when {
                        elapsedRaw <= 0 -> posPresets.firstOrNull() ?: 100
                        else -> posPresets.firstOrNull { it > elapsedRaw }
                            ?: (((elapsedRaw / 1000) + 1) * 1000)
                    }
                    nextPreset.coerceIn(1, 365000)
                }
            }
            val offset = if (includeStart) targetDays - 1 else targetDays
            val targetMs = anchorMs + offset.toLong() * 86_400_000L
            val targetStr = sdf.format(Date(targetMs))
            val remaining = ((targetMs - todayMs) / 86_400_000L).toInt()
            val ratio = (elapsedRaw.toDouble() / targetDays.toDouble()).coerceIn(0.0, 1.0)
            val label = when {
                remaining > 0 -> "还剩"
                remaining == 0 -> "就是今天"
                else -> "已达成"
            }
            return LiveMetrics(
                primaryDays = abs(remaining),
                dhDays = abs(remaining),
                hours = -1,
                directionLabel = label,
                ymdText = formatYmd(todayStr, targetStr),
                targetDate = targetStr,
                progressRatio = ratio,
                nextMilestoneLabel = "",
                nextMilestoneTarget = targetDays,
                nextMilestoneLeft = max(0, remaining),
                nextMilestoneDate = targetStr,
                nextMilestoneProgress = ratio.toFloat(),
                lastMetDaysAgo = -1,
                milestoneTargetDays = targetDays,
                milestoneElapsedDays = elapsedRaw.coerceIn(0, targetDays),
            )
        }

        val upcoming = comp?.optJSONArray("upcomingTargetIsoDates")
        val repeatRule = entry.optString("repeatRule", "none")
        if (repeatRule != "none") {
            if (upcoming != null && upcoming.length() > 0) {
                for (i in 0 until upcoming.length()) {
                    val ds = upcoming.optString(i)
                    val ms = runCatching { sdf.parse(ds)?.time }.getOrNull() ?: continue
                    if (ms >= todayMs) {
                        val diff = ((ms - todayMs) / 86_400_000L).toInt()
                        val dh = computeExactDh(ds, anchorTimeStr, nowMillisOverride)
                        return LiveMetrics(
                            primaryDays = diff,
                            dhDays = dh?.first ?: diff,
                            hours = dh?.second ?: -1,
                            directionLabel = if (diff == 0) "就是今天" else "还有",
                            ymdText = formatYmd(todayStr, ds),
                            targetDate = ds,
                            progressRatio = null,
                            nextMilestoneLabel = "",
                            nextMilestoneTarget = 0,
                            nextMilestoneLeft = 0,
                            nextMilestoneDate = "",
                            nextMilestoneProgress = 0f,
                            lastMetDaysAgo = -1,
                        )
                    }
                }
            }
            val fallbackBase = upcoming?.takeIf { it.length() > 0 }?.optString(upcoming.length() - 1)
                ?.takeIf { it.isNotEmpty() }
                ?: entry.optString("anchorDate", todayStr)
            val nextIso = nextRecurringSolarIso(todayStr, fallbackBase, repeatRule)
            val nextMs = runCatching { sdf.parse(nextIso)?.time }.getOrNull() ?: todayMs
            val diff = max(0, ((nextMs - todayMs) / 86_400_000L).toInt())
            val dh = computeExactDh(nextIso, anchorTimeStr, nowMillisOverride)
            return LiveMetrics(
                primaryDays = diff,
                dhDays = dh?.first ?: diff,
                hours = dh?.second ?: -1,
                directionLabel = if (diff == 0) "就是今天" else "还有",
                ymdText = formatYmd(todayStr, nextIso),
                targetDate = nextIso,
                progressRatio = null,
                nextMilestoneLabel = "",
                nextMilestoneTarget = 0,
                nextMilestoneLeft = 0,
                nextMilestoneDate = "",
                nextMilestoneProgress = 0f,
                lastMetDaysAgo = -1,
            )
        }

        val anchorStr = entry.optString("anchorDate", todayStr)
        val anchorMs = runCatching { sdf.parse(anchorStr)?.time }.getOrNull() ?: todayMs
        val rawDiff = ((todayMs - anchorMs) / 86_400_000L).toInt()
        val exactDh = computeExactDh(anchorStr, anchorTimeStr, nowMillisOverride)
        if (rawDiff > 0) {
            val primary = rawDiff + (if (includeStart) 1 else 0)
            val presets = parseMilestonePresets(entry.optString("autoMilestonesJson", ""))
            val nextIdx = presets.indexOfFirst { it > primary }
            val nextTarget = if (nextIdx >= 0) presets[nextIdx] else (((primary / 100) + 1) * 100)
            val prevTarget = if (nextIdx > 0) presets[nextIdx - 1] else ((primary / 100) * 100)
            val left = max(0, nextTarget - primary)
            val nextMs = anchorMs + (nextTarget - (if (includeStart) 1 else 0)).toLong() * 86_400_000L
            val nextDate = sdf.format(Date(nextMs))
            val span = max(1, nextTarget - prevTarget)
            val stageProgress = ((primary - prevTarget).toFloat() / span.toFloat()).coerceIn(0f, 1f)
            return LiveMetrics(
                primaryDays = primary,
                dhDays = exactDh?.first ?: primary,
                hours = exactDh?.second ?: -1,
                directionLabel = "已经",
                ymdText = formatYmd(anchorStr, todayStr),
                targetDate = anchorStr,
                progressRatio = null,
                nextMilestoneLabel = "距 $nextTarget 天还有 $left 天",
                nextMilestoneTarget = nextTarget,
                nextMilestoneLeft = left,
                nextMilestoneDate = nextDate,
                nextMilestoneProgress = stageProgress,
                lastMetDaysAgo = -1,
            )
        }
        val primary = if (rawDiff == 0) (if (includeStart) 1 else 0) else abs(rawDiff)
        return LiveMetrics(
            primaryDays = primary,
            dhDays = exactDh?.first ?: primary,
            hours = exactDh?.second ?: -1,
            directionLabel = if (rawDiff == 0) "就是今天" else "还有",
            ymdText = formatYmd(todayStr, anchorStr),
            targetDate = anchorStr,
            progressRatio = null,
            nextMilestoneLabel = "",
            nextMilestoneTarget = 0,
            nextMilestoneLeft = 0,
            nextMilestoneDate = "",
            nextMilestoneProgress = 0f,
            lastMetDaysAgo = -1,
        )
    }

    /** 基于目标公历日与 `anchorTime`（`HH:mm`）按本地精确时间戳差值拆解 `(dhDays, hours)`。 */
    fun computeExactDh(
        dateIso: String,
        anchorTime: String,
        nowMillisOverride: Long? = null,
    ): Pair<Int, Int>? {
        if (dateIso.isBlank() || anchorTime.isBlank()) return null
        val dParts = dateIso.split("-").mapNotNull { it.toIntOrNull() }
        val tParts = anchorTime.split(":")
        if (dParts.size != 3 || tParts.size < 2) return null
        val h = tParts[0].toIntOrNull() ?: return null
        val m = tParts[1].toIntOrNull() ?: return null
        if (h !in 0..23 || m !in 0..59) return null
        val targetMs = runCatching {
            Calendar.getInstance().apply {
                set(Calendar.YEAR, dParts[0])
                set(Calendar.MONTH, dParts[1] - 1)
                set(Calendar.DAY_OF_MONTH, dParts[2])
                set(Calendar.HOUR_OF_DAY, h)
                set(Calendar.MINUTE, m)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }.timeInMillis
        }.getOrNull() ?: return null
        val nowMs = nowMillisOverride ?: System.currentTimeMillis()
        val diffMin = abs(nowMs - targetMs) / 60_000L
        return (diffMin / 1440L).toInt() to ((diffMin % 1440L) / 60L).toInt()
    }

    /** 解析自定义里程碑 JSON 数组，为空或非法时回退默认阶梯。 */
    fun parseMilestonePresets(rawJson: String): IntArray {
        val defaultPresets = intArrayOf(0, 100, 200, 300, 520, 600, 1000, 1314, 2000, 3000, 5000, 10000)
        if (rawJson.isBlank()) return defaultPresets
        return runCatching {
            val arr = JSONArray(rawJson)
            val set = sortedSetOf(0)
            for (i in 0 until arr.length()) {
                val v = arr.optInt(i, -1)
                if (v > 0) set.add(v)
            }
            if (set.size <= 1) defaultPresets else set.toIntArray()
        }.getOrDefault(defaultPresets)
    }

    /** 当预计算表耗尽时，按公历规则推算下一个循环触发日（`yyyy-MM-dd`）。 */
    fun nextRecurringSolarIso(todayIso: String, baseIso: String, repeatRule: String): String {
        val tp = todayIso.split("-").mapNotNull { it.toIntOrNull() }
        val bp = baseIso.split("-").mapNotNull { it.toIntOrNull() }
        if (tp.size != 3 || bp.size != 3) return todayIso
        fun safeDate(y: Int, m: Int, desiredD: Int): Calendar =
            Calendar.getInstance(TimeZone.getTimeZone("UTC")).apply {
                clear()
                set(Calendar.YEAR, y)
                set(Calendar.MONTH, m - 1)
                set(Calendar.DAY_OF_MONTH, 1)
                val maxD = getActualMaximum(Calendar.DAY_OF_MONTH)
                set(Calendar.DAY_OF_MONTH, desiredD.coerceIn(1, maxD))
            }
        val sdf = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
            isLenient = false
        }
        val todayCal = safeDate(tp[0], tp[1], tp[2])
        if (repeatRule == "monthly") {
            var y = tp[0]
            var m = tp[1]
            for (i in 0 until 13) {
                val c = safeDate(y, m, bp[2])
                if (!c.before(todayCal)) return sdf.format(c.time)
                m += 1
                if (m > 12) { m = 1; y += 1 }
            }
        }
        for (y in tp[0]..tp[0] + 2) {
            val c = safeDate(y, bp[1], bp[2])
            if (!c.before(todayCal)) return sdf.format(c.time)
        }
        return todayIso
    }

    /** 计算两个 `yyyy-MM-dd` 日期间的「X年Y个月Z天」可读文案。 */
    fun formatYmd(aStr: String, bStr: String): String {
        val pa = aStr.split("-").mapNotNull { it.toIntOrNull() }
        val pb = bStr.split("-").mapNotNull { it.toIntOrNull() }
        if (pa.size != 3 || pb.size != 3) return ""
        var sy = pa[0]; var sm = pa[1]; var sd = pa[2]
        var ey = pb[0]; var em = pb[1]; var ed = pb[2]
        if (sy > ey || (sy == ey && sm > em) || (sy == ey && sm == em && sd > ed)) {
            val ty = sy; val tm = sm; val td = sd
            sy = ey; sm = em; sd = ed
            ey = ty; em = tm; ed = td
        }
        var years = ey - sy; var months = em - sm; var days = ed - sd
        if (days < 0) {
            months -= 1
            val cal = Calendar.getInstance(TimeZone.getTimeZone("UTC")).apply {
                clear()
                set(ey, em - 1, 0)
            }
            days += cal.get(Calendar.DAY_OF_MONTH)
        }
        if (months < 0) { years -= 1; months += 12 }
        val sb = StringBuilder()
        if (years > 0) sb.append("${years}年")
        if (months > 0) sb.append("${months}个月")
        if (days > 0 || sb.isEmpty()) sb.append("${days}天")
        return sb.toString()
    }

    /** 按绑定 ID 与模板槽位筛选最匹配的时光条目。 */
    fun findEntry(entries: JSONArray?, entryId: String, slotTemplate: String): JSONObject? {
        if (entries == null || entries.length() == 0) return null
        if (entryId.isNotEmpty()) {
            for (i in 0 until entries.length()) {
                val e = entries.optJSONObject(i) ?: continue
                if (e.optString("id") == entryId &&
                    TimeWidgetContract.entryMatchesTemplate(e, slotTemplate)
                ) {
                    return e
                }
            }
        }
        for (i in 0 until entries.length()) {
            val e = entries.optJSONObject(i) ?: continue
            if (!TimeWidgetContract.entryMatchesTemplate(e, slotTemplate)) continue
            val style = e.optJSONObject("widgetStyle")
            if (style?.optString("template") == slotTemplate) return e
        }
        for (i in 0 until entries.length()) {
            val e = entries.optJSONObject(i) ?: continue
            if (TimeWidgetContract.entryMatchesTemplate(e, slotTemplate)) return e
        }
        return null
    }
}
