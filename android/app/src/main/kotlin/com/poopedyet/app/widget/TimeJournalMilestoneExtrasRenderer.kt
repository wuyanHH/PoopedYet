package com.poopedyet.app.widget

import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.DiscretePathEffect
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.text.TextPaint
import android.text.TextUtils
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawCenteredText
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawDoubleRingRoundStamp
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawFourPointStar
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawGrainOverlay
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawMiniCalendarIcon
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawSoftDropShadowOval
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawSoftDropShadowRoundRect
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawSoftGlowRoundRect
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawVignetteAndGlow
import com.poopedyet.app.widget.WidgetCraftPrimitives.makeBoldTextPaint
import com.poopedyet.app.widget.WidgetCraftPrimitives.makeDisplayPaint
import com.poopedyet.app.widget.WidgetCraftPrimitives.makeMonoPaint
import com.poopedyet.app.widget.WidgetCraftPrimitives.makeTextPaint
import org.json.JSONArray
import java.io.File
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * 手帐倒数（拍立得 / 黑板粉笔）与里程碑进度（植物生长 5 阶段 / 登山海拔 / 集章手帐册）
 * 五款专属艺术主题高保真精修绘制器。
 */
internal object TimeJournalMilestoneExtrasRenderer {

    private fun ellipsize(text: String, tp: TextPaint, maxW: Float): String =
        TextUtils.ellipsize(text, tp, maxW.coerceAtLeast(16f), TextUtils.TruncateAt.END).toString()

    // ═══════════════════════════════════════════════════════════════════════════
    // 1. 拍立得相纸（journal_polaroid）— 支持真实照片裁入 + 暖霞胶片风景默认图
    // ═══════════════════════════════════════════════════════════════════════════
    fun drawPolaroid(c: Canvas, w: Float, h: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("journal_polaroid")!!
        val isWide = p.sizeMode == TimeSpecialThemeRenderer.SIZE_WIDE
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE

        // 相纸白底渐变 + 棉纸纤维颗粒 + 轻微暗角
        c.drawRect(
            0f, 0f, w, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, w, h, Color.rgb(255, 253, 249), Color.rgb(242, 234, 222), Shader.TileMode.CLAMP)
            },
        )
        drawGrainOverlay(c, w, h, WidgetCraftPrimitives.paperGrainShader, 0.24f)
        drawVignetteAndGlow(c, w, h, edgeAlpha = 20, topGlowAlpha = 14)

        val pad = if (isLarge) 48f else 30f
        val bottomArea = if (isLarge) 212f else (if (isWide) 114f else 154f)
        val photoRect = RectF(pad, pad + 8f, w - pad, h - bottomArea)
        val photoR = if (isLarge) 18f else 14f

        // 相片框外淡阴影
        drawSoftDropShadowRoundRect(c, photoRect, photoR, 0f, 4f, 6f, Color.argb(44, 72, 54, 38))

        val photoPath = Path().apply { addRoundRect(photoRect, photoR, photoR, Path.Direction.CW) }
        c.save()
        c.clipPath(photoPath)

        // 若用户上传了自定义照片则真实裁剪铺入，否则绘制精美暖霞胶片风景
        val cropArr = p.bgCropRectJson.takeIf { it.isNotBlank() }?.let { runCatching { JSONArray(it) }.getOrNull() }
        val photoFile = p.bgLocalPath.takeIf { it.isNotEmpty() }?.let { File(it) }
        val userPhotoDrawn = if (photoFile != null && photoFile.exists() && photoFile.isFile) {
            val bmp = WidgetBitmapKit.decodeCroppedOrientedBitmap(
                photoFile.path,
                cropArr,
                photoRect.width().roundToInt().coerceIn(240, 900),
                photoRect.height().roundToInt().coerceIn(180, 720),
            )
            if (bmp != null) {
                try {
                    c.drawBitmap(bmp, null, photoRect, Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG))
                } finally {
                    bmp.recycle()
                }
                // 暖胶片轻滤镜 + 保字暗角
                c.drawRect(
                    photoRect,
                    Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        shader = LinearGradient(
                            0f, photoRect.top, 0f, photoRect.bottom,
                            Color.argb(42, 48, 30, 18),
                            Color.argb(122, 24, 16, 12),
                            Shader.TileMode.CLAMP,
                        )
                    },
                )
                true
            } else {
                false
            }
        } else {
            false
        }

        if (!userPhotoDrawn) {
            // 默认高颜值暖霞胶片山海风景
            c.drawRect(
                photoRect,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = LinearGradient(
                        0f, photoRect.top, 0f, photoRect.bottom,
                        intArrayOf(
                            Color.rgb(236, 184, 148),
                            Color.rgb(244, 212, 178),
                            Color.rgb(214, 168, 144),
                        ),
                        floatArrayOf(0f, 0.56f, 1f),
                        Shader.TileMode.CLAMP,
                    )
                },
            )
            // 柔雾落日
            val sunX = photoRect.left + photoRect.width() * 0.72f
            val sunY = photoRect.top + photoRect.height() * 0.38f
            val sunR = min(photoRect.width(), photoRect.height()) * 0.22f
            c.drawCircle(
                sunX, sunY, sunR * 1.45f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(95, 255, 236, 200)
                    maskFilter = BlurMaskFilter((sunR * 0.5f).coerceAtLeast(1f), BlurMaskFilter.Blur.NORMAL)
                },
            )
            c.drawCircle(sunX, sunY, sunR * 0.72f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(235, 255, 244, 218) })
            // 远近双层柔雾山峦剪影
            val m1 = Path().apply {
                moveTo(photoRect.left, photoRect.bottom)
                lineTo(photoRect.left, photoRect.top + photoRect.height() * 0.68f)
                cubicTo(
                    photoRect.left + photoRect.width() * 0.25f, photoRect.top + photoRect.height() * 0.48f,
                    photoRect.left + photoRect.width() * 0.48f, photoRect.top + photoRect.height() * 0.76f,
                    photoRect.left + photoRect.width() * 0.74f, photoRect.top + photoRect.height() * 0.58f,
                )
                lineTo(photoRect.right, photoRect.top + photoRect.height() * 0.72f)
                lineTo(photoRect.right, photoRect.bottom)
                close()
            }
            c.drawPath(m1, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(120, 146, 98, 86) })
            val m2 = Path().apply {
                moveTo(photoRect.left, photoRect.bottom)
                lineTo(photoRect.left, photoRect.top + photoRect.height() * 0.80f)
                cubicTo(
                    photoRect.left + photoRect.width() * 0.34f, photoRect.top + photoRect.height() * 0.64f,
                    photoRect.left + photoRect.width() * 0.66f, photoRect.top + photoRect.height() * 0.88f,
                    photoRect.right, photoRect.top + photoRect.height() * 0.76f,
                )
                lineTo(photoRect.right, photoRect.bottom)
                close()
            }
            c.drawPath(m2, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(175, 92, 62, 56) })
            drawGrainOverlay(c, w, h, WidgetCraftPrimitives.paperGrainShader, 0.22f)
        }

        // 相片中心大天数 + 方向词（带轻微柔和投影保证在任意照片上都清晰）
        val numColor = if (userPhotoDrawn) Color.WHITE else Color.rgb(42, 28, 22)
        val unitColor = if (userPhotoDrawn) Color.rgb(255, 222, 168) else Color.rgb(162, 74, 34)
        val pcx = photoRect.centerX()
        val pcy = photoRect.centerY() - (if (isLarge) 18f else 8f)
        val daysStr = "${p.primaryDays}"
        val numSize = when {
            isLarge -> if (daysStr.length >= 4) 176f else 214f
            isWide -> if (daysStr.length >= 4) 118f else 142f
            else -> if (daysStr.length >= 4) 128f else 158f
        }
        val numP = makeDisplayPaint(numSize, numColor, p.displayTypeface).apply {
            textAlign = Paint.Align.CENTER
            if (userPhotoDrawn) setShadowLayer(10f, 0f, 3f, Color.argb(165, 0, 0, 0))
        }
        val numW = numP.measureText(daysStr)
        c.drawText(daysStr, pcx - 16f, pcy + numSize * 0.30f, numP)
        val unitP = makeBoldTextPaint(if (isLarge) 44f else 30f, unitColor).apply {
            if (userPhotoDrawn) setShadowLayer(8f, 0f, 2f, Color.argb(165, 0, 0, 0))
        }
        c.drawText("天", pcx - 16f + numW / 2f + 10f, pcy + numSize * 0.24f, unitP)

        val dirP = makeBoldTextPaint(if (isLarge) 32f else 24f, if (userPhotoDrawn) Color.argb(235, 255, 248, 236) else Color.rgb(88, 62, 48)).apply {
            textAlign = Paint.Align.CENTER
        }
        c.drawText(p.directionLabel, pcx, photoRect.top + (if (isLarge) 76f else 48f), dirP)

        // 右下角复古胶片橙红日期戳
        val rawDate = p.targetDate.ifEmpty { p.anchorDate }
        if (rawDate.length >= 10) {
            val filmDate = "'${rawDate.substring(2, 4)} ${rawDate.substring(5, 7)} ${rawDate.substring(8, 10)}"
            val fp = makeMonoPaint(if (isLarge) 24f else 17f, Color.argb(225, 255, 132, 62)).apply {
                textAlign = Paint.Align.RIGHT
                setShadowLayer(4f, 0f, 0f, Color.argb(160, 255, 92, 32))
            }
            c.drawText(filmDate, photoRect.right - 18f, photoRect.bottom - 16f, fp)
        }
        c.restore()

        // 内嵌相片框微凹内边框
        c.drawRoundRect(
            photoRect, photoR, photoR,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE; strokeWidth = 2.4f; color = Color.argb(115, 178, 162, 142)
            },
        )

        // 顶部微倾锯齿和纸胶带
        val tapeW = if (isLarge) 186f else (if (isWide) 168f else 128f)
        val tapeH = if (isLarge) 44f else 34f
        c.save()
        c.translate(w * 0.5f, photoRect.top - 4f)
        c.rotate(-3.2f)
        val tapeRect = RectF(-tapeW / 2f, -tapeH / 2f, tapeW / 2f, tapeH / 2f)
        c.drawRoundRect(tapeRect, 4f, 4f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(182, 232, 198, 152) })
        // 胶带斜纹细装饰
        c.save()
        c.clipRect(tapeRect)
        val stP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(56, 255, 255, 255); strokeWidth = 5f }
        var tx = -tapeW
        while (tx < tapeW) {
            c.drawLine(tx, -tapeH, tx + 24f, tapeH, stP)
            tx += 20f
        }
        c.restore()
        c.restore()

        // 4×2 / 2×2 默认相片左下/右下留足距底边距，且底部手写白边区字体锐利
        val titleY = photoRect.bottom + (if (isLarge) 76f else (if (isWide) 50f else 60f))
        val titleP = makeBoldTextPaint(if (isLarge) 44f else (if (isWide) 32f else 30f), sp.ink)
        c.drawText(ellipsize(p.title, titleP, w - pad * 2f - 16f), pad + 8f, titleY, titleP)
        c.drawLine(pad + 8f, titleY + 14f, w - pad - 8f, titleY + 14f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(60, 154, 82, 25); strokeWidth = 1.6f
        })
        val meta = buildString {
            append(rawDate)
            if (p.lunarText.isNotEmpty()) append("  ·  ${p.lunarText}")
            else if (p.ymdText.isNotEmpty() && isLarge) append("  ·  ${p.ymdText}")
        }
        val metaP = makeTextPaint(if (isLarge) 27f else 21f, sp.ink2)
        c.drawText(ellipsize(meta, metaP, w - pad * 2f - 16f), pad + 8f, titleY + (if (isLarge) 54f else 42f), metaP)
        if (isLarge) {
            val tagP = makeMonoPaint(21f, sp.accent).apply { textAlign = Paint.Align.RIGHT }
            val yr = p.anchorDate.take(4)
            c.drawText(if (yr.isNotEmpty()) "INSTANT · $yr" else "INSTANT", w - pad - 8f, h - 38f, tagP)
        }
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // 2. 黑板粉笔（journal_chalk）— 胡桃木斜接画框 + 粉笔尘笔触 + 立体粉笔槽与板擦
    // ═══════════════════════════════════════════════════════════════════════════
    fun drawChalk(c: Canvas, w: Float, h: Float, cornerR: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("journal_chalk")!!
        val isWide = p.sizeMode == TimeSpecialThemeRenderer.SIZE_WIDE
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE

        // 深墨绿石板渐变 + 粉笔灰颗粒 + 斜向擦痕雾晕
        c.drawRect(
            0f, 0f, w, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, w, h, Color.rgb(34, 56, 46), Color.rgb(20, 34, 28), Shader.TileMode.CLAMP)
            },
        )
        drawGrainOverlay(c, w, h, WidgetCraftPrimitives.chalkboardGrainShader, 0.28f)
        // 柔和擦痕雾晕（BlurMaskFilter）
        val hazeP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(18, 255, 255, 248)
            strokeWidth = 78f
            strokeCap = Paint.Cap.ROUND
            maskFilter = BlurMaskFilter(34f, BlurMaskFilter.Blur.NORMAL)
        }
        c.drawLine(w * 0.08f, h * 0.26f, w * 0.88f, h * 0.16f, hazeP)
        c.drawLine(w * 0.16f, h * 0.70f, w * 0.84f, h * 0.62f, hazeP)
        drawVignetteAndGlow(c, w, h, edgeAlpha = 62, topGlowAlpha = 10)

        // 四周真实胡桃木斜接外框
        val frameW = if (isLarge) 26f else 20f
        c.drawRoundRect(
            RectF(frameW / 2f, frameW / 2f, w - frameW / 2f, h - frameW / 2f),
            cornerR - 6f, cornerR - 6f,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = frameW
                shader = LinearGradient(0f, 0f, w, h, Color.rgb(156, 112, 72), Color.rgb(104, 70, 44), Shader.TileMode.CLAMP)
            },
        )
        // 木框内沿立体暗影线
        c.drawRoundRect(
            RectF(frameW, frameW, w - frameW, h - frameW),
            cornerR - frameW, cornerR - frameW,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE; strokeWidth = 4f; color = Color.argb(165, 16, 12, 8)
            },
        )

        // 手绘粉笔颗粒虚线内框
        val ins = frameW + (if (isLarge) 28f else 20f)
        val chalkBot = h - ins - (if (isLarge) 36f else 24f)
        c.drawRoundRect(
            RectF(ins, ins, w - ins, chalkBot),
            20f, 20f,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(145, 245, 242, 232)
                style = Paint.Style.STROKE
                strokeWidth = 3f
                pathEffect = android.graphics.ComposePathEffect(
                    DashPathEffect(floatArrayOf(16f, 10f), 0f),
                    DiscretePathEffect(6f, 1.1f),
                )
            },
        )

        // 角落粉笔小星星涂鸦
        drawFourPointStar(c, w - ins - (if (p.hideConfigBtn) 44f else 90f), ins + 44f, if (isLarge) 18f else 13f, Color.argb(185, 248, 214, 132))
        drawFourPointStar(c, w - ins - (if (p.hideConfigBtn) 82f else 128f), ins + 72f, if (isLarge) 10f else 8f, Color.argb(150, 245, 242, 232))

        val rightReserve = if (!p.hideConfigBtn) 62f else 0f
        val titleP = makeBoldTextPaint(if (isLarge) 44f else 30f, sp.ink)
        c.drawText(ellipsize(p.title, titleP, w - ins * 2f - 96f - rightReserve), ins + 26f, ins + (if (isLarge) 68f else 48f), titleP)

        // 双层粉笔质感大天数（按虚线内框可用宽度动态缩字，防止 5 位数越界）
        val daysStr = "${p.primaryDays}"
        var numSize = when {
            isLarge -> if (daysStr.length >= 4) 196f else 238f
            isWide -> if (daysStr.length >= 4) 136f else 166f
            else -> if (daysStr.length >= 4) 142f else 174f
        }
        val chalkInnerMaxW = (w - ins * 2f - 52f).coerceAtLeast(120f)
        val unitPaintProbe = makeBoldTextPaint(if (isLarge) 48f else 32f, sp.ink)
        val unitW = unitPaintProbe.measureText("天") + 16f
        val probeNumW = makeDisplayPaint(numSize, sp.accent, p.displayTypeface).measureText(daysStr)
        if (probeNumW + unitW > chalkInnerMaxW) {
            numSize = (numSize * ((chalkInnerMaxW - unitW).coerceAtLeast(60f) / probeNumW)).coerceAtLeast(48f)
        }
        val numBase = if (isLarge) h * 0.56f else (if (isWide) h * 0.65f else h * 0.61f)
        val dustP = makeDisplayPaint(numSize, Color.argb(72, 244, 202, 123), p.displayTypeface).apply {
            maskFilter = BlurMaskFilter(7f, BlurMaskFilter.Blur.NORMAL)
        }
        c.drawText(daysStr, ins + 26f, numBase, dustP)
        val mainNumP = makeDisplayPaint(numSize, sp.accent, p.displayTypeface)
        c.drawText(daysStr, ins + 26f, numBase, mainNumP)
        val nw = mainNumP.measureText(daysStr)
        c.drawText("天", ins + 38f + nw, numBase - 8f, unitPaintProbe)

        // 手绘粉笔波浪下划线
        val ulPath = Path().apply {
            moveTo(ins + 26f, numBase + 20f)
            lineTo(min(ins + 26f + nw + (if (isLarge) 84f else 56f), w - ins - 26f), numBase + 20f)
        }
        c.drawPath(
            ulPath,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(145, 245, 242, 232)
                style = Paint.Style.STROKE
                strokeWidth = 3f
                pathEffect = DiscretePathEffect(7f, 1.5f)
            },
        )

        val subText = listOf(p.directionLabel, p.targetDate.ifEmpty { p.anchorDate })
            .filter { it.isNotBlank() }
            .joinToString(" · ")
        if (subText.isNotEmpty()) {
            c.drawText(ellipsize(subText, makeTextPaint(if (isLarge) 29f else 22f, sp.ink2), w - ins * 2f - 48f), ins + 26f, chalkBot - (if (isLarge) 42f else 26f), makeTextPaint(if (isLarge) 29f else 22f, sp.ink2))
        }

        // 立体木质粉笔槽 + 彩色粉笔 + 木柄黑板擦
        val trayH = if (isLarge) 24f else 18f
        val trayRect = RectF(frameW + 24f, h - frameW - trayH, w - frameW - 24f, h - frameW + 2f)
        c.drawRoundRect(
            trayRect, 6f, 6f,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, trayRect.top, 0f, trayRect.bottom, Color.rgb(168, 122, 78), Color.rgb(98, 66, 38), Shader.TileMode.CLAMP)
            },
        )
        // 三支彩色粉笔
        val cyChalk = trayRect.top - 5f
        c.drawRoundRect(RectF(w - ins - 230f, cyChalk - 6f, w - ins - 170f, cyChalk + 5f), 4f, 4f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(245, 242, 234) })
        c.drawRoundRect(RectF(w - ins - 160f, cyChalk - 6f, w - ins - 108f, cyChalk + 5f), 4f, 4f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(246, 204, 122) })
        c.drawRoundRect(RectF(w - ins - 98f, cyChalk - 6f, w - ins - 54f, cyChalk + 5f), 4f, 4f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(232, 136, 128) })
        // 左侧双层黑板擦
        val erX = ins + 28f
        c.drawRoundRect(RectF(erX, trayRect.top - 10f, erX + 68f, trayRect.top), 2f, 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(66, 62, 58) })
        c.drawRoundRect(RectF(erX, trayRect.top - 22f, erX + 68f, trayRect.top - 10f), 4f, 4f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(196, 148, 98) })
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // 3. 植物生长 5 阶段（milestone_sprout）— 立体陶土花盆 + 贝塞尔植物 + 晨光手帐点阵
    // ═══════════════════════════════════════════════════════════════════════════
    fun drawSprout(c: Canvas, w: Float, h: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("milestone_sprout")!!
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
        val stageName = when (stage) {
            1 -> "播种"
            2 -> "破土"
            3 -> "抽叶"
            4 -> "含苞"
            else -> "盛开"
        }

        // 清新晨光纸底 + 淡点阵手帐网格 + 左上暖阳微晕
        c.drawRect(
            0f, 0f, w, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, w, h, Color.rgb(246, 252, 244), Color.rgb(222, 239, 218), Shader.TileMode.CLAMP)
            },
        )
        drawGrainOverlay(c, w, h, WidgetCraftPrimitives.paperGrainShader, 0.16f)
        drawVignetteAndGlow(c, w, h, edgeAlpha = 18, topGlowAlpha = 36, glowColor = Color.rgb(255, 246, 212))
        val dotP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(38, 44, 106, 66) }
        val dotGap = 42f
        var dy = dotGap
        while (dy < h - 18f) {
            var dx = dotGap
            while (dx < w - 18f) {
                c.drawCircle(dx, dy, 2.2f, dotP)
                dx += dotGap
            }
            dy += dotGap
        }

        // 立体陶土花盆 + 5 阶段贝塞尔植物（4×4 右移至 0.68w，彻底避免盛开花冠与左侧大数字重叠）
        val plantCx = if (isWide) w * 0.77f else (if (isLarge) w * 0.68f else w * 0.74f)
        val potTopY = if (isLarge) h * 0.60f else (if (isWide) h * 0.68f else h * 0.66f)
        val s = if (isLarge) 1.48f else (if (isWide) 1.08f else 0.78f)
        drawTerracottaPot(c, plantCx, potTopY, s)
        drawBotanicalPlant(c, plantCx, potTopY - 4f * s, stage, s, sp.accent)

        // 左侧文字信息
        val pad = if (isLarge) 54f else 36f
        val leftMaxW = if (isWide) w * 0.56f else (if (isLarge) w * 0.48f else (w - pad * 2f - if (!p.hideConfigBtn) 54f else 0f))
        val titleP = makeBoldTextPaint(if (isLarge) 44f else 30f, sp.ink)
        c.drawText(ellipsize(p.title, titleP, leftMaxW), pad, pad + (if (isLarge) 42f else 32f), titleP)
        val subTop = if (isLarge) "阶段 $stage/5 · $stageName" else "成长进度 ${(ratio * 100).roundToInt()}%"
        c.drawText(subTop, pad, pad + (if (isLarge) 84f else 66f), makeBoldTextPaint(if (isLarge) 26f else 20f, sp.accent))

        val sproutDaysStr = "${p.primaryDays}"
        var numSize = if (isLarge) 152f else (if (isWide) 136f else 118f)
        val sproutUnitP = makeBoldTextPaint(if (isLarge) 40f else 28f, sp.accent)
        val sproutMaxW = (plantCx - 76f * s - pad).coerceAtLeast(140f)
        val sproutUnitW = sproutUnitP.measureText("天") + 14f
        val sproutProbeW = makeDisplayPaint(numSize, sp.ink, p.displayTypeface).measureText(sproutDaysStr)
        if (sproutProbeW + sproutUnitW > sproutMaxW) {
            numSize = (numSize * ((sproutMaxW - sproutUnitW).coerceAtLeast(60f) / sproutProbeW)).coerceAtLeast(44f)
        }
        val numY = if (isLarge) h * 0.36f else (if (isWide) h * 0.58f else h * 0.54f)
        val numP = makeDisplayPaint(numSize, sp.ink, p.displayTypeface)
        c.drawText(sproutDaysStr, pad, numY, numP)
        c.drawText("天", pad + numP.measureText(sproutDaysStr) + 10f, numY - 8f, sproutUnitP)

        val leftDays = (p.milestoneTargetDays - p.milestoneElapsedDays).coerceAtLeast(0)
        val hintText = when {
            stage == 5 -> "已然盛开 · ${(ratio * 100).roundToInt()}%"
            leftDays > 0 -> "还差 $leftDays 天开花"
            else -> "阶段 $stage · $stageName"
        }
        val hp = makeBoldTextPaint(if (isLarge) 24f else 19f, Color.WHITE)
        val pw = hp.measureText(hintText) + 38f
        val pillY = if (isLarge) h * 0.80f else h - pad - 44f
        val pillRect = RectF(pad, pillY, pad + pw, pillY + (if (isLarge) 46f else 38f))
        c.drawRoundRect(pillRect, pillRect.height() / 2f, pillRect.height() / 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sp.accent })
        drawCenteredText(c, pillRect, hintText, hp)

        // 4×4 底部 5 阶段成长刻度轴
        if (isLarge) {
            val axY = h - 78f
            val ax0 = 80f
            val ax1 = w - 80f
            c.drawLine(ax0, axY, ax1, axY, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(72, 44, 106, 66); strokeWidth = 5f; strokeCap = Paint.Cap.ROUND })
            val progX = ax0 + (ax1 - ax0) * ratio
            c.drawLine(ax0, axY, progX, axY, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sp.accent; strokeWidth = 6f; strokeCap = Paint.Cap.ROUND })
            val labels = listOf("播种", "破土", "抽叶", "含苞", "盛开")
            labels.forEachIndexed { idx, lbl ->
                val nx = ax0 + (ax1 - ax0) * (idx / 4f)
                val reached = stage >= idx + 1
                c.drawCircle(nx, axY, 10f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = if (reached) sp.accent else Color.rgb(190, 212, 188) })
                drawCenteredText(c, RectF(nx - 42f, axY + 14f, nx + 42f, axY + 46f), lbl, makeBoldTextPaint(21f, if (reached) sp.accent else sp.ink2))
            }
        }
    }

    private fun drawTerracottaPot(c: Canvas, cx: Float, topY: Float, s: Float) {
        // 地面柔影
        drawSoftDropShadowOval(c, RectF(cx - 72f * s, topY + 72f * s, cx + 72f * s, topY + 94f * s), 0f, 3f, 8f * s, Color.argb(56, 46, 72, 48))
        // 盆身梯形
        val body = Path().apply {
            moveTo(cx - 64f * s, topY + 14f * s)
            lineTo(cx + 64f * s, topY + 14f * s)
            lineTo(cx + 46f * s, topY + 84f * s)
            lineTo(cx - 46f * s, topY + 84f * s)
            close()
        }
        c.drawPath(
            body,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(cx - 64f * s, 0f, cx + 64f * s, 0f, Color.rgb(218, 134, 96), Color.rgb(162, 82, 54), Shader.TileMode.CLAMP)
            },
        )
        // 盆沿高光环
        val rim = RectF(cx - 72f * s, topY, cx + 72f * s, topY + 20f * s)
        c.drawRoundRect(
            rim, 8f * s, 8f * s,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(rim.left, 0f, rim.right, 0f, Color.rgb(228, 148, 108), Color.rgb(174, 92, 60), Shader.TileMode.CLAMP)
            },
        )
        c.drawLine(rim.left + 10f * s, rim.top + 3f * s, rim.right - 10f * s, rim.top + 3f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(120, 255, 224, 200); strokeWidth = 2.5f })
        // 盆内松土椭圆
        c.drawOval(RectF(cx - 62f * s, topY - 12f * s, cx + 62f * s, topY + 12f * s), Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(108, 76, 54) })
    }

    private fun drawBotanicalPlant(c: Canvas, cx: Float, soilY: Float, stage: Int, s: Float, green: Int) {
        if (stage == 1) {
            c.drawOval(RectF(cx - 14f * s, soilY - 18f * s, cx + 14f * s, soilY + 4f * s), Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(198, 142, 74) })
            return
        }
        val stemH = when (stage) { 2 -> 48f * s; 3 -> 88f * s; 4 -> 122f * s; else -> 136f * s }
        val stemPath = Path().apply {
            moveTo(cx, soilY)
            cubicTo(cx - 6f * s, soilY - stemH * 0.4f, cx + 6f * s, soilY - stemH * 0.7f, cx, soilY - stemH)
        }
        c.drawPath(stemPath, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = green; style = Paint.Style.STROKE; strokeWidth = 8.5f * s; strokeCap = Paint.Cap.ROUND
        })

        fun drawLeaf(ox: Float, oy: Float, side: Float, len: Float) {
            val lp = Path().apply {
                moveTo(ox, oy)
                cubicTo(ox + side * len * 0.35f, oy - len * 0.65f, ox + side * len * 0.95f, oy - len * 0.48f, ox + side * len, oy - len * 0.12f)
                cubicTo(ox + side * len * 0.75f, oy + len * 0.25f, ox + side * len * 0.25f, oy + len * 0.22f, ox, oy)
                close()
            }
            c.drawPath(
                lp,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = LinearGradient(ox, oy, ox + side * len, oy - len * 0.2f, Color.rgb(54, 134, 78), Color.rgb(104, 178, 112), Shader.TileMode.CLAMP)
                },
            )
            // 叶脉高光
            c.drawLine(ox, oy, ox + side * len * 0.72f, oy - len * 0.16f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(120, 224, 250, 220); strokeWidth = 2f * s; strokeCap = Paint.Cap.ROUND
            })
        }

        drawLeaf(cx, soilY - stemH * 0.38f, -1f, 44f * s)
        drawLeaf(cx, soilY - stemH * 0.46f, 1f, 42f * s)
        if (stage >= 3) {
            drawLeaf(cx, soilY - stemH * 0.74f, -1f, 36f * s)
            drawLeaf(cx, soilY - stemH * 0.80f, 1f, 34f * s)
        }
        val topY = soilY - stemH
        if (stage == 4) {
            c.drawCircle(cx, topY - 12f * s, 20f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(85, 240, 146, 162); maskFilter = BlurMaskFilter(8f * s, BlurMaskFilter.Blur.NORMAL)
            })
            c.drawOval(RectF(cx - 14f * s, topY - 26f * s, cx + 14f * s, topY + 2f * s), Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(236, 132, 152) })
        } else if (stage >= 5) {
            val fy = topY - 12f * s
            c.drawCircle(cx, fy, 40f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(82, 246, 162, 178); maskFilter = BlurMaskFilter(12f * s, BlurMaskFilter.Blur.NORMAL)
            })
            for (i in 0 until 6) {
                val ang = i * PI / 3.0
                val px = cx + (cos(ang) * 20f * s).toFloat()
                val py = fy + (sin(ang) * 20f * s).toFloat()
                c.drawCircle(px, py, 15f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(242, 142, 162) })
                c.drawCircle(px, py, 8f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(252, 188, 200) })
            }
            c.drawCircle(cx, fy, 12f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(248, 198, 78) })
        }
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // 4. 登山海拔（milestone_summit）— 立体雪山双面光影 + 云海 + 海拔标尺 + 飘扬登顶旗
    // ═══════════════════════════════════════════════════════════════════════════
    fun drawSummit(c: Canvas, w: Float, h: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("milestone_summit")!!
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE
        val ratio = p.progressRatio.coerceIn(0f, 1f)

        // 清晨云海天际渐变
        c.drawRect(
            0f, 0f, w, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, 0f, h, Color.rgb(218, 234, 248), Color.rgb(246, 242, 234), Shader.TileMode.CLAMP)
            },
        )
        drawGrainOverlay(c, w, h, WidgetCraftPrimitives.paperGrainShader, 0.14f)

        // 远景微淡太阳晕
        c.drawCircle(w * 0.24f, h * 0.24f, if (isLarge) 92f else 56f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(110, 255, 244, 214); maskFilter = BlurMaskFilter(32f, BlurMaskFilter.Blur.NORMAL)
        })

        // 三层远近立体雪山（含向阳亮面/背阴暗面）
        val backM = Path().apply {
            moveTo(0f, h); lineTo(0f, h * 0.70f); lineTo(w * 0.24f, h * 0.44f)
            lineTo(w * 0.50f, h * 0.64f); lineTo(w * 0.80f, h * 0.36f); lineTo(w, h * 0.60f); lineTo(w, h); close()
        }
        c.drawPath(backM, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(85, 118, 152, 184) })

        val peakX = w * 0.70f
        val peakY = h * (if (isLarge) 0.34f else 0.27f)
        // 主峰左向阳面
        val sunFace = Path().apply {
            moveTo(w * 0.22f, h); lineTo(peakX, peakY); lineTo(peakX - w * 0.04f, h); close()
        }
        c.drawPath(sunFace, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(peakX, peakY, w * 0.35f, h, Color.rgb(92, 132, 168), Color.rgb(52, 84, 118), Shader.TileMode.CLAMP)
        })
        // 主峰右背阴面
        val shadeFace = Path().apply {
            moveTo(peakX, peakY); lineTo(w, h * 0.72f); lineTo(w, h); lineTo(peakX - w * 0.04f, h); close()
        }
        c.drawPath(shadeFace, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(peakX, peakY, w, h, Color.rgb(44, 72, 102), Color.rgb(28, 48, 72), Shader.TileMode.CLAMP)
        })
        // 峰顶积雪冠
        val snow = Path().apply {
            moveTo(peakX, peakY)
            lineTo(peakX - w * 0.095f, peakY + h * 0.14f)
            lineTo(peakX - w * 0.04f, peakY + h * 0.11f)
            lineTo(peakX, peakY + h * 0.14f)
            lineTo(peakX + w * 0.065f, peakY + h * 0.12f)
            close()
        }
        c.drawPath(snow, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(238, 250, 252, 255) })

        // 山脚柔和白色云海带
        c.drawRect(
            0f, h * 0.78f, w, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, h * 0.78f, 0f, h, Color.argb(0, 255, 255, 255), Color.argb(145, 240, 246, 252), Shader.TileMode.CLAMP)
            },
        )

        // 沿山脊的贝塞尔虚线攀登步道 + 旗帜
        val sx = w * 0.16f
        val sy = h * 0.86f
        val cxQ = w * 0.42f
        val cyQ = h * 0.74f
        val trail = Path().apply { moveTo(sx, sy); quadTo(cxQ, cyQ, peakX, peakY) }
        c.drawPath(trail, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(190, 255, 255, 255); style = Paint.Style.STROKE; strokeWidth = 4.5f
            pathEffect = DashPathEffect(floatArrayOf(12f, 10f), 0f)
        })
        // 按二次贝塞尔曲线精准插值旗帜坐标
        val inv = 1f - ratio
        val fx = inv * inv * sx + 2f * inv * ratio * cxQ + ratio * ratio * peakX
        val fy = inv * inv * sy + 2f * inv * ratio * cyQ + ratio * ratio * peakY
        val poleH = if (isLarge) 68f else 48f
        c.drawCircle(fx, fy, 16f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(120, 255, 214, 152); maskFilter = BlurMaskFilter(7f, BlurMaskFilter.Blur.NORMAL)
        })
        c.drawLine(fx, fy, fx, fy - poleH, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sp.accent; strokeWidth = 5f; strokeCap = Paint.Cap.ROUND })
        val flag = Path().apply {
            moveTo(fx, fy - poleH)
            cubicTo(fx + 20f, fy - poleH + 6f, fx + 34f, fy - poleH + 14f, fx + (if (isLarge) 48f else 36f), fy - poleH + 12f)
            lineTo(fx, fy - poleH + (if (isLarge) 32f else 24f))
            close()
        }
        c.drawPath(flag, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sp.accent })
        c.drawCircle(fx, fy, 8f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE })

        // 右侧海拔高度标尺
        val rx = w - 26f
        val rTop = h * 0.28f
        val rBot = h * 0.84f
        c.drawLine(rx, rTop, rx, rBot, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(110, 255, 255, 255); strokeWidth = 2f })
        for (i in 0..8) {
            val ty = rTop + (rBot - rTop) * (i / 8f)
            c.drawLine(rx - (if (i % 2 == 0) 14f else 8f), ty, rx, ty, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(160, 255, 255, 255); strokeWidth = 2f })
        }

        // 左上角标题与大数字
        val pad = if (isLarge) 50f else 34f
        val titleP = makeBoldTextPaint(if (isLarge) 42f else 28f, sp.ink)
        c.drawText(ellipsize(p.title, titleP, w * 0.62f), pad, pad + (if (isLarge) 40f else 30f), titleP)
        val summitDaysStr = "${p.primaryDays}"
        var numSize = if (isLarge) 150f else 112f
        val summitUnitP = makeBoldTextPaint(if (isLarge) 38f else 26f, sp.accent)
        val summitMaxW = (peakX - w * 0.08f - pad).coerceAtLeast(160f)
        val summitUnitW = summitUnitP.measureText("天") + 12f
        val summitProbeW = makeDisplayPaint(numSize, sp.ink, p.displayTypeface).measureText(summitDaysStr)
        if (summitProbeW + summitUnitW > summitMaxW) {
            numSize = (numSize * ((summitMaxW - summitUnitW).coerceAtLeast(60f) / summitProbeW)).coerceAtLeast(44f)
        }
        val numP = makeDisplayPaint(numSize, sp.ink, p.displayTypeface)
        val numY = pad + (if (isLarge) 194f else 138f)
        c.drawText(summitDaysStr, pad, numY, numP)
        c.drawText("天", pad + numP.measureText(summitDaysStr) + 8f, numY - 10f, summitUnitP)

        val altMeters = (ratio * 8848f).roundToInt()
        val badgeTxt = "海拔 ${altMeters}m · ${(ratio * 100).roundToInt()}%"
        val bp = makeBoldTextPaint(if (isLarge) 24f else 19f, Color.WHITE)
        val bw = bp.measureText(badgeTxt) + 34f
        val br = RectF(pad, h - pad - (if (isLarge) 46f else 38f), pad + bw, h - pad)
        c.drawRoundRect(br, br.height() / 2f, br.height() / 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = sp.accent })
        drawCenteredText(c, br, badgeTxt, bp)
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // 5. 集章手帐册（milestone_stamps）— 精装书脊装订边 + 复古双环朱红圆章
    // ═══════════════════════════════════════════════════════════════════════════
    fun drawStamps(c: Canvas, w: Float, h: Float, p: TimeSpecialThemeRenderer.Payload) {
        val sp = TimeSkins.paletteOrNull("milestone_stamps")!!
        val isWide = p.sizeMode == TimeSpecialThemeRenderer.SIZE_WIDE
        val isLarge = p.sizeMode == TimeSpecialThemeRenderer.SIZE_LARGE
        val ratio = p.progressRatio.coerceIn(0f, 1f)

        // 米黄棉纸手帐内页 + 颗粒 + 右侧叠纸细边
        c.drawRect(
            0f, 0f, w, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, w, h, Color.rgb(252, 247, 236), Color.rgb(236, 224, 202), Shader.TileMode.CLAMP)
            },
        )
        drawGrainOverlay(c, w, h, WidgetCraftPrimitives.paperGrainShader, 0.24f)
        // 左侧棕红精装书脊装订边 + 装订孔
        val spineW = if (isLarge) 42f else 30f
        c.drawRect(
            0f, 0f, spineW, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, spineW, 0f, Color.rgb(126, 46, 38), Color.rgb(162, 58, 48), Shader.TileMode.CLAMP)
            },
        )
        c.drawRect(
            spineW, 0f, spineW + 14f, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(spineW, 0f, spineW + 14f, 0f, Color.argb(65, 62, 34, 22), Color.argb(0, 62, 34, 22), Shader.TileMode.CLAMP)
            },
        )
        val stitchGap = if (isLarge) 92f else 68f
        var sy = stitchGap
        while (sy < h - 32f) {
            c.drawCircle(spineW * 0.55f, sy, if (isLarge) 7f else 5f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(248, 242, 230) })
            sy += stitchGap
        }

        val leftX = spineW + (if (isLarge) 36f else 26f)
        val topPad = if (isLarge) 48f else 32f
        val titleP = makeBoldTextPaint(if (isLarge) 42f else 28f, sp.ink)
        c.drawText(ellipsize(p.title, titleP, w - leftX - (if (p.hideConfigBtn) 44f else 84f)), leftX, topPad + (if (isLarge) 36f else 26f), titleP)

        val numSize = if (isLarge) 96f else 72f
        val numY = topPad + (if (isLarge) 128f else 98f)
        val numP = makeDisplayPaint(numSize, sp.ink, p.displayTypeface)
        c.drawText("${p.primaryDays}", leftX, numY, numP)
        val cols = if (isWide || isLarge) (if (isLarge) 4 else 5) else 3
        val rows = if (isLarge) 4 else 2
        val total = cols * rows
        val stamped = (ratio * total).roundToInt().coerceIn(0, total)
        c.drawText("天 · 已盖 $stamped/$total 枚", leftX + numP.measureText("${p.primaryDays}") + 12f, numY - 8f, makeBoldTextPaint(if (isLarge) 26f else 20f, sp.ink2))

        // 复古印章格子网格
        val gridTop = numY + (if (isLarge) 44f else 26f)
        val gridH = h - gridTop - (if (isLarge) 46f else 28f)
        val gridW = w - leftX - (if (isLarge) 44f else 28f)
        val cellW = gridW / cols
        val cellH = gridH / rows
        val stampR = min(cellW, cellH) * 0.37f

        for (i in 0 until total) {
            val r = i / cols
            val col = i % cols
            val cx = leftX + col * cellW + cellW / 2f
            val cy = gridTop + r * cellH + cellH / 2f
            val stepLabel = "${((i + 1) * 100 / total)}%"
            if (i < stamped) {
                val rot = ((i % 5) - 2) * 5.5f
                c.drawCircle(cx, cy, stampR, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(24, 162, 53, 44) })
                drawDoubleRingRoundStamp(c, cx, cy, stampR, stepLabel, "达成", Color.argb(228, 162, 53, 44), rotDeg = rot)
            } else if (i == stamped && stamped < total) {
                drawSoftGlowRoundRect(c, RectF(cx - stampR, cy - stampR, cx + stampR, cy + stampR), stampR, 6f, Color.argb(56, 212, 146, 56))
                c.drawCircle(cx, cy, stampR, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(190, 186, 118, 42); style = Paint.Style.STROKE; strokeWidth = 3.2f
                    pathEffect = DashPathEffect(floatArrayOf(10f, 7f), 0f)
                })
                drawCenteredText(c, RectF(cx - stampR, cy - stampR, cx + stampR, cy + stampR), stepLabel, makeBoldTextPaint(stampR * 0.42f, Color.rgb(168, 102, 34)))
            } else {
                c.drawCircle(cx, cy, stampR * 0.94f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(120, 162, 142, 118); style = Paint.Style.STROKE; strokeWidth = 2.2f
                    pathEffect = DashPathEffect(floatArrayOf(8f, 7f), 0f)
                })
                drawCenteredText(c, RectF(cx - stampR, cy - stampR, cx + stampR, cy + stampR), stepLabel, makeTextPaint(stampR * 0.36f, Color.argb(125, 132, 112, 88)))
            }
        }
    }
}
