package com.poopedyet.app.widget

import android.content.Context
import android.content.res.Configuration
import android.graphics.Color
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import com.poopedyet.app.R
import org.json.JSONObject

/**
 * 打卡小组件（小 2×2 / 中 4×2 / 大 4×4 / 快捷 2×1 / 热力条 4×1）统一调色板与着色器。
 *
 * 与时光小组件共用同一份 `appTheme` 快照令牌与系统动态取色（Material You，Android 12+）逻辑：
 * - `classic`：保留原版白卡 + 焦糖视觉（老用户升级后零外观变化）；
 * - `follow_app`：跟随应用主题色 + 纸张材质 + 深浅模式；
 * - `material_you`：API 31+ 读取系统莫奈取色，低版本自动回退 `follow_app`。
 */
internal data class PoopWidgetPalette(
    val skinId: String,
    val cardBg: Int,
    val cardBorder: Int,
    val cardLiveBg: Int,
    val cardLiveBorder: Int,
    val surface2: Int,
    val ink: Int,
    val ink2: Int,
    val ink3: Int,
    val brandFill: Int,
    val brandInk: Int,
    val brandSoft: Int,
    val live: Int,
    val onBrand: Int,
    val line: Int,
    val isDark: Boolean,
)

internal object PoopWidgetStyler {

    val baseSkins: List<String> = listOf(
        "classic",
        "follow_app",
        "material_you",
        "poop_roll",
        "poop_bristol",
        "poop_streak",
        "poop_sticky",
    )

    val exclusiveSkins: Set<String> = setOf(
        "poop_roll",
        "poop_bristol",
        "poop_streak",
        "poop_sticky",
    )

    fun availableSkinsForDevice(): List<String> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            baseSkins
        } else {
            baseSkins.filterNot { it == "material_you" }
        }

    /** 打卡小组件皮肤的中文短标签，供配置页与管理页统一展示。 */
    fun skinLabel(skinId: String): String = when (skinId) {
        "follow_app" -> "跟随主题"
        "material_you" -> "动态取色"
        "poop_roll" -> "卷纸手帐"
        "poop_bristol" -> "健康色带"
        "poop_streak" -> "连续打卡"
        "poop_sticky" -> "便签贴纸"
        else -> "经典"
    }

    /** 规范化皮肤 ID：低版本不支持 `material_you` 时自动回落 `follow_app`。 */
    fun normalizeSkinId(raw: String?): String {
        val candidate = raw?.takeIf { it.isNotBlank() } ?: "classic"
        if (candidate == "material_you" && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            return "follow_app"
        }
        return candidate
    }

    fun isNightMode(context: Context, appTheme: JSONObject?): Boolean {
        val mode = appTheme?.optString("themeMode", "system") ?: "system"
        return when (mode) {
            "dark" -> true
            "light" -> false
            else -> (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
                Configuration.UI_MODE_NIGHT_YES
        }
    }

    /** 解析指定打卡小组件皮肤对应的完整色板。 */
    fun resolve(
        context: Context,
        snapshot: JSONObject?,
        skinId: String,
    ): PoopWidgetPalette {
        val appTheme = snapshot?.optJSONObject("appTheme")
        val dark = isNightMode(context, appTheme)

        if (skinId == "material_you" && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            return resolveMaterialYou(context, dark)
        }

        if (skinId == "classic") {
            return resolveClassic(context)
        }

        when (skinId) {
            "poop_roll" -> return PoopWidgetPalette(
                skinId = "poop_roll",
                cardBg = Color.parseColor("#FFFCF5"),
                cardBorder = Color.parseColor("#DFD5C3"),
                cardLiveBg = Color.parseColor("#E3F0E7"),
                cardLiveBorder = Color.parseColor("#3F7A57"),
                surface2 = Color.parseColor("#F5EFE4"),
                ink = Color.parseColor("#2B241E"),
                ink2 = Color.parseColor("#5F5246"),
                ink3 = Color.parseColor("#766758"),
                brandFill = Color.parseColor("#8D5B34"),
                brandInk = Color.parseColor("#7F4920"),
                brandSoft = Color.parseColor("#F2E4D2"),
                live = Color.parseColor("#3B7451"),
                onBrand = Color.WHITE,
                line = Color.parseColor("#DFD5C3"),
                isDark = false,
            )
            "poop_bristol" -> return PoopWidgetPalette(
                skinId = "poop_bristol",
                cardBg = Color.parseColor("#F6FAF8"),
                cardBorder = Color.parseColor("#C6DCD2"),
                cardLiveBg = Color.parseColor("#E1F0E6"),
                cardLiveBorder = Color.parseColor("#2F6F49"),
                surface2 = Color.parseColor("#E9F2EE"),
                ink = Color.parseColor("#1C2F26"),
                ink2 = Color.parseColor("#3E584B"),
                ink3 = Color.parseColor("#546E61"),
                brandFill = Color.parseColor("#2E6A4C"),
                brandInk = Color.parseColor("#24593E"),
                brandSoft = Color.parseColor("#D9ECE2"),
                live = Color.parseColor("#2A6F49"),
                onBrand = Color.WHITE,
                line = Color.parseColor("#C6DCD2"),
                isDark = false,
            )
            "poop_streak" -> return PoopWidgetPalette(
                skinId = "poop_streak",
                cardBg = Color.parseColor("#231D18"),
                cardBorder = Color.parseColor("#7D5B32"),
                cardLiveBg = Color.parseColor("#182C21"),
                cardLiveBorder = Color.parseColor("#55A375"),
                surface2 = Color.parseColor("#302720"),
                ink = Color.parseColor("#FAF2E4"),
                ink2 = Color.parseColor("#D6C3A5"),
                ink3 = Color.parseColor("#B59F7E"),
                brandFill = Color.parseColor("#B97A2E"),
                brandInk = Color.parseColor("#F2C478"),
                brandSoft = Color.parseColor("#42311D"),
                live = Color.parseColor("#5BB07E"),
                onBrand = Color.WHITE,
                line = Color.parseColor("#4F3D29"),
                isDark = true,
            )
            "poop_sticky" -> return PoopWidgetPalette(
                skinId = "poop_sticky",
                cardBg = Color.parseColor("#FFF8DC"),
                cardBorder = Color.parseColor("#E6D49A"),
                cardLiveBg = Color.parseColor("#E5F2E8"),
                cardLiveBorder = Color.parseColor("#3E7855"),
                surface2 = Color.parseColor("#F6EAC0"),
                ink = Color.parseColor("#352B14"),
                ink2 = Color.parseColor("#63522B"),
                ink3 = Color.parseColor("#746136"),
                brandFill = Color.parseColor("#A45222"),
                brandInk = Color.parseColor("#8E4215"),
                brandSoft = Color.parseColor("#F4DEBA"),
                live = Color.parseColor("#3B7451"),
                onBrand = Color.WHITE,
                line = Color.parseColor("#E6D49A"),
                isDark = false,
            )
        }

        // 默认 follow_app：优先读取快照下发的双套完整 tokens（tokensLight / tokensDark）
        val tokensObj = if (dark) {
            appTheme?.optJSONObject("tokensDark") ?: appTheme?.optJSONObject("tokens")
        } else {
            appTheme?.optJSONObject("tokensLight") ?: appTheme?.optJSONObject("tokens")
        }
        if (tokensObj != null) {
            val card = parseColor(tokensObj, "surface", if (dark) "#231E1B" else "#FFFFFF")
            val surface2 = parseColor(tokensObj, "surface2", if (dark) "#2C2521" else "#F7F1E7")
            val line = parseColor(tokensObj, "line", if (dark) "#352D26" else "#E9DDCA")
            val live = parseColor(tokensObj, "live", if (dark) "#4E9A6F" else "#3F7A57")
            val liveSoft = parseColor(tokensObj, "liveSoft", if (dark) "#182D20" else "#E1EDE5")
            return PoopWidgetPalette(
                skinId = "follow_app",
                cardBg = card,
                cardBorder = line,
                cardLiveBg = liveSoft,
                cardLiveBorder = live,
                surface2 = surface2,
                ink = parseColor(tokensObj, "ink", if (dark) "#ECE4D9" else "#2E2622"),
                ink2 = parseColor(tokensObj, "ink2", if (dark) "#BFB09F" else "#6B5B4E"),
                ink3 = parseColor(tokensObj, "ink3", if (dark) "#968878" else "#756552"),
                brandFill = parseColor(tokensObj, "brandFill", "#A85F29"),
                brandInk = parseColor(tokensObj, "brandInk", if (dark) "#F09A55" else "#9A5219"),
                brandSoft = parseColor(tokensObj, "brandSoft", if (dark) "#3D2717" else "#F7E5D2"),
                live = live,
                onBrand = Color.WHITE,
                line = line,
                isDark = dark,
            )
        }

        // 兜底：兼容不含 tokens 字段的旧快照
        val primaryHex = appTheme?.optString("primaryHex", "#A85F29")?.takeIf { it.isNotEmpty() } ?: "#A85F29"
        val brandFill = runCatching { Color.parseColor(primaryHex) }.getOrDefault(Color.parseColor("#A85F29"))
        return resolveClassic(context).copy(
            skinId = "follow_app",
            brandFill = brandFill,
            brandInk = if (dark) blend(brandFill, Color.WHITE, 0.28f) else brandFill,
            brandSoft = Color.argb(if (dark) 62 else 40, Color.red(brandFill), Color.green(brandFill), Color.blue(brandFill)),
        )
    }

    /** Android 12+ 系统动态取色（供打卡小组件与时光小组件共同复用）。 */
    fun resolveMaterialYou(context: Context, dark: Boolean): PoopWidgetPalette {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            return resolveClassic(context)
        }
        val surface = ContextCompat.getColor(
            context,
            if (dark) android.R.color.system_neutral1_900 else android.R.color.system_neutral1_50,
        )
        val surface2 = ContextCompat.getColor(
            context,
            if (dark) android.R.color.system_neutral1_800 else android.R.color.system_neutral1_100,
        )
        val border = ContextCompat.getColor(
            context,
            if (dark) android.R.color.system_neutral1_700 else android.R.color.system_neutral1_200,
        )
        val ink = ContextCompat.getColor(
            context,
            if (dark) android.R.color.system_neutral1_50 else android.R.color.system_neutral1_900,
        )
        val ink2 = ContextCompat.getColor(
            context,
            if (dark) android.R.color.system_neutral1_200 else android.R.color.system_neutral1_700,
        )
        val ink3 = ContextCompat.getColor(
            context,
            if (dark) android.R.color.system_neutral1_300 else android.R.color.system_neutral1_600,
        )
        val brandFill = ContextCompat.getColor(
            context,
            if (dark) android.R.color.system_accent1_600 else android.R.color.system_accent1_700,
        )
        val brandInk = ContextCompat.getColor(
            context,
            if (dark) android.R.color.system_accent1_200 else android.R.color.system_accent1_700,
        )
        val brandSoft = ContextCompat.getColor(
            context,
            if (dark) android.R.color.system_accent1_800 else android.R.color.system_accent1_100,
        )
        val live = ContextCompat.getColor(context, R.color.widget_live)
        val liveSoft = if (dark) Color.parseColor("#182D20") else Color.parseColor("#E1EDE5")
        return PoopWidgetPalette(
            skinId = "material_you",
            cardBg = surface,
            cardBorder = border,
            cardLiveBg = liveSoft,
            cardLiveBorder = live,
            surface2 = surface2,
            ink = ink,
            ink2 = ink2,
            ink3 = ink3,
            brandFill = brandFill,
            brandInk = brandInk,
            brandSoft = brandSoft,
            live = live,
            onBrand = Color.WHITE,
            line = border,
            isDark = dark,
        )
    }

    /** 将 Android 12+ 系统动态取色转换为时光小组件 `TimeWidgetRenderer.SkinPalette`。 */
    fun resolveTimeMaterialYouPalette(context: Context, dark: Boolean): TimeWidgetRenderer.SkinPalette {
        val p = resolveMaterialYou(context, dark)
        return TimeWidgetRenderer.SkinPalette(
            bgResId = if (dark) R.drawable.bg_time_skin_dark else R.drawable.bg_time_skin_paper,
            bgStart = p.cardBg,
            bgEnd = blend(p.cardBg, p.brandSoft, 0.35f),
            border = p.cardBorder,
            ink = p.ink,
            ink2 = p.ink2,
            accent = p.brandInk,
            accentSoft = p.brandSoft,
            badgeBg = p.brandFill,
            badgeText = p.onBrand,
            track = Color.argb(60, Color.red(p.brandInk), Color.green(p.brandInk), Color.blue(p.brandInk)),
            tape = Color.argb(180, Color.red(p.brandInk), Color.green(p.brandInk), Color.blue(p.brandInk)),
        )
    }

    private fun resolveClassic(context: Context): PoopWidgetPalette {
        val paper = ContextCompat.getColor(context, R.color.widget_paper)
        val line = ContextCompat.getColor(context, R.color.widget_line)
        val live = ContextCompat.getColor(context, R.color.widget_live)
        val surface2 = ContextCompat.getColor(context, R.color.widget_surface_2)
        val isDark = (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES
        return PoopWidgetPalette(
            skinId = "classic",
            cardBg = paper,
            cardBorder = line,
            cardLiveBg = surface2,
            cardLiveBorder = live,
            surface2 = surface2,
            ink = ContextCompat.getColor(context, R.color.widget_ink),
            ink2 = ContextCompat.getColor(context, R.color.widget_ink_2),
            ink3 = ContextCompat.getColor(context, R.color.widget_ink_3),
            brandFill = ContextCompat.getColor(context, R.color.widget_brand_fill),
            brandInk = ContextCompat.getColor(context, R.color.widget_brand_ink),
            brandSoft = ContextCompat.getColor(context, R.color.widget_brand_soft),
            live = live,
            onBrand = ContextCompat.getColor(context, R.color.widget_on_brand),
            line = line,
            isDark = isDark,
        )
    }

    /** 为任意圆角矢量底图 ImageView 应用着色并设为可见。 */
    fun applyTintedDrawable(views: RemoteViews, viewId: Int, drawableRes: Int, color: Int) {
        views.setViewVisibility(viewId, View.VISIBLE)
        views.setImageViewResource(viewId, drawableRes)
        views.setInt(viewId, "setColorFilter", color)
    }

    /** 专属皮肤背景装饰位图缓存（按皮肤、状态、指标桶与目标比例复用，避免每次刷新重复分配，B9）。 */
    private val decorBitmapCache = android.util.LruCache<String, android.graphics.Bitmap>(16)

    /** 应用可着色卡片背景与描边层（4 款专属皮肤附加按目标比例绘制的轻量 Canvas 装饰纹，其余走纯矢量着色）。 */
    fun applyCardBackground(
        views: RemoteViews,
        bgViewId: Int,
        strokeViewId: Int,
        palette: PoopWidgetPalette,
        isLive: Boolean,
        lastBristolType: Int? = null,
        streakDays: Int = 0,
        aspectW: Int = 240,
        aspectH: Int = 160,
    ) {
        if (palette.skinId in exclusiveSkins) {
            val bmp = getOrRenderExclusiveDecorBitmap(
                palette, isLive, lastBristolType, streakDays, aspectW, aspectH,
            )
            views.setViewVisibility(bgViewId, View.VISIBLE)
            views.setInt(bgViewId, "setColorFilter", 0)
            views.setImageViewBitmap(bgViewId, bmp)
            applyTintedDrawable(
                views,
                strokeViewId,
                R.drawable.bg_widget_card_stroke_tintable,
                if (isLive) palette.cardLiveBorder else palette.cardBorder,
            )
            return
        }
        applyTintedDrawable(
            views,
            bgViewId,
            R.drawable.bg_widget_card_tintable,
            if (isLive) palette.cardLiveBg else palette.cardBg,
        )
        applyTintedDrawable(
            views,
            strokeViewId,
            R.drawable.bg_widget_card_stroke_tintable,
            if (isLive) palette.cardLiveBorder else palette.cardBorder,
        )
    }

    /** 获取或生成按真实比例分档的打卡专属皮肤装饰位图（带 16 槽 LRU 缓存，消除 fitXY 圆环拉伸与穿角）。 */
    private fun getOrRenderExclusiveDecorBitmap(
        p: PoopWidgetPalette,
        isLive: Boolean,
        lastBristolType: Int?,
        streakDays: Int,
        aspectW: Int,
        aspectH: Int,
    ): android.graphics.Bitmap {
        val w = aspectW.coerceIn(64, 360)
        val h = aspectH.coerceIn(48, 360)
        val streakBucket = when {
            streakDays >= 7 -> 3
            streakDays >= 3 -> 2
            else -> 1
        }
        val bg = if (isLive) p.cardLiveBg else p.cardBg
        val key = "${p.skinId}|$bg|${if (p.skinId == "poop_bristol") lastBristolType ?: 4 else 0}|$streakBucket|${w}x$h"
        decorBitmapCache.get(key)?.takeIf { !it.isRecycled }?.let { return it }
        val bmp = renderExclusiveDecorBitmap(p, isLive, lastBristolType, streakDays, w, h)
        decorBitmapCache.put(key, bmp)
        return bmp
    }

    /** 生成轻量化打卡专属皮肤背景装饰位图（按真实宽高比与动态圆角绘制，避免圆环椭圆化；最大约 360×360×4 ≤ 506KB）。 */
    private fun renderExclusiveDecorBitmap(
        p: PoopWidgetPalette,
        isLive: Boolean,
        lastBristolType: Int?,
        streakDays: Int,
        w: Int,
        h: Int,
    ): android.graphics.Bitmap {
        val bmp = android.graphics.Bitmap.createBitmap(w, h, android.graphics.Bitmap.Config.ARGB_8888)
        val c = android.graphics.Canvas(bmp)
        val rect = android.graphics.RectF(0f, 0f, w.toFloat(), h.toFloat())
        val cornerPx = kotlin.math.min(w, h) * 0.14f
        val clip = android.graphics.Path().apply {
            addRoundRect(rect, cornerPx, cornerPx, android.graphics.Path.Direction.CW)
        }
        c.save()
        c.clipPath(clip)
        c.drawColor(if (isLive) p.cardLiveBg else p.cardBg)

        when (p.skinId) {
            "poop_roll" -> {
                // 卷纸压花水平虚线撕痕
                val dashP = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(68, 138, 114, 86)
                    strokeWidth = 2f
                    pathEffect = android.graphics.DashPathEffect(floatArrayOf(8f, 6f), 0f)
                }
                c.drawLine(14f, h * 0.34f, w - 14f, h * 0.34f, dashP)
                c.drawLine(14f, h * 0.72f, w - 14f, h * 0.72f, dashP)
            }
            "poop_bristol" -> {
                // 底部 7 段布里斯托健康色带（1..7 型，高亮最新一次分型）
                val bandColors = intArrayOf(
                    Color.parseColor("#8B5A2B"),
                    Color.parseColor("#9C6B32"),
                    Color.parseColor("#54A06B"),
                    Color.parseColor("#2E8555"),
                    Color.parseColor("#82B366"),
                    Color.parseColor("#D69E2E"),
                    Color.parseColor("#C05621"),
                )
                val segW = w / 7f
                val activeIdx = ((lastBristolType ?: 4) - 1).coerceIn(0, 6)
                for (i in 0 until 7) {
                    val alpha = if (i == activeIdx) 235 else 95
                    val bp = android.graphics.Paint().apply {
                        color = Color.argb(alpha, Color.red(bandColors[i]), Color.green(bandColors[i]), Color.blue(bandColors[i]))
                    }
                    val topY = if (i == activeIdx) h - 10f else h - 6f
                    c.drawRect(i * segW, topY, (i + 1) * segW, h.toFloat(), bp)
                }
            }
            "poop_streak" -> {
                // 右上角暖金弧纹装饰（随连续天数递增环数）
                val ringP = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(55, 242, 196, 120)
                    style = android.graphics.Paint.Style.STROKE
                    strokeWidth = 3f
                }
                c.drawCircle(w - 18f, 18f, 38f, ringP)
                if (streakDays >= 3) c.drawCircle(w - 18f, 18f, 58f, ringP)
                if (streakDays >= 7) c.drawCircle(w - 18f, 18f, 78f, ringP)
            }
            "poop_sticky" -> {
                // 顶部暖红半透明和纸胶带 + 淡横格线
                c.drawRect(w * 0.34f, 0f, w * 0.66f, 10f, android.graphics.Paint().apply {
                    color = Color.argb(120, 212, 114, 78)
                })
                val lineP = android.graphics.Paint().apply { color = Color.argb(38, 160, 130, 65); strokeWidth = 1.5f }
                c.drawLine(14f, h * 0.45f, w - 14f, h * 0.45f, lineP)
                c.drawLine(14f, h * 0.65f, w - 14f, h * 0.65f, lineP)
            }
        }
        c.restore()
        return bmp
    }

    /** 应用可着色主按钮底色。 */
    fun applyActionPill(
        views: RemoteViews,
        pillBgViewId: Int,
        palette: PoopWidgetPalette,
        isLive: Boolean,
    ) {
        applyTintedDrawable(
            views,
            pillBgViewId,
            R.drawable.bg_widget_pill_tintable,
            if (isLive) palette.live else palette.brandFill,
        )
    }

    private fun parseColor(obj: JSONObject, key: String, fallback: String): Int {
        val raw = obj.optString(key, "").takeIf { it.isNotEmpty() } ?: fallback
        return runCatching { Color.parseColor(raw) }.getOrDefault(Color.parseColor(fallback))
    }

    private fun blend(c1: Int, c2: Int, ratio: Float): Int {
        val r = (Color.red(c1) + (Color.red(c2) - Color.red(c1)) * ratio).toInt().coerceIn(0, 255)
        val g = (Color.green(c1) + (Color.green(c2) - Color.green(c1)) * ratio).toInt().coerceIn(0, 255)
        val b = (Color.blue(c1) + (Color.blue(c2) - Color.blue(c1)) * ratio).toInt().coerceIn(0, 255)
        return Color.rgb(r, g, b)
    }
}
