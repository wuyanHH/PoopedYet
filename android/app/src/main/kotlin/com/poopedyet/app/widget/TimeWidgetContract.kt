package com.poopedyet.app.widget

import org.json.JSONObject

/**
 * 时光手帐小组件的「日子类型 ↔ 槽位模板 ↔ 合法皮肤」单一真理源契约。
 *
 * 皮肤列表、色板与元数据均委托自动生成的 [TimeSkins]（来源：`assets/skins/skins.json`），
 * 与 Flutter 侧 `lib/src/domain/time_skins.g.dart` 保持 100% 同构：
 * - `event`（重要日子）→ 允许绑定至 `love`（相恋时光）、`journal`（手帐倒数）或 `milestone`（里程碑进度）
 * - `milestone`（第N天目标）→ 允许绑定至 `milestone`（里程碑进度）或 `journal`（手帐倒数）
 * - `meeting`（见面记录）→ 仅允许绑定至 `ticket`（见面票根）
 * - 交通票根专属皮肤（`ticket_modern` / `ticket_vintage` / `ticket_boarding`）仅限 `ticket` 模板使用。
 */
internal object TimeWidgetContract {

    val generalSkins: List<String> get() = TimeSkins.generalSkins
    val loveExclusiveSkins: List<String> get() = TimeSkins.loveExclusiveSkins
    val journalExclusiveSkins: List<String> get() = TimeSkins.journalExclusiveSkins
    val milestoneExclusiveSkins: List<String> get() = TimeSkins.milestoneExclusiveSkins
    val ticketExclusiveSkins: List<String> get() = TimeSkins.ticketExclusiveSkins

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

    /** 是否属于「真车票/登机牌专属版面」皮肤。 */
    fun isTrainTicketSkin(skinId: String): Boolean = TimeSkins.isTrainTicketSkin(skinId)

    /** 是否属于采用全幅高清 Canvas 直绘的专属主题皮肤。 */
    fun isSpecialArtSkin(skinId: String): Boolean = TimeSkins.isSpecialArtSkin(skinId)

    /** 皮肤预览渐变双色（供原生贴底配置抽屉渲染精致色点）。 */
    fun skinPreviewColors(skinId: String): Pair<Int, Int> = TimeSkins.previewColors(skinId)

    /** 皮肤 ID 对应的简洁中文展示名（供原生浮层芯片使用）。 */
    fun skinDisplayName(skinId: String): String = TimeSkins.displayName(skinId)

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
    fun allowedSkinsForTemplate(template: String): List<String> =
        TimeSkins.allowedSkinsForTemplate(template)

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
