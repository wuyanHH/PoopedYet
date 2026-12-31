package com.poopedyet.app.widget

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.net.Uri
import android.util.LruCache
import androidx.core.content.FileProvider
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawChineseLantern
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawFivePetalSakura
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawFourPointStar
import com.poopedyet.app.widget.WidgetCraftPrimitives.drawGrainOverlay
import java.io.File
import java.io.FileOutputStream
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

/**
 * 四款节日/季节限定皮肤（春节红金 / 中秋月夜 / 圣诞松红 / 樱花季）
 * 高精静态氛围装饰底图渲染器（带 16 槽 LRU 缓存，零重复分配）。
 *
 * 设计红线：所有节日元素严格收敛于四角与边沿，中心文字区保持纯净高对比（≥ 4.5:1）。
 */
internal object SeasonDecorRenderer {

    private val cache = LruCache<String, Bitmap>(8)

    /**
     * 桌面下发专用：将节日装饰底图落盘至 `cacheDir/time_widgets` 并通过 FileProvider URI 下发，
     * 彻底避免 Android 12+ `RemoteViews(sizeMap)` 合并 3 档大图击穿 Binder 1MB 事务上限。
     * 注意：返回的 `bmp` 属于 [cache] 共享缓存，写盘后严禁调用 `recycle()`。
     */
    fun getOrCreateSeasonUri(
        context: Context,
        widgetId: Int,
        skinId: String,
        sizeMode: String,
        bgStart: Int,
        bgEnd: Int,
        grantUri: (Context, Uri) -> Unit,
        cleanupStale: (Context, File, String, String) -> Unit,
    ): Uri? = runCatching {
        val sig = "season_v1|$skinId|$sizeMode|$bgStart|$bgEnd".hashCode().toUInt().toString(16)
        val dir = File(context.cacheDir, "time_widgets").apply { if (!exists()) mkdirs() }
        val prefix = "season_${widgetId}_${sizeMode}_"
        val outFile = File(dir, "$prefix$sig.png")
        if (!outFile.exists() || outFile.length() <= 0L) {
            val bmp = getOrRenderBitmap(skinId, sizeMode, bgStart, bgEnd)
            FileOutputStream(outFile).use { fos ->
                bmp.compress(Bitmap.CompressFormat.PNG, 92, fos)
            }
        }
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", outFile)
        grantUri(context, uri)
        cleanupStale(context, dir, prefix, outFile.name)
        uri
    }.getOrNull()

    /** 获取或绘制按规格分档的节日装饰背景位图。 */
    fun getOrRenderBitmap(
        skinId: String,
        sizeMode: String,
        bgStart: Int,
        bgEnd: Int,
    ): Bitmap {
        val (w, h) = when (sizeMode) {
            TimeSpecialThemeRenderer.SIZE_WIDE -> 640 to 308
            TimeSpecialThemeRenderer.SIZE_LARGE -> 420 to 420
            else -> 360 to 360
        }
        val key = "$skinId|$sizeMode|$bgStart|$bgEnd"
        cache.get(key)?.takeIf { !it.isRecycled }?.let { return it }
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        val wf = w.toFloat()
        val hf = h.toFloat()
        val cornerR = when (sizeMode) {
            TimeSpecialThemeRenderer.SIZE_LARGE -> 36f
            TimeSpecialThemeRenderer.SIZE_WIDE -> 34f
            else -> 40f
        }
        c.save()
        c.clipPath(Path().apply { addRoundRect(RectF(0f, 0f, wf, hf), cornerR, cornerR, Path.Direction.CW) })
        c.drawRect(
            0f, 0f, wf, hf,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(0f, 0f, wf, hf, bgStart, bgEnd, Shader.TileMode.CLAMP)
            },
        )
        drawGrainOverlay(c, wf, hf, WidgetCraftPrimitives.paperGrainShader, 0.16f)

        when (skinId) {
            "season_spring_festival" -> drawSpringFestival(c, wf, hf)
            "season_mid_autumn" -> drawMidAutumn(c, wf, hf)
            "season_christmas" -> drawChristmas(c, wf, hf)
            "season_sakura" -> drawSakura(c, wf, hf)
        }
        c.restore()
        cache.put(key, bmp)
        return bmp
    }

    /** 春节红金：四角金色回纹边角 + 顶部左右成对挂绳红金中式灯笼 + 淡金祥云。 */
    private fun drawSpringFestival(c: Canvas, w: Float, h: Float) {
        val gold = Color.argb(135, 244, 202, 112)
        val goldP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = gold; style = Paint.Style.STROKE; strokeWidth = 2.4f }
        // 四角中式回纹装饰角框
        val ins = 14f
        val arm = 28f
        c.drawLine(ins, ins, ins + arm, ins, goldP)
        c.drawLine(ins, ins, ins, ins + arm, goldP)
        c.drawLine(w - ins, ins, w - ins - arm, ins, goldP)
        c.drawLine(w - ins, ins, w - ins, ins + arm, goldP)
        c.drawLine(ins, h - ins, ins + arm, h - ins, goldP)
        c.drawLine(ins, h - ins, ins, h - ins - arm, goldP)
        c.drawLine(w - ins, h - ins, w - ins - arm, h - ins, goldP)
        c.drawLine(w - ins, h - ins, w - ins, h - ins - arm, goldP)

        // 左右成对红金中式灯笼
        val lw = min(w, h) * 0.105f
        val lh = lw * 1.95f
        drawChineseLantern(c, w * 0.11f, 0f, lw, lh)
        drawChineseLantern(c, w - w * 0.11f, 0f, lw, lh * 0.86f)

        // 底部淡金祥云弧线
        val cloudP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(38, 248, 216, 138); style = Paint.Style.STROKE; strokeWidth = 2.4f }
        c.drawCircle(w * 0.22f, h + 18f, 52f, cloudP)
        c.drawCircle(w * 0.30f, h + 26f, 40f, cloudP)
        c.drawCircle(w * 0.78f, h + 14f, 58f, cloudP)
    }

    /** 中秋月夜：右上柔光满月与双层月晕 + 斜逸桂花枝剪影 + 底部柔雾山云与微星。 */
    private fun drawMidAutumn(c: Canvas, w: Float, h: Float) {
        val mx = w * 0.82f
        val my = h * 0.24f
        val mr = min(w, h) * 0.14f
        // 双层柔光月晕
        c.drawCircle(mx, my, mr * 2.1f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = RadialGradient(mx, my, mr * 2.1f, Color.argb(85, 245, 203, 120), Color.argb(0, 245, 203, 120), Shader.TileMode.CLAMP)
        })
        c.drawCircle(mx, my, mr, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = RadialGradient(mx - mr * 0.25f, my - mr * 0.25f, mr * 1.4f, Color.rgb(255, 244, 204), Color.rgb(238, 194, 108), Shader.TileMode.CLAMP)
        })

        // 零星夜空微星
        val starP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(145, 255, 244, 212) }
        c.drawCircle(w * 0.14f, h * 0.18f, 2.2f, starP)
        c.drawCircle(w * 0.26f, h * 0.12f, 1.8f, starP)
        c.drawCircle(w * 0.56f, h * 0.14f, 2.0f, starP)
        drawFourPointStar(c, w * 0.64f, h * 0.18f, 7f, Color.argb(185, 248, 224, 168))

        // 右侧斜逸桂花枝 + 淡金桂花点
        val branchP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(165, 16, 24, 42); style = Paint.Style.STROKE; strokeWidth = 4.2f; strokeCap = Paint.Cap.ROUND
        }
        val bPath = Path().apply {
            moveTo(w + 6f, h * 0.42f)
            quadTo(w * 0.84f, h * 0.34f, w * 0.72f, h * 0.38f)
        }
        c.drawPath(bPath, branchP)
        val osmanthusP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(195, 245, 206, 118) }
        c.drawCircle(w * 0.76f, h * 0.36f, 4.5f, osmanthusP)
        c.drawCircle(w * 0.79f, h * 0.33f, 3.8f, osmanthusP)
        c.drawCircle(w * 0.83f, h * 0.35f, 4.2f, osmanthusP)
        c.drawCircle(w * 0.87f, h * 0.38f, 3.6f, osmanthusP)

        // 底部柔雾山云
        val cloud = Path().apply {
            moveTo(0f, h)
            lineTo(0f, h * 0.84f)
            quadTo(w * 0.25f, h * 0.76f, w * 0.50f, h * 0.86f)
            quadTo(w * 0.78f, h * 0.78f, w, h * 0.85f)
            lineTo(w, h)
            close()
        }
        c.drawPath(cloud, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(54, 18, 28, 52) })
    }

    /** 圣诞松红：顶角手绘松针枝与三联红浆果 + 细腻六角雪花与微光金星。 */
    private fun drawChristmas(c: Canvas, w: Float, h: Float) {
        // 顶左松针枝 + 三联红浆果
        val pineP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(155, 62, 118, 86); strokeWidth = 2.6f; strokeCap = Paint.Cap.ROUND }
        for (i in 0..8) {
            val ang = Math.toRadians((12 + i * 16).toDouble())
            val len = 38f + (i % 2) * 14f
            c.drawLine(0f, 0f, (cos(ang) * len).toFloat(), (sin(ang) * len).toFloat(), pineP)
        }
        val berryP = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(206, 62, 56) }
        c.drawCircle(24f, 22f, 6.5f, berryP)
        c.drawCircle(35f, 18f, 5.8f, berryP)
        c.drawCircle(30f, 32f, 5.5f, berryP)

        // 右下与右上错落细腻六角雪花
        fun drawSnowflake(cx: Float, cy: Float, r: Float, alpha: Int) {
            val sp = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(alpha, 240, 248, 245); strokeWidth = 1.6f; strokeCap = Paint.Cap.ROUND }
            for (i in 0 until 6) {
                val a = i * PI / 3.0
                c.drawLine(cx - (cos(a) * r).toFloat(), cy - (sin(a) * r).toFloat(), cx + (cos(a) * r).toFloat(), cy + (sin(a) * r).toFloat(), sp)
            }
        }
        drawSnowflake(w * 0.86f, h * 0.22f, 14f, 145)
        drawSnowflake(w * 0.91f, h * 0.72f, 18f, 110)
        drawSnowflake(w * 0.14f, h * 0.80f, 12f, 105)
        drawFourPointStar(c, w * 0.78f, h * 0.14f, 10f, Color.argb(185, 240, 198, 116), glow = true)
    }

    /** 樱花季：右上纤细深棕樱花枝剪影 + 沿对角轻盈飘落的五瓣樱花花瓣。 */
    private fun drawSakura(c: Canvas, w: Float, h: Float) {
        val branchP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(150, 116, 78, 72); style = Paint.Style.STROKE; strokeWidth = 4.2f; strokeCap = Paint.Cap.ROUND
        }
        val b = Path().apply {
            moveTo(w + 6f, h * 0.14f)
            quadTo(w * 0.82f, h * 0.18f, w * 0.68f, h * 0.10f)
        }
        c.drawPath(b, branchP)
        c.drawLine(w * 0.82f, h * 0.17f, w * 0.78f, h * 0.26f, branchP.apply { strokeWidth = 2.6f })

        // 枝头盛开与轻盈飘落的樱花
        drawFivePetalSakura(c, w * 0.72f, h * 0.12f, 16f, 12f, 215)
        drawFivePetalSakura(c, w * 0.80f, h * 0.25f, 14f, -20f, 200)
        drawFivePetalSakura(c, w * 0.90f, h * 0.18f, 19f, 34f, 190)
        drawFivePetalSakura(c, w * 0.12f, h * 0.76f, 13f, -14f, 150)
        drawFivePetalSakura(c, w * 0.84f, h * 0.82f, 12f, 45f, 145)
        drawFivePetalSakura(c, w * 0.24f, h * 0.88f, 9f, 22f, 120)
    }
}
