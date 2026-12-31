package com.poopedyet.app.widget

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.text.TextPaint
import android.text.TextUtils
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * v1.4.0 新增 10 款时光手帐专属艺术主题高清 Canvas 绘制器（决策 A：仅 Kotlin 原生绘制，
 * App 内通过 `NativeTimeWidgetPreview` 1:1 实时直出，非 Android 端优雅降级）。
 *
 * 涵盖：
 * - 手帐倒数：`journal_polaroid`（拍立得）、`journal_chalk`（黑板粉笔）
 * - 里程碑：`milestone_sprout`（植物生长 5 阶段）、`milestone_summit`（登山海拔）、`milestone_stamps`（集章册）
 * - 相恋时光：`love_constellation`（双星星图）、`love_film`（胶片三帧）
 * - 见面票根：`ticket_cinema`（电影票）、`ticket_concert`（演唱会门票）、`ticket_metro`（地铁卡）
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
            "journal_polaroid" -> { drawPolaroid(c, w, h, p); true }
            "journal_chalk" -> { drawChalk(c, w, h, cornerR, p); true }
            "milestone_sprout" -> { drawSprout(c, w, h, p); true }
            "milestone_summit" -> { drawSummit(c, w, h, p); true }
            "milestone_stamps" -> { drawStamps(c, w, h, p); true }
            "love_constellation" -> { drawConstellation(c, w, h, p); true }
            "love_film" -> { drawFilm(c, w, h, p); true }
            "ticket_cinema" -> { drawCinemaTicket(c, w, h, cornerR, p); true }
            "ticket_concert" -> { drawConcertTicket(c, w, h, cornerR, p); true }
            "ticket_metro" -> { drawMetroCard(c, w, h, p); true }
            else -> false
        }
    }

    /** 新增皮肤是否需要浅色右上角「三点」编辑图标（包含深色节日与深青地铁卡顶带）。 */
    fun usesLightConfigIcon(skinId: String): Boolean = skinId in setOf(
        "journal_chalk",
        "love_constellation",
        "love_film",
        "ticket_concert",
        "ticket_metro",
        "season_spring_festival",
        "season_mid_autumn",
        "season_christmas",
    )

    /**
     * 专属艺术皮肤是否需要加载双人头像（单一真理源，A2）。
     *
     * 桌面渲染、离屏预览与单测均统一复用本函数，防止新增相恋主题时遗漏头像加载。
     */
    fun usesDualAvatars(skinId: String): Boolean = skinId in setOf(
        "love_letter",
        "love_vinyl",
        "love_constellation",
        "love_film",
    )

    // ─────────────────────────── 通用绘图辅助 ───────────────────────────

    private fun fillGradient(c: Canvas, w: Float, h: Float, start: Int, end: Int) {
        c.drawRect(
            0f, 0f, w, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, w, h, start, end, Shader.TileMode.CLAMP)
            },
        )
    }

    private fun textPaint(color: Int, size: Float, bold: Boolean = false, align: Paint.Align = Paint.Align.LEFT) =
        TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            this.color = color
            this.textSize = size
            this.isFakeBoldText = bold
            this.textAlign = align
        }

    private fun ellipsize(text: String, tp: TextPaint, maxW: Float): String =
        TextUtils.ellipsize(text, tp, maxW.coerceAtLeast(16f), TextUtils.TruncateAt.END).toString()

    private fun drawDisplayDays(
        c: Canvas,
        text: String,
        x: Float,
        baselineY: Float,
        size: Float,
        color: Int,
        p: TimeSpecialThemeRenderer.Payload,
        align: Paint.Align = Paint.Align.LEFT,
    ): Float {
        val dp = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            this.typeface = p.displayTypeface
            this.textSize = size
            this.textAlign = align
        }
        c.drawText(text, x, baselineY, dp)
        return dp.measureText(text)
    }

    private fun drawPill(
        c: Canvas,
        cx: Float,
        cy: Float,
        text: String,
        bgColor: Int,
        textColor: Int,
        textSize: Float,
        padH: Float,
        height: Float,
    ) {
        val tp = textPaint(textColor, textSize, bold = true, align = Paint.Align.CENTER)
        val tw = tp.measureText(text)
        val pw = tw + padH * 2f
        val rect = RectF(cx - pw / 2f, cy - height / 2f, cx + pw / 2f, cy + height / 2f)
        c.drawRoundRect(rect, height / 2f, height / 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = bgColor })
        val fm = tp.fontMetrics
        c.drawText(text, cx, cy - (fm.ascent + fm.descent) / 2f, tp)
    }

    private fun drawCircularAvatar(c: Canvas, bmp: Bitmap?, cx: Float, cy: Float, radius: Float, borderColor: Int) {
        if (bmp == null) return
        val rect = RectF(cx - radius, cy - radius, cx + radius, cy + radius)
        val path = Path().apply { addOval(rect, Path.Direction.CW) }
        c.save()
        c.clipPath(path)
        c.drawBitmap(bmp, Rect(0, 0, bmp.width, bmp.height), rect, Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG))
        c.restore()
        c.drawOval(rect, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = borderColor
            style = Paint.Style.STROKE
            strokeWidth = maxOf(3f, radius * 0.1f)
        })
    }

    private fun drawDualAvatars(c: Canvas, p: TimeSpecialThemeRenderer.Payload, startX: Float, cy: Float, radius: Float, borderColor: Int): Float {
        if (p.avatar1 != null && p.avatar2 != null) {
            drawCircularAvatar(c, p.avatar1, startX + radius, cy, radius, borderColor)
            drawCircularAvatar(c, p.avatar2, startX + radius * 2.45f, cy, radius, borderColor)
            return radius * 3.45f + 16f
        } else if (p.avatar1 != null) {
            drawCircularAvatar(c, p.avatar1, startX + radius, cy, radius, borderColor)
            return radius * 2f + 14f
        } else if (p.avatar2 != null) {
            // 修复仅第 2 位成员有头像时被误判为空并整块丢弃的问题（B3）
            drawCircularAvatar(c, p.avatar2, startX + radius, cy, radius, borderColor)
            return radius * 2f + 14f
        }
        return 0f
    }

    private fun drawBarcode(c: Canvas, x: Float, y: Float, w: Float, h: Float, color: Int, seed: String) {
        val bp = Paint().apply { this.color = color; style = Paint.Style.FILL; isAntiAlias = false }
        var bx = x
        var i = 0
        val hash = seed.hashCode()
        while (bx < x + w) {
            val bw = ((kotlin.math.abs((hash shr (i % 16)) xor (i * 31)) % 3) + 1) * (w / 46f)
            if (i % 2 == 0) {
                c.drawRect(bx, y, min(x + w, bx + bw), y + h, bp)
            }
            bx += bw
            i++
        }
    }

    // ─────────────────────────── 1. 拍立得（journal_polaroid） ───────────────────────────
    private fun drawPolaroid(c: Canvas, w: Float, h: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("journal_polaroid")!!
        fillGradient(c, w, h, sp.bgStart, sp.bgEnd)
        val isWide = p.sizeMode == TimeSpecialThemeRenderer.SIZE_WIDE
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE
        val pad = if (isLarge) 44f else 28f
        val bottomArea = if (isLarge) 210f else (if (isWide) 118f else 156f)

        // 内嵌相片框（暖杏胶片感）
        val photoRect = RectF(pad, pad + 6f, w - pad, h - bottomArea)
        val photoR = if (isLarge) 22f else 16f
        c.drawRoundRect(
            photoRect, photoR, photoR,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(
                    photoRect.left, photoRect.top, photoRect.right, photoRect.bottom,
                    Color.parseColor("#F5E6D3"), Color.parseColor("#E8CFAF"), Shader.TileMode.CLAMP,
                )
            },
        )
        c.drawRoundRect(
            photoRect, photoR, photoR,
            Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sp.border; style = Paint.Style.STROKE; strokeWidth = 2.5f },
        )
        // 顶部半透明纸胶带
        c.save()
        c.rotate(-4f, w * 0.5f, pad * 0.5f)
        c.drawRoundRect(
            RectF(w * 0.5f - (if (isWide) 84f else 62f), 4f, w * 0.5f + (if (isWide) 84f else 62f), pad + 18f),
            8f, 8f,
            Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(185, 224, 189, 146) },
        )
        c.restore()

        // 相片中心大天数 + 方向词
        val pcx = photoRect.centerX()
        val pcy = photoRect.centerY()
        val daysStr = "${p.primaryDays}"
        val numSize = when {
            isLarge -> if (daysStr.length >= 4) 176f else 210f
            isWide -> if (daysStr.length >= 4) 128f else 150f
            else -> if (daysStr.length >= 4) 136f else 162f
        }
        drawDisplayDays(c, daysStr, pcx - 16f, pcy + numSize * 0.30f, numSize, sp.ink, p, Paint.Align.CENTER)
        val unitP = textPaint(sp.accent, if (isLarge) 44f else 30f, bold = true, align = Paint.Align.LEFT)
        val numW = Paint().apply { typeface = p.displayTypeface; textSize = numSize }.measureText(daysStr)
        c.drawText("天", pcx - 16f + numW / 2f + 10f, pcy + numSize * 0.24f, unitP)

        val dirP = textPaint(sp.ink2, if (isLarge) 34f else 24f, bold = true, align = Paint.Align.CENTER)
        c.drawText(p.directionLabel, pcx, photoRect.top + (if (isLarge) 76f else 52f), dirP)

        // 底部手写白边区
        val titleY = photoRect.bottom + (if (isLarge) 74f else (if (isWide) 48f else 58f))
        val titleP = textPaint(sp.ink, if (isLarge) 42f else (if (isWide) 32f else 30f), bold = true)
        c.drawText(ellipsize(p.title, titleP, w - pad * 2f - 10f), pad + 6f, titleY, titleP)

        val metaP = textPaint(sp.ink2, if (isLarge) 28f else 22f)
        val meta = buildString {
            append(if (p.targetDate.isNotEmpty()) p.targetDate else p.anchorDate)
            if (p.ymdText.isNotEmpty() && isLarge) append("  ·  ${p.ymdText}")
        }
        c.drawText(ellipsize(meta, metaP, w - pad * 2f - 10f), pad + 6f, titleY + (if (isLarge) 48f else 34f), metaP)
        if (isLarge) {
            c.drawText("POLAROID · ${p.anchorDate.take(4)}", w - pad - 6f, h - 42f, textPaint(sp.accent, 22f, bold = true, align = Paint.Align.RIGHT))
        }
    }

    // ─────────────────────────── 2. 黑板粉笔（journal_chalk） ───────────────────────────
    private fun drawChalk(c: Canvas, w: Float, h: Float, cornerR: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("journal_chalk")!!
        fillGradient(c, w, h, sp.bgStart, sp.bgEnd)
        val isWide = p.sizeMode == TimeSpecialThemeRenderer.SIZE_WIDE
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE

        // 粉笔擦痕斜雾
        c.drawLine(w * 0.1f, h * 0.25f, w * 0.9f, h * 0.18f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(14, 255, 255, 255); strokeWidth = 38f; strokeCap = Paint.Cap.ROUND
        })
        c.drawLine(w * 0.15f, h * 0.72f, w * 0.85f, h * 0.66f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(12, 255, 255, 255); strokeWidth = 46f; strokeCap = Paint.Cap.ROUND
        })

        // 木质外框 + 粉笔虚线内框
        val frameW = if (isLarge) 18f else 14f
        c.drawRoundRect(
            RectF(frameW / 2f, frameW / 2f, w - frameW / 2f, h - frameW / 2f),
            cornerR - 6f, cornerR - 6f,
            Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sp.border; style = Paint.Style.STROKE; strokeWidth = frameW },
        )
        val ins = frameW + (if (isLarge) 26f else 18f)
        c.drawRoundRect(
            RectF(ins, ins, w - ins, h - ins),
            24f, 24f,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(120, 245, 242, 232)
                style = Paint.Style.STROKE
                strokeWidth = 3f
                pathEffect = DashPathEffect(floatArrayOf(12f, 9f), 0f)
            },
        )

        val rightReserve = if (!p.hideConfigBtn) 56f else 0f
        val titleP = textPaint(sp.ink, if (isLarge) 44f else 30f, bold = true)
        c.drawText(ellipsize(p.title, titleP, w - ins * 2f - 40f - rightReserve), ins + 22f, ins + (if (isLarge) 68f else 48f), titleP)

        val daysStr = "${p.primaryDays}"
        val numSize = when {
            isLarge -> if (daysStr.length >= 4) 196f else 236f
            isWide -> if (daysStr.length >= 4) 144f else 172f
            else -> if (daysStr.length >= 4) 146f else 178f
        }
        val numBase = if (isLarge) h * 0.57f else (if (isWide) h * 0.68f else h * 0.63f)
        val nw = drawDisplayDays(c, daysStr, ins + 22f, numBase, numSize, sp.accent, p)
        c.drawText("天", ins + 32f + nw, numBase - 8f, textPaint(sp.ink, if (isLarge) 48f else 34f, bold = true))

        val subText = if (p.targetDate.isNotEmpty()) "${p.directionLabel} · ${p.targetDate}" else "${p.directionLabel} · ${p.anchorDate}"
        c.drawText(ellipsize(subText, textPaint(sp.ink2, if (isLarge) 30f else 22f), w - ins * 2f - 44f), ins + 22f, h - ins - (if (isLarge) 76f else 30f), textPaint(sp.ink2, if (isLarge) 30f else 22f))

        // 右下角两支彩色粉笔示意
        val chalkY = h - frameW - 14f
        c.drawRoundRect(RectF(w - ins - 120f, chalkY, w - ins - 66f, chalkY + 10f), 4f, 4f, Paint().apply { color = Color.parseColor("#F5F2E8") })
        c.drawRoundRect(RectF(w - ins - 56f, chalkY, w - ins - 18f, chalkY + 10f), 4f, 4f, Paint().apply { color = Color.parseColor("#F4CA7B") })
    }

    // ─────────────────────────── 3. 植物生长 5 阶段（milestone_sprout） ───────────────────────────
    private fun drawSprout(c: Canvas, w: Float, h: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("milestone_sprout")!!
        fillGradient(c, w, h, sp.bgStart, sp.bgEnd)
        val isWide = p.sizeMode == TimeSpecialThemeRenderer.SIZE_WIDE
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE
        val ratio = p.progressRatio.coerceIn(0f, 1f)
        val stage = when {
            ratio < 0.20f -> 1
            ratio < 0.40f -> 2
            ratio < 0.65f -> 3
            ratio < 0.90f -> 4
            else -> 5
        }
        val stageLabel = when (stage) {
            1 -> "阶段 1 · 播种"
            2 -> "阶段 2 · 破土"
            3 -> "阶段 3 · 抽叶"
            4 -> "阶段 4 · 含苞"
            else -> "阶段 5 · 盛开"
        }

        // 右侧/下方土壤弧丘 + 矢量生长植物
        val plantCx = if (isWide) w * 0.77f else (if (isLarge) w * 0.5f else w * 0.74f)
        val soilY = if (isLarge) h * 0.72f else h * 0.80f
        val plantScale = if (isLarge) 1.65f else (if (isWide) 1.1f else 0.78f)
        c.drawOval(
            RectF(plantCx - 110f * plantScale, soilY - 18f * plantScale, plantCx + 110f * plantScale, soilY + 34f * plantScale),
            Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#9C7A58") },
        )
        drawPlantStage(c, plantCx, soilY, stage, plantScale, sp.accent)

        // 左侧文字与进度条
        val pad = if (isLarge) 48f else 32f
        val leftMaxW = if (isWide) w * 0.56f else (w - pad * 2f - if (!p.hideConfigBtn) 50f else 0f)
        val titleP = textPaint(sp.ink, if (isLarge) 44f else 30f, bold = true)
        c.drawText(ellipsize(p.title, titleP, leftMaxW), pad, pad + (if (isLarge) 44f else 34f), titleP)

        val numSize = if (isLarge) 156f else (if (isWide) 136f else 118f)
        val numY = if (isLarge) h * 0.30f else (if (isWide) h * 0.62f else h * 0.56f)
        val nw = drawDisplayDays(c, "${p.primaryDays}", pad, numY, numSize, sp.ink, p)
        c.drawText("天", pad + nw + 10f, numY - 8f, textPaint(sp.accent, if (isLarge) 40f else 28f, bold = true))

        val pillText = "$stageLabel · ${(ratio * 100).roundToInt()}%"
        drawPill(
            c,
            pad + textPaint(Color.WHITE, if (isLarge) 24f else 20f, true).measureText(pillText) / 2f + 18f,
            if (isLarge) h * 0.85f else h - pad - 24f,
            pillText, sp.accentSoft, sp.accent, if (isLarge) 24f else 19f, 18f, if (isLarge) 44f else 36f,
        )
    }

    private fun drawPlantStage(c: Canvas, cx: Float, soilY: Float, stage: Int, s: Float, green: Int) {
        val stemP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = green; style = Paint.Style.STROKE; strokeWidth = 10f * s; strokeCap = Paint.Cap.ROUND
        }
        val leafP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#4D9A62"); style = Paint.Style.FILL }
        if (stage == 1) {
            c.drawOval(RectF(cx - 16f * s, soilY - 22f * s, cx + 16f * s, soilY + 2f * s), Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#C78D4B") })
            return
        }
        val stemH = when (stage) {
            2 -> 54f * s
            3 -> 96f * s
            4 -> 132f * s
            else -> 150f * s
        }
        c.drawLine(cx, soilY, cx, soilY - stemH, stemP)
        // 低位双叶
        val leafY = soilY - stemH * 0.45f
        c.save(); c.rotate(-32f, cx, leafY)
        c.drawOval(RectF(cx - 46f * s, leafY - 14f * s, cx, leafY + 14f * s), leafP)
        c.restore()
        c.save(); c.rotate(32f, cx, leafY)
        c.drawOval(RectF(cx, leafY - 14f * s, cx + 46f * s, leafY + 14f * s), leafP)
        c.restore()
        if (stage >= 3) {
            val ly2 = soilY - stemH * 0.78f
            c.save(); c.rotate(-28f, cx, ly2)
            c.drawOval(RectF(cx - 38f * s, ly2 - 12f * s, cx, ly2 + 12f * s), leafP)
            c.restore()
            c.save(); c.rotate(28f, cx, ly2)
            c.drawOval(RectF(cx, ly2 - 12f * s, cx + 38f * s, ly2 + 12f * s), leafP)
            c.restore()
        }
        if (stage == 4) {
            c.drawCircle(cx, soilY - stemH - 12f * s, 20f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#E8929E") })
        } else if (stage >= 5) {
            val fy = soilY - stemH - 14f * s
            val petalP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#EC869A") }
            for (i in 0 until 6) {
                val ang = i * PI / 3.0
                c.drawCircle(cx + (cos(ang) * 24f * s).toFloat(), fy + (sin(ang) * 24f * s).toFloat(), 17f * s, petalP)
            }
            c.drawCircle(cx, fy, 14f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#F5C34B") })
        }
    }

    // ─────────────────────────── 4. 登山海拔（milestone_summit） ───────────────────────────
    private fun drawSummit(c: Canvas, w: Float, h: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("milestone_summit")!!
        fillGradient(c, w, h, sp.bgStart, sp.bgEnd)
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE
        val ratio = p.progressRatio.coerceIn(0f, 1f)

        // 三层远近群山剪影
        val backM = Path().apply {
            moveTo(0f, h); lineTo(0f, h * 0.68f); lineTo(w * 0.25f, h * 0.42f)
            lineTo(w * 0.55f, h * 0.62f); lineTo(w * 0.80f, h * 0.34f); lineTo(w, h * 0.58f); lineTo(w, h); close()
        }
        c.drawPath(backM, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(65, 92, 130, 166) })

        val mainPeakX = w * 0.72f
        val mainPeakY = h * (if (isLarge) 0.36f else 0.28f)
        val midM = Path().apply {
            moveTo(0f, h); lineTo(0f, h * 0.84f); lineTo(w * 0.34f, h * 0.56f)
            lineTo(mainPeakX, mainPeakY); lineTo(w, h * 0.74f); lineTo(w, h); close()
        }
        c.drawPath(midM, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(145, 58, 96, 130) })

        // 虚线攀登路径与随进度攀升的旗帜
        val startX = w * 0.14f
        val startY = h * 0.88f
        c.drawLine(
            startX, startY, mainPeakX, mainPeakY,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(150, 255, 255, 255)
                strokeWidth = 5f
                pathEffect = DashPathEffect(floatArrayOf(12f, 10f), 0f)
            },
        )
        val flagX = startX + (mainPeakX - startX) * ratio
        val flagY = startY + (mainPeakY - startY) * ratio
        c.drawLine(flagX, flagY, flagX, flagY - (if (isLarge) 56f else 42f), Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sp.accent; strokeWidth = 5f })
        val flag = Path().apply {
            moveTo(flagX, flagY - (if (isLarge) 56f else 42f))
            lineTo(flagX + (if (isLarge) 38f else 28f), flagY - (if (isLarge) 42f else 31f))
            lineTo(flagX, flagY - (if (isLarge) 28f else 20f)); close()
        }
        c.drawPath(flag, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sp.accent })
        c.drawCircle(flagX, flagY, 9f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE })

        // 左上角主信息
        val pad = if (isLarge) 48f else 32f
        val titleP = textPaint(sp.ink, if (isLarge) 42f else 28f, bold = true)
        c.drawText(ellipsize(p.title, titleP, w * 0.65f), pad, pad + (if (isLarge) 40f else 30f), titleP)
        val numSize = if (isLarge) 154f else 112f
        val nw = drawDisplayDays(c, "${p.primaryDays}", pad, pad + (if (isLarge) 196f else 142f), numSize, sp.ink, p)
        c.drawText("天", pad + nw + 8f, pad + (if (isLarge) 186f else 134f), textPaint(sp.accent, if (isLarge) 40f else 26f, bold = true))

        drawPill(
            c, w - pad - 88f, h - pad - 22f,
            "登顶 ${(ratio * 100).roundToInt()}%",
            sp.accent, Color.WHITE, if (isLarge) 24f else 20f, 18f, if (isLarge) 44f else 36f,
        )
    }

    // ─────────────────────────── 5. 集章册（milestone_stamps） ───────────────────────────
    private fun drawStamps(c: Canvas, w: Float, h: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("milestone_stamps")!!
        fillGradient(c, w, h, sp.bgStart, sp.bgEnd)
        val isWide = p.sizeMode == TimeSpecialThemeRenderer.SIZE_WIDE
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE
        val ratio = p.progressRatio.coerceIn(0f, 1f)
        val pad = if (isLarge) 44f else 28f

        // 书页双线装订边
        c.drawLine(pad - 12f, 0f, pad - 12f, h, Paint().apply { color = sp.border; strokeWidth = 3f })
        c.drawText(ellipsize(p.title, textPaint(sp.ink, if (isLarge) 42f else 28f, true), w - pad * 2f - 60f), pad + 12f, pad + (if (isLarge) 44f else 32f), textPaint(sp.ink, if (isLarge) 42f else 28f, true))

        // 印章网格：大卡 4×5=20，宽卡 5×2=10，方卡 3×2=6
        val cols = when {
            isLarge -> 5
            isWide -> 5
            else -> 3
        }
        val rows = when {
            isLarge -> 4
            isWide -> 2
            else -> 2
        }
        val total = cols * rows
        val stamped = (ratio * total).roundToInt().coerceIn(0, total)
        val gridTop = if (isLarge) 230f else (if (isWide) 156f else 172f)
        val gridH = h - gridTop - (if (isLarge) 90f else 48f)
        val gridW = w - pad * 2f - 16f
        val cellW = gridW / cols
        val cellH = gridH / rows
        val stampR = min(cellW, cellH) * 0.36f

        for (i in 0 until total) {
            val r = i / cols
            val col = i % cols
            val cx = pad + 8f + col * cellW + cellW / 2f
            val cy = gridTop + r * cellH + cellH / 2f
            if (i < stamped) {
                c.save()
                c.rotate(((i % 5) - 2) * 5f, cx, cy)
                c.drawCircle(cx, cy, stampR, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(38, 162, 53, 44) })
                c.drawCircle(cx, cy, stampR, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sp.accent; style = Paint.Style.STROKE; strokeWidth = 4f })
                c.drawText("✓", cx, cy + stampR * 0.34f, textPaint(sp.accent, stampR * 0.95f, true, Paint.Align.CENTER))
                c.restore()
            } else {
                c.drawCircle(cx, cy, stampR, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = sp.border; style = Paint.Style.STROKE; strokeWidth = 3f
                    pathEffect = DashPathEffect(floatArrayOf(8f, 6f), 0f)
                })
            }
        }

        val numSize = if (isLarge) 96f else 74f
        val numY = if (isLarge) 186f else (if (isWide) 130f else 142f)
        val nw = drawDisplayDays(c, "${p.primaryDays}", pad + 12f, numY, numSize, sp.ink, p)
        c.drawText("天 · 已集 $stamped/$total 枚", pad + 20f + nw, numY - 8f, textPaint(sp.ink2, if (isLarge) 28f else 21f, bold = true))
    }

    // ─────────────────────────── 6. 双星星图（love_constellation） ───────────────────────────
    private fun drawConstellation(c: Canvas, w: Float, h: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("love_constellation")!!
        fillGradient(c, w, h, sp.bgStart, sp.bgEnd)
        val isWide = p.sizeMode == TimeSpecialThemeRenderer.SIZE_WIDE
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE

        // 确定性星点与星座连线
        val starP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(190, 255, 248, 224) }
        val lineP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(80, 245, 195, 123); strokeWidth = 2f }
        val pts = List(16) { i ->
            val fx = ((i * 73 + 19) % 97) / 97f
            val fy = ((i * 41 + 29) % 89) / 89f
            Pair(fx * w, fy * h)
        }
        for (i in 0 until 6) {
            c.drawLine(pts[i].first, pts[i].second, pts[i + 1].first, pts[i + 1].second, lineP)
        }
        for (pt in pts) c.drawCircle(pt.first, pt.second, 3.2f, starP)

        // 双星轨道金环
        val orbitCx = if (isWide) w * 0.72f else w * 0.5f
        val orbitCy = if (isLarge) h * 0.54f else h * 0.52f
        val orbitR = min(w, h) * (if (isLarge) 0.30f else 0.34f)
        c.drawCircle(orbitCx, orbitCy, orbitR, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(90, 245, 195, 123); style = Paint.Style.STROKE; strokeWidth = 2.5f
        })
        c.drawCircle(orbitCx + orbitR, orbitCy, 8f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sp.accent })

        val pad = if (isLarge) 48f else 32f
        val avatarUsed = drawDualAvatars(c, p, pad, pad + (if (isLarge) 40f else 30f), if (isLarge) 38f else 28f, sp.accent)
        c.drawText(ellipsize(p.title, textPaint(sp.ink, if (isLarge) 42f else 28f, true), w - pad * 2f - avatarUsed - 50f), pad + avatarUsed, pad + (if (isLarge) 52f else 38f), textPaint(sp.ink, if (isLarge) 42f else 28f, true))

        val numSize = if (isLarge) 186f else (if (isWide) 150f else 142f)
        val numY = if (isLarge) h * 0.62f else (if (isWide) h * 0.68f else h * 0.64f)
        val nw = drawDisplayDays(c, "${p.primaryDays}", pad, numY, numSize, sp.accent, p)
        c.drawText("天", pad + nw + 10f, numY - 10f, textPaint(sp.ink, if (isLarge) 48f else 32f, bold = true))

        val sub = if (p.hasMilestone) "距 ${p.nextMilestoneTarget} 天还剩 ${p.nextMilestoneLeft} 天" else p.directionLabel
        c.drawText(ellipsize(sub, textPaint(sp.ink2, if (isLarge) 28f else 22f), w - pad * 2f), pad, h - pad - 12f, textPaint(sp.ink2, if (isLarge) 28f else 22f))
    }

    // ─────────────────────────── 7. 胶片三帧（love_film） ───────────────────────────
    private fun drawFilm(c: Canvas, w: Float, h: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("love_film")!!
        fillGradient(c, w, h, sp.bgStart, sp.bgEnd)
        val isWide = p.sizeMode == TimeSpecialThemeRenderer.SIZE_WIDE
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE

        // 上下胶片齿孔带
        val holePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(215, 240, 232, 218) }
        val holeW = if (isLarge) 32f else 22f
        val holeH = if (isLarge) 24f else 16f
        val gap = if (isLarge) 64f else 46f
        var hx = 22f
        while (hx + holeW < w - 12f) {
            c.drawRoundRect(RectF(hx, 18f, hx + holeW, 18f + holeH), 5f, 5f, holePaint)
            c.drawRoundRect(RectF(hx, h - 18f - holeH, hx + holeW, h - 18f), 5f, 5f, holePaint)
            hx += gap
        }

        val frameTop = 18f + holeH + 18f
        val frameBot = h - 18f - holeH - 18f
        val frameP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#2A231E"); style = Paint.Style.FILL
        }
        val frameStroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = sp.border; style = Paint.Style.STROKE; strokeWidth = 2.5f
        }

        if (isWide) {
            // 宽卡三帧：左双头像 | 中大天数 | 右里程碑
            val fw = (w - 64f) / 3f
            for (i in 0 until 3) {
                val fx = 20f + i * (fw + 12f)
                val rect = RectF(fx, frameTop, fx + fw, frameBot)
                c.drawRoundRect(rect, 14f, 14f, frameP)
                c.drawRoundRect(rect, 14f, 14f, frameStroke)
            }
            val cy = (frameTop + frameBot) / 2f
            drawDualAvatars(c, p, 36f, cy - 16f, 34f, sp.accent)
            c.drawText(ellipsize(p.title, textPaint(sp.ink, 24f, true, Paint.Align.CENTER), fw - 20f), 20f + fw / 2f, frameBot - 36f, textPaint(sp.ink, 24f, true, Paint.Align.CENTER))

            val midCx = 20f + fw + 12f + fw / 2f
            drawDisplayDays(c, "${p.primaryDays}", midCx, cy + 38f, 118f, sp.accent, p, Paint.Align.CENTER)
            c.drawText(p.directionLabel, midCx, frameTop + 42f, textPaint(sp.ink2, 22f, true, Paint.Align.CENTER))

            val rightCx = 20f + (fw + 12f) * 2 + fw / 2f
            c.drawText("01 · 02 · 03", rightCx, frameTop + 42f, textPaint(sp.accent, 20f, true, Paint.Align.CENTER))
            c.drawText(if (p.hasMilestone) "${p.nextMilestoneTarget}天" else p.anchorDate, rightCx, cy + 16f, textPaint(sp.ink, 34f, true, Paint.Align.CENTER))
            c.drawText(if (p.hasMilestone) "还剩${p.nextMilestoneLeft}天" else "FILM LOG", rightCx, frameBot - 36f, textPaint(sp.ink2, 20f, false, Paint.Align.CENTER))
        } else {
            val rect = RectF(28f, frameTop, w - 28f, frameBot)
            c.drawRoundRect(rect, 18f, 18f, frameP)
            c.drawRoundRect(rect, 18f, 18f, frameStroke)
            val pad = 52f
            val avW = drawDualAvatars(c, p, pad, frameTop + (if (isLarge) 84f else 56f), if (isLarge) 40f else 28f, sp.accent)
            c.drawText(ellipsize(p.title, textPaint(sp.ink, if (isLarge) 40f else 26f, true), w - pad * 2f - avW), pad + avW, frameTop + (if (isLarge) 98f else 66f), textPaint(sp.ink, if (isLarge) 40f else 26f, true))
            val numSize = if (isLarge) 210f else 142f
            drawDisplayDays(c, "${p.primaryDays}", w / 2f, (frameTop + frameBot) / 2f + numSize * 0.28f, numSize, sp.accent, p, Paint.Align.CENTER)
            c.drawText(p.directionLabel, w / 2f, frameBot - (if (isLarge) 64f else 36f), textPaint(sp.ink2, if (isLarge) 32f else 22f, true, Paint.Align.CENTER))
        }
    }

    // ─────────────────────────── 8. 电影票（ticket_cinema） ───────────────────────────
    private fun drawCinemaTicket(c: Canvas, w: Float, h: Float, cornerR: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("ticket_cinema")!!
        fillGradient(c, w, h, sp.bgStart, sp.bgEnd)
        val isWide = p.sizeMode == TimeSpecialThemeRenderer.SIZE_WIDE
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE
        val ins = 22f
        c.drawRoundRect(RectF(ins, ins, w - ins, h - ins), 24f, 24f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = sp.border; style = Paint.Style.STROKE; strokeWidth = 4f
        })
        c.drawRoundRect(RectF(ins + 10f, ins + 10f, w - ins - 10f, h - ins - 10f), 18f, 18f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = sp.accent; style = Paint.Style.STROKE; strokeWidth = 2f
        })

        // 电影票左右半圆撕口
        val clearP = Paint(Paint.ANTI_ALIAS_FLAG).apply { xfermode = PorterDuffXfermode(PorterDuff.Mode.CLEAR) }
        val nr = 24f
        c.drawCircle(0f, h / 2f, nr, clearP)
        c.drawCircle(w, h / 2f, nr, clearP)

        val splitX = if (isWide) w * 0.68f else w
        if (isWide) {
            c.drawLine(splitX, ins + 14f, splitX, h - ins - 14f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = sp.accent; strokeWidth = 3f; pathEffect = DashPathEffect(floatArrayOf(10f, 8f), 0f)
            })
            drawBarcode(c, splitX + 34f, h - 108f, w - splitX - 70f, 52f, sp.ink, p.title + p.anchorDate)
            c.drawText("ADMIT", (splitX + w - ins) / 2f, ins + 74f, textPaint(sp.accent, 26f, true, Paint.Align.CENTER))
            c.drawText("TWO", (splitX + w - ins) / 2f, ins + 114f, textPaint(sp.ink, 36f, true, Paint.Align.CENTER))
            c.drawText("05排20座", (splitX + w - ins) / 2f, h * 0.56f, textPaint(sp.ink2, 22f, true, Paint.Align.CENTER))
        }

        val pad = if (isLarge) 58f else 48f
        c.drawText("CINEMA · 两人专场", pad, ins + (if (isLarge) 76f else 56f), textPaint(sp.accent, if (isLarge) 28f else 22f, true))
        c.drawText(ellipsize(p.title, textPaint(sp.ink, if (isLarge) 44f else 32f, true), splitX - pad - 30f), pad, ins + (if (isLarge) 136f else 104f), textPaint(sp.ink, if (isLarge) 44f else 32f, true))
        val numSize = if (isLarge) 186f else 132f
        val nw = drawDisplayDays(c, "${p.primaryDays}", pad, h * (if (isLarge) 0.58f else 0.72f), numSize, sp.accent, p)
        c.drawText("天", pad + nw + 10f, h * (if (isLarge) 0.58f else 0.72f) - 10f, textPaint(sp.ink, if (isLarge) 48f else 32f, true))
        c.drawText(if (p.targetDate.isNotEmpty()) "${p.directionLabel} · ${p.targetDate}" else p.anchorDate, pad, h - ins - (if (isLarge) 54f else 34f), textPaint(sp.ink2, if (isLarge) 28f else 21f))
    }

    // ─────────────────────────── 9. 演唱会门票（ticket_concert） ───────────────────────────
    private fun drawConcertTicket(c: Canvas, w: Float, h: Float, cornerR: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("ticket_concert")!!
        fillGradient(c, w, h, sp.bgStart, sp.bgEnd)
        val isWide = p.sizeMode == TimeSpecialThemeRenderer.SIZE_WIDE
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE

        // 顶部霓虹紫金斜带
        val ribbon = Path().apply {
            moveTo(0f, 0f); lineTo(w * 0.42f, 0f); lineTo(w * 0.25f, h * 0.22f); lineTo(0f, h * 0.22f); close()
        }
        c.drawPath(ribbon, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(65, 247, 183, 100) })
        c.drawLine(0f, h * 0.08f, w, h * 0.08f, Paint().apply { color = Color.argb(90, 179, 136, 255); strokeWidth = 3f })

        val splitX = if (isWide) w * 0.72f else w
        if (isWide) {
            c.drawLine(splitX, 34f, splitX, h - 34f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = sp.border; strokeWidth = 3f; pathEffect = DashPathEffect(floatArrayOf(10f, 8f), 0f)
            })
            c.drawText("VIP", (splitX + w) / 2f, h * 0.34f, textPaint(sp.accent, 42f, true, Paint.Align.CENTER))
            drawBarcode(c, splitX + 30f, h * 0.56f, w - splitX - 60f, 96f, sp.ink, p.title + "LIVE")
        }

        val pad = if (isLarge) 54f else 42f
        c.drawText("LIVE TOUR · 见面现场", pad, h * (if (isLarge) 0.19f else 0.22f), textPaint(sp.accent, if (isLarge) 26f else 21f, true))
        c.drawText(ellipsize(p.title, textPaint(sp.ink, if (isLarge) 44f else 32f, true), splitX - pad - 24f), pad, h * (if (isLarge) 0.28f else 0.36f), textPaint(sp.ink, if (isLarge) 44f else 32f, true))
        val numSize = if (isLarge) 186f else 132f
        val nw = drawDisplayDays(c, "${p.primaryDays}", pad, h * (if (isLarge) 0.62f else 0.73f), numSize, sp.accent, p)
        c.drawText("天", pad + nw + 10f, h * (if (isLarge) 0.62f else 0.73f) - 10f, textPaint(sp.ink, if (isLarge) 48f else 32f, true))
        c.drawText(if (p.targetDate.isNotEmpty()) p.targetDate else p.anchorDate, pad, h - pad - 4f, textPaint(sp.ink2, if (isLarge) 28f else 22f))
    }

    // ─────────────────────────── 10. 地铁卡（ticket_metro） ───────────────────────────
    private fun drawMetroCard(c: Canvas, w: Float, h: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("ticket_metro")!!
        fillGradient(c, w, h, sp.bgStart, sp.bgEnd)
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE

        // 顶部城轨色带
        val bandH = if (isLarge) 88f else 66f
        c.drawRect(0f, 0f, w, bandH, Paint().apply { color = sp.accent })
        c.drawText("METRO PASS · 城轨重逢", 36f, bandH * 0.64f, textPaint(Color.WHITE, if (isLarge) 30f else 24f, true))

        // 底部线路折线与双站圆点
        val lineY = h * (if (isLarge) 0.76f else 0.78f)
        val lx1 = 44f
        val lx2 = w - 44f
        c.drawLine(lx1, lineY, lx2, lineY, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sp.accent; strokeWidth = 10f; strokeCap = Paint.Cap.ROUND })
        c.drawCircle(lx1, lineY, 13f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE })
        c.drawCircle(lx1, lineY, 13f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sp.accent; style = Paint.Style.STROKE; strokeWidth = 5f })
        c.drawCircle(lx2, lineY, 13f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sp.accent })
        // 仅在存在真实进度时绘制橙色列车点；meeting 类无进度时隐藏而非锁死在 10%（B3）
        if (p.progressRatio > 0f) {
            val progress = p.progressRatio.coerceIn(0.05f, 1f)
            val trainX = lx1 + (lx2 - lx1) * progress
            c.drawCircle(trainX, lineY, 16f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#E89B3C") })
        }

        val pad = if (isLarge) 48f else 36f
        c.drawText(ellipsize(p.title, textPaint(sp.ink, if (isLarge) 44f else 32f, true), w - pad * 2f), pad, bandH + (if (isLarge) 88f else 62f), textPaint(sp.ink, if (isLarge) 44f else 32f, true))
        val numSize = if (isLarge) 174f else 128f
        val numBaseline = lineY - (if (isLarge) 84f else 48f)
        val nw = drawDisplayDays(c, "${p.primaryDays}", pad, numBaseline, numSize, sp.ink, p)
        c.drawText("天", pad + nw + 10f, lineY - (if (isLarge) 92f else 54f), textPaint(sp.accent, if (isLarge) 44f else 30f, true))
        // 补绘方向文案（距离重逢 / 上次见面已 / 就是今天），避免分不清正数还是倒数（B3）
        if (p.directionLabel.isNotEmpty()) {
            c.drawText(
                p.directionLabel,
                w - pad,
                numBaseline - (if (isLarge) 12f else 8f),
                textPaint(sp.ink2, if (isLarge) 28f else 22f, true, Paint.Align.RIGHT),
            )
        }
        c.drawText("起点", lx1, h - 24f, textPaint(sp.ink2, 20f))
        c.drawText(if (p.targetDate.isNotEmpty()) p.targetDate else "终点", lx2, h - 24f, textPaint(sp.ink2, 20f, false, Paint.Align.RIGHT))
    }
}
