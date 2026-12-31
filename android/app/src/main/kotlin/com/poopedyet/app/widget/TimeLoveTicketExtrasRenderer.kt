package com.poopedyet.app.widget

import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.text.TextPaint
import android.text.TextUtils
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawCenteredText
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawCircleAvatarWithShadow
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawCode128Barcode
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawDashedH
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawFourPointStar
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawGrainOverlay
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawHeart
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawSoftGlowRoundRect
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawVignetteAndGlow
import com.poopedyet.app.widget.WidgetCraftPrimitives.makeBoldTextPaint
import com.poopedyet.app.widget.WidgetCraftPrimitives.makeDisplayPaint
import com.poopedyet.app.widget.WidgetCraftPrimitives.makeMonoPaint
import com.poopedyet.app.widget.WidgetCraftPrimitives.makeTextPaint
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

/**
 * 相恋时光（双星星图 / 胶片三帧）与见面票根（电影票 / 演唱会门票 / 地铁卡）
 * 五款专属艺术主题高保真精修绘制器。
 */
internal object TimeLoveTicketExtrasRenderer {

    private val railTrainRegex = Regex("^[GDCTZKgdctzk]\\d{1,5}次?$")
    private val flightNoRegex = Regex("^[A-Za-z]{2}\\d{3,4}$")
    private val transportSeatKeywords = listOf("二等座", "一等座", "商务座", "硬卧", "软卧", "硬座", "无座", "头等舱", "经济舱", "公务舱")

    /** 过滤明显属于铁路/航空语义的自定义字段，避免跨皮肤污染电影票/演唱会/地铁卡的 520 主题文案。 */
    private fun filterExtraLabel(raw: String, defaultLabel: String): String {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return defaultLabel
        if (railTrainRegex.matches(trimmed) || flightNoRegex.matches(trimmed)) return defaultLabel
        return trimmed
    }

    private fun filterExtraSeat(raw: String, defaultSeat: String): String {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return defaultSeat
        if (transportSeatKeywords.any { trimmed.contains(it) }) return defaultSeat
        return trimmed
    }

    private fun ellipsize(text: String, tp: TextPaint, maxW: Float): String =
        TextUtils.ellipsize(text, tp, maxW.coerceAtLeast(16f), TextUtils.TruncateAt.END).toString()

    // ═══════════════════════════════════════════════════════════════════════════
    // 1. 双星星图（love_constellation）— 天文星盘双环 + 头像化双主星金色星轨连线
    // ═══════════════════════════════════════════════════════════════════════════
    fun drawConstellation(c: Canvas, w: Float, h: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("love_constellation")!!
        val isWide = p.sizeMode == TimeSpecialThemeRenderer.SIZE_WIDE
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE

        // 深空午夜蓝紫星云渐变 + 柔雾星云光斑
        c.drawRect(
            0f, 0f, w, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, w, h, Color.rgb(15, 23, 46), Color.rgb(34, 42, 82), Shader.TileMode.CLAMP)
            },
        )
        c.drawCircle(w * 0.72f, h * 0.28f, min(w, h) * 0.48f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = RadialGradient(w * 0.72f, h * 0.28f, min(w, h) * 0.48f, Color.argb(66, 118, 86, 172), Color.argb(0, 118, 86, 172), Shader.TileMode.CLAMP)
        })
        c.drawCircle(w * 0.22f, h * 0.74f, min(w, h) * 0.42f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = RadialGradient(w * 0.22f, h * 0.74f, min(w, h) * 0.42f, Color.argb(56, 66, 118, 186), Color.argb(0, 66, 118, 186), Shader.TileMode.CLAMP)
        })
        drawVignetteAndGlow(c, w, h, edgeAlpha = 48, topGlowAlpha = 10)

        // 天文星盘烫金黄道刻度双环
        val cx = w * 0.5f
        val cy = if (isWide) h * 0.46f else h * 0.42f
        val astR = min(w, h) * (if (isLarge) 0.40f else (if (isWide) 0.52f else 0.41f))
        val goldFaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(58, 245, 195, 123); style = Paint.Style.STROKE; strokeWidth = 1.6f
        }
        c.drawCircle(cx, cy, astR, goldFaint)
        c.drawCircle(cx, cy, astR * 0.90f, goldFaint)
        for (i in 0 until 36) {
            val a = i * (2.0 * PI / 36.0)
            val rIn = if (i % 3 == 0) astR * 0.87f else astR * 0.91f
            c.drawLine(
                (cx + cos(a) * rIn).toFloat(), (cy + sin(a) * rIn).toFloat(),
                (cx + cos(a) * astR).toFloat(), (cy + sin(a) * astR).toFloat(),
                goldFaint,
            )
        }

        // 确定性星尘与十字星芒亮星
        for (i in 0 until 30) {
            val fx = ((i * 73 + 19) % 97) / 97f
            val fy = ((i * 41 + 29) % 89) / 89f
            val sr = if (i % 6 == 0) 3.4f else 1.9f
            val alpha = 95 + (i * 23) % 130
            c.drawCircle(fx * w, fy * h, sr, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(alpha, 255, 248, 224) })
        }
        drawFourPointStar(c, w * 0.14f, h * 0.22f, if (isLarge) 16f else 11f, Color.argb(210, 248, 214, 148), glow = true)
        drawFourPointStar(c, w * 0.84f, h * 0.20f, if (isLarge) 13f else 9f, Color.argb(185, 248, 226, 178), glow = true)
        drawFourPointStar(c, w * 0.88f, h * 0.72f, if (isLarge) 12f else 9f, Color.argb(175, 248, 214, 148), glow = true)

        // 核心：左右双主星（头像化）+ 发光金色贝塞尔星轨弧线
        val starY = if (isLarge) h * 0.34f else (if (isWide) h * 0.36f else h * 0.30f)
        val starSpan = if (isWide) w * 0.24f else w * 0.26f
        val s1x = cx - starSpan
        val s2x = cx + starSpan
        val midY = starY - (if (isLarge) 58f else 34f)
        val arcPath = Path().apply { moveTo(s1x, starY); quadTo(cx, midY, s2x, starY) }
        c.drawPath(
            arcPath,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(120, 245, 195, 123); style = Paint.Style.STROKE; strokeWidth = 5f
                maskFilter = BlurMaskFilter(7f, BlurMaskFilter.Blur.NORMAL)
            },
        )
        c.drawPath(arcPath, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(230, 245, 195, 123); style = Paint.Style.STROKE; strokeWidth = 2.4f
        })
        drawFourPointStar(c, cx, (starY + midY) * 0.5f, if (isLarge) 24f else 18f, Color.rgb(255, 224, 152), glow = true)

        val avSz = if (isLarge) 114f else (if (isWide) 92f else 80f)
        fun drawStarAvatar(ax: Float, bmp: android.graphics.Bitmap?) {
            c.drawCircle(ax, starY, avSz * 0.72f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(85, 245, 195, 123); maskFilter = BlurMaskFilter(16f, BlurMaskFilter.Blur.NORMAL)
            })
            if (bmp != null) {
                drawCircleAvatarWithShadow(c, bmp, ax - avSz / 2f, starY - avSz / 2f, avSz)
                c.drawCircle(ax, starY, avSz / 2f + 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE; strokeWidth = 3f; color = sp.accent
                })
            } else {
                drawFourPointStar(c, ax, starY, avSz * 0.42f, sp.accent, glow = true)
            }
        }
        drawStarAvatar(s1x, p.avatar1)
        drawStarAvatar(s2x, p.avatar2)

        // 中下部主标题 + 超大金字天数
        val numSize = if (isLarge) 168f else (if (isWide) 128f else 118f)
        val numP = makeDisplayPaint(numSize, sp.accent, p.displayTypeface).apply { textAlign = Paint.Align.CENTER }
        val unitP = makeBoldTextPaint(if (isLarge) 42f else 30f, sp.ink)
        val nw = numP.measureText("${p.primaryDays}")
        val numY = if (isLarge) h * 0.64f else (if (isWide) h * 0.72f else h * 0.67f)
        c.drawText("${p.primaryDays}", cx - 14f, numY, numP)
        c.drawText("天", cx - 14f + nw / 2f + 10f, numY - 8f, unitP)

        val titleP = makeBoldTextPaint(if (isLarge) 38f else 26f, sp.ink)
        drawCenteredText(c, RectF(44f, numY + (if (isLarge) 16f else 12f), w - 44f, numY + (if (isLarge) 64f else 48f)), ellipsize(p.title, titleP, w - 88f), titleP)

        val foot = if (p.hasMilestone) {
            "距 ${p.nextMilestoneTarget} 天还剩 ${p.nextMilestoneLeft} 天"
        } else {
            listOf(p.directionLabel, p.anchorDate).filter { it.isNotBlank() }.joinToString(" · ")
        }
        drawCenteredText(c, RectF(44f, h - (if (isLarge) 118f else 48f), w - 44f, h - (if (isLarge) 76f else 14f)), ellipsize(foot, makeTextPaint(if (isLarge) 26f else 20f, sp.ink2), w - 88f), makeTextPaint(if (isLarge) 26f else 20f, sp.ink2))
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // 2. 胶片三帧（love_film）— 35mm 齿孔胶基 + 暖橙漏光 + 全规格多帧胶片感
    // ═══════════════════════════════════════════════════════════════════════════
    fun drawFilm(c: Canvas, w: Float, h: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("love_film")!!
        val isWide = p.sizeMode == TimeSpecialThemeRenderer.SIZE_WIDE
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE

        // 暗房黑褐胶基条
        c.drawRect(
            0f, 0f, w, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, w, h, Color.rgb(32, 26, 22), Color.rgb(18, 15, 13), Shader.TileMode.CLAMP)
            },
        )
        drawGrainOverlay(c, w, h, WidgetCraftPrimitives.matteMetalGrainShader, 0.22f)

        // 上下 35mm 精准等距圆角矩形齿孔
        val holeW = if (isLarge) 34f else 22f
        val holeH = if (isLarge) 26f else 17f
        val gap = if (isLarge) 68f else 48f
        val holeP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(228, 244, 236, 222) }
        var hx = 24f
        while (hx + holeW < w - 16f) {
            c.drawRoundRect(RectF(hx, 20f, hx + holeW, 20f + holeH), 6f, 6f, holeP)
            c.drawRoundRect(RectF(hx, h - 20f - holeH, hx + holeW, h - 20f), 6f, 6f, holeP)
            hx += gap
        }
        // 琥珀背光胶片边印（右移避开右上角三点编辑图标，且与帧顶保留充裕呼吸间距）
        val edgeTopP = makeMonoPaint(if (isLarge) 18f else 13f, Color.argb(175, 232, 162, 84))
        c.drawText("KODAK 520 · 35MM", 28f, 20f + holeH + (if (isLarge) 24f else 17f), edgeTopP)
        val fTop = 20f + holeH + (if (isLarge) 40f else 28f)
        val fBot = h - 20f - holeH - (if (isLarge) 32f else 20f)

        fun drawFilmFrameBox(rect: RectF, leakColor: Int) {
            c.drawRoundRect(rect, 14f, 14f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(42, 34, 29) })
            // 柔和胶片边缘漏光晕
            c.save()
            val clip = Path().apply { addRoundRect(rect, 14f, 14f, Path.Direction.CW) }
            c.clipPath(clip)
            c.drawCircle(rect.left + rect.width() * 0.14f, rect.top + rect.height() * 0.2f, rect.width() * 0.65f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = RadialGradient(rect.left + rect.width() * 0.14f, rect.top + rect.height() * 0.2f, rect.width() * 0.65f, leakColor, Color.TRANSPARENT, Shader.TileMode.CLAMP)
            })
            c.restore()
            c.drawRoundRect(rect, 14f, 14f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE; strokeWidth = 2.2f; color = Color.argb(145, 198, 152, 92)
            })
        }

        if (isWide) {
            val fw = (w - 72f) / 3f
            val r1 = RectF(24f, fTop, 24f + fw, fBot)
            val r2 = RectF(24f + fw + 12f, fTop, 24f + fw * 2f + 12f, fBot)
            val r3 = RectF(24f + (fw + 12f) * 2f, fTop, w - 24f, fBot)
            drawFilmFrameBox(r1, Color.argb(46, 238, 142, 72))
            drawFilmFrameBox(r2, Color.argb(38, 248, 192, 102))
            drawFilmFrameBox(r3, Color.argb(40, 212, 108, 86))

            // 帧 1：起点双头像
            drawCenteredText(c, RectF(r1.left, r1.top + 16f, r1.right, r1.top + 48f), "FRAME 01 · 起点", makeMonoPaint(17f, sp.accent))
            val avSz = 78f
            val cy1 = r1.centerY() - 8f
            if (p.avatar1 != null && p.avatar2 != null) {
                drawCircleAvatarWithShadow(c, p.avatar1, r1.centerX() - avSz * 0.88f, cy1 - avSz / 2f, avSz)
                drawCircleAvatarWithShadow(c, p.avatar2, r1.centerX() - avSz * 0.12f, cy1 - avSz / 2f, avSz)
            } else {
                val single = p.avatar1 ?: p.avatar2
                if (single != null) drawCircleAvatarWithShadow(c, single, r1.centerX() - avSz / 2f, cy1 - avSz / 2f, avSz)
                else drawHeart(c, r1.centerX(), cy1, 48f, sp.accent)
            }
            drawCenteredText(c, RectF(r1.left + 8f, r1.bottom - 52f, r1.right - 8f, r1.bottom - 18f), p.anchorDate.ifEmpty { "相遇" }, makeMonoPaint(20f, sp.ink))

            // 帧 2：今天大天数（按帧宽动态缩字，防止 3×2 或 5 位数冲出边框）
            drawCenteredText(c, RectF(r2.left, r2.top + 16f, r2.right, r2.top + 48f), "FRAME 02 · 今天", makeMonoPaint(17f, sp.accent))
            val daysStr = "${p.primaryDays}"
            var f2Size = 122f
            var f2Paint = makeDisplayPaint(f2Size, sp.accent, p.displayTypeface)
            val f2MaxW = (r2.width() - 24f).coerceAtLeast(80f)
            val f2W = f2Paint.measureText(daysStr)
            if (f2W > f2MaxW) {
                f2Size = (f2Size * (f2MaxW / f2W)).coerceAtLeast(48f)
                f2Paint = makeDisplayPaint(f2Size, sp.accent, p.displayTypeface)
            }
            drawCenteredText(c, RectF(r2.left, r2.centerY() - 56f, r2.right, r2.centerY() + 42f), daysStr, f2Paint)
            val f2Sub = "${p.directionLabel} · 天"
            val f2SubP = makeBoldTextPaint(22f, sp.ink)
            drawCenteredText(c, RectF(r2.left + 8f, r2.bottom - 52f, r2.right - 8f, r2.bottom - 18f), ellipsize(f2Sub, f2SubP, r2.width() - 16f), f2SubP)

            // 帧 3：下站里程碑（测量与绘制统一同一画笔并做截断）
            drawCenteredText(c, RectF(r3.left, r3.top + 16f, r3.right, r3.top + 48f), "FRAME 03 · 下站", makeMonoPaint(17f, sp.accent))
            val f3MainP = makeBoldTextPaint(34f, sp.ink)
            val f3Main = if (p.hasMilestone) "${p.nextMilestoneTarget}天" else p.title
            drawCenteredText(c, RectF(r3.left + 10f, r3.centerY() - 40f, r3.right - 10f, r3.centerY() + 14f), ellipsize(f3Main, f3MainP, r3.width() - 24f), f3MainP)
            val f3SubP = makeTextPaint(21f, sp.ink2)
            val f3Sub = if (p.hasMilestone) "还剩 ${p.nextMilestoneLeft} 天" else "LOVE · 520"
            drawCenteredText(c, RectF(r3.left + 8f, r3.bottom - 52f, r3.right - 8f, r3.bottom - 18f), ellipsize(f3Sub, f3SubP, r3.width() - 16f), f3SubP)
        } else if (isLarge) {
            // 4×4：顶部宽幅主画帧 + 底部三联缩略胶片帧
            val splitY = fTop + (fBot - fTop) * 0.62f
            val mainR = RectF(34f, fTop, w - 34f, splitY - 12f)
            drawFilmFrameBox(mainR, Color.argb(46, 238, 162, 82))
            val avSz = 104f
            val titleX = if (p.avatar1 != null && p.avatar2 != null) {
                drawCircleAvatarWithShadow(c, p.avatar1, mainR.left + 44f, mainR.top + 38f, avSz)
                drawCircleAvatarWithShadow(c, p.avatar2, mainR.left + 44f + avSz + 26f, mainR.top + 38f, avSz)
                drawHeart(c, mainR.left + 44f + avSz + 13f, mainR.top + 38f + avSz / 2f, 26f, sp.accent)
                mainR.left + 300f
            } else {
                val single = p.avatar1 ?: p.avatar2
                if (single != null) {
                    drawCircleAvatarWithShadow(c, single, mainR.left + 44f, mainR.top + 38f, avSz)
                } else {
                    drawHeart(c, mainR.left + 44f + avSz / 2f, mainR.top + 38f + avSz / 2f, 52f, sp.accent)
                }
                mainR.left + 178f
            }
            val titleP = makeBoldTextPaint(40f, sp.ink)
            c.drawText(ellipsize(p.title, titleP, mainR.right - titleX - 32f), titleX, mainR.top + 104f, titleP)
            val numP = makeDisplayPaint(192f, sp.accent, p.displayTypeface)
            c.drawText("${p.primaryDays}", mainR.left + 48f, mainR.bottom - 48f, numP)
            c.drawText("天 · ${p.directionLabel}", mainR.left + 64f + numP.measureText("${p.primaryDays}"), mainR.bottom - 60f, makeBoldTextPaint(34f, sp.ink))

            val fw = (w - 92f) / 3f
            val labels = listOf("起点", "里程碑", "达成日")
            val values = listOf(
                p.anchorDate.ifEmpty { "相遇" },
                if (p.hasMilestone) "${p.nextMilestoneTarget}天" else "长期珍藏",
                if (p.hasMilestone && p.nextMilestoneDate.isNotEmpty()) p.nextMilestoneDate else p.targetDate.ifEmpty { "∞" },
            )
            for (i in 0 until 3) {
                val fx = 34f + i * (fw + 12f)
                val tr = RectF(fx, splitY + 10f, fx + fw, fBot)
                drawFilmFrameBox(tr, Color.argb(34, 232, 162, 84))
                drawCenteredText(c, RectF(tr.left, tr.top + 22f, tr.right, tr.top + 56f), "0${i + 1}A · ${labels[i]}", makeMonoPaint(19f, sp.accent))
                drawCenteredText(c, RectF(tr.left + 10f, tr.centerY() - 8f, tr.right - 10f, tr.bottom - 26f), values[i], makeBoldTextPaint(28f, sp.ink))
            }
        } else {
            // 2×2：上下双帧胶片窗
            val midY = (fTop + fBot) * 0.44f
            val topR = RectF(28f, fTop, w - 28f, midY - 8f)
            val botR = RectF(28f, midY + 8f, w - 28f, fBot)
            drawFilmFrameBox(topR, Color.argb(46, 238, 142, 72))
            drawFilmFrameBox(botR, Color.argb(40, 248, 192, 102))
            val avSz = 76f
            val titleX = if (p.avatar1 != null && p.avatar2 != null) {
                drawCircleAvatarWithShadow(c, p.avatar1, topR.left + 26f, topR.centerY() - avSz / 2f, avSz)
                drawCircleAvatarWithShadow(c, p.avatar2, topR.left + 26f + avSz * 0.86f, topR.centerY() - avSz / 2f, avSz)
                topR.left + 196f
            } else {
                val single = p.avatar1 ?: p.avatar2
                if (single != null) {
                    drawCircleAvatarWithShadow(c, single, topR.left + 26f, topR.centerY() - avSz / 2f, avSz)
                } else {
                    drawHeart(c, topR.left + 26f + avSz / 2f, topR.centerY(), 40f, sp.accent)
                }
                topR.left + 124f
            }
            val titleP = makeBoldTextPaint(30f, sp.ink)
            c.drawText(ellipsize(p.title, titleP, topR.right - titleX - 20f), titleX, topR.centerY() + 10f, titleP)
            drawCenteredText(c, RectF(botR.left, botR.top + 16f, botR.right, botR.bottom - 52f), "${p.primaryDays}", makeDisplayPaint(138f, sp.accent, p.displayTypeface))
            drawCenteredText(c, RectF(botR.left, botR.bottom - 54f, botR.right, botR.bottom - 14f), "${p.directionLabel} · ${if (p.hasMilestone) "剩${p.nextMilestoneLeft}天" else p.anchorDate}", makeTextPaint(22f, sp.ink2))
        }
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // 3. 电影票（ticket_cinema）— 物理撕口 + 烫金双框角花 + 真实影厅/座位 + Code128
    // ═══════════════════════════════════════════════════════════════════════════
    fun drawCinemaTicket(c: Canvas, w: Float, h: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("ticket_cinema")!!
        val isWide = p.sizeMode == TimeSpecialThemeRenderer.SIZE_WIDE
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE
        val hall = filterExtraLabel(p.trainNo, "IMAX 520厅")
        val seat = filterExtraSeat(p.seatNote, "05排20座")
        val cityTag = p.locationNote.replace("⇄", " · ").trim()
        val cinemaSubInfo = if (cityTag.isNotEmpty()) "$cityTag · $hall · $seat" else "$hall  ·  $seat"

        c.drawRect(
            0f, 0f, w, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, w, h, Color.rgb(254, 245, 230), Color.rgb(238, 218, 186), Shader.TileMode.CLAMP)
            },
        )
        drawGrainOverlay(c, w, h, WidgetCraftPrimitives.paperGrainShader, 0.25f)

        // 双层复古烫金影院边框
        val ins = 24f
        c.drawRoundRect(RectF(ins, ins, w - ins, h - ins), 20f, 20f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = sp.border; style = Paint.Style.STROKE; strokeWidth = 4f
        })
        c.drawRoundRect(RectF(ins + 10f, ins + 10f, w - ins - 10f, h - ins - 10f), 14f, 14f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = sp.accent; style = Paint.Style.STROKE; strokeWidth = 2f
        })
        // 顶部酒红影院横额
        val headerH = if (isLarge) 84f else 62f
        c.drawRect(ins + 12f, ins + 12f, w - ins - 12f, ins + 12f + headerH, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sp.accent })
        c.drawText("CINEMA TICKET · 两人专场", ins + 34f, ins + 12f + headerH * 0.64f, makeBoldTextPaint(if (isLarge) 28f else 22f, Color.rgb(255, 244, 224)))

        val splitX = if (isWide) w * 0.68f else w
        if (isWide) {
            c.drawLine(splitX, ins + 14f, splitX, h - ins - 14f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = sp.accent; strokeWidth = 3f; pathEffect = DashPathEffect(floatArrayOf(10f, 8f), 0f)
            })
            val stubCx = (splitX + w - ins - 10f) / 2f
            val stubW = (w - ins - 10f - splitX).coerceAtLeast(120f)
            val stubTopText = if (p.meetingCount > 0) "第${p.meetingCount}次" else "ADMIT TWO"
            drawCenteredText(c, RectF(splitX, ins + 12f + headerH + 22f, w - ins - 10f, ins + 12f + headerH + 62f), stubTopText, makeBoldTextPaint(24f, sp.accent))
            val hallStubP = makeBoldTextPaint(23f, sp.ink)
            drawCenteredText(c, RectF(splitX, ins + 12f + headerH + 62f, w - ins - 10f, ins + 12f + headerH + 104f), ellipsize(hall, hallStubP, stubW - 28f), hallStubP)
            val seatStubP = makeTextPaint(20f, sp.ink2)
            drawCenteredText(c, RectF(splitX, ins + 12f + headerH + 104f, w - ins - 10f, ins + 12f + headerH + 140f), ellipsize(seat, seatStubP, stubW - 28f), seatStubP)
            val bcW = (stubW - 36f).coerceIn(112f, 196f)
            drawCode128Barcode(c, stubCx - bcW / 2f, h - ins - 92f, bcW, 54f, sp.ink)
        } else {
            // 2×2 / 4×4 下部撕线副券 + 条形码
            val tearY = h * 0.72f
            drawDashedH(c, ins + 14f, w - ins - 14f, tearY, sp.accent, 2.6f)
            drawCode128Barcode(c, ins + 34f, tearY + 26f, w - (ins + 34f) * 2f, if (isLarge) 76f else 48f, sp.ink)
            val botMetaP = makeBoldTextPaint(if (isLarge) 26f else 19f, sp.accent)
            val botMeta = if (p.meetingCount > 0) "$hall · $seat · 第${p.meetingCount}次" else "$hall  ·  $seat"
            drawCenteredText(c, RectF(ins + 24f, h - ins - (if (isLarge) 68f else 42f), w - ins - 24f, h - ins - 16f), ellipsize(botMeta, botMetaP, w - (ins + 24f) * 2f), botMetaP)
        }

        val pad = ins + 34f
        val titleP = makeBoldTextPaint(if (isLarge) 44f else 32f, sp.ink)
        c.drawText(ellipsize(p.title, titleP, splitX - pad - 24f), pad, ins + headerH + (if (isLarge) 84f else 62f), titleP)
        val infoP = makeTextPaint(if (isLarge) 26f else 20f, sp.ink2)
        c.drawText(ellipsize(cinemaSubInfo, infoP, splitX - pad - 24f), pad, ins + headerH + (if (isLarge) 128f else 98f), infoP)

        val numSize = if (isLarge) 186f else 128f
        val numY = if (isLarge) h * 0.56f else (if (isWide) h * 0.71f else h * 0.58f)
        val numP = makeDisplayPaint(numSize, sp.accent, p.displayTypeface)
        c.drawText("${p.primaryDays}", pad, numY, numP)
        c.drawText("天", pad + numP.measureText("${p.primaryDays}") + 10f, numY - 8f, makeBoldTextPaint(if (isLarge) 46f else 32f, sp.ink))
        c.drawText(if (p.targetDate.isNotEmpty()) "${p.directionLabel} · ${p.targetDate}" else p.anchorDate, pad, (if (isWide) h - ins - 34f else h * 0.67f), makeTextPaint(if (isLarge) 28f else 21f, sp.ink2))
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // 4. 演唱会门票（ticket_concert）— 舞台光束 + 全息镭射带 + 声波律动 + Code128
    // ═══════════════════════════════════════════════════════════════════════════
    fun drawConcertTicket(c: Canvas, w: Float, h: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("ticket_concert")!!
        val isWide = p.sizeMode == TimeSpecialThemeRenderer.SIZE_WIDE
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE
        val tour = filterExtraLabel(p.trainNo, "LIVE TOUR 520")
        val zone = filterExtraSeat(p.seatNote, "VIP 内场前排")

        c.drawRect(
            0f, 0f, w, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, w, h, Color.rgb(24, 16, 42), Color.rgb(52, 26, 84), Shader.TileMode.CLAMP)
            },
        )
        drawGrainOverlay(c, w, h, WidgetCraftPrimitives.matteMetalGrainShader, 0.16f)

        // 双束交叉舞台聚光灯锥
        val beam1 = Path().apply { moveTo(w * 0.18f, 0f); lineTo(w * 0.42f, 0f); lineTo(w * 0.68f, h); lineTo(w * 0.28f, h); close() }
        c.drawPath(beam1, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(w * 0.3f, 0f, w * 0.5f, h, Color.argb(60, 247, 183, 100), Color.argb(0, 247, 183, 100), Shader.TileMode.CLAMP)
        })
        // 斜向霓虹全息镭射反光带
        val holo = Path().apply { moveTo(w * 0.56f, 0f); lineTo(w * 0.72f, 0f); lineTo(w * 0.54f, h); lineTo(w * 0.38f, h); close() }
        c.drawPath(holo, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(w * 0.45f, 0f, w * 0.65f, h, intArrayOf(
                Color.argb(54, 168, 120, 255),
                Color.argb(52, 255, 134, 198),
                Color.argb(46, 122, 232, 255),
            ), null, Shader.TileMode.CLAMP)
        })

        val splitX = if (isWide) w * 0.72f else w
        if (isWide) {
            c.drawLine(splitX, 34f, splitX, h - 34f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = sp.border; strokeWidth = 3f; pathEffect = DashPathEffect(floatArrayOf(10f, 8f), 0f)
            })
            val stubCx = (splitX + w) / 2f
            val stubW = (w - splitX).coerceAtLeast(120f)
            drawFourPointStar(c, stubCx, h * 0.20f, 20f, sp.accent, glow = true)
            drawCenteredText(c, RectF(splitX, h * 0.27f, w, h * 0.42f), if (p.meetingCount > 0) "第${p.meetingCount}次" else "VIP", makeBoldTextPaint(if (p.meetingCount > 0) 30f else 44f, sp.accent))
            val zoneStubP = makeTextPaint(20f, sp.ink)
            drawCenteredText(c, RectF(splitX + 8f, h * 0.42f, w - 8f, h * 0.52f), ellipsize(zone, zoneStubP, stubW - 24f), zoneStubP)
            val bcW = (stubW - 36f).coerceIn(112f, 184f)
            drawCode128Barcode(c, stubCx - bcW / 2f, h * 0.58f, bcW, 86f, Color.argb(235, 248, 243, 255))
        } else {
            val tearY = h * 0.73f
            drawDashedH(c, 28f, w - 28f, tearY, Color.argb(165, 168, 132, 232), 2.6f)
            drawCode128Barcode(c, 48f, tearY + 28f, w - 96f, if (isLarge) 82f else 50f, Color.argb(235, 248, 243, 255))
            val botTourP = makeBoldTextPaint(if (isLarge) 26f else 20f, sp.accent)
            val botTourText = if (p.meetingCount > 0) "$tour · $zone · 第${p.meetingCount}次" else "$tour  ·  $zone"
            drawCenteredText(c, RectF(32f, h - (if (isLarge) 76f else 48f), w - 32f, h - 18f), ellipsize(botTourText, botTourP, w - 64f), botTourP)
        }

        val pad = if (isLarge) 56f else 44f
        val tourMaxW = splitX - pad - (if (p.hideConfigBtn) 28f else 72f)
        val tourP = makeBoldTextPaint(if (isLarge) 26f else 20f, sp.accent)
        c.drawText(ellipsize(tour, tourP, tourMaxW), pad, h * (if (isLarge) 0.14f else 0.19f), tourP)
        val titleP = makeBoldTextPaint(if (isLarge) 44f else 32f, sp.ink)
        c.drawText(ellipsize(p.title, titleP, splitX - pad - 24f), pad, h * (if (isLarge) 0.24f else 0.34f), titleP)

        // 荧光高亮大天数
        val numSize = if (isLarge) 186f else 128f
        val numY = h * (if (isLarge) 0.54f else (if (isWide) 0.70f else 0.58f))
        val glowP = makeDisplayPaint(numSize, Color.argb(115, 247, 183, 100), p.displayTypeface).apply {
            maskFilter = BlurMaskFilter(10f, BlurMaskFilter.Blur.NORMAL)
        }
        c.drawText("${p.primaryDays}", pad, numY, glowP)
        val numP = makeDisplayPaint(numSize, sp.accent, p.displayTypeface)
        c.drawText("${p.primaryDays}", pad, numY, numP)
        c.drawText("天", pad + numP.measureText("${p.primaryDays}") + 10f, numY - 8f, makeBoldTextPaint(if (isLarge) 46f else 32f, sp.ink))

        // 声波律动装饰柱
        val waveY = if (isWide) h - 54f else h * 0.68f
        val barCount = if (isLarge) 24 else 16
        for (i in 0 until barCount) {
            val bh = (10f + ((i * 19 + 7) % 24)) * (if (isLarge) 1.2f else 0.85f)
            val bx = pad + i * (if (isLarge) 16f else 14f)
            if (bx < splitX - 40f) {
                c.drawRoundRect(
                    RectF(bx, waveY - bh, bx + 7f, waveY),
                    3.5f, 3.5f,
                    Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(145, 247, 183, 100) },
                )
            }
        }
        val cityTag = p.locationNote.replace("⇄", " · ").trim()
        val rawDtStr = listOf(p.directionLabel, p.targetDate.ifEmpty { p.anchorDate })
            .filter { it.isNotBlank() }
            .joinToString(" · ")
        val dtStr = listOf(cityTag, rawDtStr).filter { it.isNotBlank() }.joinToString(" · ")
        if (isWide) {
            if (dtStr.isNotEmpty()) {
                val dp = makeTextPaint(21f, sp.ink2)
                val clipped = ellipsize(dtStr, dp, (splitX - pad - 24f).coerceAtLeast(100f))
                c.drawText(clipped, splitX - 24f - dp.measureText(clipped), h - 42f, dp)
            }
        } else if (dtStr.isNotEmpty()) {
            // 2×2 / 4×4 补齐日期与方向词，位于声波上方靠右对齐避免重叠
            val dp = makeTextPaint(if (isLarge) 24f else 18f, sp.ink2)
            c.drawText(ellipsize(dtStr, dp, w - pad * 2f), pad, waveY - (if (isLarge) 42f else 30f), dp)
        }
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // 5. 地铁卡（ticket_metro）— EMV 金属触点芯片 + NFC 波纹 + 多站城轨拓扑图
    // ═══════════════════════════════════════════════════════════════════════════
    fun drawMetroCard(c: Canvas, w: Float, h: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("ticket_metro")!!
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE
        val isWide = p.sizeMode == TimeSpecialThemeRenderer.SIZE_WIDE
        val lineName = filterExtraLabel(p.trainNo, "520号线")
        val fallbackRoute = if (p.locationNote.contains("⇄")) {
            val parts = p.locationNote.split("⇄").map { it.trim() }.filter { it.isNotEmpty() }
            if (parts.size >= 2) "${parts[0]} → ${parts[1]}" else "心动站 → 重逢站"
        } else {
            "心动站 → 重逢站"
        }
        val routeText = filterExtraSeat(p.seatNote, fallbackRoute)

        c.drawRect(
            0f, 0f, w, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, w, h, Color.rgb(240, 249, 249), Color.rgb(212, 234, 234), Shader.TileMode.CLAMP)
            },
        )
        drawGrainOverlay(c, w, h, WidgetCraftPrimitives.paperGrainShader, 0.14f)
        drawVignetteAndGlow(c, w, h, edgeAlpha = 16, topGlowAlpha = 26, glowColor = Color.WHITE)

        // 顶部城轨青绿渐变徽标带
        val bandH = if (isLarge) 92f else 68f
        c.drawRect(
            0f, 0f, w, bandH,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, w, bandH, Color.rgb(14, 107, 116), Color.rgb(22, 138, 148), Shader.TileMode.CLAMP)
            },
        )
        // 右侧 NFC 非接触波纹矢量图标（避让右上角三点按钮）
        val nfcX = w - (if (p.hideConfigBtn) 54f else 112f)
        val nfcY = bandH * 0.50f
        val metroHeaderP = makeBoldTextPaint(if (isLarge) 29f else 23f, Color.WHITE)
        c.drawText(
            ellipsize("METRO PASS · $lineName", metroHeaderP, (nfcX - 36f - 38f).coerceAtLeast(100f)),
            38f,
            bandH * 0.64f,
            metroHeaderP,
        )
        val nfcP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(225, 255, 255, 255); style = Paint.Style.STROKE; strokeWidth = 2.6f; strokeCap = Paint.Cap.ROUND
        }
        for (rr in floatArrayOf(8f, 15f, 22f)) {
            c.drawArc(RectF(nfcX - rr, nfcY - rr, nfcX + rr, nfcY + rr), -50f, 100f, false, nfcP)
        }

        val pad = if (isLarge) 48f else 36f
        // 金色 EMV 金属触点芯片（4×2 与 4×4 展示）
        val chipOffset = if (isWide || isLarge) {
            val cw = if (isLarge) 84f else 68f
            val ch = if (isLarge) 62f else 50f
            val cy = bandH + (if (isLarge) 54f else 36f)
            val chipR = RectF(pad, cy, pad + cw, cy + ch)
            c.drawRoundRect(
                chipR, 10f, 10f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = LinearGradient(chipR.left, chipR.top, chipR.right, chipR.bottom, Color.rgb(242, 206, 128), Color.rgb(196, 154, 72), Shader.TileMode.CLAMP)
                },
            )
            val slotP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(155, 118, 86, 32); style = Paint.Style.STROKE; strokeWidth = 2f
            }
            c.drawRoundRect(chipR, 10f, 10f, slotP)
            c.drawLine(chipR.left + cw * 0.34f, chipR.top, chipR.left + cw * 0.34f, chipR.bottom, slotP)
            c.drawLine(chipR.left + cw * 0.66f, chipR.top, chipR.left + cw * 0.66f, chipR.bottom, slotP)
            c.drawLine(chipR.left, chipR.top + ch * 0.50f, chipR.right, chipR.top + ch * 0.50f, slotP)
            cw + 22f
        } else {
            0f
        }

        val titleX = pad + chipOffset
        c.drawText(ellipsize(p.title, makeBoldTextPaint(if (isLarge) 42f else 30f, sp.ink), w - titleX - pad), titleX, bandH + (if (isLarge) 86f else 62f), makeBoldTextPaint(if (isLarge) 42f else 30f, sp.ink))
        c.drawText(ellipsize(routeText, makeTextPaint(if (isLarge) 26f else 20f, sp.ink2), w - titleX - pad), titleX, bandH + (if (isLarge) 124f else 92f), makeTextPaint(if (isLarge) 26f else 20f, sp.ink2))

        // 余额风超大天数看板 + 右侧方向标签
        val lineY = if (isLarge) h * 0.74f else (if (isWide) h * 0.76f else h * 0.78f)
        val numSize = if (isLarge) 172f else 124f
        val numBaseline = lineY - (if (isLarge) 88f else 48f)
        val numP = makeDisplayPaint(numSize, sp.ink, p.displayTypeface)
        c.drawText("${p.primaryDays}", pad, numBaseline, numP)
        c.drawText("天", pad + numP.measureText("${p.primaryDays}") + 10f, numBaseline - 8f, makeBoldTextPaint(if (isLarge) 44f else 30f, sp.accent))
        if (p.directionLabel.isNotEmpty()) {
            val dp = makeBoldTextPaint(if (isLarge) 28f else 22f, sp.accent).apply { textAlign = Paint.Align.RIGHT }
            c.drawText(p.directionLabel, w - pad, numBaseline - 10f, dp)
        }

        // 多站城轨拓扑线路图
        val lx1 = 48f
        val lx2 = w - 48f
        c.drawLine(lx1, lineY, lx2, lineY, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sp.accent; strokeWidth = 10f; strokeCap = Paint.Cap.ROUND })
        val stations = 5
        for (i in 0 until stations) {
            val sx = lx1 + (lx2 - lx1) * (i / (stations - 1f))
            val isEnd = (i == 0 || i == stations - 1)
            c.drawCircle(sx, lineY, if (isEnd) 14f else 9f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE })
            c.drawCircle(sx, lineY, if (isEnd) 14f else 9f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = sp.accent; style = Paint.Style.STROKE; strokeWidth = if (isEnd) 5.5f else 3.5f
            })
        }
        if (p.progressRatio > 0f) {
            val trainX = lx1 + (lx2 - lx1) * p.progressRatio.coerceIn(0.05f, 1f)
            drawSoftGlowRoundRect(c, RectF(trainX - 20f, lineY - 12f, trainX + 20f, lineY + 12f), 12f, 6f, Color.argb(145, 232, 155, 60))
            c.drawRoundRect(RectF(trainX - 18f, lineY - 11f, trainX + 18f, lineY + 11f), 11f, 11f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(232, 155, 60) })
        }

        // 底部起终点 + 等宽卡号
        c.drawText("起点", lx1, h - 26f, makeTextPaint(20f, sp.ink2))
        val targetStr = if (p.targetDate.isNotEmpty()) p.targetDate else "终点"
        c.drawText(targetStr, lx2, h - 26f, makeTextPaint(20f, sp.ink2).apply { textAlign = Paint.Align.RIGHT })
        if (isWide || isLarge) {
            drawCenteredText(c, RectF(lx1 + 80f, h - 46f, lx2 - 80f, h - 16f), "NO. 5200 1314 ${p.anchorDate.take(4).ifEmpty { "2026" }}", makeMonoPaint(18f, Color.argb(150, 14, 107, 116)))
        }
    }
}
