package com.poopedyet.app.widget

import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.text.TextPaint
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.random.Random

/**
 * 桌面小组件全量专属与节日主题共享物理质感原语库（100% 纯程序化离线 Canvas 绘制）。
 *
 * 设计原则：
 * 1. 所有无缝平铺微颗粒纹理通过 `BitmapShader`（128×128）全局 lazy 缓存，零重复分配、极低内存；
 * 2. 柔和投影与外发光均使用 Android 软件 Canvas 原生支持的 `BlurMaskFilter`；
 * 3. 螺丝、锯齿邮票、波浪邮戳、多谐波融蜡火漆、金属柱面活页环、3D 翻页滚轮、深陷物理凹槽卡尺、
 *    Code 128 条码、四芒星、樱花、中式灯笼等全部封装为可复用原语，保证全系皮肤工艺一致。
 */
internal object WidgetCraftPrimitives {

    /** 标准 Code 128 条空宽度串（ISO/IEC 15417，编码 `"5201314"`）。 */
    const val CODE128_5201314 = "2112322133112221222123211141312212312123212331112"

    // ─────────────────────────── 程序化无缝微颗粒 Shader（只读底图 + ThreadLocal 隔离） ───────────────────────────
    // 共享底层只读 128×128 纹理 Bitmap（永不 recycle），每线程独占 BitmapShader 实例，
    // 彻底消除跨线程绑定 Shader.mNativeInstance 引发的 JNI/Skia 竞态风险。

    private val paperGrainTile: Bitmap by lazy {
        buildTileBitmap(seed = 42, strength = 12, horizontalFiber = true, baseNeutral = 128)
    }
    private val matteMetalGrainTile: Bitmap by lazy {
        buildTileBitmap(seed = 77, strength = 18, horizontalFiber = false, baseNeutral = 128)
    }
    private val velvetGrainTile: Bitmap by lazy {
        buildTileBitmap(seed = 99, strength = 14, horizontalFiber = true, baseNeutral = 128)
    }
    private val chalkboardGrainTile: Bitmap by lazy {
        buildTileBitmap(seed = 131, strength = 22, horizontalFiber = false, baseNeutral = 134)
    }

    private val paperGrainShaderLocal = ThreadLocal<BitmapShader>()
    private val matteMetalGrainShaderLocal = ThreadLocal<BitmapShader>()
    private val velvetGrainShaderLocal = ThreadLocal<BitmapShader>()
    private val chalkboardGrainShaderLocal = ThreadLocal<BitmapShader>()

    private fun threadShader(local: ThreadLocal<BitmapShader>, tile: Bitmap): BitmapShader =
        local.get() ?: BitmapShader(tile, Shader.TileMode.REPEAT, Shader.TileMode.REPEAT).also {
            local.set(it)
        }

    /** 双尺度棉纸纤维颗粒 Shader（线程安全）。 */
    val paperGrainShader: BitmapShader
        get() = threadShader(paperGrainShaderLocal, paperGrainTile)

    /** 复古相机暗褐哑光磨砂颗粒 Shader（线程安全）。 */
    val matteMetalGrainShader: BitmapShader
        get() = threadShader(matteMetalGrainShaderLocal, matteMetalGrainTile)

    /** 深酒红细腻丝绒微粒 Shader（线程安全）。 */
    val velvetGrainShader: BitmapShader
        get() = threadShader(velvetGrainShaderLocal, velvetGrainTile)

    /** 黑板石板粉笔灰微颗粒 Shader（线程安全）。 */
    val chalkboardGrainShader: BitmapShader
        get() = threadShader(chalkboardGrainShaderLocal, chalkboardGrainTile)

    private fun buildTileBitmap(
        seed: Int,
        strength: Int,
        horizontalFiber: Boolean,
        baseNeutral: Int,
    ): Bitmap {
        val sz = 128
        val bmp = Bitmap.createBitmap(sz, sz, Bitmap.Config.ARGB_8888)
        val rng = Random(seed)
        val pixels = IntArray(sz * sz)
        for (y in 0 until sz) {
            val rowBias = if (horizontalFiber) rng.nextInt(-strength / 3, strength / 3 + 1) else 0
            for (x in 0 until sz) {
                val n = rng.nextInt(-strength, strength + 1) + rowBias
                val v = (baseNeutral + n).coerceIn(0, 255)
                // 使用中性灰配合低 alpha 叠加，避免偏色
                val alpha = if (v >= baseNeutral) {
                    ((v - baseNeutral) * 2).coerceIn(0, 90)
                } else {
                    ((baseNeutral - v) * 2).coerceIn(0, 90)
                }
                val tone = if (v >= baseNeutral) 255 else 0
                pixels[y * sz + x] = Color.argb(alpha, tone, tone, tone)
            }
        }
        bmp.setPixels(pixels, 0, sz, 0, 0, sz, sz)
        return bmp
    }

    /** 叠加程序化微颗粒纹理层（`alphaScale` 建议 0.12f ~ 0.45f）。 */
    fun drawGrainOverlay(c: Canvas, w: Float, h: Float, shader: BitmapShader, alphaScale: Float = 0.25f) {
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.shader = shader
            this.alpha = (alphaScale.coerceIn(0f, 1f) * 255f).roundToInt()
        }
        c.drawRect(0f, 0f, w, h, p)
    }

    /** 四周轻柔环境暗角 + 左上微漫射光。 */
    fun drawVignetteAndGlow(
        c: Canvas,
        w: Float,
        h: Float,
        edgeAlpha: Int = 42,
        topGlowAlpha: Int = 22,
        glowColor: Int = Color.rgb(255, 248, 236),
    ) {
        val cx = w * 0.5f
        val cy = h * 0.5f
        val maxR = kotlin.math.hypot(cx.toDouble(), cy.toDouble()).toFloat().coerceAtLeast(10f)
        if (edgeAlpha > 0) {
            c.drawRect(
                0f, 0f, w, h,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = RadialGradient(
                        cx, cy, maxR,
                        intArrayOf(
                            Color.argb(0, 0, 0, 0),
                            Color.argb(0, 0, 0, 0),
                            Color.argb(edgeAlpha.coerceIn(0, 255), 0, 0, 0),
                        ),
                        floatArrayOf(0f, 0.58f, 1f),
                        Shader.TileMode.CLAMP,
                    )
                },
            )
        }
        if (topGlowAlpha > 0) {
            val gx = w * 0.22f
            val gy = h * 0.16f
            val gr = maxOf(w, h) * 0.72f
            c.drawRect(
                0f, 0f, w, h,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = RadialGradient(
                        gx, gy, gr,
                        intArrayOf(
                            Color.argb(topGlowAlpha.coerceIn(0, 255), Color.red(glowColor), Color.green(glowColor), Color.blue(glowColor)),
                            Color.argb(0, Color.red(glowColor), Color.green(glowColor), Color.blue(glowColor)),
                        ),
                        null,
                        Shader.TileMode.CLAMP,
                    )
                },
            )
        }
    }

    // ─────────────────────────── 真实物理阴影与发光原语 ───────────────────────────

    /** 绘制带高斯模糊的圆角矩形柔影。 */
    fun drawSoftDropShadowRoundRect(
        c: Canvas,
        rect: RectF,
        cornerR: Float,
        offsetX: Float,
        offsetY: Float,
        blurR: Float,
        shadowColor: Int,
    ) {
        val shRect = RectF(rect).apply { offset(offsetX, offsetY) }
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = shadowColor
            if (blurR > 0.5f) maskFilter = BlurMaskFilter(blurR, BlurMaskFilter.Blur.NORMAL)
        }
        c.drawRoundRect(shRect, cornerR, cornerR, p)
    }

    /** 绘制带高斯模糊的椭圆/圆形柔影。 */
    fun drawSoftDropShadowOval(
        c: Canvas,
        rect: RectF,
        offsetX: Float,
        offsetY: Float,
        blurR: Float,
        shadowColor: Int,
    ) {
        val shRect = RectF(rect).apply { offset(offsetX, offsetY) }
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = shadowColor
            if (blurR > 0.5f) maskFilter = BlurMaskFilter(blurR, BlurMaskFilter.Blur.NORMAL)
        }
        c.drawOval(shRect, p)
    }

    /** 绘制圆角矩形外发光（用于琥珀 LED 灯阵、末位滚轮暖光）。 */
    fun drawSoftGlowRoundRect(c: Canvas, rect: RectF, cornerR: Float, blurR: Float, glowColor: Int) {
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = glowColor
            if (blurR > 0.5f) maskFilter = BlurMaskFilter(blurR, BlurMaskFilter.Blur.NORMAL)
        }
        c.drawRoundRect(rect, cornerR, cornerR, p)
    }

    /** 绘制发光线条（用于发光表盘刻度、星座星轨）。 */
    fun drawSoftGlowLine(
        c: Canvas,
        x1: Float,
        y1: Float,
        x2: Float,
        y2: Float,
        strokeW: Float,
        blurR: Float,
        glowColor: Int,
    ) {
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = glowColor
            strokeWidth = strokeW
            strokeCap = Paint.Cap.ROUND
            if (blurR > 0.5f) maskFilter = BlurMaskFilter(blurR, BlurMaskFilter.Blur.NORMAL)
        }
        c.drawLine(x1, y1, x2, y2, p)
    }

    // ─────────────────────────── 精密拟物组件原语 ───────────────────────────

    /** 立体金属一字槽螺丝：落影 + 凹坑暗环 + 偏心径向球面金属头 + 斜凹槽与高光沿。 */
    fun drawSlottedScrew(c: Canvas, cx: Float, cy: Float, r: Float, angleDeg: Float = 35f) {
        // 落影与凹坑
        c.drawCircle(cx, cy + r * 0.24f, r * 1.06f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(150, 0, 0, 0) })
        c.drawCircle(cx, cy, r * 1.14f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(225, 10, 9, 8) })
        // 偏心径向金属球面
        c.drawCircle(
            cx, cy, r,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = RadialGradient(
                    cx - r * 0.32f, cy - r * 0.34f, r * 1.45f,
                    intArrayOf(
                        Color.rgb(186, 176, 164),
                        Color.rgb(108, 100, 90),
                        Color.rgb(46, 42, 38),
                    ),
                    floatArrayOf(0f, 0.52f, 1f),
                    Shader.TileMode.CLAMP,
                )
            },
        )
        c.drawCircle(cx, cy, r, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(210, 28, 24, 20)
            style = Paint.Style.STROKE
            strokeWidth = maxOf(1f, r * 0.13f)
        })
        // 旋转一字凹槽 + 下沿反光
        val rad = Math.toRadians(angleDeg.toDouble())
        val dx = (cos(rad) * r * 0.72).toFloat()
        val dy = (sin(rad) * r * 0.72).toFloat()
        val nx = (-sin(rad) * r * 0.19).toFloat()
        val ny = (cos(rad) * r * 0.19).toFloat()
        c.drawLine(
            cx - dx + nx, cy - dy + ny, cx + dx + nx, cy + dy + ny,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(155, 224, 212, 198)
                strokeWidth = maxOf(1f, r * 0.16f)
                strokeCap = Paint.Cap.ROUND
            },
        )
        c.drawLine(
            cx - dx, cy - dy, cx + dx, cy + dy,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(245, 16, 14, 12)
                strokeWidth = maxOf(1.6f, r * 0.28f)
                strokeCap = Paint.Cap.ROUND
            },
        )
    }

    /** 同心圆角航空红蓝斜纹细框 + 内沿淡金棕信封细线。 */
    fun drawConcentricAirmailBorder(c: Canvas, w: Float, h: Float, thick: Float, cornerR: Float) {
        val red = Color.argb(188, 196, 86, 78)
        val blue = Color.argb(188, 88, 126, 164)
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
        val step = 36f
        val span = 15.5f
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
        // 内沿淡金棕信封内线
        val it = thick + 8f
        c.drawRoundRect(
            RectF(it, it, w - it, h - it),
            (innerR - 8f).coerceAtLeast(6f),
            (innerR - 8f).coerceAtLeast(6f),
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(110, 182, 138, 102)
                style = Paint.Style.STROKE
                strokeWidth = 1.6f
            },
        )
    }

    /**
     * 真锯齿齿孔邮票 + 印泥双环圆形邮戳 + 3 条古典波浪戳线 + 多谐波不规则融蜡立体火漆。
     */
    fun drawPerforatedStampAndPostmark(
        c: Canvas,
        x: Float,
        y: Float,
        scale: Float,
        showSeal: Boolean,
        year: String,
    ) {
        val sw = 68f * scale
        val sh = 80f * scale

        // 1. 构建带真实半圆齿孔的邮票路径
        val stampPath = Path().apply { addRect(0f, 0f, sw, sh, Path.Direction.CW) }
        val holePath = Path()
        val holeR = 3.2f * scale
        val step = 9.4f * scale
        var px = 6.5f * scale
        while (px < sw - 2f * scale) {
            holePath.addCircle(px, 0f, holeR, Path.Direction.CW)
            holePath.addCircle(px, sh, holeR, Path.Direction.CW)
            px += step
        }
        var py = 6.5f * scale
        while (py < sh - 2f * scale) {
            holePath.addCircle(0f, py, holeR, Path.Direction.CW)
            holePath.addCircle(sw, py, holeR, Path.Direction.CW)
            py += step
        }
        stampPath.op(holePath, Path.Op.DIFFERENCE)

        c.save()
        c.translate(x + sw / 2f, y + sh / 2f)
        c.rotate(-5f)
        c.translate(-sw / 2f, -sh / 2f)
        // 邮票柔影
        c.save()
        c.translate(2.2f * scale, 3.6f * scale)
        c.drawPath(
            stampPath,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(66, 72, 42, 34)
                maskFilter = BlurMaskFilter(3.5f * scale, BlurMaskFilter.Blur.NORMAL)
            },
        )
        c.restore()
        // 邮票白纸面
        c.drawPath(stampPath, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#FFFBF4") })
        // 邮票内框
        val padIn = 8.2f * scale
        val inner = RectF(padIn, padIn, sw - padIn, sh - padIn)
        c.drawRect(inner, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#F7E0DD") })
        c.drawRect(inner, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = 1.6f * scale; color = Color.argb(196, 176, 72, 66)
        })
        c.drawRect(
            RectF(inner.left + 3f * scale, inner.top + 3f * scale, inner.right - 3f * scale, inner.bottom - 3f * scale),
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE; strokeWidth = 0.9f * scale; color = Color.argb(110, 176, 72, 66)
            },
        )
        drawHeart(c, sw / 2f, sh * 0.43f, 26f * scale, Color.argb(235, 174, 58, 52))
        drawCenteredText(
            c,
            RectF(inner.left, sh * 0.62f, inner.right, inner.bottom - 2f * scale),
            "520",
            makeMonoPaint(11f * scale, Color.argb(232, 146, 48, 44)),
        )
        c.restore()

        // 2. 右向延伸 3 条古典波浪戳线
        val waveInk = Color.argb(96, 148, 52, 48)
        val waveP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = waveInk
            style = Paint.Style.STROKE
            strokeWidth = 1.3f * scale
            strokeCap = Paint.Cap.ROUND
        }
        val waveStartX = x - 10f * scale
        val waveW = 68f * scale
        for (row in 0 until 3) {
            val path = Path()
            val baseY = y + (29f + row * 9.5f) * scale
            for (i in 0..24) {
                val wx = waveStartX + (i / 24f) * waveW
                val wy = baseY + sin(i * 0.78 + row * 0.45).toFloat() * 2.6f * scale
                if (i == 0) path.moveTo(wx, wy) else path.lineTo(wx, wy)
            }
            c.drawPath(path, waveP)
        }

        // 3. 叠压印泥双环圆形邮戳
        val pmCx = x - 6f * scale
        val pmCy = y + 40f * scale
        val r1 = 35f * scale
        val r2 = 26f * scale
        val pmInk = Color.argb(128, 154, 52, 48)
        c.save()
        c.translate(pmCx, pmCy)
        c.rotate(13f)
        c.drawCircle(0f, 0f, r1, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = 2.0f * scale; color = pmInk
            pathEffect = android.graphics.DiscretePathEffect(5f, 0.55f)
        })
        c.drawCircle(0f, 0f, r2, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = 1.2f * scale; color = pmInk
        })
        c.drawLine(-r2, -7.2f * scale, r2, -7.2f * scale, Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeWidth = 1.1f * scale; color = pmInk })
        c.drawLine(-r2, 7.2f * scale, r2, 7.2f * scale, Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeWidth = 1.1f * scale; color = pmInk })
        drawCenteredText(c, RectF(-r2, -7f * scale, r2, 7f * scale), "LOVE·$year", makeMonoPaint(7.4f * scale, pmInk))
        drawCenteredText(c, RectF(-r2, -r1 + 2f * scale, r2, -7f * scale), "AIRMAIL", makeMonoPaint(5.8f * scale, pmInk))
        c.restore()

        // 4. 多谐波不规则融蜡立体火漆印章
        if (showSeal) {
            drawWaxSeal(c, x + 31f * scale, y + 64f * scale, 24f * scale)
        }
    }

    /** 多谐波不规则融蜡立体火漆印章。 */
    fun drawWaxSeal(c: Canvas, cx: Float, cy: Float, r: Float) {
        val waxPath = Path()
        val steps = 72
        for (i in 0..steps) {
            val a = (i.toDouble() / steps) * 2.0 * PI
            val wobble = 1.0 + 0.075 * sin(a * 5 + 0.6) + 0.048 * cos(a * 3 - 0.9) + 0.030 * sin(a * 8 + 1.2)
            val rr = (r * wobble).toFloat()
            val px = cx + (cos(a) * rr).toFloat()
            val py = cy + (sin(a) * rr).toFloat()
            if (i == 0) waxPath.moveTo(px, py) else waxPath.lineTo(px, py)
        }
        waxPath.close()

        // 融蜡底部柔和落影
        c.save()
        c.translate(-1.5f, 4.5f)
        c.drawPath(
            waxPath,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(115, 72, 18, 14)
                maskFilter = BlurMaskFilter(4.5f, BlurMaskFilter.Blur.NORMAL)
            },
        )
        c.restore()

        // 偏左上径向立体融蜡渐变
        c.drawPath(
            waxPath,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = RadialGradient(
                    cx - r * 0.34f, cy - r * 0.36f, r * 1.55f,
                    intArrayOf(
                        Color.rgb(212, 76, 68),
                        Color.rgb(162, 42, 38),
                        Color.rgb(104, 22, 20),
                    ),
                    floatArrayOf(0f, 0.55f, 1f),
                    Shader.TileMode.CLAMP,
                )
            },
        )

        // 上暗下亮内凹压环
        val ir = r * 0.72f
        val oval = RectF(cx - ir, cy - ir, cx + ir, cy + ir)
        c.drawArc(oval, 195f, 180f, false, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = maxOf(2f, r * 0.09f); color = Color.argb(195, 76, 16, 14)
        })
        c.drawArc(oval, 15f, 180f, false, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = maxOf(1.5f, r * 0.07f); color = Color.argb(165, 238, 134, 122)
        })
        // 凸起浮雕白心
        drawHeart(c, cx + 1f, cy + 2f, r * 0.86f, Color.argb(135, 92, 22, 18))
        drawHeart(c, cx, cy + 0.5f, r * 0.82f, Color.argb(242, 255, 226, 218))
    }

    /** 渐变朱红装订顶带 + 顶高光 + 下沿凹痕阴影 + 紧贴穿孔撕裂虚线。 */
    fun drawTearHeaderBand(c: Canvas, w: Float, bandH: Float) {
        c.drawRect(
            0f, 0f, w, bandH,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(
                    0f, 0f, 0f, bandH,
                    intArrayOf(
                        Color.rgb(208, 74, 64),
                        Color.rgb(184, 54, 46),
                        Color.rgb(150, 38, 32),
                    ),
                    floatArrayOf(0f, 0.55f, 1f),
                    Shader.TileMode.CLAMP,
                )
            },
        )
        c.drawLine(0f, 2f, w, 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(82, 255, 198, 186); strokeWidth = 2f })
        c.drawLine(0f, bandH, w, bandH, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(230, 110, 24, 20); strokeWidth = 3f })
        // 顶带下方柔暗凹槽投影
        c.drawRect(
            0f, bandH + 1f, w, bandH + 14f,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(
                    0f, bandH + 1f, 0f, bandH + 14f,
                    Color.argb(56, 0, 0, 0),
                    Color.argb(0, 0, 0, 0),
                    Shader.TileMode.CLAMP,
                )
            },
        )
        // 紧贴下沿穿孔虚线
        drawDashedH(c, 12f, w - 12f, bandH + 10f, Color.argb(108, 162, 134, 118), 1.8f, floatArrayOf(7f, 7f))
    }

    /** 柱面金属渐变活页环 + 银白气眼 + 深酒红孔洞内影 + 环底投影。 */
    fun drawMetallicBinderRing(c: Canvas, cx: Float, topY: Float, ringW: Float, ringH: Float) {
        val eyeR = ringW * 0.90f
        val ey = topY + ringH - ringW * 0.22f
        c.drawCircle(cx, ey + 2f, eyeR, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(175, 64, 18, 16) })
        c.drawCircle(cx, ey, eyeR, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(214, 218, 224) })
        c.drawCircle(cx, ey, eyeR, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = 2f; color = Color.rgb(112, 114, 122)
        })
        c.drawCircle(cx, ey, eyeR * 0.65f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(245, 58, 14, 12) })

        val rect = RectF(cx - ringW / 2f, topY, cx + ringW / 2f, topY + ringH)
        drawSoftDropShadowRoundRect(c, rect, ringW / 2f, 2f, 3f, 3.5f, Color.argb(132, 36, 10, 8))
        c.drawRoundRect(
            rect, ringW / 2f, ringW / 2f,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(
                    rect.left, 0f, rect.right, 0f,
                    intArrayOf(
                        Color.rgb(148, 152, 160),
                        Color.rgb(248, 250, 255),
                        Color.rgb(186, 190, 198),
                        Color.rgb(108, 112, 120),
                        Color.rgb(148, 152, 160),
                    ),
                    floatArrayOf(0f, 0.28f, 0.58f, 0.86f, 1f),
                    Shader.TileMode.CLAMP,
                )
            },
        )
        c.drawRoundRect(rect, ringW / 2f, ringW / 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = 1.6f; color = Color.rgb(104, 108, 118)
        })
    }

    /** 贴合底圆角曲线自然收边的 4 层厚纸叠页截面阴影 + 底边极淡压纹文字。 */
    fun drawCurvedSheetLayers(c: Canvas, w: Float, h: Float, cornerR: Float, stampText: String) {
        if (stampText.isNotEmpty()) {
            drawCenteredText(
                c,
                RectF(cornerR, h - 46f, w - cornerR, h - 22f),
                stampText,
                makeMonoPaint(16f, Color.argb(142, 170, 152, 132)),
            )
        }
        val alphas = intArrayOf(210, 195, 170, 145)
        val rgb = arrayOf(
            intArrayOf(194, 180, 160),
            intArrayOf(178, 162, 142),
            intArrayOf(164, 148, 128),
            intArrayOf(146, 132, 114),
        )
        for (i in 0 until 4) {
            val off = (20f - i * 5.2f)
            val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(alphas[i], rgb[i][0], rgb[i][1], rgb[i][2])
                style = Paint.Style.STROKE
                strokeWidth = 2.2f
            }
            val leftArc = RectF(0f, h - cornerR * 2f - off, cornerR * 2f, h - off)
            val rightArc = RectF(w - cornerR * 2f, h - cornerR * 2f - off, w, h - off)
            c.drawArc(leftArc, 90f, 90f, false, p)
            c.drawArc(rightArc, 0f, 90f, false, p)
            c.drawLine(cornerR, h - off, w - cornerR, h - off, p)
        }
    }

    /** 深陷凹槽 + 3D 柱面金属渐变翻页滚轮 + 微型转轴销钉 + 末位琥珀暖光漫反射。 */
    fun draw3dOdometerDigits(
        c: Canvas,
        startX: Float,
        y: Float,
        digits: String,
        boxW: Float,
        boxH: Float,
        gap: Float,
        fontPx: Float,
    ): Float {
        val totalW = digits.length * boxW + (digits.length - 1) * gap
        val slotPad = 7f
        val slotRect = RectF(startX - slotPad, y - slotPad, startX + totalW + slotPad, y + boxH + slotPad)
        // 深黑圆角内凹槽
        c.drawRoundRect(slotRect, 18f, 18f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(10, 8, 7) })
        c.drawRoundRect(slotRect, 18f, 18f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = 1.6f; color = Color.argb(115, 92, 82, 72)
        })
        c.drawLine(
            slotRect.left + 12f, slotRect.bottom, slotRect.right - 12f, slotRect.bottom,
            Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(74, 168, 152, 136); strokeWidth = 1.5f },
        )

        var curX = startX
        val digitPaint = makeMonoPaint(fontPx, Color.parseColor("#F6F0E8"))
        digits.forEachIndexed { idx, ch ->
            val isLast = idx == digits.lastIndex
            val rect = RectF(curX, y, curX + boxW, y + boxH)
            if (isLast) {
                drawSoftGlowRoundRect(c, rect, 12f, 9f, Color.argb(76, 242, 162, 68))
            }
            val colors = if (isLast) {
                intArrayOf(
                    Color.rgb(42, 24, 14),
                    Color.rgb(92, 54, 28),
                    Color.rgb(112, 68, 34),
                    Color.rgb(74, 42, 22),
                    Color.rgb(32, 18, 10),
                )
            } else {
                intArrayOf(
                    Color.rgb(24, 21, 18),
                    Color.rgb(58, 52, 46),
                    Color.rgb(74, 66, 58),
                    Color.rgb(48, 42, 38),
                    Color.rgb(20, 18, 16),
                )
            }
            c.drawRoundRect(
                rect, 12f, 12f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = LinearGradient(
                        0f, rect.top, 0f, rect.bottom,
                        colors,
                        floatArrayOf(0f, 0.28f, 0.50f, 0.72f, 1f),
                        Shader.TileMode.CLAMP,
                    )
                },
            )
            c.drawRoundRect(rect, 12f, 12f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 2f
                color = if (isLast) Color.argb(215, 238, 164, 78) else Color.argb(175, 112, 100, 88)
            })
            val midY = rect.centerY()
            c.drawLine(rect.left + 2f, midY, rect.right - 2f, midY, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(245, 6, 5, 4); strokeWidth = 3.2f })
            c.drawLine(rect.left + 3f, midY + 2.5f, rect.right - 3f, midY + 2.5f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(28, 255, 255, 255); strokeWidth = 1.4f })
            val pinR = maxOf(2.5f, boxW * 0.042f)
            val pinP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(220, 150, 138, 126) }
            c.drawCircle(rect.left + 1.5f, midY, pinR, pinP)
            c.drawCircle(rect.right - 1.5f, midY, pinR, pinP)

            digitPaint.color = if (isLast) Color.rgb(255, 194, 112) else Color.rgb(246, 240, 232)
            drawCenteredText(c, rect, ch.toString(), digitPaint)
            curX += boxW + gap
        }
        return curX - gap
    }

    /** 圆角深陷物理凹槽 + 上下双排精密刻度 + 发光琥珀实体条 + 立体高光倒三角游标。 */
    fun drawRecessedRulerProgress(
        c: Canvas,
        x0: Float,
        x1: Float,
        y: Float,
        h: Float,
        ratio: Float,
        amber: Int,
    ) {
        val safeR = ratio.coerceIn(0f, 1f)
        val groove = RectF(x0, y, x1, y + h)
        c.drawRoundRect(groove, 12f, 12f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(16, 13, 11) })
        c.drawRoundRect(groove, 12f, 12f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = 2f; color = Color.argb(132, 92, 82, 72)
        })
        c.drawLine(x0 + 14f, y + 2f, x1 - 14f, y + 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(235, 0, 0, 0); strokeWidth = 2.6f })
        c.drawLine(x0 + 14f, y + h, x1 - 14f, y + h, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(72, 176, 160, 144); strokeWidth = 1.6f })

        val padIn = 10f
        val span = (x1 - x0 - padIn * 2f).coerceAtLeast(10f)
        val barW = maxOf(8f, span * safeR)
        val barRect = RectF(x0 + padIn, groove.centerY() - 5f, x0 + padIn + barW, groove.centerY() + 5f)
        if (safeR > 0f) {
            drawSoftGlowRoundRect(c, barRect, 5f, 7f, Color.argb(135, Color.red(amber), Color.green(amber), Color.blue(amber)))
            c.drawRoundRect(
                barRect, 5f, 5f,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = LinearGradient(
                        barRect.left, 0f, barRect.right, 0f,
                        Color.rgb(255, 206, 120),
                        amber,
                        Shader.TileMode.CLAMP,
                    )
                },
            )
        }

        val ticks = 40
        val step = span / ticks
        for (i in 0..ticks) {
            val tx = x0 + padIn + i * step
            val major = i % 5 == 0
            val th = if (major) h * 0.28f else h * 0.16f
            val active = (i.toFloat() / ticks) <= safeR
            val tp = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = if (active) Color.rgb(248, 186, 98) else Color.argb(175, 112, 100, 88)
                strokeWidth = if (major) 3.4f else 1.8f
                strokeCap = Paint.Cap.ROUND
            }
            c.drawLine(tx, y + 3f, tx, y + 3f + th, tp)
            c.drawLine(tx, y + h - 3f - th, tx, y + h - 3f, tp)
        }

        val px = x0 + padIn + span * safeR
        val ptr = Path().apply {
            moveTo(px, y + 4f)
            lineTo(px - 12f, y - 16f)
            lineTo(px + 12f, y - 16f)
            close()
        }
        c.drawPath(ptr, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(255, 198, 108) })
        c.drawPath(ptr, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = 1.6f; color = Color.argb(215, 92, 52, 20)
        })
        c.drawLine(px - 9f, y - 14.5f, px + 9f, y - 14.5f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(220, 255, 238, 198); strokeWidth = 2f })
    }

    /** 实心高对比亮琥珀金属胶囊（配深黑粗字）。 */
    fun drawAmberSolidBadge(c: Canvas, rect: RectF, text: String, textSize: Float) {
        val r = rect.height() / 2f
        c.drawRoundRect(rect, r, r, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(238, 166, 78) })
        c.drawLine(rect.left + r * 0.65f, rect.top + 2.2f, rect.right - r * 0.65f, rect.top + 2.2f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(195, 255, 228, 168); strokeWidth = 1.8f
        })
        drawCenteredText(c, rect, text, makeBoldTextPaint(textSize, Color.rgb(28, 20, 14)))
    }

    /** 精密双层斜切倒角金属外壳 + 四角立体一字槽螺丝。 */
    fun drawMachinedBezel(c: Canvas, w: Float, h: Float, cornerR: Float, inset: Float, screwR: Float) {
        c.drawRoundRect(
            RectF(3f, 3f, w - 3f, h - 3f),
            cornerR - 2f, cornerR - 2f,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE; strokeWidth = 2.4f; color = Color.argb(92, 130, 118, 106)
            },
        )
        val ir = (cornerR - inset).coerceAtLeast(16f)
        c.drawRoundRect(
            RectF(inset, inset, w - inset, h - inset),
            ir, ir,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE; strokeWidth = 3.2f; color = Color.argb(212, 14, 12, 10)
            },
        )
        c.drawRoundRect(
            RectF(inset + 3f, inset + 3f, w - inset - 3f, h - inset - 3f),
            (ir - 3f).coerceAtLeast(12f), (ir - 3f).coerceAtLeast(12f),
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE; strokeWidth = 1.4f; color = Color.argb(60, 148, 134, 118)
            },
        )
        val sp = inset + screwR * 3.1f
        drawSlottedScrew(c, sp, sp, screwR, 32f)
        drawSlottedScrew(c, w - sp, sp, screwR, -28f)
        drawSlottedScrew(c, sp, h - sp, screwR, 65f)
        drawSlottedScrew(c, w - sp, h - sp, screwR, -42f)
    }

    /** 标准 Code 128 条形码绘制（干净锐利）。 */
    fun drawCode128Barcode(c: Canvas, x: Float, y: Float, w: Float, h: Float, color: Int, vertical: Boolean = false) {
        val totalUnits = CODE128_5201314.sumOf { it - '0' }.toFloat().coerceAtLeast(1f)
        val p = Paint().apply { this.color = color; style = Paint.Style.FILL; isAntiAlias = false }
        if (!vertical) {
            val unit = w / totalUnits
            var bx = x
            for (i in CODE128_5201314.indices) {
                val bw = (CODE128_5201314[i] - '0') * unit
                if (i % 2 == 0) c.drawRect(bx, y, min(x + w, bx + bw), y + h, p)
                bx += bw
            }
        } else {
            val unit = h / totalUnits
            var by = y
            for (i in CODE128_5201314.indices) {
                val bh = (CODE128_5201314[i] - '0') * unit
                if (i % 2 == 0) c.drawRect(x, by, x + w, min(y + h, by + bh), p)
                by += bh
            }
        }
    }

    /** 微型矢量日历图标。 */
    fun drawMiniCalendarIcon(c: Canvas, x: Float, y: Float, size: Float, color: Int) {
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color; style = Paint.Style.STROKE; strokeWidth = maxOf(1.6f, size * 0.09f)
        }
        c.drawRoundRect(RectF(x, y + size * 0.16f, x + size, y + size), size * 0.18f, size * 0.18f, p)
        c.drawLine(x + size * 0.28f, y, x + size * 0.28f, y + size * 0.30f, p)
        c.drawLine(x + size * 0.72f, y, x + size * 0.72f, y + size * 0.30f, p)
        c.drawLine(x + size * 0.10f, y + size * 0.44f, x + size * 0.90f, y + size * 0.44f, p)
    }

    /** 矢量心形路径填充。 */
    fun drawHeart(c: Canvas, cx: Float, cy: Float, size: Float, color: Int) {
        val path = Path()
        for (i in 0..48) {
            val t = (i / 48.0) * 2.0 * PI
            val hx = 16.0 * Math.pow(sin(t), 3.0)
            val hy = -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
            val px = (cx + hx * size / 32.0).toFloat()
            val py = (cy + hy * size / 32.0).toFloat()
            if (i == 0) path.moveTo(px, py) else path.lineTo(px, py)
        }
        path.close()
        c.drawPath(path, Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color })
    }

    /** 带外发光的心形游标。 */
    fun drawGlowHeart(c: Canvas, cx: Float, cy: Float, size: Float, color: Int) {
        val path = Path()
        for (i in 0..40) {
            val t = (i / 40.0) * 2.0 * PI
            val hx = 16.0 * Math.pow(sin(t), 3.0)
            val hy = -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
            val px = (cx + hx * size * 1.15 / 32.0).toFloat()
            val py = (cy + hy * size * 1.15 / 32.0).toFloat()
            if (i == 0) path.moveTo(px, py) else path.lineTo(px, py)
        }
        path.close()
        c.drawPath(
            path,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                this.color = Color.argb(128, Color.red(color), Color.green(color), Color.blue(color))
                maskFilter = BlurMaskFilter(maxOf(4f, size * 0.24f), BlurMaskFilter.Blur.NORMAL)
            },
        )
        drawHeart(c, cx, cy, size, color)
    }

    /** 精致四芒星（用于星空/圣诞/演唱会高光点缀）。 */
    fun drawFourPointStar(c: Canvas, cx: Float, cy: Float, outerR: Float, color: Int, glow: Boolean = false) {
        val innerR = outerR * 0.24f
        val path = Path()
        for (i in 0 until 8) {
            val ang = i * PI / 4.0 - PI / 2.0
            val rr = if (i % 2 == 0) outerR else innerR
            val px = cx + (cos(ang) * rr).toFloat()
            val py = cy + (sin(ang) * rr).toFloat()
            if (i == 0) path.moveTo(px, py) else path.lineTo(px, py)
        }
        path.close()
        if (glow) {
            c.drawPath(
                path,
                Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    this.color = Color.argb(130, Color.red(color), Color.green(color), Color.blue(color))
                    maskFilter = BlurMaskFilter(maxOf(3f, outerR * 0.45f), BlurMaskFilter.Blur.NORMAL)
                },
            )
        }
        c.drawPath(path, Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color })
    }

    /** 五瓣樱花花瓣（带微淡花蕊与旋转）。 */
    fun drawFivePetalSakura(c: Canvas, cx: Float, cy: Float, r: Float, rotDeg: Float, alpha: Int = 210) {
        c.save()
        c.translate(cx, cy)
        c.rotate(rotDeg)
        val petalP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(alpha, 248, 178, 200) }
        val innerP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb((alpha * 0.7f).toInt(), 255, 224, 234) }
        for (i in 0 until 5) {
            c.save()
            c.rotate(i * 72f)
            val p = Path().apply {
                moveTo(0f, 0f)
                cubicTo(-r * 0.52f, -r * 0.35f, -r * 0.42f, -r * 1.05f, 0f, -r * 0.90f)
                cubicTo(r * 0.42f, -r * 1.05f, r * 0.52f, -r * 0.35f, 0f, 0f)
                close()
            }
            c.drawPath(p, petalP)
            c.restore()
        }
        c.drawCircle(0f, 0f, r * 0.22f, innerP)
        c.drawCircle(0f, 0f, r * 0.10f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(alpha, 218, 118, 146) })
        c.restore()
    }

    /** 中式红金灯笼（挂绳 + 金盖 + 渐变灯体 + 竖骨筋 + 金底托 + 双流苏）。 */
    fun drawChineseLantern(c: Canvas, cx: Float, topY: Float, w: Float, h: Float) {
        val ropeEnd = topY + h * 0.18f
        val gold = Color.rgb(244, 202, 112)
        c.drawLine(cx, topY, cx, ropeEnd, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = gold; strokeWidth = 2.2f })
        val bodyRect = RectF(cx - w / 2f, ropeEnd + 3f, cx + w / 2f, ropeEnd + 3f + h * 0.62f)
        // 暖光晕
        drawSoftGlowRoundRect(c, bodyRect, bodyRect.height() * 0.46f, 8f, Color.argb(85, 248, 178, 82))
        c.drawOval(
            bodyRect,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = RadialGradient(
                    bodyRect.centerX() - w * 0.14f, bodyRect.centerY() - h * 0.08f, w * 0.72f,
                    intArrayOf(Color.rgb(236, 78, 56), Color.rgb(190, 32, 26), Color.rgb(138, 18, 16)),
                    floatArrayOf(0f, 0.58f, 1f),
                    Shader.TileMode.CLAMP,
                )
            },
        )
        // 竖向金色筋线
        val ribP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(95, 248, 212, 128); style = Paint.Style.STROKE; strokeWidth = 1.2f
        }
        c.drawOval(RectF(cx - w * 0.24f, bodyRect.top + 2f, cx + w * 0.24f, bodyRect.bottom - 2f), ribP)
        c.drawLine(cx, bodyRect.top + 2f, cx, bodyRect.bottom - 2f, ribP)
        // 金色顶盖与底托
        val capW = w * 0.46f
        c.drawRoundRect(RectF(cx - capW / 2f, ropeEnd, cx + capW / 2f, ropeEnd + 6f), 2f, 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = gold })
        c.drawRoundRect(RectF(cx - capW / 2f, bodyRect.bottom - 3f, cx + capW / 2f, bodyRect.bottom + 3f), 2f, 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = gold })
        // 金红流苏
        val tTop = bodyRect.bottom + 3f
        val tBot = topY + h
        c.drawLine(cx, tTop, cx, tBot, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = gold; strokeWidth = 2f; strokeCap = Paint.Cap.ROUND })
        c.drawLine(cx - 2.5f, tTop + 4f, cx - 3.5f, tBot - 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(224, 146, 62); strokeWidth = 1.3f })
        c.drawLine(cx + 2.5f, tTop + 4f, cx + 3.5f, tBot - 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(224, 146, 62); strokeWidth = 1.3f })
    }

    /** 复古双环圆形朱红印章。 */
    fun drawDoubleRingRoundStamp(
        c: Canvas,
        cx: Float,
        cy: Float,
        r: Float,
        topLine: String,
        botLine: String,
        color: Int,
        rotDeg: Float = -8f,
    ) {
        c.save()
        c.translate(cx, cy)
        c.rotate(rotDeg)
        c.drawCircle(0f, 0f, r, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = maxOf(2.4f, r * 0.08f); this.color = color
            pathEffect = android.graphics.DiscretePathEffect(4f, 0.45f)
        })
        c.drawCircle(0f, 0f, r * 0.84f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = maxOf(1.2f, r * 0.036f)
            this.color = Color.argb(185, Color.red(color), Color.green(color), Color.blue(color))
        })
        val dotP = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color }
        c.drawCircle(-r * 0.62f, 0f, maxOf(1.8f, r * 0.045f), dotP)
        c.drawCircle(r * 0.62f, 0f, maxOf(1.8f, r * 0.045f), dotP)
        val fp = makeBoldTextPaint(r * 0.40f, color)
        if (botLine.isEmpty()) {
            drawCenteredText(c, RectF(-r * 0.72f, -r * 0.5f, r * 0.72f, r * 0.5f), topLine, fp)
        } else {
            drawCenteredText(c, RectF(-r * 0.72f, -r * 0.54f, r * 0.72f, 2f), topLine, fp)
            drawCenteredText(c, RectF(-r * 0.72f, -2f, r * 0.72f, r * 0.54f), botLine, fp)
        }
        c.restore()
    }

    /** 水平虚线辅助。 */
    fun drawDashedH(
        c: Canvas,
        x0: Float,
        x1: Float,
        y: Float,
        color: Int,
        width: Float,
        intervals: FloatArray = floatArrayOf(10f, 8f),
    ) {
        c.drawLine(
            x0, y, x1, y,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                this.color = color
                strokeWidth = width
                pathEffect = DashPathEffect(intervals, 0f)
            },
        )
    }

    /** 带柔和底影的圆形位图头像（内置 `isRecycled` 防御）。 */
    fun drawCircleAvatarWithShadow(c: Canvas, bmp: Bitmap, x: Float, y: Float, size: Float) {
        if (bmp.isRecycled) return
        val dst = RectF(x, y, x + size, y + size)
        drawSoftDropShadowOval(c, dst, 0f, size * 0.04f, size * 0.08f, Color.argb(66, 54, 28, 22))
        c.drawCircle(dst.centerX(), dst.centerY(), size / 2f + 3f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#FFFCF6") })
        c.save()
        val path = Path().apply { addCircle(dst.centerX(), dst.centerY(), size / 2f, Path.Direction.CW) }
        c.clipPath(path)
        c.drawBitmap(bmp, null, dst, Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG))
        c.restore()
    }

    /** 将目标区域居中绘制文字（精确垂直居中）。 */
    fun drawCenteredText(c: Canvas, box: RectF, text: String, paint: Paint) {
        val bounds = Rect()
        paint.getTextBounds(text, 0, text.length, bounds)
        val tw = paint.measureText(text)
        val x = box.left + (box.width() - tw) / 2f
        val y = box.centerY() - (bounds.top + bounds.bottom) / 2f
        c.drawText(text, x, y, paint)
    }

    /** 构造圆形透明遮罩裁剪后的圆角矩形路径（用于撕口票根与撕页日历）。 */
    fun buildRoundedNotchedClipPath(w: Float, h: Float, cornerR: Float, notchY: Float, notchR: Float): Path {
        val p = Path().apply { addRoundRect(RectF(0f, 0f, w, h), cornerR, cornerR, Path.Direction.CW) }
        if (notchR > 0f) {
            val holes = Path().apply {
                addCircle(0f, notchY, notchR, Path.Direction.CW)
                addCircle(w, notchY, notchR, Path.Direction.CW)
            }
            p.op(holes, Path.Op.DIFFERENCE)
        }
        return p
    }

    /** 统一绘制文本画笔。 */
    fun makeTextPaint(sizePx: Float, color: Int): TextPaint =
        TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            this.color = color
            textSize = sizePx
        }

    /** 统一绘制粗体文本画笔。 */
    fun makeBoldTextPaint(sizePx: Float, color: Int): TextPaint =
        TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            this.color = color
            textSize = sizePx
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }

    /** 统一绘制等宽粗体画笔。 */
    fun makeMonoPaint(sizePx: Float, color: Int): TextPaint =
        TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            this.color = color
            textSize = sizePx
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        }

    /** 统一绘制展示字体画笔。 */
    fun makeDisplayPaint(sizePx: Float, color: Int, tf: Typeface): Paint =
        Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            this.color = color
            textSize = sizePx
            typeface = tf
        }
}
