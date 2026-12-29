package com.poopedyet.app.widget

import android.graphics.Color
import org.json.JSONObject

/**
 * 时光手帐小组件的「日子类型 ↔ 槽位模板 ↔ 合法皮肤」单一真理源契约。
 *
 * 与 Flutter 侧 `lib/src/domain/time_entry_calculator.dart` 保持 100% 同构：
 * - `event`（重要日子）→ 允许绑定至 `love`（相恋时光）、`journal`（手帐倒数）或 `milestone`（里程碑进度）
 * - `milestone`（第N天目标）→ 允许绑定至 `milestone`（里程碑进度）或 `journal`（手帐倒数）
 * - `meeting`（见面记录）→ 仅允许绑定至 `ticket`（见面票根）
 * - 交通票根专属皮肤（`ticket_modern` / `ticket_vintage` / `ticket_boarding`）仅限 `ticket` 模板使用，且采用完整圆角真车票/登机牌专属版面。
 */
internal object TimeWidgetContract {

    val generalSkins: List<String> = listOf(
        "follow_app",
        "paper",
        "rose",
        "matcha",
        "starry",
        "glass",
        "photo",
    )

    val loveExclusiveSkins: List<String> = listOf(
        "love_letter",
        "love_vinyl",
    )

    val journalExclusiveSkins: List<String> = listOf(
        "journal_calendar",
    )

    val milestoneExclusiveSkins: List<String> = listOf(
        "milestone_odometer",
    )

    val ticketExclusiveSkins: List<String> = listOf(
        "ticket_modern",
        "ticket_vintage",
        "ticket_boarding",
    )

    /** 通过 AppWidget Provider 类名权威反查槽位模板，防止系统添加小组件时误判为 journal。 */
    fun templateFromProviderClass(className: String?): String? = when (className) {
        TimeLoveWidgetProvider::class.java.name,
        TimeLoveSquareWidgetProvider::class.java.name -> "love"
        TimeJournalWidgetProvider::class.java.name,
        TimeJournalWideWidgetProvider::class.java.name -> "journal"
        TimeMilestoneWidgetProvider::class.java.name,
        TimeMilestoneSquareWidgetProvider::class.java.name -> "milestone"
        TimeTicketWidgetProvider::class.java.name,
        TimeTicketSquareWidgetProvider::class.java.name -> "ticket"
        else -> null
    }

    /** 是否属于「真车票/登机牌专属版面」皮肤（完整圆角无撕口、真高铁蓝票 / 普快红票 / 登机牌布局）。 */
    fun isTrainTicketSkin(skinId: String): Boolean =
        skinId == "ticket_modern" || skinId == "ticket_vintage" || skinId == "ticket_boarding"

    /** 是否属于采用全幅高清 Canvas 直绘的四大全新专属主题皮肤。 */
    fun isSpecialArtSkin(skinId: String): Boolean =
        skinId == "love_letter" ||
            skinId == "love_vinyl" ||
            skinId == "journal_calendar" ||
            skinId == "milestone_odometer"

    /** 皮肤预览渐变双色（供原生贴底配置抽屉渲染精致色点）。 */
    fun skinPreviewColors(skinId: String): Pair<Int, Int> = when (skinId) {
        "follow_app" -> Color.parseColor("#FAF5EC") to Color.parseColor("#A85F29")
        "paper" -> Color.parseColor("#FFFDF8") to Color.parseColor("#F3E8D8")
        "rose" -> Color.parseColor("#FFF4F2") to Color.parseColor("#F8C9C9")
        "matcha" -> Color.parseColor("#F4FAF4") to Color.parseColor("#D4E7DA")
        "starry" -> Color.parseColor("#162033") to Color.parseColor("#2B3B5E")
        "glass" -> Color.parseColor("#D9E8F5") to Color.parseColor("#FFFFFF")
        "photo" -> Color.parseColor("#8E5163") to Color.parseColor("#2D3250")
        "love_letter" -> Color.parseColor("#FDF8EF") to Color.parseColor("#B8463E")
        "love_vinyl" -> Color.parseColor("#4A2226") to Color.parseColor("#E8BA9E")
        "journal_calendar" -> Color.parseColor("#B83B32") to Color.parseColor("#FFFDF7")
        "milestone_odometer" -> Color.parseColor("#24201C") to Color.parseColor("#E59A4B")
        "ticket_modern" -> Color.parseColor("#EBF7FE") to Color.parseColor("#CBE9F8")
        "ticket_vintage" -> Color.parseColor("#FDEFF0") to Color.parseColor("#F5D5D6")
        "ticket_boarding" -> Color.parseColor("#12457A") to Color.parseColor("#F2F7FC")
        else -> Color.parseColor("#FFFDF8") to Color.parseColor("#F3E8D8")
    }

    /** 皮肤 ID 对应的简洁中文展示名（供原生浮层芯片使用）。 */
    fun skinDisplayName(skinId: String): String = when (skinId) {
        "" -> "跟随默认"
        "follow_app" -> "跟随主题"
        "paper" -> "经典暖纸"
        "rose" -> "玫瑰晚霞"
        "matcha" -> "抹茶微风"
        "starry" -> "星夜深蓝"
        "glass" -> "通透磨砂"
        "photo" -> "原图背景"
        "love_letter" -> "情书邮戳"
        "love_vinyl" -> "黑胶情歌"
        "journal_calendar" -> "撕页日历"
        "milestone_odometer" -> "机械里程"
        "ticket_modern" -> "新式蓝票"
        "ticket_vintage" -> "老式红票"
        "ticket_boarding" -> "登机牌"
        else -> skinId
    }

    /** 指定槽位模板允许绑定的日子类型 `kind` 集合。 */
    fun allowedKindsForTemplate(template: String): Set<String> = when (template) {
        "love" -> setOf("event")
        "milestone" -> setOf("event", "milestone")
        "ticket" -> setOf("meeting")
        else -> setOf("event", "milestone")
    }

    /** 判断某条时光记录是否匹配当前桌面小组件槽位。 */
    fun entryMatchesTemplate(entry: JSONObject?, template: String): Boolean {
        if (entry == null) return false
        val kind = entry.optString("kind", "event")
        return kind in allowedKindsForTemplate(template)
    }

    /** 指定模板允许选择的全部皮肤 ID 列表（专属主题置顶且严格按模板隔离）。 */
    fun allowedSkinsForTemplate(template: String): List<String> = when (template) {
        "love" -> loveExclusiveSkins + generalSkins
        "journal" -> journalExclusiveSkins + generalSkins
        "milestone" -> milestoneExclusiveSkins + generalSkins
        "ticket" -> ticketExclusiveSkins + generalSkins
        else -> generalSkins
    }

    /** 指定模板的默认兜底皮肤。 */
    fun defaultSkinForTemplate(template: String): String =
        if (template == "ticket") "ticket_modern" else "paper"

    /** 将任意历史脏 `skinId` 清洗为指定模板下的合法皮肤。 */
    fun sanitizeSkin(template: String, skinId: String?, allowEmpty: Boolean = false): String {
        val raw = skinId?.trim().orEmpty()
        if (raw.isEmpty()) return if (allowEmpty) "" else defaultSkinForTemplate(template)
        val allowed = allowedSkinsForTemplate(template)
        return if (raw in allowed) raw else (if (allowEmpty) "" else defaultSkinForTemplate(template))
    }

    /** 是否支持独立的 `days / ymd / dh` 展示格式覆盖（仅 `love` 与 `journal` 生效）。 */
    fun supportsDisplayFormat(template: String): Boolean =
        template == "love" || template == "journal"

    /** 是否支持小组件实例级的独立目标天数覆盖（仅 `milestone` 里程碑进度卡生效）。 */
    fun supportsTargetDaysOverride(template: String): Boolean =
        template == "milestone"

    /** 见面记录票根三态操作按钮文案（与 Dart `meetingActionLabel` 100% 同构）。 */
    fun meetingActionLabel(directionLabel: String): String = when (directionLabel) {
        "就是今天" -> "今天见面啦"
        "距离重逢" -> "见面打卡"
        else -> "约下次见面"
    }

    /** 槽位模板中文名称。 */
    fun templateLabel(template: String): String = when (template) {
        "love" -> "相恋时光卡"
        "milestone" -> "里程碑进度卡"
        "ticket" -> "见面票根卡"
        else -> "手帐倒数卡"
    }

    /** 当该槽位暂无匹配日子时的空状态引导文案。 */
    fun emptyGuideForTemplate(template: String): String = when (template) {
        "love" -> "还没有重要日子，点此去添加"
        "milestone" -> "还没有重要日子或第N天目标，点此去添加"
        "ticket" -> "还没有见面记录，点此去添加"
        else -> "还没有时光记录，点此去添加"
    }
}
