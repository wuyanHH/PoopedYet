package com.poopedyet.app.widget

import android.graphics.Canvas

/**
 * v1.4.0 新增 10 款时光手帐专属艺术主题分发门面（薄委托层）。
 *
 * 具体高保真 Canvas 绘制已按模板拆分为：
 * - [TimeJournalMilestoneExtrasRenderer]：拍立得 / 黑板粉笔 / 植物生长 / 登山海拔 / 集章手帐册；
 * - [TimeLoveTicketExtrasRenderer]：双星星图 / 胶片三帧 / 电影票 / 演唱会门票 / 地铁卡。
 */
internal object TimeSpecialThemeExtrasRenderer {

    /** 尝试绘制新增的 10 款专属皮肤；返回 `true` 表示已绘制。 */
    fun drawIfSupported(
        c: Canvas,
        w: Float,
        h: Float,
        cornerR: Float,
        p: TimeSpecialThemeRenderer.Payload,
    ): Boolean {
        return when (p.skinId) {
            "journal_polaroid" -> { TimeJournalMilestoneExtrasRenderer.drawPolaroid(c, w, h, p); true }
            "journal_chalk" -> { TimeJournalMilestoneExtrasRenderer.drawChalk(c, w, h, cornerR, p); true }
            "milestone_sprout" -> { TimeJournalMilestoneExtrasRenderer.drawSprout(c, w, h, p); true }
            "milestone_summit" -> { TimeJournalMilestoneExtrasRenderer.drawSummit(c, w, h, p); true }
            "milestone_stamps" -> { TimeJournalMilestoneExtrasRenderer.drawStamps(c, w, h, p); true }
            "love_constellation" -> { TimeLoveTicketExtrasRenderer.drawConstellation(c, w, h, p); true }
            "love_film" -> { TimeLoveTicketExtrasRenderer.drawFilm(c, w, h, p); true }
            "ticket_cinema" -> { TimeLoveTicketExtrasRenderer.drawCinemaTicket(c, w, h, p); true }
            "ticket_concert" -> { TimeLoveTicketExtrasRenderer.drawConcertTicket(c, w, h, p); true }
            "ticket_metro" -> { TimeLoveTicketExtrasRenderer.drawMetroCard(c, w, h, p); true }
            else -> false
        }
    }

    /** 新增皮肤与深色节日皮肤是否需要浅色右上角「三点」编辑图标。 */
    fun usesLightConfigIcon(skinId: String): Boolean = skinId in setOf(
        "journal_chalk",
        "love_constellation",
        "love_film",
        "ticket_cinema",
        "ticket_concert",
        "ticket_metro",
        "season_spring_festival",
        "season_mid_autumn",
        "season_christmas",
    )

    /**
     * 专属艺术皮肤是否需要加载双人头像（单一真理源）。
     *
     * 桌面渲染、离屏预览与单测均统一复用本函数，防止新增相恋主题时遗漏头像加载。
     */
    fun usesDualAvatars(skinId: String): Boolean = skinId in setOf(
        "love_letter",
        "love_vinyl",
        "love_constellation",
        "love_film",
    )
}
