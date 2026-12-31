package com.poopedyet.app.widget

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import androidx.core.content.FileProvider
import org.json.JSONArray
import java.io.File
import java.io.FileOutputStream
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * 桌面小组件位图绘制、EXIF 扶正裁剪与缓存 URI 管理工具箱。
 *
 * 从 [TimeWidgetRenderer] 拆分出来，供票纸、专属艺术主题与后续打卡小组件皮肤共同复用。
 */
internal object WidgetBitmapKit {

    fun readExifOrientation(filePath: String): Int = runCatching {
        ExifInterface(filePath).getAttributeInt(
            ExifInterface.TAG_ORIENTATION,
            ExifInterface.ORIENTATION_NORMAL,
        )
    }.getOrDefault(ExifInterface.ORIENTATION_NORMAL)

    fun isExifSwapped(orientation: Int): Boolean =
        orientation == ExifInterface.ORIENTATION_ROTATE_90 ||
            orientation == ExifInterface.ORIENTATION_ROTATE_270 ||
            orientation == ExifInterface.ORIENTATION_TRANSPOSE ||
            orientation == ExifInterface.ORIENTATION_TRANSVERSE

    /** 将「EXIF 扶正后」的归一化矩形 `[l, t, r, b]` 逆映射回原始未旋转像素矩形。 */
    fun orientedNormRectToRawRect(
        l: Double,
        t: Double,
        r: Double,
        b: Double,
        rawW: Int,
        rawH: Int,
        orientation: Int,
    ): Rect {
        val (rl, rt, rr, rb) = when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> listOf(t, 1.0 - r, b, 1.0 - l)
            ExifInterface.ORIENTATION_ROTATE_180 -> listOf(1.0 - r, 1.0 - b, 1.0 - l, 1.0 - t)
            ExifInterface.ORIENTATION_ROTATE_270 -> listOf(1.0 - b, l, 1.0 - t, r)
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> listOf(1.0 - r, t, 1.0 - l, b)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> listOf(l, 1.0 - b, r, 1.0 - t)
            ExifInterface.ORIENTATION_TRANSPOSE -> listOf(t, l, b, r)
            ExifInterface.ORIENTATION_TRANSVERSE -> listOf(1.0 - b, 1.0 - r, 1.0 - t, 1.0 - l)
            else -> listOf(l, t, r, b)
        }
        val left = (rl.coerceIn(0.0, 1.0) * rawW).roundToInt().coerceIn(0, max(0, rawW - 1))
        val top = (rt.coerceIn(0.0, 1.0) * rawH).roundToInt().coerceIn(0, max(0, rawH - 1))
        val right = (rr.coerceIn(0.0, 1.0) * rawW).roundToInt().coerceIn(left + 1, max(left + 1, rawW))
        val bottom = (rb.coerceIn(0.0, 1.0) * rawH).roundToInt().coerceIn(top + 1, max(top + 1, rawH))
        return Rect(left, top, right, bottom)
    }

    /** 按 EXIF 方向生成旋转/镜像扶正矩阵。 */
    fun exifMatrix(orientation: Int): Matrix = Matrix().apply {
        when (orientation) {
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> postScale(-1f, 1f)
            ExifInterface.ORIENTATION_ROTATE_180 -> postRotate(180f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> postScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> {
                postRotate(90f)
                postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_ROTATE_90 -> postRotate(90f)
            ExifInterface.ORIENTATION_TRANSVERSE -> {
                postRotate(-90f)
                postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_ROTATE_270 -> postRotate(270f)
        }
    }

    /** 按 EXIF 方向扶正并可选缩放到目标最大边（自动回收旧 Bitmap，防泄漏）。 */
    fun applyOrientationAndScale(src: Bitmap, orientation: Int, maxEdgePx: Int): Bitmap {
        val m = exifMatrix(orientation)
        val oriented = if (!m.isIdentity) {
            Bitmap.createBitmap(src, 0, 0, src.width, src.height, m, true).also {
                if (it !== src) src.recycle()
            }
        } else {
            src
        }
        val longest = max(oriented.width, oriented.height)
        if (maxEdgePx > 0 && longest > maxEdgePx) {
            val scale = maxEdgePx.toFloat() / longest.toFloat()
            val nw = max(1, (oriented.width * scale).roundToInt())
            val nh = max(1, (oriented.height * scale).roundToInt())
            return Bitmap.createScaledBitmap(oriented, nw, nh, true).also {
                if (it !== oriented) oriented.recycle()
            }
        }
        return oriented
    }

    /** 高清局部解码 + EXIF 方向扶正（兼容手机竖拍与 3~5 倍放大特写裁剪）。 */
    fun decodeCroppedOrientedBitmap(
        filePath: String,
        cropArr: JSONArray?,
        targetW: Int,
        targetH: Int,
    ): Bitmap? {
        val orientation = readExifOrientation(filePath)
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(filePath, bounds)
        val rawW = bounds.outWidth
        val rawH = bounds.outHeight
        if (rawW <= 0 || rawH <= 0) return null

        val swapped = isExifSwapped(orientation)
        val effW = if (swapped) rawH else rawW
        val effH = if (swapped) rawW else rawH

        var nl = 0.0; var nt = 0.0; var nr = 1.0; var nb = 1.0
        if (cropArr != null && cropArr.length() == 4) {
            val l = cropArr.optDouble(0, 0.0).coerceIn(0.0, 0.99)
            val t = cropArr.optDouble(1, 0.0).coerceIn(0.0, 0.99)
            val r = cropArr.optDouble(2, 1.0).coerceIn(l + 0.01, 1.0)
            val b = cropArr.optDouble(3, 1.0).coerceIn(t + 0.01, 1.0)
            if (r > l + 0.01 && b > t + 0.01) {
                nl = l; nt = t; nr = r; nb = b
            }
        }
        val regW = (nr - nl) * effW
        val regH = (nb - nt) * effH
        if (targetW > 0 && targetH > 0 && regW > 1.0 && regH > 1.0) {
            val targetAspect = targetW.toDouble() / targetH.toDouble()
            val regAspect = regW / regH
            if (regAspect > targetAspect) {
                val keepFrac = targetAspect / regAspect
                val span = nr - nl
                val center = (nl + nr) / 2.0
                nl = (center - span * keepFrac / 2.0).coerceIn(0.0, 1.0)
                nr = (center + span * keepFrac / 2.0).coerceIn(0.0, 1.0)
            } else {
                val keepFrac = regAspect / targetAspect
                val span = nb - nt
                val center = (nt + nb) / 2.0
                nt = (center - span * keepFrac / 2.0).coerceIn(0.0, 1.0)
                nb = (center + span * keepFrac / 2.0).coerceIn(0.0, 1.0)
            }
        }

        val rawRect = orientedNormRectToRawRect(nl, nt, nr, nb, rawW, rawH, orientation)
        val outMaxEdge = max(targetW, targetH).coerceAtLeast(600)
        val regionLongest = max(rawRect.width(), rawRect.height())
        var sample = 1
        while (regionLongest / (sample * 2) >= outMaxEdge) sample *= 2

        val regionBmp = runCatching {
            val decoder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                BitmapRegionDecoder.newInstance(filePath)
            } else {
                @Suppress("DEPRECATION")
                BitmapRegionDecoder.newInstance(filePath, false)
            }
            try {
                val opts = BitmapFactory.Options().apply { inSampleSize = sample }
                decoder?.decodeRegion(rawRect, opts)
            } finally {
                decoder?.recycle()
            }
        }.getOrNull()

        if (regionBmp != null) {
            return applyOrientationAndScale(regionBmp, orientation, outMaxEdge)
        }

        return runCatching {
            var fullSample = 1
            while (max(rawW, rawH) / (fullSample * 2) >= 1600) fullSample *= 2
            val fullRaw = BitmapFactory.decodeFile(
                filePath,
                BitmapFactory.Options().apply { inSampleSize = fullSample },
            ) ?: return null
            val fullOriented = applyOrientationAndScale(fullRaw, orientation, 0)
            val l = (nl * fullOriented.width).roundToInt().coerceIn(0, max(0, fullOriented.width - 1))
            val t = (nt * fullOriented.height).roundToInt().coerceIn(0, max(0, fullOriented.height - 1))
            val w = ((nr - nl) * fullOriented.width).roundToInt().coerceIn(1, fullOriented.width - l)
            val h = ((nb - nt) * fullOriented.height).roundToInt().coerceIn(1, fullOriented.height - t)
            val cropped = Bitmap.createBitmap(fullOriented, l, t, w, h).also {
                if (it !== fullOriented) fullOriented.recycle()
            }
            applyOrientationAndScale(cropped, ExifInterface.ORIENTATION_NORMAL, outMaxEdge)
        }.getOrNull()
    }

    fun drawCroppedPhoto(
        canvas: Canvas,
        filePath: String,
        targetW: Int,
        targetH: Int,
        cropArr: JSONArray?,
    ): Boolean = runCatching {
        val cropped = decodeCroppedOrientedBitmap(filePath, cropArr, targetW, targetH) ?: return false
        canvas.drawBitmap(
            cropped,
            Rect(0, 0, cropped.width, cropped.height),
            Rect(0, 0, targetW, targetH),
            Paint(Paint.FILTER_BITMAP_FLAG),
        )
        cropped.recycle()
        true
    }.getOrDefault(false)

    /** 按文字真实测量宽度生成高清单行胶囊位图。 */
    fun renderTextPillBitmap(
        text: String,
        bgColor: Int,
        textColor: Int,
        textSizeSp: Float,
        heightDp: Float,
        padHDp: Float,
        density: Float,
    ): Bitmap {
        val h = (heightDp * density).roundToInt().coerceAtLeast(36)
        val padH = (padHDp * density).roundToInt()
        val textP = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            color = textColor
            textSize = textSizeSp * density
            isFakeBoldText = true
            textAlign = Paint.Align.CENTER
        }
        val textW = textP.measureText(text)
        val w = (ceil(textW).toInt() + padH * 2).coerceAtLeast(h)
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val r = h / 2f
        canvas.drawRoundRect(
            RectF(0f, 0f, w.toFloat(), h.toFloat()),
            r,
            r,
            Paint(Paint.ANTI_ALIAS_FLAG).apply { color = bgColor },
        )
        val fm = textP.fontMetrics
        val baseline = (h - (fm.ascent + fm.descent)) / 2f
        canvas.drawText(text, w / 2f, baseline, textP)
        return bmp
    }

    /** 按两行文字真实最大宽度生成高清圆角小卡片位图。 */
    fun renderTwoLineCardBitmap(
        topText: String,
        bottomText: String,
        bgColor: Int,
        topColor: Int,
        bottomColor: Int,
        heightDp: Float,
        density: Float,
    ): Bitmap {
        val h = (heightDp * density).roundToInt().coerceAtLeast(64)
        val padH = (12f * density).roundToInt()
        val topP = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            color = topColor
            textSize = 10.5f * density
            textAlign = Paint.Align.RIGHT
        }
        val botP = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            color = bottomColor
            textSize = 14.5f * density
            isFakeBoldText = true
            textAlign = Paint.Align.RIGHT
        }
        val w = (ceil(max(topP.measureText(topText), botP.measureText(bottomText))).toInt() + padH * 2)
            .coerceAtLeast(h)
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val r = 12f * density
        canvas.drawRoundRect(
            RectF(0f, 0f, w.toFloat(), h.toFloat()),
            r,
            r,
            Paint(Paint.ANTI_ALIAS_FLAG).apply { color = bgColor },
        )
        val tfm = topP.fontMetrics
        val bfm = botP.fontMetrics
        val gap = 2.5f * density
        val totalH = (tfm.descent - tfm.ascent) + gap + (bfm.descent - bfm.ascent)
        val startY = (h - totalH) / 2f
        val topBaseline = startY - tfm.ascent
        val botBaseline = startY + (tfm.descent - tfm.ascent) + gap - bfm.ascent
        canvas.drawText(topText, (w - padH).toFloat(), topBaseline, topP)
        canvas.drawText(bottomText, (w - padH).toFloat(), botBaseline, botP)
        return bmp
    }

    /** 生成精准纯色/半透明圆角胶囊位图。 */
    fun renderRoundedPillBitmap(w: Int, h: Int, color: Int, radius: Float): Bitmap {
        val bmp = Bitmap.createBitmap(max(4, w), max(4, h), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        canvas.drawRoundRect(
            RectF(0f, 0f, w.toFloat(), h.toFloat()),
            radius,
            radius,
            Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color },
        )
        return bmp
    }

    /** 绘制经典中国铁路细长单边箭头位图。 */
    fun renderRailwayArrowBitmap(color: Int, density: Float): Bitmap {
        val w = (46f * density).roundToInt().coerceAtLeast(60)
        val h = (8f * density).roundToInt().coerceAtLeast(14)
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val midY = h * 0.72f
        val lineColor = Color.argb(216, Color.red(color), Color.green(color), Color.blue(color))
        val strokeP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = lineColor
            strokeWidth = max(2f, 1.4f * density)
            strokeCap = Paint.Cap.ROUND
        }
        val fillP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = lineColor
            style = Paint.Style.FILL
        }
        canvas.drawLine(0f, midY, w - 1f, midY, strokeP)
        val head = Path().apply {
            moveTo(w - 11.5f * density, midY - 4.2f * density)
            lineTo(w.toFloat(), midY)
            lineTo(w - 9.0f * density, midY)
            close()
        }
        canvas.drawPath(head, fillP)
        return bmp
    }

    /** 绘制航空登机牌航线位图：虚线航迹 + 实心朝右小飞机剪影 + 虚线航迹。 */
    fun renderFlightRouteBitmap(color: Int, density: Float, widthDp: Float = 54f): Bitmap {
        val w = (widthDp * density).roundToInt().coerceAtLeast(56)
        val h = (14f * density).roundToInt().coerceAtLeast(20)
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val cy = h / 2f
        val dashP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = Color.argb(150, Color.red(color), Color.green(color), Color.blue(color))
            strokeWidth = max(2f, 1.3f * density)
            pathEffect = DashPathEffect(floatArrayOf(4f * density, 3f * density), 0f)
        }
        val gap = h * 0.55f
        canvas.drawLine(0f, cy, w / 2f - gap, cy, dashP)
        canvas.drawLine(w / 2f + gap, cy, w.toFloat(), cy, dashP)
        drawPlaneSilhouette(canvas, w / 2f, cy, h * 0.85f, color)
        return bmp
    }

    /** 绘制朝右对称小飞机剪影（纯矢量 Path，无 Emoji 依赖）。 */
    fun drawPlaneSilhouette(canvas: Canvas, cx: Float, cy: Float, size: Float, color: Int) {
        val s = size / 24f
        val p = Path().apply {
            moveTo(cx + 12f * s, cy)
            lineTo(cx + 4f * s, cy - 2f * s)
            lineTo(cx - 2f * s, cy - 10f * s)
            lineTo(cx - 5f * s, cy - 10f * s)
            lineTo(cx - 1.5f * s, cy - 2f * s)
            lineTo(cx - 8f * s, cy - 1.6f * s)
            lineTo(cx - 11f * s, cy - 5.2f * s)
            lineTo(cx - 12.5f * s, cy - 5.2f * s)
            lineTo(cx - 10.5f * s, cy)
            lineTo(cx - 12.5f * s, cy + 5.2f * s)
            lineTo(cx - 11f * s, cy + 5.2f * s)
            lineTo(cx - 8f * s, cy + 1.6f * s)
            lineTo(cx - 1.5f * s, cy + 2f * s)
            lineTo(cx - 5f * s, cy + 10f * s)
            lineTo(cx - 2f * s, cy + 10f * s)
            lineTo(cx + 4f * s, cy + 2f * s)
            close()
        }
        canvas.drawPath(
            p,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                this.color = color
                style = Paint.Style.FILL
            },
        )
    }

    fun renderDisplayNumberBitmap(
        typeface: Typeface,
        text: String,
        color: Int,
        targetHeightPx: Int,
    ): Bitmap {
        val h = max(32, targetHeightPx)
        val probeSize = h.toFloat()
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            this.typeface = typeface
            textSize = probeSize
        }
        val bounds = Rect()
        paint.getTextBounds(text, 0, text.length, bounds)
        val inkH = max(1, bounds.height())
        paint.textSize = (probeSize * (h * 0.88f / inkH)).coerceAtMost(h * 0.94f)
        paint.getTextBounds(text, 0, text.length, bounds)

        val measuredW = max(bounds.width().toFloat(), paint.measureText(text))
        val padL = max(4, (h * 0.06f).roundToInt())
        val padR = max(8, (h * 0.14f).roundToInt())
        val w = max(24, ceil(measuredW).toInt() + padL + padR)
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val drawX = (padL - min(0, bounds.left)).toFloat()
        val baseline = (h - bounds.height()) / 2f - bounds.top
        canvas.drawText(text, drawX, baseline, paint)
        return bmp
    }

    fun renderProgressBarBitmap(progress: Float, trackColor: Int, fillColor: Int): Bitmap {
        val w = 600
        val h = 24
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val r = h / 2f
        canvas.drawRoundRect(
            RectF(0f, 0f, w.toFloat(), h.toFloat()),
            r,
            r,
            Paint(Paint.ANTI_ALIAS_FLAG).apply { color = trackColor },
        )
        val fillW = max(h.toFloat(), w * progress.coerceIn(0f, 1f))
        if (progress > 0f) {
            canvas.drawRoundRect(
                RectF(0f, 0f, fillW, h.toFloat()),
                r,
                r,
                Paint(Paint.ANTI_ALIAS_FLAG).apply { color = fillColor },
            )
        }
        return bmp
    }

    fun renderProgressRingBitmap(
        typeface: Typeface,
        daysText: String,
        progress: Float,
        trackColor: Int,
        fillColor: Int,
        inkColor: Int,
    ): Bitmap {
        val size = 360
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val stroke = 26f
        val inset = stroke / 2f + 6f
        val oval = RectF(inset, inset, size - inset, size - inset)
        val trackPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = trackColor; style = Paint.Style.STROKE; strokeWidth = stroke; strokeCap = Paint.Cap.ROUND
        }
        val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = fillColor; style = Paint.Style.STROKE; strokeWidth = stroke; strokeCap = Paint.Cap.ROUND
        }
        canvas.drawArc(oval, -90f, 360f, false, trackPaint)
        canvas.drawArc(oval, -90f, 360f * progress.coerceIn(0f, 1f), false, fillPaint)
        val numSize = when {
            daysText.length >= 5 -> 92f
            daysText.length == 4 -> 110f
            else -> 128f
        }
        val numPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = inkColor
            this.typeface = typeface
            textSize = numSize
            textAlign = Paint.Align.CENTER
        }
        val unitPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            color = fillColor
            textSize = 34f
            isFakeBoldText = true
            textAlign = Paint.Align.CENTER
        }
        val fm = numPaint.fontMetrics
        val ufm = unitPaint.fontMetrics
        val gap = 4f
        val totalH = (fm.descent - fm.ascent) + gap + (ufm.descent - ufm.ascent)
        val topY = (size - totalH) / 2f
        val numBase = topY - fm.ascent
        val unitBase = topY + (fm.descent - fm.ascent) + gap - ufm.ascent
        canvas.drawText(daysText, size / 2f, numBase, numPaint)
        canvas.drawText("天", size / 2f, unitBase, unitPaint)
        return bmp
    }

    /** 向所有桌面及负一屏宿主授予临时 URI 读取权限。 */
    fun grantUriToAllLaunchers(context: Context, uri: Uri) {
        val homeIntent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        val launchers = context.packageManager.queryIntentActivities(homeIntent, 0)
        for (ri in launchers) {
            val pkg = ri.activityInfo?.packageName ?: continue
            runCatching { context.grantUriPermission(pkg, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION) }
        }
    }

    /** 清理指定前缀下非当前指纹的旧缓存文件，并先撤销 URI 授权防止授权项长期堆积。 */
    fun cleanupStaleCachedFiles(context: Context, dir: File, prefix: String, keepName: String) {
        val authority = "${context.packageName}.fileprovider"
        val oldFiles = dir.listFiles { f -> f.name.startsWith(prefix) && f.name != keepName }.orEmpty()
        for (old in oldFiles) {
            runCatching {
                val oldUri = FileProvider.getUriForFile(context, authority, old)
                context.revokeUriPermission(oldUri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            runCatching { old.delete() }
        }
    }

    fun preparePhotoUri(
        context: Context,
        widgetId: Int,
        suffix: String,
        filePath: String,
        cropArr: JSONArray?,
        targetW: Int = 960,
        targetH: Int = 462,
    ): Uri? = runCatching {
        val srcFile = File(filePath)
        val sig = "v3|$suffix|$targetW|$targetH|$filePath|${srcFile.lastModified()}|${cropArr?.toString().orEmpty()}"
            .hashCode().toUInt().toString(16)
        val dir = File(context.cacheDir, "time_widgets").apply { if (!exists()) mkdirs() }
        val prefix = "bg_${widgetId}_${suffix}_"
        val outFile = File(dir, "$prefix$sig.jpg")
        val authority = "${context.packageName}.fileprovider"
        if (!outFile.exists() || outFile.length() <= 0L) {
            val cropped = decodeCroppedOrientedBitmap(filePath, cropArr, targetW, targetH)
                ?: return null
            FileOutputStream(outFile).use { fos -> cropped.compress(Bitmap.CompressFormat.JPEG, 92, fos) }
            cropped.recycle()
        }
        val uri = FileProvider.getUriForFile(context, authority, outFile)
        grantUriToAllLaunchers(context, uri)
        cleanupStaleCachedFiles(context, dir, prefix, outFile.name)
        uri
    }.getOrNull()

    private val luminanceCache = object : java.util.LinkedHashMap<String, Float>(24, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Float>?): Boolean = size > 32
    }

    /** 将位图下采样至 16×16 计算平均感知亮度 `L ∈ [0, 1]`（极低开销，用于自动暗角遮罩）。 */
    fun computeAverageLuminance(bmp: Bitmap): Float {
        val sample = Bitmap.createScaledBitmap(bmp, 16, 16, true)
        val pixels = IntArray(256)
        sample.getPixels(pixels, 0, 16, 0, 0, 16, 16)
        if (sample !== bmp && !sample.isRecycled) sample.recycle()
        var sum = 0.0
        for (px in pixels) {
            val r = Color.red(px) / 255.0
            val g = Color.green(px) / 255.0
            val b = Color.blue(px) / 255.0
            sum += 0.2126 * r + 0.7152 * g + 0.0722 * b
        }
        return (sum / pixels.size).toFloat().coerceIn(0f, 1f)
    }

    /**
     * 按原图局部裁剪区域的平均亮度自动计算可读性遮罩不透明度：
     * `clamp(0.28 + 0.50 * L, 0.28, 0.78)`，确保亮图白字对比度 ≥ 4.5:1、暗图不过度压黑。
     */
    fun resolveAutoScrimOpacity(filePath: String, cropArr: JSONArray?, fallback: Float): Float {
        if (filePath.isEmpty()) return fallback
        val f = File(filePath)
        if (!f.exists()) return fallback
        val key = "$filePath|${f.lastModified()}|${cropArr?.toString().orEmpty()}"
        synchronized(luminanceCache) {
            luminanceCache[key]?.let { return it }
        }
        val computed = runCatching {
            val bmp = decodeCroppedOrientedBitmap(filePath, cropArr, 128, 128) ?: return@runCatching fallback
            val lum = computeAverageLuminance(bmp)
            if (!bmp.isRecycled) bmp.recycle()
            (0.28f + 0.50f * lum).coerceIn(0.28f, 0.78f)
        }.getOrDefault(fallback)
        synchronized(luminanceCache) {
            luminanceCache[key] = computed
        }
        return computed
    }

    /**
     * 生成轻量级纯渐变底图（仅约 16~24KB），供 `RemoteViews` 在 `clipToOutline` 内无损展示
     * `follow_app`（含 4 套纸张材质）、`material_you` 及开启 `skinAutoDark` 的暗色通用皮肤渐变。
     */
    fun renderLinearGradientFill(
        w: Int,
        h: Int,
        startColor: Int,
        endColor: Int,
    ): Bitmap {
        val safeW = max(16, w)
        val safeH = max(16, h)
        val bmp = Bitmap.createBitmap(safeW, safeH, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = android.graphics.LinearGradient(
                0f, 0f, safeW.toFloat(), safeH.toFloat(),
                startColor, endColor,
                android.graphics.Shader.TileMode.CLAMP,
            )
        }
        canvas.drawRect(0f, 0f, safeW.toFloat(), safeH.toFloat(), p)
        return bmp
    }

    /**
     * 将位图等比降采样至字节数不超过 [maxBytes]（默认 600KB，留足 RemoteViews Binder 安全余量，B1）。
     * 若原图已在预算内则原样返回。
     */
    fun downsampleToMaxBytes(src: Bitmap, maxBytes: Int = 600 * 1024): Bitmap {
        val currentBytes = src.width.toLong() * src.height.toLong() * 4L
        if (currentBytes <= maxBytes || src.width <= 1 || src.height <= 1) return src
        val scale = kotlin.math.sqrt(maxBytes.toDouble() / currentBytes.toDouble()).toFloat()
        val dstW = max(1, (src.width * scale).roundToInt())
        val dstH = max(1, (src.height * scale).roundToInt())
        return Bitmap.createScaledBitmap(src, dstW, dstH, true)
    }
}
