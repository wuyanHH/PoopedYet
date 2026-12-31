package com.poopedyet.app.widget

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.net.Uri
import android.text.TextPaint
import android.text.TextUtils
import androidx.core.content.FileProvider
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * 时光手帐四大专属艺术主题（情书邮戳 / 黑胶情歌 / 复古撕页日历 / 机械里程表）
 * 高清全幅 Canvas 直绘渲染器。
 *
 * 设计铁律：
 * 1. 所有装饰纹理、邮戳火漆、活页金属环、迷你月历网格、机械翻页滚轮数字格、游标刻度槽与
 *    10×10 精确百格灯阵均在单张 PNG 内抗锯齿直绘，在任意国产 ROM 上 0.00px 偏移；
 * 2. 统一兼容三种规格：`square`（2×2，600×600）、`wide`（4×2，960×462）、`large`（4×4，900×900）；
 * 3. 通过内容指纹缓存至 `cacheDir/time_widgets`，避免无变更重复绘图与 IPC 溢出。
 */
internal object TimeSpecialThemeRenderer {

    /** 跨尺寸规格标识。 */
    const val SIZE_SQUARE = "sq"
    const val SIZE_WIDE = "wide"
    const val SIZE_LARGE = "lg"

    /** 供渲染器传入的纯值数据快照（与 `TimeWidgetRenderer` 解耦）。 */
    data class Payload(
        val skinId: String,
        val sizeMode: String,
        val title: String,
        val primaryDays: Int,
        val directionLabel: String,
        val ymdText: String,
        val dhText: String,
        val anchorDate: String,
        val targetDate: String,
        val lunarText: String,
        val repeatRule: String,
        val hasMilestone: Boolean,
        val nextMilestoneTarget: Int,
        val nextMilestoneLeft: Int,
        val nextMilestoneDate: String,
        val nextMilestoneProgress: Float,
        val progressRatio: Float,
        val milestoneTargetDays: Int,
        val milestoneElapsedDays: Int,
        val avatar1: Bitmap?,
        val avatar2: Bitmap?,
        val avatarFingerprint: String,
        val displayTypeface: Typeface,
        val canvasWidth: Int = 0,
        val canvasHeight: Int = 0,
        val hideConfigBtn: Boolean = false,
    )

    /** 生成缓存后的专属主题 PNG 并授权给所有桌面 Launcher。 */
    fun getOrCreateArtUri(
        context: Context,
        widgetId: Int,
        payload: Payload,
        grantUri: (Context, Uri) -> Unit,
        cleanupStale: (Context, File, String, String) -> Unit,
    ): Uri? = runCatching {
        // 固定 Locale.US 避免泰语佛历或阿拉伯数字区域导致指纹错乱（B8）
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val sigRaw = listOf(
            "art_v3",
            today,
            payload.skinId,
            payload.sizeMode,
            payload.canvasWidth,
            payload.canvasHeight,
            payload.hideConfigBtn,
            payload.title,
            payload.primaryDays,
            payload.directionLabel,
            payload.ymdText,
            payload.dhText,
            payload.anchorDate,
            payload.targetDate,
            payload.lunarText,
            payload.nextMilestoneTarget,
            payload.nextMilestoneLeft,
            payload.nextMilestoneDate,
            (payload.nextMilestoneProgress * 1000).roundToInt(),
            (payload.progressRatio * 1000).roundToInt(),
            payload.milestoneTargetDays,
            payload.milestoneElapsedDays,
            payload.avatarFingerprint,
        ).joinToString("|")
        val sig = sigRaw.hashCode().toUInt().toString(16)
        val dir = File(context.cacheDir, "time_widgets").apply { if (!exists()) mkdirs() }
        // 前缀包含精确宽高维度标签，防止同一 widgetId 的 4×2 (960×462) 与 3×2 (720×462) 缓存被互相误删
        val dimTag = if (payload.canvasWidth > 0 && payload.canvasHeight > 0) {
            "${payload.canvasWidth}x${payload.canvasHeight}"
        } else {
            "std"
        }
        val prefix = "art_${widgetId}_${payload.sizeMode}_${dimTag}_"
        val outFile = File(dir, "$prefix$sig.png")
        val authority = "${context.packageName}.fileprovider"
        if (!outFile.exists() || outFile.length() <= 0L) {
            val bmp = renderBitmap(payload)
            FileOutputStream(outFile).use { fos ->
                bmp.compress(Bitmap.CompressFormat.PNG, 95, fos)
            }
            bmp.recycle()
        }
        val uri = FileProvider.getUriForFile(context, authority, outFile)
        grantUri(context, uri)
        cleanupStale(context, dir, prefix, outFile.name)
        uri
    }.getOrNull()

    /** 直接渲染位图（支持按真实桌面 dp 比例动态生成画布尺寸，防止黑胶圆盘/头像/仪表盘被压扁）。 */
    fun renderBitmap(payload: Payload): Bitmap {
        val (w, h) = when (payload.sizeMode) {
            SIZE_WIDE -> if (payload.canvasWidth > 0 && payload.canvasHeight > 0) {
                payload.canvasWidth to payload.canvasHeight
            } else {
                960 to 462
            }
            SIZE_LARGE -> if (payload.canvasWidth > 0 && payload.canvasHeight > 0) {
                payload.canvasWidth to payload.canvasHeight
            } else {
                900 to 900
            }
            else -> if (payload.canvasWidth > 0 && payload.canvasHeight > 0) {
                payload.canvasWidth to payload.canvasHeight
            } else {
                600 to 600
            }
        }
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val cornerR = when (payload.sizeMode) {
            SIZE_LARGE -> 58f
            SIZE_WIDE -> 56f
            else -> 66f
        }
        val clipPath = Path().apply {
            addRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), cornerR, cornerR, Path.Direction.CW)
        }
        canvas.save()
        canvas.clipPath(clipPath)

        when (payload.skinId) {
            "love_letter" -> drawLoveLetter(canvas, w.toFloat(), h.toFloat(), cornerR, payload)
            "love_vinyl" -> drawLoveVinyl(canvas, w.toFloat(), h.toFloat(), payload)
            "journal_calendar" -> drawJournalCalendar(canvas, w.toFloat(), h.toFloat(), payload)
            "milestone_odometer" -> drawMilestoneOdometer(canvas, w.toFloat(), h.toFloat(), payload)
            else -> TimeSpecialThemeExtrasRenderer.drawIfSupported(canvas, w.toFloat(), h.toFloat(), cornerR, payload)
        }

        canvas.restore()
        return bmp
    }

    /**
     * 供 App 内预览页调用的纯内存直出入口（不写磁盘、不触碰桌面缓存）。
     *
     * 当 [showConfigButton] 为 `true` 时，按 `widget_time_*.xml` 中 `btn_time_config`
     * 的真实 dp 坐标（28×28dp，距顶 2dp、距右 2dp，内部图标 14×14dp 居中）叠加绘制
     * `ic_time_widget_more`，确保预览与真机桌面 100% 像素级一致。
     */
    internal fun renderPreviewBitmap(
        context: Context,
        payload: Payload,
        showConfigButton: Boolean,
    ): Bitmap {
        val bmp = renderBitmap(payload)
        if (!showConfigButton) return bmp
        try {
            val canvas = Canvas(bmp)
            val (dpW, dpH) = when (payload.sizeMode) {
                SIZE_WIDE -> 316f to 152f
                SIZE_LARGE -> 316f to 316f
                else -> 168f to 168f
            }
            val scaleX = bmp.width / dpW
            val scaleY = bmp.height / dpH
            val scale = min(scaleX, scaleY)
            // 与 XML 1:1 对齐：btn_time_config 为 28dp×28dp，marginTop=2dp，marginEnd=2dp，图标 14dp 居中
            val btnCenterX = bmp.width - (2f + 14f) * scale
            val btnCenterY = (2f + 14f) * scale
            val iconHalf = 7f * scale
            val drawable = androidx.core.content.ContextCompat.getDrawable(
                context,
                com.poopedyet.app.R.drawable.ic_time_widget_more,
            )?.mutate()
            if (drawable != null) {
                val isLightIcon = payload.skinId == "love_vinyl" ||
                    payload.skinId == "milestone_odometer" ||
                    (payload.skinId == "journal_calendar" && payload.sizeMode != SIZE_WIDE) ||
                    TimeSpecialThemeExtrasRenderer.usesLightConfigIcon(payload.skinId)
                val tint = if (isLightIcon) Color.argb(225, 255, 252, 248) else Color.argb(140, 52, 34, 29)
                drawable.setTint(tint)
                drawable.setBounds(
                    (btnCenterX - iconHalf).roundToInt(),
                    (btnCenterY - iconHalf).roundToInt(),
                    (btnCenterX + iconHalf).roundToInt(),
                    (btnCenterY + iconHalf).roundToInt(),
                )
                drawable.draw(canvas)
            }
            return bmp
        } catch (e: Throwable) {
            bmp.recycle()
            throw e
        }
    }

    /** 构造用于缓存指纹的成员头像摘要（含首尾字符采样，避免同长度换图漏刷）。 */
    fun buildAvatarFingerprint(member1: JSONObject?, member2: JSONObject?): String {
        fun fp(m: JSONObject?): String {
            if (m == null) return "-"
            val b64 = m.optString("avatarBase64", "")
            val edge = if (b64.isNotEmpty()) "${b64.take(6)}_${b64.takeLast(6)}" else ""
            val icon = m.optString("iconKey", "")
            val initial = m.optString("initial", "")
            return "${m.optString("id")}:${b64.length}:$edge:$icon:$initial"
        }
        return "${fp(member1)}_${fp(member2)}"
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // 1. 相恋时光 · 情书邮戳（love_letter）
    // ═══════════════════════════════════════════════════════════════════════════
    private fun drawLoveLetter(c: Canvas, w: Float, h: Float, cornerR: Float, p: Payload) {
        val sp = TimeSkins.paletteOrNull("love_letter")!!
        val ink = sp.ink
        val ink2 = sp.ink2
        val accent = sp.accent
        val track = sp.track

        // 暖米棉纸底渐变
        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f, 0f, w, h,
                sp.bgStart,
                sp.bgEnd,
                Shader.TileMode.CLAMP,
            )
        }
        c.drawRect(0f, 0f, w, h, bgPaint)

        // 细腻棉纸纤维斜线微纹
        drawSubtlePaperTexture(c, w, h, Color.argb(14, 140, 102, 72))

        // 同心圆角航空红蓝斜纹边框（彻底消除四角厚三角）
        val borderThick = if (p.sizeMode == SIZE_LARGE) 11f else 9f
        drawAirmailBorder(c, w, h, borderThick, cornerR)

        val subLine = p.dhText.ifEmpty {
            if (p.ymdText.isNotEmpty() && p.ymdText.replace(" ", "") != "${p.primaryDays}天") p.ymdText else ""
        }

        when (p.sizeMode) {
            SIZE_SQUARE -> {
                // 邮票邮戳回归右上角信封位（紧凑 0.95 倍，不撞左双头像也不撞中段 4~5 位大数字）
                val stampX = w - (if (p.hideConfigBtn) 108f else 124f)
                drawStampAndPostmark(c, stampX, 46f, 0.95f, showSeal = false, year = extractYear(p.anchorDate))
                // 放大版双头像 + 爱心
                val avSz = 98f
                drawCoupleAvatars(c, 44f, 54f, avSz, 30f, accent, p.avatar1, p.avatar2)
                // 标题
                val titlePaint = makeBoldTextPaint(46f, ink)
                c.drawText(ellipsize(p.title, titlePaint, w - 88f), 44f, 214f, titlePaint)
                // 中段大数字按位数自适应字号，绝不溢出或撞邮票
                val numStr = "${p.primaryDays}"
                val numSize = when {
                    numStr.length <= 2 -> 162f
                    numStr.length == 3 -> 142f
                    numStr.length == 4 -> 118f
                    else -> 96f
                }
                val numPaint = makeDisplayPaint(numSize, ink, p.displayTypeface)
                c.drawText(numStr, 44f, 388f, numPaint)
                val numW = numPaint.measureText(numStr)
                c.drawText("天", 44f + numW + 12f, 382f, makeBoldTextPaint(44f, accent))
                // 底分隔线 + 贴底辅信息
                val lineP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(60, 168, 56, 50)
                    strokeWidth = 2.2f
                }
                c.drawLine(44f, 446f, w - 44f, 446f, lineP)
                if (subLine.isNotEmpty()) {
                    val sp = makeTextPaint(35f, ink2)
                    c.drawText(ellipsize(subLine, sp, w - 88f), 44f, 496f, sp)
                }
                if (p.hasMilestone) {
                    val msTxt = "距 ${p.nextMilestoneTarget} 天剩 ${p.nextMilestoneLeft} 天"
                    val mp = makeBoldTextPaint(33f, accent)
                    c.drawText(ellipsize(msTxt, mp, w - 88f), 44f, 548f, mp)
                } else if (p.targetDate.isNotEmpty()) {
                    c.drawText(p.targetDate, 44f, 548f, makeBoldTextPaint(33f, accent))
                }
            }

            SIZE_WIDE -> {
                // 邮票邮戳+火漆右对齐归位至自然信封右上角（随 28dp 三点图标瘦身，不再悬空留 118px 缝）
                val stampX = w - (if (p.hideConfigBtn) 108f else 128f)
                drawStampAndPostmark(c, stampX, 24f, 1.02f, showSeal = true, year = extractYear(p.anchorDate))
                // 顶行：放大双头像 + 标题 + 流式日期胶囊（紧凑 3×2 宽度下自动将日期收拢到副信息行）
                val avSz = 92f
                var curX = 44f
                curX = drawCoupleAvatars(c, curX, 42f, avSz, 28f, accent, p.avatar1, p.avatar2)
                val dateTxt = p.anchorDate.ifEmpty { p.targetDate }
                val showTopPill = dateTxt.isNotEmpty() && w >= 760f
                val pillW = 190f
                val rightLimit = stampX - 50f
                val titleMaxW = if (showTopPill) {
                    (rightLimit - pillW - 20f - curX - 16f).coerceAtLeast(100f)
                } else {
                    (rightLimit - curX - 16f).coerceAtLeast(110f)
                }
                val titlePaint = makeBoldTextPaint(39f, ink)
                c.drawText(ellipsize(p.title, titlePaint, titleMaxW), curX + 16f, 102f, titlePaint)
                if (showTopPill) {
                    val pillRight = rightLimit - 4f
                    val pillRect = RectF(pillRight - pillW, 64f, pillRight, 114f)
                    val pillBg = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#F2DAD4") }
                    val pillBd = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        style = Paint.Style.STROKE
                        strokeWidth = 2f
                        color = Color.argb(120, 168, 56, 50)
                    }
                    c.drawRoundRect(pillRect, 25f, 25f, pillBg)
                    c.drawRoundRect(pillRect, 25f, 25f, pillBd)
                    drawCenteredText(c, pillRect, dateTxt, makeMonoPaint(23f, accent))
                }
                // 中行：方向词 + 超大数字同行底部对齐（字号随画布宽度与位数自适应）
                val numStr = "${p.primaryDays}"
                val dirP = makeBoldTextPaint(28f, accent)
                c.drawText(p.directionLabel, 44f, 272f, dirP)
                val numX = 44f + dirP.measureText(p.directionLabel) + 12f
                val numSize = when {
                    w < 760f && numStr.length >= 4 -> 96f
                    w < 760f -> 114f
                    numStr.length >= 5 -> 108f
                    else -> 134f
                }
                val numP = makeDisplayPaint(numSize, ink, p.displayTypeface)
                c.drawText(numStr, numX, 276f, numP)
                val unitP = makeBoldTextPaint(33f, accent)
                val unitX = numX + numP.measureText(numStr) + 10f
                c.drawText("天", unitX, 270f, unitP)
                val numEndX = unitX + unitP.measureText("天")
                val midSub = if (!showTopPill && dateTxt.isNotEmpty() && subLine.isNotEmpty()) {
                    "$dateTxt · $subLine"
                } else if (!showTopPill && dateTxt.isNotEmpty()) {
                    dateTxt
                } else {
                    subLine
                }
                if (midSub.isNotEmpty()) {
                    val sp = makeTextPaint(27f, ink2)
                    c.drawText(ellipsize(midSub, sp, (w - 92f).coerceAtLeast(240f)), 44f, 326f, sp)
                }
                // 右侧信笺小便签（仅空间充裕时显示，避免与 4~5 位大数字碰撞）
                val noteLeft = maxOf(w * 0.605f, numEndX + 24f)
                val noteRight = w - 44f
                if ((p.hasMilestone || p.targetDate.isNotEmpty()) && (noteRight - noteLeft) >= 210f) {
                    val noteRect = RectF(noteLeft, 194f, noteRight, 316f)
                    c.drawRoundRect(noteRect, 22f, 22f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(238, 255, 250, 244) })
                    c.drawRoundRect(noteRect, 22f, 22f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        style = Paint.Style.STROKE
                        strokeWidth = 2f
                        color = Color.argb(90, 168, 56, 50)
                    })
                    val topLbl = if (p.hasMilestone) "下个里程碑 · ${p.nextMilestoneTarget}天" else if (p.repeatRule != "none") "下次日期" else "目标日期"
                    val botLbl = if (p.hasMilestone) "还剩 ${p.nextMilestoneLeft} 天" else p.targetDate
                    drawCenteredText(c, RectF(noteRect.left + 8f, noteRect.top + 10f, noteRect.right - 8f, noteRect.top + 56f), topLbl, makeTextPaint(24f, ink2))
                    drawCenteredText(c, RectF(noteRect.left + 8f, noteRect.top + 56f, noteRect.right - 8f, noteRect.bottom - 10f), botLbl, makeBoldTextPaint(32f, accent))
                }
                // 底行：有里程碑画带爱心游标的进度条；无里程碑画信笺虚线 + 起止/农历摘要，消除底部空洞
                if (p.hasMilestone) {
                    val prog = p.nextMilestoneProgress.coerceIn(0f, 1f)
                    val bx0 = 44f
                    val bx1 = w - 44f
                    val by = 366f
                    c.drawRoundRect(RectF(bx0, by, bx1, by + 13f), 7f, 7f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = track })
                    val px = bx0 + (bx1 - bx0) * prog
                    c.drawRoundRect(RectF(bx0, by, px.coerceAtLeast(bx0 + 14f), by + 13f), 7f, 7f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = accent })
                    drawHeart(c, px.coerceIn(bx0 + 12f, bx1 - 12f), by + 6.5f, 24f, accent)
                    val pct = String.format(Locale.US, "%.1f%%", prog * 100f)
                    c.drawText("距 ${p.nextMilestoneTarget} 天 · $pct", 44f, 424f, makeBoldTextPaint(27f, accent))
                    if (p.nextMilestoneDate.isNotEmpty()) {
                        val rt = "${p.nextMilestoneDate} 达成"
                        val rp = makeTextPaint(27f, ink2)
                        c.drawText(rt, w - 44f - rp.measureText(rt), 424f, rp)
                    }
                } else {
                    drawDashedH(c, 44f, w - 44f, 366f, Color.argb(85, 168, 56, 50), 2.2f)
                    val leftFoot = when {
                        p.anchorDate.isNotEmpty() -> "始于 ${p.anchorDate}"
                        p.targetDate.isNotEmpty() -> "目标 ${p.targetDate}"
                        else -> "重要日子 · 认真收藏"
                    }
                    c.drawText(leftFoot, 44f, 418f, makeBoldTextPaint(26f, accent))
                    val rightFoot = p.lunarText.ifEmpty { p.ymdText }
                    if (rightFoot.isNotEmpty()) {
                        val rp = makeTextPaint(26f, ink2)
                        c.drawText(ellipsize(rightFoot, rp, w * 0.45f), w - 44f - rp.measureText(ellipsize(rightFoot, rp, w * 0.45f)), 418f, rp)
                    }
                }
            }

            else -> { // SIZE_LARGE 4×4
                // 邮票+火漆右移归位至右上角自然信封位
                val stampX = w - (if (p.hideConfigBtn) 156f else 184f)
                drawStampAndPostmark(c, stampX, 44f, 1.48f, showSeal = true, year = extractYear(p.anchorDate))
                drawCoupleAvatars(c, 58f, 58f, 124f, 38f, accent, p.avatar1, p.avatar2)
                val titlePaint = makeBoldTextPaint(46f, ink)
                c.drawText(ellipsize(p.title, titlePaint, w - 160f), 58f, 250f, titlePaint)
                val meta = if (p.anchorDate.isNotEmpty()) "始于 ${p.anchorDate}  ·  ${p.directionLabel} ${p.primaryDays} 天" else p.directionLabel
                val metaP = makeTextPaint(28f, ink2)
                c.drawText(ellipsize(meta, metaP, w - 116f), 58f, 298f, metaP)

                val numStr = "${p.primaryDays}"
                val numSize = if (numStr.length >= 5) 156f else 188f
                val numP = makeDisplayPaint(numSize, ink, p.displayTypeface)
                c.drawText(numStr, 58f, 488f, numP)
                val nw = numP.measureText(numStr)
                val unitP = makeBoldTextPaint(46f, accent)
                c.drawText("天", 58f + nw + 14f, 480f, unitP)
                if (subLine.isNotEmpty()) {
                    val subX = 58f + nw + 14f + unitP.measureText("天") + 28f
                    if (subX < w - 220f) {
                        val sp = makeTextPaint(30f, ink2)
                        c.drawText(ellipsize(subLine, sp, w - 58f - subX), subX, 480f, sp)
                    } else {
                        val sp = makeTextPaint(28f, ink2)
                        c.drawText(ellipsize(subLine, sp, w - 116f), 58f, 532f, sp)
                    }
                }

                // 动态里程碑时间轴：围绕当前天数与真实 nextMilestoneTarget 选取 6 个连续节点，彻底与底部便签对齐
                val ty = 586f
                val tx0 = 78f
                val tx1 = w - 78f
                val milestones = buildDynamicMilestones(p.primaryDays, p.nextMilestoneTarget)
                val curFrac = run {
                    var res = 1f
                    if (p.primaryDays <= milestones.first()) {
                        res = 0f
                    } else {
                        for (i in 0 until milestones.lastIndex) {
                            val a = milestones[i]
                            val b = milestones[i + 1]
                            if (p.primaryDays <= b) {
                                val seg = (p.primaryDays - a).toFloat() / (b - a).coerceAtLeast(1).toFloat()
                                res = (i + seg) / milestones.lastIndex.toFloat()
                                break
                            }
                        }
                    }
                    res.coerceIn(0f, 1f)
                }
                c.drawRoundRect(RectF(tx0, ty, tx1, ty + 10f), 5f, 5f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = track })
                val curX = tx0 + (tx1 - tx0) * curFrac
                c.drawRoundRect(RectF(tx0, ty, curX.coerceAtLeast(tx0 + 10f), ty + 10f), 5f, 5f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = accent })
                drawHeart(c, curX, ty + 5f, 28f, accent)
                for ((idx, mVal) in milestones.withIndex()) {
                    val nx = tx0 + (tx1 - tx0) * (idx / (milestones.size - 1f))
                    val done = p.primaryDays >= mVal
                    c.drawCircle(nx, ty + 5f, 10f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = if (done) accent else Color.parseColor("#BC968C") })
                    c.drawCircle(nx, ty + 5f, 10f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        style = Paint.Style.STROKE
                        strokeWidth = 3f
                        color = Color.parseColor("#FDF8EF")
                    })
                    val lbl = if (mVal == 0) "起点" else "${mVal}天"
                    drawCenteredText(c, RectF(nx - 62f, ty + 24f, nx + 62f, ty + 62f), lbl, if (done) makeBoldTextPaint(25f, accent) else makeTextPaint(25f, ink2))
                }

                // 底部微倾信笺小便签
                c.save()
                c.rotate(-0.8f, w / 2f, 756f)
                val noteRect = RectF(58f, 678f, w - 58f, 836f)
                c.drawRoundRect(noteRect, 26f, 26f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(244, 255, 252, 246) })
                c.drawRoundRect(noteRect, 26f, 26f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE
                    strokeWidth = 2.2f
                    color = Color.argb(72, 168, 56, 50)
                })
                val lnP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(34, 168, 56, 50); strokeWidth = 1.6f }
                c.drawLine(noteRect.left + 36f, noteRect.top + 66f, noteRect.right - 36f, noteRect.top + 66f, lnP)
                c.drawLine(noteRect.left + 36f, noteRect.top + 118f, noteRect.right - 36f, noteRect.top + 118f, lnP)
                val headTxt = if (p.hasMilestone) "下个纪念日 · ${p.nextMilestoneTarget} 天" else "致我们 · 重要日子"
                c.drawText(headTxt, noteRect.left + 38f, noteRect.top + 49f, makeBoldTextPaint(28f, accent))
                if (p.hasMilestone) {
                    val lt = "还剩 ${p.nextMilestoneLeft} 天"
                    val lp = makeBoldTextPaint(28f, accent)
                    c.drawText(lt, noteRect.right - 38f - lp.measureText(lt), noteRect.top + 49f, lp)
                    val dt = if (p.nextMilestoneDate.isNotEmpty()) "预计达成日：${p.nextMilestoneDate}" else "每一天都值得被认真收藏"
                    c.drawText(dt, noteRect.left + 38f, noteRect.top + 104f, makeTextPaint(26f, ink))
                } else {
                    val dt = if (p.targetDate.isNotEmpty()) "目标日：${p.targetDate} ${p.lunarText}".trim() else "每一天都值得被认真收藏"
                    c.drawText(dt, noteRect.left + 38f, noteRect.top + 104f, makeTextPaint(26f, ink))
                }
                c.restore()
            }
        }
    }

    /** 围绕当前天数与真实下一个里程碑生成连续 6 节点窗口，兼容 >3000 / >10000 天场景。 */
    private fun buildDynamicMilestones(primaryDays: Int, nextTarget: Int): List<Int> {
        val base = sortedSetOf(0, 100, 200, 300, 520, 600, 1000, 1314, 2000, 3000, 5000, 10000)
        if (nextTarget > 0) base.add(nextTarget)
        val list = base.toMutableList()
        while (list.last() < primaryDays + 1000 || list.last() < nextTarget) {
            list.add(((list.last() / 1000) + 1) * 1000)
        }
        val anchorIdx = list.indexOfFirst { it > primaryDays }.let { if (it < 0) list.lastIndex else it }
        val start = (anchorIdx - 4).coerceIn(0, (list.size - 6).coerceAtLeast(0))
        return list.subList(start, min(start + 6, list.size))
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // 2. 相恋时光 · 黑胶情歌（love_vinyl）
    // ═══════════════════════════════════════════════════════════════════════════
    private fun drawLoveVinyl(c: Canvas, w: Float, h: Float, p: Payload) {
        val sp = TimeSkins.paletteOrNull("love_vinyl")!!
        val cream = sp.ink
        val roseSoft = sp.accent
        val muted = sp.ink2
        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(0f, 0f, w, h, sp.bgStart, sp.bgEnd, Shader.TileMode.CLAMP)
        }
        c.drawRect(0f, 0f, w, h, bgPaint)
        drawSubtlePaperTexture(c, w, h, Color.argb(10, 255, 224, 210))

        val prog = p.nextMilestoneProgress.coerceIn(0f, 1f)

        when (p.sizeMode) {
            SIZE_SQUARE -> {
                val discR = min(138f, w * 0.24f)
                drawVinylDisc(c, w / 2f, 212f, discR, p.avatar1, p.avatar2, roseSoft)
                val titleStr = "${p.title} · ${p.primaryDays} 天"
                val tp = makeBoldTextPaint(42f, cream)
                drawCenteredText(c, RectF(36f, 380f, w - 36f, 438f), ellipsize(titleStr, tp, w - 72f), tp)
                if (p.hasMilestone) {
                    drawPlayerBar(c, 54f, w - 54f, 474f, 11f, prog, roseSoft, Color.argb(65, 255, 255, 255))
                    c.drawText(String.format(Locale.US, "%.1f%%", prog * 100f), 54f, 534f, makeMonoPaint(32f, roseSoft))
                    val rightStr = "剩 ${p.nextMilestoneLeft} 天"
                    val rp = makeTextPaint(30f, muted)
                    c.drawText(rightStr, w - 54f - rp.measureText(rightStr), 534f, rp)
                } else {
                    drawIdlePlayerTrack(c, 54f, w - 54f, 476f, roseSoft, Color.argb(58, 255, 255, 255))
                    c.drawText(p.directionLabel, 54f, 534f, makeBoldTextPaint(30f, roseSoft))
                    if (p.anchorDate.isNotEmpty()) {
                        val rp = makeMonoPaint(28f, muted)
                        c.drawText(p.anchorDate, w - 54f - rp.measureText(p.anchorDate), 534f, rp)
                    }
                }
            }

            SIZE_WIDE -> {
                val discR = min(152f, w * 0.168f)
                val discCx = 46f + discR
                drawVinylDisc(c, discCx, h / 2f - 4f, discR, p.avatar1, p.avatar2, roseSoft)
                val rx = discCx + discR + (if (w < 780f) 30f else 48f)
                val rightPad = if (p.hideConfigBtn) 48f else 74f
                // 主标题放大突出，副标签降为次级小粉字
                val titleP = makeBoldTextPaint(if (w < 780f) 32f else 36f, cream)
                c.drawText(ellipsize(p.title, titleP, w - rx - rightPad), rx, 92f, titleP)
                val subTopP = makeTextPaint(23f, roseSoft)
                val subTag = if (p.hasMilestone) "单曲循环中" else "${p.directionLabel} · 单曲循环"
                c.drawText(ellipsize(subTag, subTopP, w - rx - 48f), rx, 128f, subTopP)

                val numStr = "${p.primaryDays}"
                val numSize = when {
                    w < 780f && numStr.length >= 4 -> 100f
                    w < 780f -> 118f
                    numStr.length <= 3 -> 146f
                    numStr.length == 4 -> 124f
                    else -> 102f
                }
                val numP = makeDisplayPaint(numSize, cream, p.displayTypeface)
                c.drawText(numStr, rx, 260f, numP)
                c.drawText("天", rx + numP.measureText(numStr) + 12f, 252f, makeBoldTextPaint(34f, roseSoft))
                val subStr = if (p.hasMilestone) "距 ${p.nextMilestoneTarget} 天还剩 ${p.nextMilestoneLeft} 天" else p.ymdText.ifEmpty { p.anchorDate }
                val sp = makeTextPaint(26f, muted)
                c.drawText(ellipsize(subStr, sp, w - rx - 48f), rx, 310f, sp)
                if (p.hasMilestone) {
                    drawPlayerBar(c, rx, w - 50f, 358f, 11f, prog, roseSoft, Color.argb(65, 255, 255, 255))
                    val leftLbl = "${p.primaryDays}d"
                    val rightLbl = "${p.nextMilestoneTarget}d"
                    c.drawText(leftLbl, rx, 412f, makeMonoPaint(26f, muted))
                    val rp = makeMonoPaint(26f, muted)
                    c.drawText(rightLbl, w - 50f - rp.measureText(rightLbl), 412f, rp)
                } else {
                    drawIdlePlayerTrack(c, rx, w - 50f, 360f, roseSoft, Color.argb(58, 255, 255, 255))
                    c.drawText(p.anchorDate.ifEmpty { p.directionLabel }, rx, 412f, makeMonoPaint(26f, muted))
                    val rp = makeMonoPaint(26f, roseSoft)
                    c.drawText("∞", w - 50f - rp.measureText("∞"), 412f, rp)
                }
            }

            else -> { // SIZE_LARGE 4×4
                drawVinylDisc(c, w / 2f, 296f, 206f, p.avatar1, p.avatar2, roseSoft)
                val tp = makeBoldTextPaint(44f, cream)
                drawCenteredText(c, RectF(60f, 534f, w - 60f, 592f), ellipsize(p.title, tp, w - 120f), tp)
                val bigP = makeDisplayPaint(132f, cream, p.displayTypeface)
                val ns = "${p.primaryDays} 天"
                drawCenteredText(c, RectF(60f, 598f, w - 60f, 704f), ns, bigP)
                if (p.hasMilestone) {
                    drawPlayerBar(c, 82f, w - 82f, 738f, 12f, prog, roseSoft, Color.argb(65, 255, 255, 255))
                    c.drawText("已爱 ${p.primaryDays} 天", 82f, 798f, makeMonoPaint(28f, roseSoft))
                    val rightT = "距 ${p.nextMilestoneTarget} 天剩 ${p.nextMilestoneLeft} 天"
                    val rp = makeTextPaint(28f, muted)
                    c.drawText(rightT, w - 82f - rp.measureText(rightT), 798f, rp)
                } else {
                    drawIdlePlayerTrack(c, 82f, w - 82f, 740f, roseSoft, Color.argb(58, 255, 255, 255))
                    c.drawText(p.anchorDate.ifEmpty { "时光记录" }, 82f, 798f, makeMonoPaint(28f, roseSoft))
                    val rp = makeTextPaint(28f, muted)
                    c.drawText(p.directionLabel, w - 82f - rp.measureText(p.directionLabel), 798f, rp)
                }
                if (p.nextMilestoneDate.isNotEmpty()) {
                    drawCenteredText(c, RectF(82f, 824f, w - 82f, 864f), "预计达成：${p.nextMilestoneDate}", makeTextPaint(26f, muted))
                }
            }
        }
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // 3. 手帐倒数 · 复古撕页日历（journal_calendar）
    // ═══════════════════════════════════════════════════════════════════════════
    private fun drawJournalCalendar(c: Canvas, w: Float, h: Float, p: Payload) {
        val sp = TimeSkins.paletteOrNull("journal_calendar")!!
        val red = sp.accent
        val redDark = Color.parseColor("#922822")
        val ink = sp.ink
        val ink2 = sp.ink2

        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(0f, 0f, 0f, h, sp.bgStart, sp.bgEnd, Shader.TileMode.CLAMP)
        }
        c.drawRect(0f, 0f, w, h, bgPaint)
        drawSubtlePaperTexture(c, w, h, Color.argb(10, 120, 96, 72))

        val targetCal = parseDateToCalendar(p.targetDate.ifEmpty { p.anchorDate })
        val ymHeader = "${targetCal.get(Calendar.YEAR)}年${targetCal.get(Calendar.MONTH) + 1}月"
        val dayStr = "${p.primaryDays}"

        when (p.sizeMode) {
            SIZE_SQUARE -> {
                // 朱红装订顶带 + 严格居中对称的双活页金属环
                c.drawRect(0f, 0f, w, 142f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = red })
                c.drawLine(0f, 142f, w, 142f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = redDark; strokeWidth = 4f })
                drawBinderRings(c, listOf(w * 0.25f, w * 0.75f), 20f, 50f, 22f)
                drawCenteredText(c, RectF(0f, 78f, w, 134f), "$ymHeader · ${p.directionLabel}", makeBoldTextPaint(34f, Color.parseColor("#FFF2EE")))

                // 按位数自适应字号 + 真实测量单位宽度实现像素级居中
                val numSize = when {
                    dayStr.length <= 2 -> 212f
                    dayStr.length == 3 -> 184f
                    dayStr.length == 4 -> 152f
                    else -> 124f
                }
                val numP = makeDisplayPaint(numSize, ink, p.displayTypeface)
                val unitP = makeBoldTextPaint(50f, red)
                val nw = numP.measureText(dayStr)
                val unitW = unitP.measureText("天")
                val numX = (w - nw - 10f - unitW) / 2f
                c.drawText(dayStr, numX, 382f, numP)
                c.drawText("天", numX + nw + 10f, 374f, unitP)

                drawDashedH(c, 48f, w - 48f, 430f, Color.argb(92, 184, 59, 50), 2.5f)
                val tp = makeBoldTextPaint(44f, ink)
                drawCenteredText(c, RectF(32f, 444f, w - 32f, 504f), ellipsize(p.title, tp, w - 64f), tp)
                val dateLbl = p.targetDate.ifEmpty { p.anchorDate }
                drawCenteredText(c, RectF(32f, 504f, w - 32f, 554f), dateLbl, makeTextPaint(32f, ink2))
                drawSheetLayers(c, w, h)
            }

            SIZE_WIDE -> {
                // 左侧独立撕页小日历块（按画布总宽自适应，数字严格限宽防止 4~5 位溢出框线）
                val blkRight = (w * 0.365f).coerceIn(248f, 360f)
                val blk = RectF(44f, 46f, blkRight, h - 50f)
                val blkW = blk.width()
                c.drawRoundRect(RectF(blk.left + 6f, blk.top + 8f, blk.right + 6f, blk.bottom + 8f), 32f, 32f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(38, 120, 96, 72) })
                c.drawRoundRect(blk, 32f, 32f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#FFFFFC") })
                c.drawRoundRect(blk, 32f, 32f, Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 2.5f; color = Color.parseColor("#DACEBE") })
                c.save()
                val blkTopPath = Path().apply { addRoundRect(RectF(blk.left, blk.top, blk.right, blk.top + 98f), floatArrayOf(32f, 32f, 32f, 32f, 0f, 0f, 0f, 0f), Path.Direction.CW) }
                c.clipPath(blkTopPath)
                c.drawRect(blk.left, blk.top, blk.right, blk.top + 98f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = red })
                c.restore()
                drawBinderRings(c, listOf(blk.left + blkW * 0.24f, blk.right - blkW * 0.24f), blk.top + 14f, 30f, 15f)
                val monShort = targetCal.getDisplayName(Calendar.MONTH, Calendar.SHORT, Locale.US)?.uppercase(Locale.US) ?: "JAN"
                drawCenteredText(c, RectF(blk.left + 8f, blk.top + 48f, blk.right - 8f, blk.top + 94f), "$monShort · ${p.directionLabel}", makeBoldTextPaint(23f, Color.parseColor("#FFF0EC")))
                val baseNumSize = when {
                    dayStr.length <= 2 -> 168f
                    dayStr.length == 3 -> 142f
                    dayStr.length == 4 -> 114f
                    else -> 92f
                }
                val numP = makeDisplayPaint(baseNumSize, ink, p.displayTypeface)
                val maxNumW = blkW - 34f
                val measuredNw = numP.measureText(dayStr)
                if (measuredNw > maxNumW && measuredNw > 0f) {
                    numP.textSize = baseNumSize * (maxNumW / measuredNw)
                }
                drawCenteredText(c, RectF(blk.left + 12f, blk.top + 114f, blk.right - 12f, blk.bottom - 58f), dayStr, numP)
                drawCenteredText(c, RectF(blk.left, blk.bottom - 58f, blk.right, blk.bottom - 18f), "DAYS", makeMonoPaint(24f, red))

                // 右侧宽阔事件与农历信息（随 28dp 三点图标瘦身，右留白收为 68px / 隐藏时 44px）
                val rx = blkRight + (if (w < 780f) 34f else 52f)
                val rightPad = if (p.hideConfigBtn) 44f else 68f
                c.drawText("$ymHeader · 重要倒数", rx, 102f, makeBoldTextPaint(27f, red))
                val tPaint = makeBoldTextPaint(if (w < 780f) 44f else 50f, ink)
                c.drawText(ellipsize(p.title, tPaint, w - rx - rightPad), rx, 184f, tPaint)
                c.drawLine(rx, 222f, w - 48f, 222f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(60, 184, 59, 50); strokeWidth = 2.4f })
                val sealSize = if (w < 780f) 88f else 106f
                val seal = RectF(w - 52f - sealSize, h - 56f - sealSize, w - 52f, h - 56f)
                val dt = p.targetDate.ifEmpty { p.anchorDate }
                val dtPaint = makeTextPaint(28f, ink)
                c.drawText(ellipsize("目标日期  $dt", dtPaint, seal.left - rx - 14f), rx, 286f, dtPaint)
                val subTxt = when {
                    p.lunarText.isNotEmpty() -> "农历参考  ${p.lunarText}"
                    p.ymdText.isNotEmpty() && p.ymdText.replace(" ", "") != "${p.primaryDays}天" -> "时间跨度  ${p.ymdText}"
                    else -> ""
                }
                if (subTxt.isNotEmpty()) {
                    val subP = makeTextPaint(26f, ink2)
                    c.drawText(ellipsize(subTxt, subP, seal.left - rx - 14f), rx, 344f, subP)
                }
                // 右下朱红线性方印章
                c.drawRoundRect(seal, 18f, 18f, Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 4f; color = red })
                val sealFont = if (w < 780f) 22f else 26f
                drawCenteredText(c, RectF(seal.left, seal.top + 8f, seal.right, seal.centerY() + 2f), "岁岁", makeBoldTextPaint(sealFont, red))
                drawCenteredText(c, RectF(seal.left, seal.centerY() - 2f, seal.right, seal.bottom - 8f), "平安", makeBoldTextPaint(sealFont, red))
                drawSheetLayers(c, w, h)
            }

            else -> { // SIZE_LARGE 4×4（内嵌真实当月高亮迷你月历）
                c.drawRect(0f, 0f, w, 134f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = red })
                c.drawLine(0f, 134f, w, 134f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = redDark; strokeWidth = 4f })
                // 严格对称三金属装订环
                drawBinderRings(c, listOf(w * 0.22f, w * 0.50f, w * 0.78f), 18f, 44f, 20f)
                c.drawText(ymHeader, 58f, 108f, makeBoldTextPaint(32f, Color.parseColor("#FFF4F0")))
                if (p.lunarText.isNotEmpty()) {
                    val lp = makeTextPaint(26f, Color.parseColor("#FFE4DC"))
                    val rightLimit = w - (if (p.hideConfigBtn) 58f else 92f)
                    val clipped = ellipsize(p.lunarText, lp, 380f)
                    c.drawText(clipped, rightLimit - lp.measureText(clipped), 106f, lp)
                }
                // 上半事件与大字
                val tp = makeBoldTextPaint(48f, ink)
                c.drawText(ellipsize(p.title, tp, 500f), 58f, 232f, tp)
                c.drawText("${p.directionLabel}  ·  ${p.targetDate.ifEmpty { p.anchorDate }}", 58f, 288f, makeTextPaint(28f, ink2))
                val numSize = if (dayStr.length >= 5) 128f else 158f
                val numP = makeDisplayPaint(numSize, ink, p.displayTypeface)
                val nw = numP.measureText(dayStr)
                c.drawText(dayStr, w - 126f - nw, 290f, numP)
                c.drawText("天", w - 110f, 284f, makeBoldTextPaint(40f, red))
                drawDashedH(c, 58f, w - 58f, 336f, Color.argb(85, 184, 59, 50), 2.5f)

                // 迷你月历网格（按实际 5/6 周行数动态调节行高，永不触底）
                val gx0 = 64f
                val gy0 = 374f
                val cellW = (w - 128f) / 7f
                val firstCal = (targetCal.clone() as Calendar).apply { set(Calendar.DAY_OF_MONTH, 1) }
                val firstDayOffset = (firstCal.get(Calendar.DAY_OF_WEEK) + 5) % 7 // 周一=0 .. 周日=6
                val daysInMonth = firstCal.getActualMaximum(Calendar.DAY_OF_MONTH)
                val totalRows = ceil((firstDayOffset + daysInMonth) / 7.0).toInt()
                val cellH = if (totalRows >= 6) 62f else 68f
                val weeks = listOf("一", "二", "三", "四", "五", "六", "日")
                weeks.forEachIndexed { idx, wd ->
                    drawCenteredText(
                        c,
                        RectF(gx0 + idx * cellW, gy0, gx0 + (idx + 1) * cellW, gy0 + 46f),
                        wd,
                        makeBoldTextPaint(25f, if (idx >= 5) red else ink2),
                    )
                }
                val highlightDay = targetCal.get(Calendar.DAY_OF_MONTH)
                for (day in 1..daysInMonth) {
                    val idx = firstDayOffset + day - 1
                    val row = idx / 7
                    val col = idx % 7
                    val cellRect = RectF(gx0 + col * cellW, gy0 + 56f + row * cellH, gx0 + (col + 1) * cellW, gy0 + 56f + (row + 1) * cellH)
                    if (day == highlightDay) {
                        c.drawCircle(cellRect.centerX(), cellRect.centerY(), if (totalRows >= 6) 27f else 29f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = red })
                        drawCenteredText(c, cellRect, "$day", makeBoldTextPaint(29f, Color.WHITE))
                    } else {
                        drawCenteredText(c, cellRect, "$day", makeTextPaint(28f, if (col >= 5) red else ink))
                    }
                }
                drawSheetLayers(c, w, h)
            }
        }
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // 4. 里程碑进度 · 机械里程表（milestone_odometer）
    // ═══════════════════════════════════════════════════════════════════════════
    private fun drawMilestoneOdometer(c: Canvas, w: Float, h: Float, p: Payload) {
        val sp = TimeSkins.paletteOrNull("milestone_odometer")!!
        val amber = sp.accent
        val cream = sp.ink
        val muted = sp.ink2

        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(0f, 0f, w, h, sp.bgStart, sp.bgEnd, Shader.TileMode.CLAMP)
        }
        c.drawRect(0f, 0f, w, h, bgPaint)
        drawSubtlePaperTexture(c, w, h, Color.argb(9, 255, 240, 220))

        // 精密外内双金属框线与四角铆钉
        c.drawRoundRect(RectF(14f, 14f, w - 14f, h - 14f), 44f, 44f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = 2.2f; color = Color.argb(72, 180, 160, 140)
        })
        val rivetR = if (p.sizeMode == SIZE_LARGE) 7f else 5.5f
        val inset = if (p.sizeMode == SIZE_LARGE) 38f else 32f
        val rivetPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#5C5248") }
        c.drawCircle(inset, inset, rivetR, rivetPaint)
        c.drawCircle(w - inset, inset, rivetR, rivetPaint)
        c.drawCircle(inset, h - inset, rivetR, rivetPaint)
        c.drawCircle(w - inset, h - inset, rivetR, rivetPaint)

        val ratio = p.progressRatio.coerceIn(0f, 1f)
        val pctText = String.format(Locale.US, "%.1f%%", ratio * 100f)
        val digits = p.primaryDays.coerceAtLeast(0).toString().padStart(if (p.primaryDays < 100) 2 else if (p.primaryDays < 1000) 3 else 4, '0').takeLast(6)

        when (p.sizeMode) {
            SIZE_SQUARE -> {
                // 标题与百分比胶囊顶部左右平衡对齐（右侧紧贴 28dp 三点图标，不再左倾堆积）
                val pillW = 128f
                val pillRight = w - (if (p.hideConfigBtn) 44f else 84f)
                val pillR = RectF(pillRight - pillW, 50f, pillRight, 94f)
                val tp = makeBoldTextPaint(40f, cream)
                c.drawText(ellipsize(p.title, tp, pillR.left - 58f), 46f, 86f, tp)
                c.drawRoundRect(pillR, 22f, 22f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(48, 229, 154, 75) })
                drawCenteredText(c, pillR, pctText, makeMonoPaint(26f, amber))

                // 环形精密刻度表盘
                val cx = w / 2f
                val cy = 330f
                val rr = min(158f, w * 0.27f)
                val totalTicks = 48
                for (i in 0 until totalTicks) {
                    val deg = -220f + i * (260f / (totalTicks - 1))
                    val rad = Math.toRadians(deg.toDouble())
                    val major = i % 6 == 0
                    val rIn = rr - (if (major) 22f else 13f)
                    val active = (i.toFloat() / (totalTicks - 1)) <= ratio
                    val tickP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        color = if (active) amber else Color.argb(175, 86, 78, 70)
                        strokeWidth = if (major) 5.5f else 3f
                        strokeCap = Paint.Cap.ROUND
                    }
                    c.drawLine(
                        (cx + cos(rad) * rIn).toFloat(),
                        (cy + sin(rad) * rIn).toFloat(),
                        (cx + cos(rad) * rr).toFloat(),
                        (cy + sin(rad) * rr).toFloat(),
                        tickP,
                    )
                }
                // 表盘居中直立等宽翻页滚轮数字
                val boxW = if (digits.length <= 3) 60f else 48f
                val gap = 7f
                val totalW = digits.length * boxW + (digits.length - 1) * gap
                drawOdometerDigits(c, cx - totalW / 2f, cy - 38f, digits, boxW, 82f, gap, 56f)
                // 修复「还剩天 / 已经天 / 就是今天天」文案 Bug
                val subDir = if (p.directionLabel == "就是今天") "就是今天" else "${p.directionLabel} · 天"
                drawCenteredText(c, RectF(cx - 120f, cy + 58f, cx + 120f, cy + 98f), subDir, makeTextPaint(30f, muted))
                if (p.targetDate.isNotEmpty()) {
                    drawCenteredText(c, RectF(36f, 504f, w - 36f, 556f), "达成 ${p.targetDate}", makeTextPaint(31f, muted))
                }
            }

            SIZE_WIDE -> {
                // 百分比胶囊右对齐归位，消除右侧 144px 悬空洞
                val pillW = if (w < 780f) 216f else 242f
                val pillRight = w - (if (p.hideConfigBtn) 48f else 78f)
                val pillR = RectF(pillRight - pillW, 46f, pillRight, 98f)
                val tp = makeBoldTextPaint(if (w < 780f) 38f else 42f, cream)
                c.drawText(ellipsize(p.title, tp, pillR.left - 66f), 50f, 86f, tp)
                c.drawRoundRect(pillR, 26f, 26f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(48, 229, 154, 75) })
                c.drawRoundRect(pillR, 26f, 26f, Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 2f; color = Color.argb(120, 229, 154, 75) })
                drawCenteredText(c, pillR, "已完成 $pctText", makeBoldTextPaint(25f, amber))

                c.drawText(p.directionLabel, 50f, 154f, makeBoldTextPaint(28f, amber))
                val plateW = if (w < 780f) 210f else 330f
                val plate = RectF(w - 48f - plateW, 174f, w - 48f, 300f)
                val maxDigitsAreaW = (plate.left - 50f - 66f).coerceAtLeast(180f)
                val gap = if (w < 780f) 7f else 10f
                val rawBoxW = if (digits.length <= 4) 86f else if (digits.length == 5) 72f else 60f
                val boxW = min(rawBoxW, (maxDigitsAreaW - gap * (digits.length - 1)) / digits.length)
                val fontPx = (boxW * 1.06f).coerceIn(50f, 92f)
                val dEndX = drawOdometerDigits(c, 50f, 174f, digits, boxW, 126f, gap, fontPx)
                c.drawText("天", dEndX + 12f, 286f, makeBoldTextPaint(34f, amber))

                // 右侧铭牌框
                c.drawRoundRect(plate, 24f, 24f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(18, 255, 255, 255) })
                c.drawRoundRect(plate, 24f, 24f, Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 2f; color = Color.argb(120, 128, 114, 100) })
                c.drawText(ellipsize("已走 ${p.milestoneElapsedDays} 天", makeBoldTextPaint(if (w < 780f) 27f else 31f, cream), plate.width() - 40f), plate.left + 22f, plate.top + 54f, makeBoldTextPaint(if (w < 780f) 27f else 31f, cream))
                val totStr = if (p.milestoneTargetDays > 0) "总目标 ${p.milestoneTargetDays} 天" else "自动阶梯目标"
                c.drawText(ellipsize(totStr, makeTextPaint(if (w < 780f) 23f else 26f, muted), plate.width() - 40f), plate.left + 22f, plate.top + 98f, makeTextPaint(if (w < 780f) 23f else 26f, muted))

                // 游标刻度进度槽
                drawRulerProgress(c, 50f, w - 50f, 344f, 34f, ratio, amber)
                c.drawText(p.anchorDate, 50f, 422f, makeMonoPaint(26f, muted))
                if (p.targetDate.isNotEmpty()) {
                    val tp2 = makeMonoPaint(26f, muted)
                    c.drawText(p.targetDate, w - 50f - tp2.measureText(p.targetDate), 422f, tp2)
                }
            }

            else -> { // SIZE_LARGE 4×4（精确 20×5 = 100 格灯阵）
                val pillW = 244f
                val pillRight = w - (if (p.hideConfigBtn) 60f else 94f)
                val pillR = RectF(pillRight - pillW, 64f, pillRight, 120f)
                c.drawText(ellipsize(p.title, makeBoldTextPaint(48f, cream), pillR.left - 78f), 60f, 100f, makeBoldTextPaint(48f, cream))
                val totSub = if (p.milestoneTargetDays > 0) "总程 ${p.milestoneTargetDays} 天  ·  已走 ${p.milestoneElapsedDays} 天" else "已走 ${p.milestoneElapsedDays} 天"
                c.drawText(totSub, 60f, 146f, makeTextPaint(27f, muted))
                c.drawRoundRect(pillR, 28f, 28f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(48, 229, 154, 75) })
                c.drawRoundRect(pillR, 28f, 28f, Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 2f; color = Color.argb(120, 229, 154, 75) })
                drawCenteredText(c, pillR, "已完成 $pctText", makeBoldTextPaint(27f, amber))

                // 方向词置翻页格上方，右侧仅展示「天」（彻底修复「还剩天 / 已经天 / 就是今天天」）
                c.drawText(p.directionLabel, 60f, 182f, makeBoldTextPaint(27f, amber))
                val boxW = if (digits.length <= 4) 114f else 90f
                val gap = 14f
                val dEndX = drawOdometerDigits(c, 60f, 196f, digits, boxW, 146f, gap, if (digits.length <= 4) 108f else 88f)
                c.drawText("天", dEndX + 18f, 326f, makeBoldTextPaint(42f, amber))

                // 双层精密游标卡尺
                drawRulerProgress(c, 60f, w - 60f, 384f, 38f, ratio, amber)

                // 精确 20×5 = 100 格灯阵（每格 = 总程 1%）
                c.drawText("进度灯阵  (1 格 = 1%，共 100 格)", 60f, 466f, makeTextPaint(26f, muted))
                val litCount = (ratio * 100f).toInt().coerceIn(0, 100)
                val cols = 20
                val rows = 5
                val gapM = 9f
                val gridX0 = 60f
                val gridY0 = 492f
                val cellW = (w - 120f - gapM * (cols - 1)) / cols
                val cellH = 44f
                for (idx in 0 until (cols * rows)) {
                    val r = idx / cols
                    val col = idx % cols
                    val rx = gridX0 + col * (cellW + gapM)
                    val ry = gridY0 + r * (cellH + gapM)
                    val cellColor = when {
                        idx < litCount -> amber
                        idx == litCount && litCount < 100 -> Color.parseColor("#FFD48A")
                        else -> Color.argb(210, 64, 56, 48)
                    }
                    c.drawRoundRect(RectF(rx, ry, rx + cellW, ry + cellH), 8f, 8f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = cellColor })
                }

                c.drawLine(60f, 782f, w - 60f, 782f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(80, 128, 114, 100); strokeWidth = 1.6f })
                c.drawText("起点 ${p.anchorDate}", 60f, 834f, makeMonoPaint(27f, muted))
                if (p.targetDate.isNotEmpty()) {
                    val endTxt = "达成 ${p.targetDate}"
                    val ep = makeMonoPaint(27f, amber)
                    c.drawText(endTxt, w - 60f - ep.measureText(endTxt), 834f, ep)
                }
            }
        }
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // 共享高精度绘图原语
    // ═══════════════════════════════════════════════════════════════════════════

    private fun drawSubtlePaperTexture(c: Canvas, w: Float, h: Float, color: Int) {
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color; strokeWidth = 1f }
        var x = -h
        while (x < w + h) {
            c.drawLine(x, 0f, x + h * 0.55f, h, p)
            x += 18f
        }
    }

    /** 同心圆角航空红蓝斜纹边框：外框与内洞使用同心圆角，消除四角突兀厚三角。 */
    private fun drawAirmailBorder(c: Canvas, w: Float, h: Float, thick: Float, cornerR: Float) {
        val red = Color.argb(180, 196, 86, 78)
        val blue = Color.argb(180, 88, 126, 164)
        c.save()
        val innerR = (cornerR - thick).coerceAtLeast(8f)
        val borderPath = Path().apply {
            fillType = Path.FillType.EVEN_ODD
            addRoundRect(RectF(0f, 0f, w, h), cornerR, cornerR, Path.Direction.CW)
            addRoundRect(RectF(thick, thick, w - thick, h - thick), innerR, innerR, Path.Direction.CW)
        }
        c.clipPath(borderPath)
        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        var x = -h
        var i = 0
        val step = 34f
        val span = 15f
        while (x < w + h) {
            p.color = if (i % 2 == 0) red else blue
            val stripe = Path().apply {
                moveTo(x, 0f)
                lineTo(x + span, 0f)
                lineTo(x + span - h, h)
                lineTo(x - h, h)
                close()
            }
            c.drawPath(stripe, p)
            x += step
            i++
        }
        c.restore()
    }

    private fun drawStampAndPostmark(c: Canvas, x: Float, y: Float, scale: Float, showSeal: Boolean, year: String) {
        val sw = 62f * scale
        val sh = 74f * scale
        c.save()
        c.translate(x + sw / 2f, y + sh / 2f)
        c.rotate(-5f)
        val sr = RectF(-sw / 2f, -sh / 2f, sw / 2f, sh / 2f)
        c.drawRect(sr, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#FFFBF4") })
        c.drawRect(sr, Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 2f; color = Color.argb(90, 176, 72, 66) })
        val inner = RectF(sr.left + 7f * scale, sr.top + 7f * scale, sr.right - 7f * scale, sr.bottom - 7f * scale)
        c.drawRect(inner, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#F7E0DD") })
        c.drawRect(inner, Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 1.6f; color = Color.argb(175, 176, 72, 66) })
        drawHeart(c, 0f, -6f * scale, 24f * scale, Color.argb(225, 176, 62, 56))
        drawCenteredText(c, RectF(inner.left, 10f * scale, inner.right, inner.bottom), "520", makeMonoPaint(11f * scale, Color.argb(220, 150, 52, 48)))
        c.restore()

        // 叠压圆形邮戳
        val pmCx = x - 8f * scale
        val pmCy = y + 36f * scale
        val r1 = 32f * scale
        val r2 = 24f * scale
        val pmInk = Color.argb(115, 158, 56, 52)
        c.save()
        c.translate(pmCx, pmCy)
        c.rotate(14f)
        c.drawCircle(0f, 0f, r1, Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 2.2f * scale; color = pmInk })
        c.drawCircle(0f, 0f, r2, Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 1.3f * scale; color = pmInk })
        c.drawLine(-r2, -7f * scale, r2, -7f * scale, Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeWidth = 1.2f * scale; color = pmInk })
        c.drawLine(-r2, 7f * scale, r2, 7f * scale, Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeWidth = 1.2f * scale; color = pmInk })
        drawCenteredText(c, RectF(-r2, -7f * scale, r2, 7f * scale), "LOVE·$year", makeMonoPaint(7.2f * scale, pmInk))
        c.restore()

        if (showSeal) {
            val sx = x + 30f * scale
            val sy = y + 58f * scale
            val rad = 22f * scale
            c.drawCircle(sx - 2f, sy + 4f, rad, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(65, 90, 26, 22) })
            c.drawCircle(sx, sy, rad, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#A6302C") })
            c.drawCircle(sx, sy, rad * 0.78f, Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 2f; color = Color.argb(195, 228, 138, 126) })
            drawHeart(c, sx, sy + 1f, rad * 0.85f, Color.argb(235, 255, 228, 220))
        }
    }

    private fun drawCoupleAvatars(
        c: Canvas,
        startX: Float,
        y: Float,
        size: Float,
        heartSize: Float,
        heartColor: Int,
        av1: Bitmap?,
        av2: Bitmap?,
    ): Float {
        var curX = startX
        if (av1 != null) {
            drawCircleBitmap(c, av1, curX, y, size)
            curX += size
        }
        if (av1 != null && av2 != null) {
            drawHeart(c, curX + heartSize * 0.75f, y + size / 2f, heartSize, heartColor)
            curX += heartSize * 1.5f
        }
        if (av2 != null) {
            drawCircleBitmap(c, av2, curX, y, size)
            curX += size
        }
        if (av1 == null && av2 == null) {
            drawHeart(c, curX + size * 0.35f, y + size / 2f, size * 0.65f, heartColor)
            curX += size * 0.7f
        }
        return curX
    }

    private fun drawCircleBitmap(c: Canvas, bmp: Bitmap, x: Float, y: Float, size: Float) {
        val dst = RectF(x, y, x + size, y + size)
        c.drawCircle(dst.centerX(), dst.centerY(), size / 2f + 2.5f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#FFFCF6") })
        c.save()
        val path = Path().apply { addCircle(dst.centerX(), dst.centerY(), size / 2f, Path.Direction.CW) }
        c.clipPath(path)
        c.drawBitmap(bmp, null, dst, Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG))
        c.restore()
    }

    /** 绘制黑胶唱片：中心支持双人并排叠头像 + 迷你爱心，并配备折角唱臂与唱头细节。 */
    private fun drawVinylDisc(
        c: Canvas,
        cx: Float,
        cy: Float,
        radius: Float,
        av1: Bitmap?,
        av2: Bitmap?,
        heartColor: Int,
    ) {
        c.drawCircle(cx, cy, radius, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#141316") })
        val grooveP = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 1.6f }
        var r = radius * 0.44f
        var idx = 0
        while (r < radius - 6f) {
            grooveP.color = if (idx % 2 == 0) Color.parseColor("#2A292E") else Color.parseColor("#1D1C20")
            c.drawCircle(cx, cy, r, grooveP)
            r += 8f
            idx++
        }
        val shineP = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 18f; color = Color.argb(30, 255, 255, 255) }
        val ar = RectF(cx - radius * 0.80f, cy - radius * 0.80f, cx + radius * 0.80f, cy + radius * 0.80f)
        c.drawArc(ar, 200f, 60f, false, shineP)
        c.drawArc(ar, 20f, 60f, false, shineP)

        val lr = radius * 0.42f
        c.drawCircle(cx, cy, lr, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#A63634") })
        if (av1 != null && av2 != null) {
            // 双人头像微重叠并排居中 + 底部小爱心点缀，不再丢掉另一半
            val avSz = lr * 0.94f
            val overlap = avSz * 0.14f
            val totalW = avSz * 2f - overlap
            val startX = cx - totalW / 2f
            val startY = cy - avSz / 2f
            drawCircleBitmap(c, av1, startX, startY, avSz)
            drawCircleBitmap(c, av2, startX + avSz - overlap, startY, avSz)
            drawHeart(c, cx, cy + avSz * 0.46f, lr * 0.30f, Color.parseColor("#FFE4DE"))
        } else {
            val single = av1 ?: av2
            if (single != null) {
                val avSz = lr * 1.54f
                drawCircleBitmap(c, single, cx - avSz / 2f, cy - avSz / 2f, avSz)
            } else {
                drawHeart(c, cx, cy, lr * 0.86f, Color.parseColor("#FFE4DE"))
            }
        }

        // 香槟金折角唱臂（金属双圈底座 + 折角臂 + 唱头方块），微收远离右上角三点按钮
        val px = cx + radius * 0.78f
        val py = cy - radius * 0.68f
        val elbowX = cx + radius * 0.70f
        val elbowY = cy - radius * 0.24f
        val headX = cx + radius * 0.34f
        val headY = cy + radius * 0.10f
        val armPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#E0C490")
            strokeWidth = maxOf(4.5f, radius * 0.042f)
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
            style = Paint.Style.STROKE
        }
        val armPath = Path().apply {
            moveTo(px, py)
            lineTo(elbowX, elbowY)
            lineTo(headX, headY)
        }
        c.drawPath(armPath, armPaint)
        // 唱头小矩形
        c.save()
        c.translate(headX, headY)
        c.rotate(42f)
        c.drawRoundRect(RectF(-7f, -5f, 11f, 5f), 2.5f, 2.5f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#C7A66E") })
        c.restore()
        // 转轴底座双环
        c.drawCircle(px, py, maxOf(10f, radius * 0.09f), Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#8A7048") })
        c.drawCircle(px, py, maxOf(6f, radius * 0.055f), Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#E8CFA0") })
    }

    /** 无里程碑时的黑胶装饰细轨（居中微光心点，避免写死 50% 假进度）。 */
    private fun drawIdlePlayerTrack(c: Canvas, x0: Float, x1: Float, y: Float, heartC: Int, trackC: Int) {
        c.drawRoundRect(RectF(x0, y + 3f, x1, y + 8f), 3f, 3f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = trackC })
        drawHeart(c, (x0 + x1) / 2f, y + 5.5f, 16f, heartC)
    }

    private fun drawPlayerBar(c: Canvas, x0: Float, x1: Float, y: Float, h: Float, prog: Float, fillC: Int, trackC: Int) {
        c.drawRoundRect(RectF(x0, y, x1, y + h), h / 2f, h / 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = trackC })
        val px = x0 + (x1 - x0) * prog.coerceIn(0f, 1f)
        c.drawRoundRect(RectF(x0, y, px.coerceAtLeast(x0 + h), y + h), h / 2f, h / 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = fillC })
        c.drawCircle(px, y + h / 2f, h * 1.15f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#FFF6F2") })
    }

    private fun drawBinderRings(c: Canvas, centers: List<Float>, topY: Float, ringH: Float, ringW: Float) {
        for (cx in centers) {
            c.drawCircle(cx, topY + ringH - 4f, ringW * 0.78f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#5F1C18") })
            val rect = RectF(cx - ringW / 2f, topY, cx + ringW / 2f, topY + ringH)
            c.drawRoundRect(RectF(rect.left + 3f, rect.top + 3f, rect.right + 3f, rect.bottom + 3f), ringW / 2f, ringW / 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(85, 40, 12, 10) })
            c.drawRoundRect(rect, ringW / 2f, ringW / 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#E0E2E8") })
            c.drawRoundRect(rect, ringW / 2f, ringW / 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 1.6f; color = Color.parseColor("#91949C") })
            c.drawRoundRect(RectF(rect.left + 3f, rect.top + 4f, rect.centerX(), rect.bottom - 5f), 4f, 4f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(235, 252, 253, 255) })
        }
    }

    private fun drawSheetLayers(c: Canvas, w: Float, h: Float) {
        c.drawLine(0f, h - 22f, w, h - 22f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(180, 195, 182, 162); strokeWidth = 2.4f })
        c.drawLine(0f, h - 11f, w, h - 11f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(135, 195, 182, 162); strokeWidth = 2.4f })
    }

    /** 绘制机械翻页滚轮数字格：采用直立粗体等宽数字，居中端正更具真实仪表感。 */
    private fun drawOdometerDigits(
        c: Canvas,
        startX: Float,
        y: Float,
        digits: String,
        boxW: Float,
        boxH: Float,
        gap: Float,
        fontPx: Float,
    ): Float {
        var curX = startX
        val digitPaint = makeMonoPaint(fontPx, Color.parseColor("#F6F0E8"))
        digits.forEachIndexed { idx, ch ->
            val isLast = idx == digits.lastIndex
            val rect = RectF(curX, y, curX + boxW, y + boxH)
            c.drawRoundRect(RectF(rect.left - 2f, rect.top - 2f, rect.right + 2f, rect.bottom + 2f), 16f, 16f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#0C0A09") })
            c.drawRoundRect(rect, 14f, 14f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = if (isLast) Color.parseColor("#4A301C") else Color.parseColor("#342E28") })
            c.drawRoundRect(rect, 14f, 14f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 2f
                color = if (isLast) Color.argb(190, 229, 154, 75) else Color.argb(165, 92, 82, 72)
            })
            c.drawRoundRect(RectF(rect.left + 4f, rect.top + 4f, rect.right - 4f, rect.centerY()), 10f, 10f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(16, 255, 255, 255) })
            c.drawLine(rect.left, rect.centerY(), rect.right, rect.centerY(), Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(220, 10, 9, 8); strokeWidth = 3f })
            digitPaint.color = if (isLast) Color.parseColor("#F6AE58") else Color.parseColor("#F6F0E8")
            drawCenteredText(c, rect, ch.toString(), digitPaint)
            curX += boxW + gap
        }
        return curX - gap
    }

    private fun drawRulerProgress(c: Canvas, x0: Float, x1: Float, y: Float, h: Float, ratio: Float, amber: Int) {
        val ticks = 40
        val step = (x1 - x0) / ticks
        for (i in 0..ticks) {
            val tx = x0 + i * step
            val major = i % 5 == 0
            val th = if (major) h else h * 0.56f
            val active = (i.toFloat() / ticks) <= ratio
            c.drawLine(
                tx,
                y + h - th,
                tx,
                y + h,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = if (active) amber else Color.argb(190, 96, 86, 76)
                    strokeWidth = if (major) 4.8f else 2.6f
                    strokeCap = Paint.Cap.ROUND
                },
            )
        }
        val px = x0 + (x1 - x0) * ratio.coerceIn(0f, 1f)
        val ptr = Path().apply {
            moveTo(px, y - 3f)
            lineTo(px - 10f, y - 18f)
            lineTo(px + 10f, y - 18f)
            close()
        }
        c.drawPath(ptr, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = amber })
    }

    private fun drawHeart(c: Canvas, cx: Float, cy: Float, size: Float, color: Int) {
        val path = Path()
        for (i in 0..48) {
            val t = (i / 48.0) * 2.0 * Math.PI
            val hx = 16.0 * Math.pow(sin(t), 3.0)
            val hy = -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
            val px = (cx + hx * size / 32.0).toFloat()
            val py = (cy + hy * size / 32.0).toFloat()
            if (i == 0) path.moveTo(px, py) else path.lineTo(px, py)
        }
        path.close()
        c.drawPath(path, Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color })
    }

    private fun drawDashedH(c: Canvas, x0: Float, x1: Float, y: Float, color: Int, width: Float) {
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            strokeWidth = width
            pathEffect = DashPathEffect(floatArrayOf(10f, 8f), 0f)
        }
        c.drawLine(x0, y, x1, y, p)
    }

    private fun drawCenteredText(c: Canvas, box: RectF, text: String, paint: Paint) {
        val bounds = Rect()
        paint.getTextBounds(text, 0, text.length, bounds)
        val tw = paint.measureText(text)
        val x = box.left + (box.width() - tw) / 2f
        val y = box.centerY() - (bounds.top + bounds.bottom) / 2f
        c.drawText(text, x, y, paint)
    }

    private fun makeDisplayPaint(sizePx: Float, color: Int, tf: Typeface): Paint =
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            textSize = sizePx
            typeface = tf
        }

    private fun makeBoldTextPaint(sizePx: Float, color: Int): TextPaint =
        TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            textSize = sizePx
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }

    private fun makeTextPaint(sizePx: Float, color: Int): TextPaint =
        TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            textSize = sizePx
        }

    private fun makeMonoPaint(sizePx: Float, color: Int): TextPaint =
        TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            textSize = sizePx
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        }

    private fun ellipsize(text: String, paint: TextPaint, maxWidth: Float): String =
        TextUtils.ellipsize(text, paint, maxWidth.coerceAtLeast(10f), TextUtils.TruncateAt.END).toString()

    private fun extractYear(dateStr: String): String =
        if (dateStr.length >= 4 && dateStr.substring(0, 4).all { it.isDigit() }) dateStr.substring(0, 4) else "2026"

    private fun parseDateToCalendar(dateStr: String): Calendar {
        val cal = Calendar.getInstance()
        val parsed = runCatching { SimpleDateFormat("yyyy-MM-dd", Locale.US).parse(dateStr) }.getOrNull()
        if (parsed != null) cal.time = parsed
        return cal
    }
}
