package com.poopedyet.app.widget

import android.content.Context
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
import android.net.Uri
import androidx.core.content.FileProvider
import org.json.JSONArray
import java.io.File
import java.io.FileOutputStream
import kotlin.math.roundToInt

/**
 * 见面票根专属底纸渲染与指纹缓存器（老式红票 / 新式蓝票 / 登机牌 / 手帐撕口票根）。
 *
 * 从 [TimeWidgetRenderer] 拆分出来，保持二维码/条形码矩阵与撕口几何单一来源。
 */
internal object TicketPaperRenderer {

    /**
     * 标准 QR Code Version 1-M（21×21，Numeric Mode 编码 `"5201314"`），
     * 已通过 OpenCV `QRCodeDetector` 实测解码返回 `"5201314"`。
     */
    private val QR_5201314 = arrayOf(
        "111111101011101111111",
        "100000100010101000001",
        "101110101111101011101",
        "101110100010001011101",
        "101110100010101011101",
        "100000101100001000001",
        "111111101010101111111",
        "000000000011000000000",
        "101000110111100100101",
        "011011000010000000000",
        "101110100110001001010",
        "010101011010100010000",
        "110000111010001001111",
        "000000001011011101101",
        "111111101111110110100",
        "100000100011011100010",
        "101110100011111111111",
        "101110100010000000000",
        "101110101100001001111",
        "100000100100100010010",
        "111111101000001001111",
    )

    /**
     * 标准 Code 128C/B 条空宽度串（ISO/IEC 15417，编码 `"5201314"`，总 90 模块、49 位，
     * 偶数索引为黑条、奇数索引为白空）。
     */
    private const val CODE128_5201314 = "2112322133112221222123211141312212312123212331112"

    /**
     * 绘制带真实半圆撕口、垂直打孔虚线、老式红票菱形网纹/条形码、
     * 新式蓝票高铁色带/二维码及登机牌撕联的高清票纸底图。
     */
    fun renderTicketPaperBitmap(
        skinId: String,
        p: TimeWidgetRenderer.SkinPalette,
        isWide: Boolean,
        photoPath: String?,
        cropArr: JSONArray?,
        scrimOpacity: Float,
        isEmpty: Boolean = false,
        bpBrandText: String = "",
        bpStubTopText: String = "",
    ): Bitmap {
        val w = if (isWide) 840 else 420
        val h = 400
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val radius = 52f
        val rect = RectF(2f, 2f, w - 2f, h - 2f)

        val clipPath = Path().apply { addRoundRect(rect, radius, radius, Path.Direction.CW) }
        canvas.save()
        canvas.clipPath(clipPath)

        // 1. 底色渐变或原图（动态尊重用户设置的 scrimOpacity 暗角滑块）
        var photoDrawn = false
        if (skinId == "photo" && !photoPath.isNullOrEmpty()) {
            photoDrawn = WidgetBitmapKit.drawCroppedPhoto(canvas, photoPath, w, h, cropArr)
            if (photoDrawn) {
                val topAlpha = (scrimOpacity * 0.78f * 255f).roundToInt().coerceIn(35, 225)
                val botAlpha = (scrimOpacity * 1.15f * 255f).roundToInt().coerceIn(55, 238)
                val scrim = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = LinearGradient(
                        0f, 0f, 0f, h.toFloat(),
                        Color.argb(topAlpha, 18, 12, 10),
                        Color.argb(botAlpha, 18, 12, 10),
                        Shader.TileMode.CLAMP,
                    )
                }
                canvas.drawRect(rect, scrim)
            }
        }
        if (!photoDrawn) {
            val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, w.toFloat(), h.toFloat(), p.bgStart, p.bgEnd, Shader.TileMode.CLAMP)
            }
            canvas.drawRect(rect, bgPaint)
        }

        val isTrainStyle = TimeWidgetContract.isTrainTicketSkin(skinId)

        // 2. 专属火车票/登机牌防伪纹理与装饰
        if (skinId == "ticket_vintage") {
            val gridP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(20, 168, 40, 32)
                strokeWidth = 1.6f
            }
            var x = -h.toFloat()
            while (x < w + h) {
                canvas.drawLine(x, 0f, x + h, h.toFloat(), gridP)
                canvas.drawLine(x + h, 0f, x, h.toFloat(), gridP)
                x += 36f
            }
            val barP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(140, 194, 91, 83) }
            canvas.drawRect(0f, h - 26f, w.toFloat(), h.toFloat(), barP)

            if (isWide && !isEmpty) {
                val cx = w - 68f
                val cy = 44f
                val sr = 20f
                canvas.drawCircle(
                    cx,
                    cy,
                    sr,
                    Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        color = Color.argb(190, 168, 40, 32)
                        style = Paint.Style.STROKE
                        strokeWidth = 2.6f
                    },
                )
                val stampTextP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(210, 168, 40, 32)
                    textSize = 21f
                    textAlign = Paint.Align.CENTER
                    isFakeBoldText = true
                }
                val sfm = stampTextP.fontMetrics
                canvas.drawText("爱", cx, cy - (sfm.ascent + sfm.descent) / 2f, stampTextP)

                val unit = 2.4f
                val bcP = Paint().apply {
                    color = Color.parseColor("#23100E")
                    style = Paint.Style.FILL
                    isAntiAlias = false
                }
                var bx = 40f
                val byTop = h - 26f - 10f - 34f
                val byBot = byTop + 34f
                for (i in CODE128_5201314.indices) {
                    val bw = (CODE128_5201314[i] - '0') * unit
                    if (i % 2 == 0) {
                        canvas.drawRect(bx, byTop, bx + bw, byBot, bcP)
                    }
                    bx += bw
                }
            } else if (!isWide && !isEmpty) {
                val unit = 1.6f
                val totalBcW = CODE128_5201314.sumOf { (it - '0') } * unit
                var bx = (w - totalBcW) / 2f
                val byTop = h - 26f - 6f - 18f
                val byBot = byTop + 18f
                val bcP = Paint().apply {
                    color = Color.argb(190, 35, 16, 14)
                    style = Paint.Style.FILL
                    isAntiAlias = false
                }
                for (i in CODE128_5201314.indices) {
                    val bw = (CODE128_5201314[i] - '0') * unit
                    if (i % 2 == 0) {
                        canvas.drawRect(bx, byTop, bx + bw, byBot, bcP)
                    }
                    bx += bw
                }
                val bandTextP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(235, 255, 245, 242)
                    textSize = 15f
                    textAlign = Paint.Align.CENTER
                    isFakeBoldText = true
                }
                val bfm = bandTextP.fontMetrics
                canvas.drawText("爱意专列", w / 2f, h - 13f - (bfm.ascent + bfm.descent) / 2f, bandTextP)
            }
        } else if (skinId == "ticket_modern") {
            val stripeP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(18, 18, 92, 148) }
            canvas.drawPath(
                Path().apply {
                    moveTo(w * 0.44f, 0f); lineTo(w * 0.60f, 0f)
                    lineTo(w * 0.42f, h.toFloat()); lineTo(w * 0.26f, h.toFloat()); close()
                },
                stripeP,
            )
            val bandH = if (isWide) 42f else 26f
            val bandP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(184, 79, 158, 208) }
            canvas.drawRect(0f, h - bandH, w.toFloat(), h.toFloat(), bandP)

            if (isWide && !isEmpty) {
                val bandTextP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(242, 255, 255, 255)
                    textSize = 21f
                    isFakeBoldText = true
                }
                val bfm = bandTextP.fontMetrics
                val bBase = h - bandH / 2f - (bfm.ascent + bfm.descent) / 2f
                canvas.drawText("仅供两人重逢检票使用", 46f, bBase, bandTextP)

                val cell = 4.8f
                val qrDim = QR_5201314.size
                val qrSize = qrDim * cell
                val qx = w - 34f - qrSize
                val qy = h - bandH - 14f - qrSize
                val qrP = Paint().apply {
                    color = Color.parseColor("#10283B")
                    style = Paint.Style.FILL
                    isAntiAlias = false
                }
                for (r in 0 until qrDim) {
                    val row = QR_5201314[r]
                    for (c in 0 until qrDim) {
                        if (row[c] == '1') {
                            canvas.drawRect(qx + c * cell, qy + r * cell, qx + (c + 1) * cell, qy + (r + 1) * cell, qrP)
                        }
                    }
                }
            } else if (!isWide && !isEmpty) {
                val bandTextP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(242, 255, 255, 255)
                    textSize = 15f
                    textAlign = Paint.Align.CENTER
                    isFakeBoldText = true
                }
                val bfm = bandTextP.fontMetrics
                canvas.drawText("重逢检票", w / 2f, h - bandH / 2f - (bfm.ascent + bfm.descent) / 2f, bandTextP)
            }
        } else if (skinId == "ticket_boarding") {
            val headerH = 74f
            val headerP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(
                    0f, 0f, w.toFloat(), headerH,
                    Color.parseColor("#0F3B6C"),
                    Color.parseColor("#1D60A6"),
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawRect(0f, 0f, w.toFloat(), headerH, headerP)
            canvas.drawRect(
                0f, headerH, w.toFloat(), headerH + 3f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#D4A44A") },
            )
            val arcP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(12, 18, 69, 122)
                style = Paint.Style.STROKE
                strokeWidth = 2.2f
            }
            canvas.drawCircle(w * 0.44f, h * 0.80f, 200f, arcP)
            canvas.drawCircle(w * 0.44f, h * 0.80f, 136f, arcP)

            if (isWide && !isEmpty) {
                val splitX = w * 0.67f
                val headerCy = headerH * 0.50f
                WidgetBitmapKit.drawPlaneSilhouette(canvas, 44f, headerCy, 20f, Color.WHITE)

                val headerTextP = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
                    color = Color.WHITE
                    textSize = 23f
                    isFakeBoldText = true
                    letterSpacing = 0.04f
                }
                val hBounds = Rect()
                val probe = if (bpBrandText.isNotEmpty()) bpBrandText else "爱意航空"
                headerTextP.getTextBounds(probe, 0, probe.length, hBounds)
                val hBaseline = headerCy - (hBounds.top + hBounds.bottom) / 2f
                if (bpBrandText.isNotEmpty()) {
                    canvas.drawText(bpBrandText, 70f, hBaseline, headerTextP)
                }
                if (bpStubTopText.isNotEmpty()) {
                    headerTextP.letterSpacing = 0.02f
                    canvas.drawText(bpStubTopText, splitX + 22f, hBaseline, headerTextP)
                }

                val dashP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(88, 19, 75, 132)
                    strokeWidth = 2.6f
                    pathEffect = DashPathEffect(floatArrayOf(10f, 8f), 0f)
                }
                canvas.drawLine(splitX, headerH + 8f, splitX, h - 18f, dashP)

                val unit = 2.35f
                val bcP = Paint().apply {
                    color = Color.parseColor("#0D2238")
                    style = Paint.Style.FILL
                    isAntiAlias = false
                }
                var bx = 36f
                val byTop = h - 14f - 28f
                val byBot = byTop + 28f
                for (i in CODE128_5201314.indices) {
                    val bw = (CODE128_5201314[i] - '0') * unit
                    if (i % 2 == 0) {
                        canvas.drawRect(bx, byTop, bx + bw, byBot, bcP)
                    }
                    bx += bw
                }
            } else if (!isWide && !isEmpty) {
                val headerCy = headerH * 0.50f
                WidgetBitmapKit.drawPlaneSilhouette(canvas, 38f, headerCy, 18f, Color.WHITE)
                val headerTextP = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
                    color = Color.WHITE
                    textSize = 22f
                    isFakeBoldText = true
                    letterSpacing = 0.04f
                }
                val hBounds = Rect()
                val label = bpBrandText.ifEmpty { "CA520" }
                headerTextP.getTextBounds(label, 0, label.length, hBounds)
                val hBaseline = headerCy - (hBounds.top + hBounds.bottom) / 2f
                canvas.drawText(label, 60f, hBaseline, headerTextP)

                val dashP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(66, 19, 75, 132)
                    strokeWidth = 1.8f
                    pathEffect = DashPathEffect(floatArrayOf(7f, 6f), 0f)
                }
                canvas.drawLine(32f, h - 42f, w - 32f, h - 42f, dashP)

                val unit = 1.65f
                val totalBcW = CODE128_5201314.sumOf { (it - '0') } * unit
                var bx = (w - totalBcW) / 2f
                val byTop = h - 30f
                val byBot = h - 12f
                val bcP = Paint().apply {
                    color = Color.argb(200, 13, 34, 56)
                    style = Paint.Style.FILL
                    isAntiAlias = false
                }
                for (i in CODE128_5201314.indices) {
                    val bw = (CODE128_5201314[i] - '0') * unit
                    if (i % 2 == 0) {
                        canvas.drawRect(bx, byTop, bx + bw, byBot, bcP)
                    }
                    bx += bw
                }
            }
        }

        // 3. 通用手帐撕口票根中缝打孔垂直虚线
        if (isWide && !isEmpty && !isTrainStyle) {
            val splitX = w * 0.635f
            val dashP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(95, Color.red(p.ink), Color.green(p.ink), Color.blue(p.ink))
                strokeWidth = 3f
                pathEffect = DashPathEffect(floatArrayOf(12f, 10f), 0f)
            }
            canvas.drawLine(splitX, 26f, splitX, h - 26f, dashP)
        }

        canvas.restore()

        // 4. 外描边
        val borderP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 3f
            color = p.border
        }
        canvas.drawRoundRect(rect, radius, radius, borderP)

        // 5. 撕口挖孔
        if (isWide && !isEmpty && skinId == "ticket_boarding") {
            val clearP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                xfermode = PorterDuffXfermode(PorterDuff.Mode.CLEAR)
            }
            val splitX = w * 0.67f
            val notchR = 15f
            canvas.drawCircle(splitX, 0f, notchR, clearP)
            canvas.drawCircle(splitX, h.toFloat(), notchR, clearP)
            canvas.drawArc(RectF(splitX - notchR, -notchR, splitX + notchR, notchR), 0f, 180f, false, borderP)
            canvas.drawArc(RectF(splitX - notchR, h - notchR, splitX + notchR, h + notchR), 180f, 180f, false, borderP)
        } else if (isWide && !isTrainStyle) {
            val clearP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                xfermode = PorterDuffXfermode(PorterDuff.Mode.CLEAR)
            }
            val notchR = 26f
            canvas.drawCircle(0f, h / 2f, notchR, clearP)
            canvas.drawCircle(w.toFloat(), h / 2f, notchR, clearP)
            canvas.drawArc(RectF(-notchR, h / 2f - notchR, notchR, h / 2f + notchR), -90f, 180f, false, borderP)
            canvas.drawArc(RectF(w - notchR, h / 2f - notchR, w + notchR, h / 2f + notchR), 90f, 180f, false, borderP)

            if (!isEmpty) {
                val splitX = w * 0.635f
                val smallR = 14f
                canvas.drawCircle(splitX, 0f, smallR, clearP)
                canvas.drawCircle(splitX, h.toFloat(), smallR, clearP)
            }
        }

        return bmp
    }

    /** 按内容与外观参数指纹缓存票纸底图 PNG。 */
    fun getOrCreateTicketPaperUri(
        context: Context,
        widgetId: Int,
        suffix: String,
        skinId: String,
        p: TimeWidgetRenderer.SkinPalette,
        isWide: Boolean,
        photoPath: String?,
        cropArr: JSONArray?,
        scrimOpacity: Float,
        isEmpty: Boolean,
        bpBrandText: String = "",
        bpStubTopText: String = "",
    ): Uri? = runCatching {
        val photoMtime = if (!photoPath.isNullOrEmpty()) File(photoPath).lastModified() else 0L
        val sig = "v7|$skinId|$isWide|$isEmpty|${p.bgStart}|${p.bgEnd}|${p.border}|${photoPath.orEmpty()}|$photoMtime|${cropArr?.toString().orEmpty()}|$scrimOpacity|$bpBrandText|$bpStubTopText"
            .hashCode().toUInt().toString(16)
        val dir = File(context.cacheDir, "time_widgets").apply { if (!exists()) mkdirs() }
        val prefix = "paper_${widgetId}_${suffix}_"
        val outFile = File(dir, "$prefix$sig.png")
        val authority = "${context.packageName}.fileprovider"
        if (!outFile.exists() || outFile.length() <= 0L) {
            val bmp = renderTicketPaperBitmap(
                skinId = skinId,
                p = p,
                isWide = isWide,
                photoPath = photoPath,
                cropArr = cropArr,
                scrimOpacity = scrimOpacity,
                isEmpty = isEmpty,
                bpBrandText = bpBrandText,
                bpStubTopText = bpStubTopText,
            )
            FileOutputStream(outFile).use { fos ->
                bmp.compress(Bitmap.CompressFormat.PNG, 100, fos)
            }
            bmp.recycle()
        }
        val uri = FileProvider.getUriForFile(context, authority, outFile)
        WidgetBitmapKit.grantUriToAllLaunchers(context, uri)
        WidgetBitmapKit.cleanupStaleCachedFiles(context, dir, prefix, outFile.name)
        uri
    }.getOrNull()
}
