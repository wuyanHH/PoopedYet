package com.poopedyet.app.widget

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Color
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
import com.poopedyet.app.widget.WidgetCraftPrimitives.draw3dOdometerDigits
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawAmberSolidBadge
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawCenteredText
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawCircleAvatarWithShadow
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawConcentricAirmailBorder
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawCurvedSheetLayers
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawDashedH
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawDoubleRingRoundStamp
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawGlowHeart
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawGrainOverlay
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawHeart
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawMachinedBezel
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawMetallicBinderRing
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawMiniCalendarIcon
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawPerforatedStampAndPostmark
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawRecessedRulerProgress
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawSlottedScrew
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawSoftDropShadowOval
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawSoftDropShadowRoundRect
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawSoftGlowLine
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawSoftGlowRoundRect
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawTearHeaderBand
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawVignetteAndGlow
import com.poopedyet.app.widget.WidgetCraftPrimitives.makeBoldTextPaint
import com.poopedyet.app.widget.WidgetCraftPrimitives.makeDisplayPaint
import com.poopedyet.app.widget.WidgetCraftPrimitives.makeMonoPaint
import com.poopedyet.app.widget.WidgetCraftPrimitives.makeTextPaint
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
 * 时光手帐四大经典专属艺术主题（情书邮戳 / 黑胶情歌 / 复古撕页日历 / 机械里程表）
 * 高清全幅 Canvas 直绘渲染器（v4 高保真精修版）。
 *
 * 精修升级：
 * - 全部接入 `WidgetCraftPrimitives` 程序化微颗粒、柔和模糊阴影/外发光与立体拟物部件；
 * - 撕页日历 `2×2`/`4×4` 与电影票/演唱会门票使用 `Path.Op.DIFFERENCE` 精准裁出真实透明半圆内凹撕口；
 * - `Payload` 新增 `bgLocalPath` / `bgCropRectJson` / `trainNo` / `seatNote` / `meetingCount`，
 *   供拍立得真实载入自定义照片与电影票/演唱会/地铁卡真实呈现业务信息。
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
        val bgLocalPath: String = "",
        val bgCropRectJson: String = "",
        val trainNo: String = "",
        val seatNote: String = "",
        val meetingCount: Int = 0,
        val locationNote: String = "",
    )

    /** 生成缓存后的专属主题 PNG 并授权给所有桌面 Launcher。 */
    fun getOrCreateArtUri(
        context: Context,
        widgetId: Int,
        payload: Payload,
        grantUri: (Context, Uri) -> Unit,
        cleanupStale: (Context, File, String, String) -> Unit,
    ): Uri? = runCatching {
        // 固定 Locale.US 避免泰语佛历或阿拉伯数字区域导致指纹错乱
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val bgStamp = if (payload.bgLocalPath.isNotEmpty()) {
            runCatching { File(payload.bgLocalPath).lastModified() }.getOrDefault(0L)
        } else {
            0L
        }
        val sigRaw = listOf(
            "art_v7",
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
            payload.bgLocalPath,
            bgStamp,
            payload.bgCropRectJson,
            payload.trainNo,
            payload.seatNote,
            payload.meetingCount,
            payload.locationNote,
        ).joinToString("|")
        val sig = sigRaw.hashCode().toUInt().toString(16)
        val dir = File(context.cacheDir, "time_widgets").apply { if (!exists()) mkdirs() }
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

    /** 直接渲染位图（支持真实透明物理半圆撕口裁切与动态桌面 dp 比例）。 */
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
        val wf = w.toFloat()
        val hf = h.toFloat()
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val cornerR = when (payload.sizeMode) {
            SIZE_LARGE -> 58f
            SIZE_WIDE -> 56f
            else -> 66f
        }
        // 为撕页日历（sq/lg）与电影票/演唱会门票预计算左右对称物理内凹撕口，透明透底无黑边
        val (notchY, notchR) = resolveNotchSpec(payload.skinId, payload.sizeMode, hf)
        val clipPath = WidgetCraftPrimitives.buildRoundedNotchedClipPath(wf, hf, cornerR, notchY, notchR)
        canvas.save()
        canvas.clipPath(clipPath)

        when (payload.skinId) {
            "love_letter" -> drawLoveLetter(canvas, wf, hf, cornerR, payload)
            "love_vinyl" -> drawLoveVinyl(canvas, wf, hf, cornerR, payload)
            "journal_calendar" -> drawJournalCalendar(canvas, wf, hf, cornerR, notchY, payload)
            "milestone_odometer" -> drawMilestoneOdometer(canvas, wf, hf, cornerR, payload)
            else -> TimeSpecialThemeExtrasRenderer.drawIfSupported(canvas, wf, hf, cornerR, payload)
        }

        canvas.restore()
        return bmp
    }

    /** 统一计算需要物理透明半圆撕口的皮肤撕口位置与半径（按画布高度比例定位，返回 0f 表示无撕口）。 */
    private fun resolveNotchSpec(skinId: String, sizeMode: String, h: Float): Pair<Float, Float> {
        return when {
            // 2×2 (h=600) 精确还原至 428f（位于大数字下方、标题上方）；4×4 (h=900) 精确还原至 334f（顶部数字与下方迷你月历之间）
            skinId == "journal_calendar" && sizeMode == SIZE_SQUARE -> (h * (428f / 600f)) to 20f
            skinId == "journal_calendar" && sizeMode == SIZE_LARGE -> (h * (334f / 900f)) to 22f
            skinId == "ticket_cinema" && sizeMode != SIZE_WIDE -> h * 0.72f to 20f
            skinId == "ticket_concert" && sizeMode != SIZE_WIDE -> h * 0.73f to 20f
            skinId == "ticket_cinema" && sizeMode == SIZE_WIDE -> h * 0.50f to 22f
            skinId == "ticket_concert" && sizeMode == SIZE_WIDE -> h * 0.50f to 22f
            else -> 0f to 0f
        }
    }

    /**
     * 供 App 内预览页调用的纯内存直出入口（不写磁盘、不触碰桌面缓存）。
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
                val tint = if (isLightIcon) Color.argb(225, 255, 252, 248) else Color.argb(145, 52, 34, 29)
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

    /** 判断当前是否恰逢纪念日当天或整百 / 520 / 1314 / 整千等特殊里程碑日（克制点亮当日限定彩蛋）。 */
    private fun isCelebrationDay(p: Payload): Boolean =
        p.directionLabel == "就是今天" || p.primaryDays in setOf(100, 200, 300, 520, 600, 1000, 1314, 2000, 3000, 5000, 10000)

    // ═══════════════════════════════════════════════════════════════════════════
    // 1. 相恋时光 · 情书邮戳（love_letter）
    // ═══════════════════════════════════════════════════════════════════════════
    private fun drawLoveLetter(c: Canvas, w: Float, h: Float, cornerR: Float, p: Payload) {
        val sp = TimeSkins.paletteOrNull("love_letter")!!
        val ink = sp.ink
        val ink2 = sp.ink2
        val accent = sp.accent
        val track = sp.track

        // 暖米棉纸底渐变 + 双尺度棉纸颗粒 + 轻柔暗角与左上漫射光
        c.drawRect(
            0f, 0f, w, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, w, h, sp.bgStart, sp.bgEnd, Shader.TileMode.CLAMP)
            },
        )
        drawGrainOverlay(c, w, h, WidgetCraftPrimitives.paperGrainShader, 0.24f)
        drawVignetteAndGlow(c, w, h, edgeAlpha = 26, topGlowAlpha = 18)

        // 同心圆角航空红蓝斜纹细框 + 内沿淡金棕信封内线
        val borderThick = if (p.sizeMode == SIZE_LARGE) 11f else 9f
        drawConcentricAirmailBorder(c, w, h, borderThick, cornerR)

        val subLine = p.dhText.ifEmpty {
            if (p.ymdText.isNotEmpty() && p.ymdText.replace(" ", "") != "${p.primaryDays}天") p.ymdText else ""
        }

        when (p.sizeMode) {
            SIZE_SQUARE -> {
                val stampX = w - (if (p.hideConfigBtn) 118f else 132f)
                drawPerforatedStampAndPostmark(c, stampX, 42f, 1.02f, showSeal = false, year = extractYear(p.anchorDate))
                drawCoupleAvatars(c, 44f, 54f, 100f, 30f, accent, p.avatar1, p.avatar2)

                val titlePaint = makeBoldTextPaint(46f, ink)
                c.drawText(ellipsize(p.title, titlePaint, w - 88f), 44f, 214f, titlePaint)

                val numStr = "${p.primaryDays}"
                val numSize = when {
                    numStr.length <= 2 -> 166f
                    numStr.length == 3 -> 144f
                    numStr.length == 4 -> 118f
                    else -> 96f
                }
                val numPaint = makeDisplayPaint(numSize, ink, p.displayTypeface)
                c.drawText(numStr, 44f, 386f, numPaint)
                c.drawText("天", 44f + numPaint.measureText(numStr) + 12f, 380f, makeBoldTextPaint(44f, accent))

                c.drawLine(44f, 446f, w - 44f, 446f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(62, 168, 56, 50); strokeWidth = 2.2f })
                if (subLine.isNotEmpty()) {
                    val sp2 = makeTextPaint(34f, ink2)
                    c.drawText(ellipsize(subLine, sp2, w - 88f), 44f, 496f, sp2)
                }
                if (p.hasMilestone) {
                    val mp = makeBoldTextPaint(31f, accent)
                    c.drawText(ellipsize("距 ${p.nextMilestoneTarget} 天剩 ${p.nextMilestoneLeft} 天", mp, w - 92f), 44f, 540f, mp)
                } else if (p.targetDate.isNotEmpty()) {
                    c.drawText(p.targetDate, 44f, 540f, makeBoldTextPaint(31f, accent))
                }
            }

            SIZE_WIDE -> {
                val stampX = w - (if (p.hideConfigBtn) 118f else 138f)
                val celebrating = isCelebrationDay(p)
                if (celebrating) {
                    // 当日限定彩蛋：邮戳与火漆处点亮柔和鎏金微光环
                    c.drawCircle(
                        stampX + 26f, 88f, 64f,
                        Paint(Paint.ANTI_ALIAS_FLAG).apply {
                            color = Color.argb(96, 246, 206, 118)
                            maskFilter = BlurMaskFilter(20f, BlurMaskFilter.Blur.NORMAL)
                        },
                    )
                }
                drawPerforatedStampAndPostmark(c, stampX, 24f, 1.06f, showSeal = true, year = extractYear(p.anchorDate))
                var curX = drawCoupleAvatars(c, 44f, 40f, 94f, 28f, accent, p.avatar1, p.avatar2)

                val dateTxt = p.anchorDate.ifEmpty { p.targetDate }
                val showTopPill = dateTxt.isNotEmpty() && w >= 760f
                val pillW = 192f
                val rightLimit = stampX - 58f
                val titleMaxW = if (showTopPill) {
                    (rightLimit - pillW - 22f - curX - 16f).coerceAtLeast(100f)
                } else {
                    (rightLimit - curX - 16f).coerceAtLeast(110f)
                }
                val titlePaint = makeBoldTextPaint(40f, ink)
                c.drawText(ellipsize(p.title, titlePaint, titleMaxW), curX + 18f, 100f, titlePaint)
                if (showTopPill) {
                    val pillRight = rightLimit - 4f
                    val pillRect = RectF(pillRight - pillW, 62f, pillRight, 112f)
                    c.drawRoundRect(pillRect, 25f, 25f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#F2DAD4") })
                    c.drawRoundRect(pillRect, 25f, 25f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        style = Paint.Style.STROKE
                        strokeWidth = if (celebrating) 2.6f else 2f
                        color = if (celebrating) Color.rgb(218, 166, 68) else Color.argb(126, 168, 56, 50)
                    })
                    drawCenteredText(c, pillRect, dateTxt, makeMonoPaint(22.5f, accent))
                }

                // 中行主数据
                val numStr = "${p.primaryDays}"
                val dirP = makeBoldTextPaint(29f, accent)
                c.drawText(p.directionLabel, 44f, 272f, dirP)
                val numX = 44f + dirP.measureText(p.directionLabel) + 12f
                val numSize = when {
                    w < 760f && numStr.length >= 4 -> 96f
                    w < 760f -> 114f
                    numStr.length >= 5 -> 108f
                    else -> 136f
                }
                val numP = makeDisplayPaint(numSize, ink, p.displayTypeface)
                c.drawText(numStr, numX, 276f, numP)
                val unitP = makeBoldTextPaint(34f, accent)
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
                    val sp2 = makeTextPaint(26f, ink2)
                    c.drawText(ellipsize(midSub, sp2, (w - 92f).coerceAtLeast(240f)), 44f, 326f, sp2)
                }

                // 右侧带柔和落影和红胶带条的信笺小便签
                val noteLeft = maxOf(w * 0.605f, numEndX + 24f)
                val noteRight = w - 44f
                if ((p.hasMilestone || p.targetDate.isNotEmpty()) && (noteRight - noteLeft) >= 210f) {
                    val noteRect = RectF(noteLeft, 196f, noteRight, 316f)
                    drawSoftDropShadowRoundRect(c, noteRect, 22f, 2f, 6f, 8f, Color.argb(52, 92, 54, 42))
                    c.drawRoundRect(noteRect, 22f, 22f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(248, 255, 251, 245) })
                    c.drawRoundRect(noteRect, 22f, 22f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        style = Paint.Style.STROKE; strokeWidth = 2f; color = Color.argb(92, 168, 56, 50)
                    })
                    // 顶部极窄红和纸胶带条
                    c.drawRoundRect(
                        RectF(noteRect.centerX() - 36f, noteRect.top - 9f, noteRect.centerX() + 36f, noteRect.top + 9f),
                        4f, 4f,
                        Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(152, 198, 92, 84) },
                    )
                    val topLbl = if (p.hasMilestone) "下个里程碑 · ${p.nextMilestoneTarget}天" else if (p.repeatRule != "none") "下次日期" else "目标日期"
                    val botLbl = if (p.hasMilestone) "还剩 ${p.nextMilestoneLeft} 天" else p.targetDate
                    drawCenteredText(c, RectF(noteRect.left + 8f, noteRect.top + 14f, noteRect.right - 8f, noteRect.top + 56f), topLbl, makeTextPaint(23f, ink2))
                    drawCenteredText(c, RectF(noteRect.left + 8f, noteRect.top + 56f, noteRect.right - 8f, noteRect.bottom - 10f), botLbl, makeBoldTextPaint(31f, accent))
                }

                // 底部暖红渐变进度条 + 发光爱心游标
                if (p.hasMilestone) {
                    val prog = p.nextMilestoneProgress.coerceIn(0f, 1f)
                    val bx0 = 44f
                    val bx1 = w - 44f
                    val by = 366f
                    c.drawRoundRect(RectF(bx0, by, bx1, by + 13f), 7f, 7f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = track })
                    val px = bx0 + (bx1 - bx0) * prog
                    val fillRight = px.coerceAtLeast(bx0 + 14f)
                    c.drawRoundRect(
                        RectF(bx0, by, fillRight, by + 13f), 7f, 7f,
                        Paint(Paint.ANTI_ALIAS_FLAG).apply {
                            shader = LinearGradient(bx0, 0f, fillRight, 0f, Color.rgb(218, 96, 86), Color.rgb(168, 50, 44), Shader.TileMode.CLAMP)
                        },
                    )
                    drawGlowHeart(c, px.coerceIn(bx0 + 14f, bx1 - 14f), by + 6.5f, 26f, accent)
                    val pct = String.format(Locale.US, "%.1f%%", prog * 100f)
                    c.drawText("距 ${p.nextMilestoneTarget} 天 · $pct", 44f, 424f, makeBoldTextPaint(26f, accent))
                    if (p.nextMilestoneDate.isNotEmpty()) {
                        val rt = "${p.nextMilestoneDate} 达成"
                        val rp = makeTextPaint(26f, ink2)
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
                        val clipped = ellipsize(rightFoot, rp, w * 0.45f)
                        c.drawText(clipped, w - 44f - rp.measureText(clipped), 418f, rp)
                    }
                }
            }

            else -> { // SIZE_LARGE 4×4
                val stampX = w - (if (p.hideConfigBtn) 166f else 192f)
                drawPerforatedStampAndPostmark(c, stampX, 42f, 1.50f, showSeal = true, year = extractYear(p.anchorDate))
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
                        val sp2 = makeTextPaint(30f, ink2)
                        c.drawText(ellipsize(subLine, sp2, w - 58f - subX), subX, 480f, sp2)
                    } else {
                        val sp2 = makeTextPaint(28f, ink2)
                        c.drawText(ellipsize(subLine, sp2, w - 116f), 58f, 532f, sp2)
                    }
                }

                // 动态里程碑时间轴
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
                c.drawRoundRect(
                    RectF(tx0, ty, curX.coerceAtLeast(tx0 + 10f), ty + 10f), 5f, 5f,
                    Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        shader = LinearGradient(tx0, 0f, curX.coerceAtLeast(tx0 + 10f), 0f, Color.rgb(218, 96, 86), Color.rgb(168, 50, 44), Shader.TileMode.CLAMP)
                    },
                )
                for ((idx, mVal) in milestones.withIndex()) {
                    val nx = tx0 + (tx1 - tx0) * (idx / (milestones.size - 1f))
                    val done = p.primaryDays >= mVal
                    c.drawCircle(nx, ty + 5f, 10f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = if (done) accent else Color.parseColor("#BC968C") })
                    c.drawCircle(nx, ty + 5f, 10f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        style = Paint.Style.STROKE; strokeWidth = 3f; color = Color.parseColor("#FDF8EF")
                    })
                    val lbl = if (mVal == 0) "起点" else "${mVal}天"
                    drawCenteredText(c, RectF(nx - 62f, ty + 24f, nx + 62f, ty + 62f), lbl, if (done) makeBoldTextPaint(25f, accent) else makeTextPaint(25f, ink2))
                }
                drawGlowHeart(c, curX, ty + 5f, 28f, accent)

                // 底部微倾信笺小便签（带柔和投影与横格线）
                c.save()
                c.rotate(-0.8f, w / 2f, 756f)
                val noteRect = RectF(58f, 678f, w - 58f, 836f)
                drawSoftDropShadowRoundRect(c, noteRect, 26f, 3f, 8f, 10f, Color.argb(56, 86, 52, 40))
                c.drawRoundRect(noteRect, 26f, 26f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(248, 255, 252, 246) })
                c.drawRoundRect(noteRect, 26f, 26f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE; strokeWidth = 2.2f; color = Color.argb(74, 168, 56, 50)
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
                    val dt = if (p.nextMilestoneDate.isNotEmpty()) {
                        buildString {
                            append("预计达成日：${p.nextMilestoneDate}")
                            if (p.lunarText.isNotEmpty()) append("（${p.lunarText}）")
                        }
                    } else {
                        "每一天都值得被认真收藏"
                    }
                    c.drawText(ellipsize(dt, makeTextPaint(25f, ink), noteRect.width() - 76f), noteRect.left + 38f, noteRect.top + 104f, makeTextPaint(25f, ink))
                } else {
                    val dt = if (p.targetDate.isNotEmpty()) "目标日：${p.targetDate} ${p.lunarText}".trim() else "每一天都值得被认真收藏"
                    c.drawText(ellipsize(dt, makeTextPaint(25f, ink), noteRect.width() - 76f), noteRect.left + 38f, noteRect.top + 104f, makeTextPaint(25f, ink))
                }
                c.restore()
            }
        }
    }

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
    private fun drawLoveVinyl(c: Canvas, w: Float, h: Float, cornerR: Float, p: Payload) {
        val sp = TimeSkins.paletteOrNull("love_vinyl")!!
        val cream = sp.ink
        val roseSoft = sp.accent
        val muted = sp.ink2

        c.drawRect(
            0f, 0f, w, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, w, h, Color.rgb(82, 34, 40), Color.rgb(34, 17, 22), Shader.TileMode.CLAMP)
            },
        )
        drawGrainOverlay(c, w, h, WidgetCraftPrimitives.velvetGrainShader, 0.22f)
        drawVignetteAndGlow(c, w, h, edgeAlpha = 54, topGlowAlpha = 24, glowColor = Color.rgb(244, 168, 158))
        c.drawRoundRect(
            RectF(3f, 3f, w - 3f, h - 3f), cornerR - 2f, cornerR - 2f,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE; strokeWidth = 2f; color = Color.argb(42, 255, 216, 206)
            },
        )

        val prog = p.nextMilestoneProgress.coerceIn(0f, 1f)

        when (p.sizeMode) {
            SIZE_SQUARE -> {
                val discR = min(142f, w * 0.245f)
                drawRefinedVinylDisc(c, w / 2f, 206f, discR, p.avatar1, p.avatar2)
                if (isCelebrationDay(p)) {
                    c.drawCircle(w / 2f, 206f, discR + 7f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        style = Paint.Style.STROKE; strokeWidth = 3.2f; color = Color.argb(185, 246, 206, 128)
                    })
                }
                val titleStr = "${p.title} · ${p.primaryDays} 天"
                val tp = makeBoldTextPaint(40f, cream)
                drawCenteredText(c, RectF(34f, 378f, w - 34f, 434f), ellipsize(titleStr, tp, w - 68f), tp)
                if (p.hasMilestone) {
                    drawGlowPlayerBar(c, 52f, w - 52f, 470f, 11f, prog, roseSoft, Color.argb(60, 255, 255, 255))
                    c.drawText(String.format(Locale.US, "%.1f%%", prog * 100f), 52f, 532f, makeMonoPaint(28f, roseSoft))
                    val rightStr = "剩 ${p.nextMilestoneLeft} 天"
                    val rp = makeTextPaint(28f, muted)
                    c.drawText(rightStr, w - 52f - rp.measureText(rightStr), 532f, rp)
                } else {
                    drawIdlePlayerTrack(c, 52f, w - 52f, 472f, roseSoft, Color.argb(56, 255, 255, 255))
                    c.drawText(p.directionLabel, 52f, 532f, makeBoldTextPaint(28f, roseSoft))
                    if (p.anchorDate.isNotEmpty()) {
                        val rp = makeMonoPaint(26f, muted)
                        c.drawText(p.anchorDate, w - 52f - rp.measureText(p.anchorDate), 532f, rp)
                    }
                }
            }

            SIZE_WIDE -> {
                val discR = min(158f, w * 0.172f)
                val discCx = 46f + discR
                drawRefinedVinylDisc(c, discCx, h / 2f - 4f, discR, p.avatar1, p.avatar2)
                if (isCelebrationDay(p)) {
                    c.drawCircle(discCx, h / 2f - 4f, discR + 8f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        style = Paint.Style.STROKE; strokeWidth = 3.2f; color = Color.argb(185, 246, 206, 128)
                    })
                }
                val rx = discCx + discR + (if (w < 780f) 30f else 48f)
                val rightPad = if (p.hideConfigBtn) 48f else 76f
                val titleP = makeBoldTextPaint(if (w < 780f) 32f else 36f, cream)
                c.drawText(ellipsize(p.title, titleP, w - rx - rightPad), rx, 92f, titleP)
                val subTag = if (p.hasMilestone) "单曲循环中" else "${p.directionLabel} · 单曲循环"
                c.drawText(ellipsize(subTag, makeTextPaint(23f, roseSoft), w - rx - 48f), rx, 128f, makeTextPaint(23f, roseSoft))

                val numStr = "${p.primaryDays}"
                val numSize = when {
                    w < 780f && numStr.length >= 4 -> 100f
                    w < 780f -> 118f
                    numStr.length <= 3 -> 148f
                    numStr.length == 4 -> 124f
                    else -> 102f
                }
                val numP = makeDisplayPaint(numSize, cream, p.displayTypeface)
                c.drawText(numStr, rx, 260f, numP)
                c.drawText("天", rx + numP.measureText(numStr) + 12f, 252f, makeBoldTextPaint(34f, roseSoft))
                val subStr = if (p.hasMilestone) "距 ${p.nextMilestoneTarget} 天还剩 ${p.nextMilestoneLeft} 天" else p.ymdText.ifEmpty { p.anchorDate }
                val sp2 = makeTextPaint(25f, muted)
                c.drawText(ellipsize(subStr, sp2, w - rx - 48f), rx, 310f, sp2)
                if (p.hasMilestone) {
                    drawGlowPlayerBar(c, rx, w - 50f, 358f, 11f, prog, roseSoft, Color.argb(60, 255, 255, 255))
                    c.drawText("${p.primaryDays}d", rx, 412f, makeMonoPaint(24f, muted))
                    val rightLbl = "${p.nextMilestoneTarget}d"
                    val rp = makeMonoPaint(24f, muted)
                    c.drawText(rightLbl, w - 50f - rp.measureText(rightLbl), 412f, rp)
                } else {
                    drawIdlePlayerTrack(c, rx, w - 50f, 360f, roseSoft, Color.argb(56, 255, 255, 255))
                    c.drawText(p.anchorDate.ifEmpty { p.directionLabel }, rx, 412f, makeMonoPaint(24f, muted))
                    val rp = makeMonoPaint(26f, roseSoft)
                    c.drawText("∞", w - 50f - rp.measureText("∞"), 412f, rp)
                }
            }

            else -> { // SIZE_LARGE 4×4 完整播放器视图
                drawRefinedVinylDisc(c, w / 2f, 294f, 210f, p.avatar1, p.avatar2)
                val tp = makeBoldTextPaint(38f, cream)
                drawCenteredText(c, RectF(60f, 526f, w - 60f, 578f), ellipsize("${p.title} · 单曲循环中", tp, w - 120f), tp)
                val bigP = makeDisplayPaint(120f, cream, p.displayTypeface)
                drawCenteredText(c, RectF(60f, 578f, w - 60f, 686f), "${p.primaryDays} 天", bigP)
                if (p.hasMilestone) {
                    drawGlowPlayerBar(c, 82f, w - 82f, 706f, 11f, prog, roseSoft, Color.argb(60, 255, 255, 255))
                    c.drawText("已爱 ${p.primaryDays} 天", 82f, 756f, makeTextPaint(25f, roseSoft))
                    val rightT = "距 ${p.nextMilestoneTarget} 天剩 ${p.nextMilestoneLeft} 天"
                    val rp = makeTextPaint(25f, muted)
                    c.drawText(rightT, w - 82f - rp.measureText(rightT), 756f, rp)
                } else {
                    drawIdlePlayerTrack(c, 82f, w - 82f, 708f, roseSoft, Color.argb(56, 255, 255, 255))
                    c.drawText(p.anchorDate.ifEmpty { "时光记录" }, 82f, 756f, makeTextPaint(25f, roseSoft))
                    val rp = makeTextPaint(25f, muted)
                    c.drawText(p.directionLabel, w - 82f - rp.measureText(p.directionLabel), 756f, rp)
                }
                // 极简矢量播放器控件装饰
                drawVinylControls(c, w / 2f, 804f, muted, roseSoft)
                val footStr = if (p.nextMilestoneDate.isNotEmpty()) "预计达成：${p.nextMilestoneDate}" else "每一天都值得单曲循环"
                drawCenteredText(c, RectF(82f, 846f, w - 82f, 882f), footStr, makeTextPaint(22f, Color.argb(200, 196, 166, 162)))
            }
        }
    }

    /** 盘底柔影 + 高密细沟槽 + 柔和双扇形模糊光束 + 双细金环红标 + 立体香槟金折角唱臂。 */
    private fun drawRefinedVinylDisc(
        c: Canvas,
        cx: Float,
        cy: Float,
        radius: Float,
        av1: Bitmap?,
        av2: Bitmap?,
    ) {
        // 盘底柔和扩散投影
        drawSoftDropShadowOval(
            c,
            RectF(cx - radius, cy - radius, cx + radius, cy + radius),
            0f, radius * 0.06f, radius * 0.14f,
            Color.argb(150, 0, 0, 0),
        )
        // 黑胶本体
        c.drawCircle(cx, cy, radius, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(16, 15, 18) })
        // 高密精细沟槽
        val grooveP = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 1.3f }
        var r = radius * 0.44f
        var idx = 0
        val step = maxOf(3.2f, radius * 0.024f)
        while (r < radius - 5f) {
            grooveP.color = when {
                r > radius - 14f -> Color.rgb(54, 54, 58)
                idx % 2 == 0 -> Color.rgb(38, 38, 42)
                else -> Color.rgb(24, 24, 27)
            }
            c.drawCircle(cx, cy, r, grooveP)
            r += step
            idx++
        }
        // 柔和双扇形斜向高光光束（BlurMaskFilter）
        val beamOval = RectF(cx - radius * 0.94f, cy - radius * 0.94f, cx + radius * 0.94f, cy + radius * 0.94f)
        val beamP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(48, 255, 246, 242)
            maskFilter = BlurMaskFilter(radius * 0.14f, BlurMaskFilter.Blur.NORMAL)
        }
        c.drawArc(beamOval, 208f, 40f, true, beamP)
        c.drawArc(beamOval, 28f, 40f, true, beamP)
        // 盘沿极细高光圈
        c.drawCircle(cx, cy, radius, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = 1.6f; color = Color.argb(52, 255, 232, 224)
        })
        // 深红唱标 + 双细金装饰环
        val lr = radius * 0.42f
        c.drawCircle(cx, cy, lr, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(162, 48, 46) })
        c.drawCircle(cx, cy, lr, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = 2.2f; color = Color.argb(190, 228, 192, 138)
        })
        c.drawCircle(cx, cy, lr * 0.90f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = 1.3f; color = Color.argb(110, 228, 192, 138)
        })

        if (av1 != null && av2 != null) {
            val avSz = lr * 0.98f
            val overlap = avSz * 0.16f
            val totalW = avSz * 2f - overlap
            val sx = cx - totalW / 2f
            val sy = cy - avSz / 2f
            drawCircleAvatarWithShadow(c, av1, sx, sy, avSz)
            drawCircleAvatarWithShadow(c, av2, sx + avSz - overlap, sy, avSz)
            drawHeart(c, cx, cy + avSz * 0.48f, lr * 0.30f, Color.argb(245, 255, 228, 222))
        } else {
            val single = av1 ?: av2
            if (single != null) {
                val avSz = lr * 1.54f
                drawCircleAvatarWithShadow(c, single, cx - avSz / 2f, cy - avSz / 2f, avSz)
            } else {
                drawHeart(c, cx, cy, lr * 0.84f, Color.parseColor("#FFE4DE"))
            }
            // 单头像/无头像时露中心金属主轴孔
            val spR = maxOf(5f, radius * 0.045f)
            c.drawCircle(cx, cy, spR * 1.45f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(235, 214, 192, 152) })
            c.drawCircle(cx, cy, spR, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(24, 18, 20) })
        }

        // 立体香槟金折角唱臂 + 柔和盘面落影
        val px = cx + radius * 0.80f
        val py = cy - radius * 0.72f
        val ex = cx + radius * 0.72f
        val ey = cy - radius * 0.22f
        val hx = cx + radius * 0.36f
        val hy = cy + radius * 0.14f
        val armW = maxOf(5f, radius * 0.046f)
        val armPath = Path().apply { moveTo(px, py); lineTo(ex, ey); lineTo(hx, hy) }

        c.save()
        c.translate(3f, 6f)
        c.drawPath(
            armPath,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(130, 0, 0, 0)
                style = Paint.Style.STROKE
                strokeWidth = armW + 3f
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
                maskFilter = BlurMaskFilter(5f, BlurMaskFilter.Blur.NORMAL)
            },
        )
        c.restore()

        c.drawPath(armPath, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(156, 126, 78); style = Paint.Style.STROKE; strokeWidth = armW + 2f
            strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND
        })
        c.drawPath(armPath, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(230, 198, 146); style = Paint.Style.STROKE; strokeWidth = armW
            strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND
        })
        c.drawPath(armPath, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(185, 255, 240, 206); style = Paint.Style.STROKE; strokeWidth = maxOf(1.5f, armW * 0.32f)
            strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND
        })
        // 唱壳头
        c.save()
        c.translate(hx, hy)
        c.rotate(44f)
        c.drawRoundRect(RectF(-12f, -7f, 16f, 7f), 3.5f, 3.5f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(198, 166, 112) })
        c.drawRoundRect(RectF(-12f, -7f, 16f, 7f), 3.5f, 3.5f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = 1.4f; color = Color.argb(185, 255, 236, 196)
        })
        c.restore()
        // 多层金属转轴底座
        val br = maxOf(14f, radius * 0.115f)
        c.drawCircle(px, py + 3f, br, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(125, 0, 0, 0) })
        c.drawCircle(px, py, br, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(124, 98, 62) })
        c.drawCircle(px, py, br, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = 1.8f; color = Color.argb(165, 232, 204, 152)
        })
        c.drawCircle(px, py, br * 0.62f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(238, 210, 160) })
        c.drawCircle(px, py, br * 0.24f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(88, 68, 42) })
    }

    private fun drawGlowPlayerBar(c: Canvas, x0: Float, x1: Float, y: Float, h: Float, prog: Float, fillC: Int, trackC: Int) {
        c.drawRoundRect(RectF(x0, y, x1, y + h), h / 2f, h / 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = trackC })
        val px = x0 + (x1 - x0) * prog.coerceIn(0f, 1f)
        val right = px.coerceAtLeast(x0 + h)
        c.drawRoundRect(
            RectF(x0, y, right, y + h), h / 2f, h / 2f,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(x0, 0f, right, 0f, Color.rgb(255, 216, 206), fillC, Shader.TileMode.CLAMP)
            },
        )
        c.drawCircle(
            px, y + h / 2f, h * 1.9f,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(145, 255, 224, 216)
                maskFilter = BlurMaskFilter(h * 0.7f, BlurMaskFilter.Blur.NORMAL)
            },
        )
        c.drawCircle(px, y + h / 2f, h * 1.15f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(255, 248, 244) })
    }

    private fun drawIdlePlayerTrack(c: Canvas, x0: Float, x1: Float, y: Float, heartC: Int, trackC: Int) {
        c.drawRoundRect(RectF(x0, y + 3f, x1, y + 8f), 3f, 3f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = trackC })
        drawGlowHeart(c, (x0 + x1) / 2f, y + 5.5f, 18f, heartC)
    }

    private fun drawVinylControls(c: Canvas, cx: Float, cy: Float, color: Int, accent: Int) {
        val cr = 30f
        c.drawCircle(cx, cy, cr, Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = accent })
        drawHeart(c, cx, cy + 1f, 25f, Color.rgb(62, 22, 26))
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color }
        val lx = cx - 80f
        val prev = Path().apply { moveTo(lx - 11f, cy); lineTo(lx + 7f, cy - 11f); lineTo(lx + 7f, cy + 11f); close() }
        c.drawPath(prev, p)
        c.drawRect(lx - 16f, cy - 11f, lx - 12f, cy + 11f, p)
        val rx = cx + 80f
        val next = Path().apply { moveTo(rx + 11f, cy); lineTo(rx - 7f, cy - 11f); lineTo(rx - 7f, cy + 11f); close() }
        c.drawPath(next, p)
        c.drawRect(rx + 12f, cy - 11f, rx + 16f, cy + 11f, p)
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // 3. 手帐倒数 · 复古撕页日历（journal_calendar）
    // ═══════════════════════════════════════════════════════════════════════════
    private fun drawJournalCalendar(c: Canvas, w: Float, h: Float, cornerR: Float, notchY: Float, p: Payload) {
        val sp = TimeSkins.paletteOrNull("journal_calendar")!!
        val red = sp.accent
        val ink = sp.ink
        val ink2 = sp.ink2

        c.drawRect(
            0f, 0f, w, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, 0f, h, sp.bgStart, sp.bgEnd, Shader.TileMode.CLAMP)
            },
        )
        drawGrainOverlay(c, w, h, WidgetCraftPrimitives.paperGrainShader, 0.22f)
        drawVignetteAndGlow(c, w, h, edgeAlpha = 22, topGlowAlpha = 14)

        val targetCal = parseDateToCalendar(p.targetDate.ifEmpty { p.anchorDate })
        val ymHeader = "${targetCal.get(Calendar.YEAR)}年${targetCal.get(Calendar.MONTH) + 1}月"
        val monShort = targetCal.getDisplayName(Calendar.MONTH, Calendar.SHORT, Locale.US)?.uppercase(Locale.US) ?: "JAN"
        val stampFooter = "$monShort · ${targetCal.get(Calendar.YEAR)}"
        val dayStr = "${p.primaryDays}"

        when (p.sizeMode) {
            SIZE_SQUARE -> {
                drawTearHeaderBand(c, w, 142f)
                drawMetallicBinderRing(c, w * 0.25f, 18f, 23f, 52f)
                drawMetallicBinderRing(c, w * 0.75f, 18f, 23f, 52f)
                drawCenteredText(c, RectF(0f, 78f, w, 134f), "$ymHeader · ${p.directionLabel}", makeBoldTextPaint(33f, Color.parseColor("#FFF4F0")))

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
                c.drawText(dayStr, numX, 380f, numP)
                c.drawText("天", numX + nw + 10f, 372f, unitP)

                val lineY = if (notchY > 0f) notchY else 428f
                drawDashedH(c, 30f, w - 30f, lineY, Color.argb(102, 184, 56, 48), 2.6f)
                val tp = makeBoldTextPaint(42f, ink)
                drawCenteredText(c, RectF(34f, lineY + 14f, w - 34f, lineY + 68f), ellipsize(p.title, tp, w - 68f), tp)
                drawCenteredText(c, RectF(34f, lineY + 68f, w - 34f, lineY + 114f), p.targetDate.ifEmpty { p.anchorDate }, makeTextPaint(28f, ink2))
                drawCurvedSheetLayers(c, w, h, cornerR, stampFooter)
            }

            SIZE_WIDE -> {
                val blkRight = (w * 0.365f).coerceIn(248f, 360f)
                val blk = RectF(44f, 44f, blkRight, h - 56f)
                val blkW = blk.width()
                // 多层厚纸堆叠阴影 + 柔影
                drawSoftDropShadowRoundRect(c, blk, 32f, 4f, 16f, 10f, Color.argb(72, 86, 62, 46))
                for (off in floatArrayOf(12f, 8f, 4f)) {
                    c.drawRoundRect(
                        RectF(blk.left + off * 0.6f, blk.top + off, blk.right + off * 0.6f, blk.bottom + off),
                        32f, 32f,
                        Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(185, 198, 186, 168) },
                    )
                }
                c.save()
                val blkClip = Path().apply { addRoundRect(blk, 32f, 32f, Path.Direction.CW) }
                c.clipPath(blkClip)
                c.drawRect(blk, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = LinearGradient(0f, blk.top, 0f, blk.bottom, Color.parseColor("#FFFFFC"), Color.parseColor("#F8F2E8"), Shader.TileMode.CLAMP)
                })
                c.translate(blk.left, blk.top)
                drawTearHeaderBand(c, blkW, 98f)
                drawMetallicBinderRing(c, blkW * 0.24f, 12f, 18f, 38f)
                drawMetallicBinderRing(c, blkW * 0.76f, 12f, 18f, 38f)
                drawCenteredText(c, RectF(8f, 48f, blkW - 8f, 94f), "$monShort · ${p.directionLabel}", makeBoldTextPaint(23f, Color.parseColor("#FFF2EE")))
                c.restore()

                c.drawRoundRect(blk, 32f, 32f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE; strokeWidth = 2.4f; color = Color.parseColor("#D6C8B6")
                })
                val baseNumSize = when {
                    dayStr.length <= 2 -> 168f
                    dayStr.length == 3 -> 142f
                    dayStr.length == 4 -> 114f
                    else -> 92f
                }
                val numP = makeDisplayPaint(baseNumSize, ink, p.displayTypeface)
                val maxNumW = blkW - 36f
                val measuredNw = numP.measureText(dayStr)
                if (measuredNw > maxNumW && measuredNw > 0f) numP.textSize = baseNumSize * (maxNumW / measuredNw)
                drawCenteredText(c, RectF(blk.left + 12f, blk.top + 114f, blk.right - 12f, blk.bottom - 58f), dayStr, numP)
                drawCenteredText(c, RectF(blk.left, blk.bottom - 58f, blk.right, blk.bottom - 18f), "DAYS LEFT", makeMonoPaint(21f, red))

                // 右侧信息 + 淡粉徽章 + 复古双环圆形印章
                val rx = blkRight + (if (w < 780f) 34f else 52f)
                val rightPad = if (p.hideConfigBtn) 44f else 72f
                c.drawText("$ymHeader · 重要倒数", rx, 100f, makeBoldTextPaint(26f, red))
                if (w >= 780f) {
                    val badgeTxt = if (p.directionLabel == "就是今天") "就在今天" else "${p.directionLabel} ${p.primaryDays} 天"
                    val bp = makeBoldTextPaint(22f, red)
                    val bw = bp.measureText(badgeTxt) + 40f
                    val br = RectF(w - rightPad - bw, 60f, w - rightPad, 108f)
                    c.drawRoundRect(br, 24f, 24f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#F6DEDA") })
                    c.drawRoundRect(br, 24f, 24f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        style = Paint.Style.STROKE; strokeWidth = 1.8f; color = Color.argb(98, 184, 56, 48)
                    })
                    drawCenteredText(c, br, badgeTxt, bp)
                }

                val tPaint = makeBoldTextPaint(if (w < 780f) 44f else 52f, ink)
                c.drawText(ellipsize(p.title, tPaint, w - rx - rightPad), rx, 184f, tPaint)
                c.drawLine(rx, 222f, w - 48f, 222f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(62, 184, 56, 48); strokeWidth = 2.4f })

                val stampR = if (w < 780f) 48f else 58f
                val stampCx = w - 58f - stampR
                val stampCy = h - 66f - stampR
                val dt = p.targetDate.ifEmpty { p.anchorDate }
                val dtPaint = makeTextPaint(27f, ink)
                c.drawText(ellipsize("目标日期  $dt", dtPaint, stampCx - stampR - rx - 14f), rx, 286f, dtPaint)
                val subTxt = when {
                    p.lunarText.isNotEmpty() -> "农历参考  ${p.lunarText}"
                    p.ymdText.isNotEmpty() && p.ymdText.replace(" ", "") != "${p.primaryDays}天" -> "时间跨度  ${p.ymdText}"
                    else -> ""
                }
                if (subTxt.isNotEmpty()) {
                    val subP = makeTextPaint(25f, ink2)
                    c.drawText(ellipsize(subTxt, subP, stampCx - stampR - rx - 14f), rx, 344f, subP)
                }
                // 纪念日或特殊整数天当日彩蛋：切换为专属双环纪念章
                val calCelebrating = isCelebrationDay(p)
                val stampTop = when {
                    calCelebrating && (p.primaryDays == 520 || p.primaryDays == 1314) -> "${p.primaryDays}"
                    calCelebrating -> "今日"
                    else -> "岁岁"
                }
                val stampBot = when {
                    calCelebrating && (p.primaryDays == 520 || p.primaryDays == 1314) -> "纪念"
                    calCelebrating -> "可期"
                    else -> "平安"
                }
                val stampColor = if (calCelebrating) Color.argb(235, 198, 128, 36) else Color.argb(225, 184, 54, 46)
                drawDoubleRingRoundStamp(c, stampCx, stampCy, stampR, stampTop, stampBot, stampColor)
                drawCurvedSheetLayers(c, w, h, cornerR, "${targetCal.get(Calendar.YEAR)} · CALENDAR")
            }

            else -> { // SIZE_LARGE 4×4
                drawTearHeaderBand(c, w, 134f)
                drawMetallicBinderRing(c, w * 0.22f, 16f, 22f, 46f)
                drawMetallicBinderRing(c, w * 0.50f, 16f, 22f, 46f)
                drawMetallicBinderRing(c, w * 0.78f, 16f, 22f, 46f)
                c.drawText(ymHeader, 58f, 112f, makeBoldTextPaint(32f, Color.parseColor("#FFF4F0")))
                if (p.lunarText.isNotEmpty()) {
                    val lp = makeTextPaint(26f, Color.parseColor("#FFE4DC"))
                    val rightLimit = w - (if (p.hideConfigBtn) 58f else 92f)
                    val clipped = ellipsize(p.lunarText, lp, 380f)
                    c.drawText(clipped, rightLimit - lp.measureText(clipped), 110f, lp)
                }

                val tp = makeBoldTextPaint(48f, ink)
                c.drawText(ellipsize(p.title, tp, 500f), 58f, 232f, tp)
                c.drawText("${p.directionLabel}  ·  ${p.targetDate.ifEmpty { p.anchorDate }}", 58f, 286f, makeTextPaint(28f, ink2))
                val numSize = if (dayStr.length >= 5) 128f else 158f
                val numP = makeDisplayPaint(numSize, ink, p.displayTypeface)
                val nw = numP.measureText(dayStr)
                c.drawText(dayStr, w - 126f - nw, 288f, numP)
                c.drawText("天", w - 110f, 282f, makeBoldTextPaint(40f, red))

                val lineY = if (notchY > 0f) notchY else 334f
                drawDashedH(c, 36f, w - 36f, lineY, Color.argb(96, 184, 56, 48), 2.5f)

                // 迷你月历网格
                val gx0 = 64f
                val gy0 = lineY + 34f
                val cellW = (w - 128f) / 7f
                val firstCal = (targetCal.clone() as Calendar).apply { set(Calendar.DAY_OF_MONTH, 1) }
                val firstDayOffset = (firstCal.get(Calendar.DAY_OF_WEEK) + 5) % 7
                val daysInMonth = firstCal.getActualMaximum(Calendar.DAY_OF_MONTH)
                val totalRows = ceil((firstDayOffset + daysInMonth) / 7.0).toInt()
                val cellH = if (totalRows >= 6) 62f else 68f
                listOf("一", "二", "三", "四", "五", "六", "日").forEachIndexed { idx, wd ->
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
                    val cellRect = RectF(gx0 + col * cellW, gy0 + 54f + row * cellH, gx0 + (col + 1) * cellW, gy0 + 54f + (row + 1) * cellH)
                    if (day == highlightDay) {
                        val cr = if (totalRows >= 6) 27f else 30f
                        drawSoftDropShadowOval(
                            c,
                            RectF(cellRect.centerX() - cr, cellRect.centerY() - cr, cellRect.centerX() + cr, cellRect.centerY() + cr),
                            0f, 5f, 7f, Color.argb(102, 150, 32, 26),
                        )
                        c.drawCircle(cellRect.centerX(), cellRect.centerY(), cr, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = red })
                        drawCenteredText(c, cellRect, "$day", makeBoldTextPaint(29f, Color.WHITE))
                    } else {
                        drawCenteredText(c, cellRect, "$day", makeTextPaint(28f, if (col >= 5) red else ink))
                    }
                }
                drawCurvedSheetLayers(c, w, h, cornerR, stampFooter)
            }
        }
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // 4. 里程碑进度 · 机械里程表（milestone_odometer）
    // ═══════════════════════════════════════════════════════════════════════════
    private fun drawMilestoneOdometer(c: Canvas, w: Float, h: Float, cornerR: Float, p: Payload) {
        val sp = TimeSkins.paletteOrNull("milestone_odometer")!!
        val amber = sp.accent
        val cream = sp.ink
        val muted = sp.ink2

        c.drawRect(
            0f, 0f, w, h,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, w, h, Color.rgb(46, 40, 35), Color.rgb(20, 17, 15), Shader.TileMode.CLAMP)
            },
        )
        drawGrainOverlay(c, w, h, WidgetCraftPrimitives.matteMetalGrainShader, 0.28f)
        drawVignetteAndGlow(c, w, h, edgeAlpha = 56, topGlowAlpha = 18, glowColor = Color.rgb(255, 222, 180))

        val bezelInset = if (p.sizeMode == SIZE_LARGE) 18f else 14f
        val screwR = if (p.sizeMode == SIZE_LARGE) 9.5f else 8f
        drawMachinedBezel(c, w, h, cornerR, bezelInset, screwR)

        val ratio = p.progressRatio.coerceIn(0f, 1f)
        val pctText = String.format(Locale.US, "%.1f%%", ratio * 100f)
        val digits = p.primaryDays.coerceAtLeast(0).toString().padStart(if (p.primaryDays < 100) 2 else if (p.primaryDays < 1000) 3 else 4, '0').takeLast(6)

        when (p.sizeMode) {
            SIZE_SQUARE -> {
                val pillW = 132f
                val pillRight = w - (if (p.hideConfigBtn) 52f else 98f)
                val pillR = RectF(pillRight - pillW, 50f, pillRight, 94f)
                val tp = makeBoldTextPaint(38f, cream)
                c.drawText(ellipsize(p.title, tp, pillR.left - 60f), 50f, 84f, tp)
                drawAmberSolidBadge(c, pillR, pctText, 24f)

                // 双层深凹金属表盘 + 发光琥珀刻度
                val cx = w / 2f
                val cy = 330f
                val rr = min(158f, w * 0.27f)
                c.drawCircle(cx, cy, rr + 18f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(245, 14, 12, 10) })
                c.drawCircle(cx, cy, rr + 18f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE; strokeWidth = 2.6f; color = Color.argb(145, 104, 92, 80)
                })
                c.drawCircle(cx, cy, rr + 6f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE; strokeWidth = 3f; color = Color.argb(220, 38, 34, 30)
                })
                val totalTicks = 48
                for (i in 0 until totalTicks) {
                    val deg = -220f + i * (260f / (totalTicks - 1))
                    val rad = Math.toRadians(deg.toDouble())
                    val major = i % 6 == 0
                    val rIn = rr - (if (major) 22f else 13f)
                    val active = (i.toFloat() / (totalTicks - 1)) <= ratio
                    val x1 = (cx + cos(rad) * rIn).toFloat()
                    val y1 = (cy + sin(rad) * rIn).toFloat()
                    val x2 = (cx + cos(rad) * rr).toFloat()
                    val y2 = (cy + sin(rad) * rr).toFloat()
                    if (active) {
                        drawSoftGlowLine(c, x1, y1, x2, y2, if (major) 7f else 4f, 6f, Color.argb(145, 248, 174, 82))
                    }
                    c.drawLine(
                        x1, y1, x2, y2,
                        Paint(Paint.ANTI_ALIAS_FLAG).apply {
                            color = if (active) Color.rgb(255, 198, 108) else Color.argb(175, 86, 78, 70)
                            strokeWidth = if (major) 5.2f else 2.8f
                            strokeCap = Paint.Cap.ROUND
                        },
                    )
                }

                val gap = if (digits.length >= 5) 5f else 7f
                val maxRowW = rr * 1.56f
                val boxW = min(if (digits.length <= 3) 60f else 48f, (maxRowW - gap * (digits.length - 1)) / digits.length)
                val fontPx = (boxW * 0.84f).coerceIn(28f, 50f)
                val totalW = digits.length * boxW + (digits.length - 1) * gap
                draw3dOdometerDigits(c, cx - totalW / 2f, cy - 38f, digits, boxW, 80f, gap, fontPx)
                val subDir = if (p.directionLabel == "就是今天") "就是今天" else "${p.directionLabel} · 天"
                drawCenteredText(c, RectF(cx - 120f, cy + 56f, cx + 120f, cy + 96f), subDir, makeBoldTextPaint(26f, muted))
                if (p.targetDate.isNotEmpty()) {
                    val dtStr = "达成 ${p.targetDate}"
                    val dp = makeTextPaint(25f, muted)
                    val tw = dp.measureText(dtStr)
                    val sx = (w - tw) / 2f
                    drawMiniCalendarIcon(c, sx - 28f, 514f, 20f, muted)
                    c.drawText(dtStr, sx + 4f, 533f, dp)
                }
            }

            SIZE_WIDE -> {
                val pillW = if (w < 780f) 216f else 242f
                val pillRight = w - (if (p.hideConfigBtn) 56f else 88f)
                val pillR = RectF(pillRight - pillW, 48f, pillRight, 98f)
                val tp = makeBoldTextPaint(if (w < 780f) 38f else 42f, cream)
                c.drawText(ellipsize(p.title, tp, pillR.left - 66f), 54f, 86f, tp)
                drawAmberSolidBadge(c, pillR, "已完成 $pctText", 24f)

                c.drawText(p.directionLabel, 54f, 152f, makeBoldTextPaint(26f, amber))
                val plateW = if (w < 780f) 220f else 330f
                val plate = RectF(w - 52f - plateW, 168f, w - 52f, 298f)
                val maxDigitsAreaW = (plate.left - 54f - 66f).coerceAtLeast(180f)
                val gap = if (w < 780f) 7f else 10f
                val rawBoxW = if (digits.length <= 4) 86f else if (digits.length == 5) 72f else 60f
                val boxW = min(rawBoxW, (maxDigitsAreaW - gap * (digits.length - 1)) / digits.length)
                val fontPx = (boxW * 0.92f).coerceIn(44f, 78f)
                val dEndX = draw3dOdometerDigits(c, 56f, 174f, digits, boxW, 120f, gap, fontPx)
                c.drawText("天", dEndX + 14f, 282f, makeBoldTextPaint(34f, amber))

                // 右侧独立凸起金属铭牌（投影 + 四角微缩螺丝）
                drawSoftDropShadowRoundRect(c, plate, 22f, 3f, 8f, 9f, Color.argb(145, 0, 0, 0))
                c.drawRoundRect(
                    plate, 22f, 22f,
                    Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        shader = LinearGradient(plate.left, plate.top, plate.right, plate.bottom, Color.rgb(62, 54, 48), Color.rgb(38, 33, 29), Shader.TileMode.CLAMP)
                    },
                )
                c.drawRoundRect(plate, 22f, 22f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE; strokeWidth = 2.2f; color = Color.argb(168, 140, 126, 112)
                })
                c.drawLine(plate.left + 20f, plate.top + 2.5f, plate.right - 20f, plate.top + 2.5f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(96, 210, 196, 180); strokeWidth = 1.6f
                })
                drawSlottedScrew(c, plate.left + 18f, plate.top + 18f, 5.2f, 25f)
                drawSlottedScrew(c, plate.right - 18f, plate.top + 18f, 5.2f, -35f)
                drawSlottedScrew(c, plate.left + 18f, plate.bottom - 18f, 5.2f, 52f)
                drawSlottedScrew(c, plate.right - 18f, plate.bottom - 18f, 5.2f, -18f)

                c.drawText(ellipsize("已走 ${p.milestoneElapsedDays} 天", makeBoldTextPaint(if (w < 780f) 26f else 31f, cream), plate.width() - 62f), plate.left + 38f, plate.top + 56f, makeBoldTextPaint(if (w < 780f) 26f else 31f, cream))
                val totStr = if (p.milestoneTargetDays > 0) "总目标 ${p.milestoneTargetDays} 天" else "自动阶梯目标"
                c.drawText(ellipsize(totStr, makeTextPaint(if (w < 780f) 22f else 25f, muted), plate.width() - 62f), plate.left + 38f, plate.top + 98f, makeTextPaint(if (w < 780f) 22f else 25f, muted))

                // 物理凹槽双排刻度游标卡尺
                drawRecessedRulerProgress(c, 54f, w - 54f, 342f, 38f, ratio, amber)
                if (p.anchorDate.isNotEmpty()) {
                    drawMiniCalendarIcon(c, 54f, 398f, 20f, muted)
                    c.drawText(p.anchorDate, 82f, 416f, makeTextPaint(23f, muted))
                }
                if (p.targetDate.isNotEmpty()) {
                    val tp2 = makeTextPaint(23f, amber)
                    val tw = tp2.measureText(p.targetDate)
                    drawMiniCalendarIcon(c, w - 82f - tw, 398f, 20f, amber)
                    c.drawText(p.targetDate, w - 54f - tw, 416f, tp2)
                }
            }

            else -> { // SIZE_LARGE 4×4 深陷凹窗 LED 百格灯阵
                val pillW = 248f
                val pillRight = w - (if (p.hideConfigBtn) 62f else 96f)
                val pillR = RectF(pillRight - pillW, 64f, pillRight, 120f)
                c.drawText(ellipsize(p.title, makeBoldTextPaint(46f, cream), pillR.left - 80f), 62f, 100f, makeBoldTextPaint(46f, cream))
                val totSub = if (p.milestoneTargetDays > 0) "总程 ${p.milestoneTargetDays} 天  ·  已走 ${p.milestoneElapsedDays} 天" else "已走 ${p.milestoneElapsedDays} 天"
                c.drawText(totSub, 62f, 144f, makeTextPaint(25f, muted))
                drawAmberSolidBadge(c, pillR, "已完成 $pctText", 26f)

                c.drawText(p.directionLabel, 62f, 184f, makeBoldTextPaint(26f, amber))
                val boxW = if (digits.length <= 4) 112f else 88f
                val gap = 14f
                val dEndX = draw3dOdometerDigits(c, 64f, 198f, digits, boxW, 142f, gap, if (digits.length <= 4) 94f else 76f)
                c.drawText("天", dEndX + 20f, 326f, makeBoldTextPaint(42f, amber))

                drawRecessedRulerProgress(c, 62f, w - 62f, 386f, 40f, ratio, amber)

                // 独立深陷凹窗面板内的 20×5 = 100 格 LED 发光灯阵
                val litCount = (ratio * 100f).toInt().coerceIn(0, 100)
                c.drawText("进度灯阵  (1 格 = 1%，前 $litCount 格已点亮)", 64f, 464f, makeTextPaint(24f, muted))
                val panel = RectF(58f, 482f, w - 58f, 756f)
                c.drawRoundRect(panel, 24f, 24f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(15, 13, 11) })
                c.drawRoundRect(panel, 24f, 24f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE; strokeWidth = 2.2f; color = Color.argb(128, 104, 92, 80)
                })
                c.drawLine(panel.left + 22f, panel.top + 2.5f, panel.right - 22f, panel.top + 2.5f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(240, 0, 0, 0); strokeWidth = 3f })
                c.drawLine(panel.left + 22f, panel.bottom, panel.right - 22f, panel.bottom, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(66, 168, 152, 134); strokeWidth = 1.6f })

                val cols = 20
                val rows = 5
                val gapM = 9f
                val padP = 22f
                val cellW = (panel.width() - padP * 2f - gapM * (cols - 1)) / cols
                val cellH = (panel.height() - padP * 2f - gapM * (rows - 1)) / rows
                for (idx in 0 until (cols * rows)) {
                    val r = idx / cols
                    val col = idx % cols
                    val rx = panel.left + padP + col * (cellW + gapM)
                    val ry = panel.top + padP + r * (cellH + gapM)
                    val cellRect = RectF(rx, ry, rx + cellW, ry + cellH)
                    when {
                        idx < litCount -> {
                            drawSoftGlowRoundRect(c, cellRect, 7f, 6f, Color.argb(115, 242, 158, 66))
                            c.drawRoundRect(cellRect, 7f, 7f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(238, 158, 72) })
                            c.drawLine(rx + 4f, ry + 2.2f, rx + cellW - 4f, ry + 2.2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(185, 255, 228, 168); strokeWidth = 1.5f })
                        }
                        idx == litCount && litCount < 100 -> {
                            drawSoftGlowRoundRect(c, cellRect, 7f, 8f, Color.argb(185, 255, 224, 152))
                            c.drawRoundRect(cellRect, 7f, 7f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(255, 222, 144) })
                        }
                        else -> {
                            c.drawRoundRect(cellRect, 7f, 7f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(52, 45, 39) })
                            c.drawRoundRect(cellRect, 7f, 7f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                                style = Paint.Style.STROKE; strokeWidth = 1.2f; color = Color.argb(145, 74, 66, 58)
                            })
                            c.drawLine(rx + 4f, ry + 2f, rx + cellW - 4f, ry + 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(65, 120, 108, 96); strokeWidth = 1.2f })
                        }
                    }
                }

                c.drawLine(62f, 788f, w - 62f, 788f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(90, 124, 112, 100); strokeWidth = 1.6f })
                if (p.anchorDate.isNotEmpty()) {
                    drawMiniCalendarIcon(c, 62f, 814f, 22f, muted)
                    c.drawText("起点 ${p.anchorDate}", 94f, 834f, makeTextPaint(25f, muted))
                }
                if (p.targetDate.isNotEmpty()) {
                    val endTxt = "达成 ${p.targetDate}"
                    val ep = makeTextPaint(25f, amber)
                    val tw = ep.measureText(endTxt)
                    drawMiniCalendarIcon(c, w - 94f - tw, 814f, 22f, amber)
                    c.drawText(endTxt, w - 62f - tw, 834f, ep)
                }
            }
        }
    }

    // ─────────────────────────── 共享辅助 ───────────────────────────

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
            drawCircleAvatarWithShadow(c, av1, curX, y, size)
            curX += size
        }
        if (av1 != null && av2 != null) {
            drawHeart(c, curX + heartSize * 0.75f, y + size / 2f, heartSize, heartColor)
            curX += heartSize * 1.5f
        }
        if (av2 != null) {
            drawCircleAvatarWithShadow(c, av2, curX, y, size)
            curX += size
        }
        if (av1 == null && av2 == null) {
            drawHeart(c, curX + size * 0.35f, y + size / 2f, size * 0.65f, heartColor)
            curX += size * 0.7f
        }
        return curX
    }

    private fun ellipsize(text: String, paint: TextPaint, maxWidth: Float): String =
        TextUtils.ellipsize(text, paint, maxWidth.coerceAtLeast(10f), TextUtils.TruncateAt.END).toString()

    private fun extractYear(dateStr: String): String =
        if (dateStr.length >= 4 && dateStr.substring(0, 4).all { it.isDigit() }) dateStr.substring(0, 4) else "2026"

    private fun parseDateToCalendar(dateStr: String): Calendar {
        val cal = Calendar.getInstance()
        val parsed = runCatching { SimpleDateFormat("yyyy-MM-dd", Locale.US).apply { isLenient = false }.parse(dateStr) }.getOrNull()
        if (parsed != null) cal.time = parsed
        return cal
    }
}
