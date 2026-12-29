package com.poopedyet.app.widget

/**
 * 时光手帐 4 款互补默认规格的桌面小组件 Provider。
 *
 * 与原有 4 款 Provider 配合，提供 4×2 / 2×2 双默认规格入口，且全部保持响应式自由缩放
 * （`fixedIsWide = null`），用户在桌面拖大拖小时自动切换宽卡/方卡布局。
 */
class TimeLoveSquareWidgetProvider : BaseTimeWidgetProvider() {
    override val templateId: String = "love"
}

class TimeJournalWideWidgetProvider : BaseTimeWidgetProvider() {
    override val templateId: String = "journal"
}

class TimeMilestoneSquareWidgetProvider : BaseTimeWidgetProvider() {
    override val templateId: String = "milestone"
}

class TimeTicketSquareWidgetProvider : BaseTimeWidgetProvider() {
    override val templateId: String = "ticket"
}
