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
    /** 进行中「完成/达成」主按钮底色（与计时文本亮绿 [live] 语义分离，确保深浅模式下盖字高对比度） */
    val liveFill: Int = live,
    /** 进行中「完成/达成」主按钮前景色 */
    val onLiveFill: Int = Color.WHITE,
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

    /** 纯 Kotlin 十六进制颜色解析（兼容 `#RRGGBB` / `#AARRGGBB`，纯 JVM 单元测试可直接执行）。 */
    internal fun parseHexColor(hex: String, fallback: Int): Int {
        val raw = hex.trim().removePrefix("#")
        return when (raw.length) {
            6 -> raw.toLongOrNull(16)?.let { (0xFF000000L or it).toInt() } ?: fallback
            8 -> raw.toLongOrNull(16)?.toInt() ?: fallback
            else -> fallback
        }
    }

    /** 计算颜色的 WCAG 2.1 相对亮度（0.0 ~ 1.0）。 */
    internal fun relativeLuminance(color: Int): Double {
        fun channel(v: Int): Double {
            val s = v / 255.0
            return if (s <= 0.03928) s / 12.92 else Math.pow((s + 0.055) / 1.055, 2.4)
        }
        val r = channel((color ushr 16) and 0xFF)
        val g = channel((color ushr 8) and 0xFF)
        val b = channel(color and 0xFF)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /** 计算两个不透明颜色之间的 WCAG 2.1 对比度（1.0 ~ 21.0）。 */
    internal fun contrastRatio(a: Int, b: Int): Double {
        val la = relativeLuminance(a)
        val lb = relativeLuminance(b)
        val hi = maxOf(la, lb)
        val lo = minOf(la, lb)
        return (hi + 0.05) / (lo + 0.05)
    }

    /** 在纯白与深炭黑之间选择对背景 [bg] 对比度更高的前景色。 */
    internal fun pickHighContrastOnColor(bg: Int): Int {
        val darkInk = 0xFF1A1613.toInt()
        val whiteRatio = contrastRatio(0xFFFFFFFF.toInt(), bg)
        val darkRatio = contrastRatio(darkInk, bg)
        return if (whiteRatio >= darkRatio) 0xFFFFFFFF.toInt() else darkInk
    }

    /**
     * 若前景色 [fg] 对背景 [bg] 的对比度低于 [minRatio]，
     * 按步长向纯白（[preferLight] 为 true）或深炭黑平滑插值直至达标。
     */
    internal fun ensureMinContrast(
        fg: Int,
        bg: Int,
        minRatio: Double,
        preferLight: Boolean,
    ): Int {
        if (contrastRatio(fg, bg) >= minRatio) return fg
        val target = if (preferLight) 0xFFFFFFFF.toInt() else 0xFF1A1613.toInt()
        var best = fg
        var bestRatio = contrastRatio(fg, bg)
        for (step in 1..20) {
            val ratio = step * 0.05f
            val candidate = blend(fg, target, ratio)
            val cr = contrastRatio(candidate, bg)
            if (cr >= minRatio) return candidate
            if (cr > bestRatio) {
                bestRatio = cr
                best = candidate
            }
        }
        return if (contrastRatio(target, bg) > bestRatio) target else best
    }

    /**
     * 解析指定打卡小组件皮肤的「浅色 / 深色」双模式调色板，
     * 供 API 31+ `RemoteViews.setColorInt` 原子级随系统深浅色即时切换，杜绝底色与文字色撕裂。
     */
    fun resolvePair(
        context: Context,
        snapshot: JSONObject?,
        skinId: String,
    ): Pair<PoopWidgetPalette, PoopWidgetPalette> {
        val appTheme = snapshot?.optJSONObject("appTheme")
        return when (skinId) {
            "classic" -> resolveClassicPalette(false) to resolveClassicPalette(true)
            "material_you" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                resolveMaterialYou(context, false) to resolveMaterialYou(context, true)
            } else {
                val p = resolveFollowApp(context, appTheme, false)
                val d = resolveFollowApp(context, appTheme, true)
                when (appTheme?.optString("themeMode", "system") ?: "system") {
                    "dark" -> d to d
                    "light" -> p to p
                    else -> p to d
                }
            }
            "poop_roll", "poop_bristol", "poop_streak", "poop_sticky" -> {
                val p = resolve(context, snapshot, skinId)
                p to p
            }
            else -> {
                when (appTheme?.optString("themeMode", "system") ?: "system") {
                    "dark" -> {
                        val d = resolveFollowApp(context, appTheme, true)
                        d to d
                    }
                    "light" -> {
                        val l = resolveFollowApp(context, appTheme, false)
                        l to l
                    }
                    else -> resolveFollowApp(context, appTheme, false) to resolveFollowApp(context, appTheme, true)
                }
            }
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
            return resolveClassicPalette(dark)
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
                liveFill = Color.parseColor("#2F7A4F"),
                onLiveFill = Color.WHITE,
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
                liveFill = Color.parseColor("#2F7A4F"),
                onLiveFill = Color.WHITE,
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
                brandFill = Color.parseColor("#9A6321"),
                brandInk = Color.parseColor("#F2C478"),
                brandSoft = Color.parseColor("#42311D"),
                live = Color.parseColor("#6AD092"),
                onBrand = Color.WHITE,
                line = Color.parseColor("#4F3D29"),
                isDark = true,
                liveFill = Color.parseColor("#2F7A4F"),
                onLiveFill = Color.WHITE,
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
                liveFill = Color.parseColor("#2F7A4F"),
                onLiveFill = Color.WHITE,
            )
        }

        return resolveFollowApp(context, appTheme, dark)
    }

    /** 解析「跟随主题（follow_app）」指定明暗模式下的完整调色板（内建 WCAG 对比度保护）。 */
    internal fun resolveFollowApp(
        context: Context?,
        appTheme: JSONObject?,
        dark: Boolean,
    ): PoopWidgetPalette {
        val tokensObj = if (dark) {
            appTheme?.optJSONObject("tokensDark") ?: appTheme?.optJSONObject("tokens")
        } else {
            appTheme?.optJSONObject("tokensLight") ?: appTheme?.optJSONObject("tokens")
        }
        if (tokensObj != null) {
            val card = parseColor(tokensObj, "surface", if (dark) "#231E1B" else "#FFFFFF")
            val surface2 = parseColor(tokensObj, "surface2", if (dark) "#2C2521" else "#F7F1E7")
            val line = parseColor(tokensObj, "line", if (dark) "#352D26" else "#E9DDCA")
            val rawLive = parseColor(tokensObj, "live", if (dark) "#5CB37E" else "#3F7A57")
            val cardLiveBg = parseColor(tokensObj, "liveSoft", if (dark) "#182D20" else "#E1EDE5")
            val rawInk = parseColor(tokensObj, "ink", if (dark) "#ECE4D9" else "#2E2622")
            val rawInk2 = parseColor(tokensObj, "ink2", if (dark) "#BFB09F" else "#6B5B4E")
            val rawInk3 = parseColor(tokensObj, "ink3", if (dark) "#B0A69E" else "#756552")
            val brandFill = parseColor(tokensObj, "brandFill", "#A85F29")
            val rawBrandInk = parseColor(tokensObj, "brandInk", if (dark) "#F09A55" else "#9A5219")
            val brandSoft = parseColor(tokensObj, "brandSoft", if (dark) "#3D2717" else "#F7E5D2")

            val ink = ensureMinContrast(rawInk, card, 7.0, preferLight = dark)
            val ink2 = ensureMinContrast(rawInk2, card, 4.8, preferLight = dark)
            val ink3 = ensureMinContrast(rawInk3, card, if (dark) 5.2 else 4.5, preferLight = dark)
            val liveTextOnCard = ensureMinContrast(rawLive, card, 4.5, preferLight = dark)
            val liveText = ensureMinContrast(liveTextOnCard, cardLiveBg, 5.0, preferLight = dark)
            val rawLiveFill = if (dark) 0xFF2F7A4F.toInt() else rawLive
            val liveFill = if (contrastRatio(0xFFFFFFFF.toInt(), rawLiveFill) >= 4.5) {
                rawLiveFill
            } else {
                ensureMinContrast(rawLiveFill, 0xFFFFFFFF.toInt(), 4.5, preferLight = false)
            }
            val onBrand = pickHighContrastOnColor(brandFill)
            val onLiveFill = pickHighContrastOnColor(liveFill)
            val brandInk = ensureMinContrast(rawBrandInk, card, 4.5, preferLight = dark)

            return PoopWidgetPalette(
                skinId = "follow_app",
                cardBg = card,
                cardBorder = line,
                cardLiveBg = cardLiveBg,
                cardLiveBorder = liveText,
                surface2 = surface2,
                ink = ink,
                ink2 = ink2,
                ink3 = ink3,
                brandFill = brandFill,
                brandInk = brandInk,
                brandSoft = brandSoft,
                live = liveText,
                onBrand = onBrand,
                line = line,
                isDark = dark,
                liveFill = liveFill,
                onLiveFill = onLiveFill,
            )
        }

        // 兜底：兼容不含 tokens 字段的旧快照
        val primaryHex = appTheme?.optString("primaryHex", "#A85F29")?.takeIf { it.isNotEmpty() } ?: "#A85F29"
        val brandFill = runCatching { Color.parseColor(primaryHex) }.getOrDefault(Color.parseColor("#A85F29"))
        val base = resolveClassicPalette(dark)
        val onBrand = pickHighContrastOnColor(brandFill)
        return base.copy(
            skinId = "follow_app",
            brandFill = brandFill,
            brandInk = ensureMinContrast(
                if (dark) blend(brandFill, Color.WHITE, 0.35f) else brandFill,
                base.cardBg,
                4.5,
                preferLight = dark,
            ),
            brandSoft = Color.argb(if (dark) 62 else 40, Color.red(brandFill), Color.green(brandFill), Color.blue(brandFill)),
            onBrand = onBrand,
        )
    }

    /** Android 12+ 系统动态取色（供打卡小组件与时光小组件共同复用，内建深浅色独立对比度兜底）。 */
    fun resolveMaterialYou(context: Context, dark: Boolean): PoopWidgetPalette {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            return resolveClassicPalette(dark)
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
        val rawInk = ContextCompat.getColor(
            context,
            if (dark) android.R.color.system_neutral1_50 else android.R.color.system_neutral1_900,
        )
        val rawInk2 = ContextCompat.getColor(
            context,
            if (dark) android.R.color.system_neutral1_200 else android.R.color.system_neutral1_700,
        )
        val rawInk3 = ContextCompat.getColor(
            context,
            if (dark) android.R.color.system_neutral1_300 else android.R.color.system_neutral1_600,
        )
        val brandFill = ContextCompat.getColor(
            context,
            if (dark) android.R.color.system_accent1_600 else android.R.color.system_accent1_700,
        )
        val rawBrandInk = ContextCompat.getColor(
            context,
            if (dark) android.R.color.system_accent1_200 else android.R.color.system_accent1_700,
        )
        val brandSoft = ContextCompat.getColor(
            context,
            if (dark) android.R.color.system_accent1_800 else android.R.color.system_accent1_100,
        )
        // 显式指定高对比度深浅绿色，避免误读进程当前 uiMode 下的 R.color.widget_live
        val live = if (dark) Color.parseColor("#6AD092") else Color.parseColor("#2F7A4F")
        val liveFill = Color.parseColor("#2F7A4F")
        val liveSoft = if (dark) Color.parseColor("#182D20") else Color.parseColor("#E1EDE5")
        val onBrand = pickHighContrastOnColor(brandFill)
        val onLiveFill = pickHighContrastOnColor(liveFill)
        return PoopWidgetPalette(
            skinId = "material_you",
            cardBg = surface,
            cardBorder = border,
            cardLiveBg = liveSoft,
            cardLiveBorder = live,
            surface2 = surface2,
            ink = ensureMinContrast(rawInk, surface, 7.0, preferLight = dark),
            ink2 = ensureMinContrast(rawInk2, surface, 5.0, preferLight = dark),
            ink3 = ensureMinContrast(rawInk3, surface, 4.8, preferLight = dark),
            brandFill = brandFill,
            brandInk = ensureMinContrast(rawBrandInk, surface, 4.5, preferLight = dark),
            brandSoft = brandSoft,
            live = ensureMinContrast(live, liveSoft, 4.5, preferLight = dark),
            onBrand = onBrand,
            line = border,
            isDark = dark,
            liveFill = liveFill,
            onLiveFill = onLiveFill,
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

    /**
     * 显式按明暗模式解析经典（classic）皮肤调色板，严格对齐 `values/colors.xml`
     * 与 `values-night/colors.xml`，不依赖当前进程 `uiMode` 防止深浅色切换撕裂。
     */
    internal fun resolveClassicPalette(dark: Boolean): PoopWidgetPalette {
        return if (dark) {
            PoopWidgetPalette(
                skinId = "classic",
                cardBg = 0xFF1C1917.toInt(),
                cardBorder = 0xFF3A342F.toInt(),
                cardLiveBg = 0xFF302B28.toInt(),
                cardLiveBorder = 0xFF5CB37E.toInt(),
                surface2 = 0xFF302B28.toInt(),
                ink = 0xFFF5F1EC.toInt(),
                ink2 = 0xFFC8BFB6.toInt(),
                ink3 = 0xFFB0A69E.toInt(),
                brandFill = 0xFFA85F29.toInt(),
                brandInk = 0xFFF0A05C.toInt(),
                brandSoft = 0xFF3A2716.toInt(),
                live = 0xFF5CB37E.toInt(),
                onBrand = 0xFFFFFFFF.toInt(),
                line = 0xFF3A342F.toInt(),
                isDark = true,
                liveFill = 0xFF2F7A4F.toInt(),
                onLiveFill = 0xFFFFFFFF.toInt(),
            )
        } else {
            PoopWidgetPalette(
                skinId = "classic",
                cardBg = 0xFFFFFFFF.toInt(),
                cardBorder = 0xFFECE6E0.toInt(),
                cardLiveBg = 0xFFF5F2EF.toInt(),
                cardLiveBorder = 0xFF2F7A4F.toInt(),
                surface2 = 0xFFF5F2EF.toInt(),
                ink = 0xFF1A1613.toInt(),
                ink2 = 0xFF5F5852.toInt(),
                ink3 = 0xFF6F665E.toInt(),
                brandFill = 0xFFA85F29.toInt(),
                brandInk = 0xFF8F4A15.toInt(),
                brandSoft = 0xFFFDF0E4.toInt(),
                live = 0xFF2F7A4F.toInt(),
                onBrand = 0xFFFFFFFF.toInt(),
                line = 0xFFECE6E0.toInt(),
                isDark = false,
                liveFill = 0xFF2F7A4F.toInt(),
                onLiveFill = 0xFFFFFFFF.toInt(),
            )
        }
    }

    /** 双模式原子级文本着色：API 31+ 随系统深浅色即时切换，低版本使用当前模式色值。 */
    fun setDynamicTextColor(
        views: RemoteViews,
        viewId: Int,
        lightColor: Int,
        darkColor: Int,
        isCurrentlyDark: Boolean,
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && lightColor != darkColor) {
            views.setColorInt(viewId, "setTextColor", lightColor, darkColor)
        } else {
            views.setTextColor(viewId, if (isCurrentlyDark) darkColor else lightColor)
        }
    }

    /** 经典模式条件文本着色：API 31+ 保留 `@color/` 动态资源引用，避免写死 ARGB 整数造成切换撕裂。 */
    fun setClassicTextColorRes(
        views: RemoteViews,
        viewId: Int,
        colorRes: Int,
        context: Context,
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            views.setColorStateList(viewId, "setTextColor", colorRes)
        } else {
            views.setTextColor(viewId, ContextCompat.getColor(context, colorRes))
        }
    }

    /** 双模式原子级 `ImageView` 着色：API 31+ 随系统深浅色即时切换。 */
    fun setDynamicColorFilter(
        views: RemoteViews,
        viewId: Int,
        lightColor: Int,
        darkColor: Int,
        isCurrentlyDark: Boolean,
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && lightColor != darkColor) {
            views.setColorInt(viewId, "setColorFilter", lightColor, darkColor)
        } else {
            views.setInt(viewId, "setColorFilter", if (isCurrentlyDark) darkColor else lightColor)
        }
    }

    /** 双模式原子级背景色设置：API 31+ 随系统深浅色即时切换。 */
    fun setDynamicBackgroundColor(
        views: RemoteViews,
        viewId: Int,
        lightColor: Int,
        darkColor: Int,
        isCurrentlyDark: Boolean,
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && lightColor != darkColor) {
            views.setColorInt(viewId, "setBackgroundColor", lightColor, darkColor)
        } else {
            views.setInt(viewId, "setBackgroundColor", if (isCurrentlyDark) darkColor else lightColor)
        }
    }

    /** 为任意圆角矢量底图 ImageView 应用着色并设为可见（单色重载）。 */
    fun applyTintedDrawable(views: RemoteViews, viewId: Int, drawableRes: Int, color: Int) {
        views.setViewVisibility(viewId, View.VISIBLE)
        views.setImageViewResource(viewId, drawableRes)
        views.setInt(viewId, "setColorFilter", color)
    }

    /** 为任意圆角矢量底图 ImageView 应用双模式原子着色并设为可见。 */
    fun applyTintedDrawable(
        views: RemoteViews,
        viewId: Int,
        drawableRes: Int,
        lightColor: Int,
        darkColor: Int,
        isCurrentlyDark: Boolean,
    ) {
        views.setViewVisibility(viewId, View.VISIBLE)
        views.setImageViewResource(viewId, drawableRes)
        setDynamicColorFilter(views, viewId, lightColor, darkColor, isCurrentlyDark)
    }

    /** 专属皮肤背景装饰位图缓存（按皮肤、状态、指标桶与目标比例复用，避免每次刷新重复分配）。 */
    private val decorBitmapCache = android.util.LruCache<String, android.graphics.Bitmap>(16)

    /** 应用可着色卡片背景与描边层（单调色板重载）。 */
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
        todayCount: Int = 0,
    ) {
        applyCardBackground(
            views = views,
            bgViewId = bgViewId,
            strokeViewId = strokeViewId,
            lightPalette = palette,
            darkPalette = palette,
            isCurrentlyDark = palette.isDark,
            isLive = isLive,
            lastBristolType = lastBristolType,
            streakDays = streakDays,
            aspectW = aspectW,
            aspectH = aspectH,
            todayCount = todayCount,
        )
    }

    /** 应用可着色卡片背景与描边层（4 款专属皮肤附加轻量 Canvas 装饰纹，其余走双模式原子矢量着色）。 */
    fun applyCardBackground(
        views: RemoteViews,
        bgViewId: Int,
        strokeViewId: Int,
        lightPalette: PoopWidgetPalette,
        darkPalette: PoopWidgetPalette,
        isCurrentlyDark: Boolean,
        isLive: Boolean,
        lastBristolType: Int? = null,
        streakDays: Int = 0,
        aspectW: Int = 240,
        aspectH: Int = 160,
        todayCount: Int = 0,
    ) {
        val activePalette = if (isCurrentlyDark) darkPalette else lightPalette
        if (activePalette.skinId in exclusiveSkins) {
            val bmp = getOrRenderExclusiveDecorBitmap(
                activePalette, isLive, lastBristolType, streakDays, aspectW, aspectH, todayCount,
            )
            views.setViewVisibility(bgViewId, View.VISIBLE)
            views.setInt(bgViewId, "setColorFilter", 0)
            views.setImageViewBitmap(bgViewId, bmp)
            applyTintedDrawable(
                views,
                strokeViewId,
                R.drawable.bg_widget_card_stroke_tintable,
                if (isLive) lightPalette.cardLiveBorder else lightPalette.cardBorder,
                if (isLive) darkPalette.cardLiveBorder else darkPalette.cardBorder,
                isCurrentlyDark,
            )
            return
        }
        applyTintedDrawable(
            views,
            bgViewId,
            R.drawable.bg_widget_card_tintable,
            if (isLive) lightPalette.cardLiveBg else lightPalette.cardBg,
            if (isLive) darkPalette.cardLiveBg else darkPalette.cardBg,
            isCurrentlyDark,
        )
        applyTintedDrawable(
            views,
            strokeViewId,
            R.drawable.bg_widget_card_stroke_tintable,
            if (isLive) lightPalette.cardLiveBorder else lightPalette.cardBorder,
            if (isLive) darkPalette.cardLiveBorder else darkPalette.cardBorder,
            isCurrentlyDark,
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
        todayCount: Int,
    ): android.graphics.Bitmap {
        val w = aspectW.coerceIn(64, 360)
        val h = aspectH.coerceIn(48, 360)
        val streakBucket = when {
            streakDays >= 30 -> 4
            streakDays >= 7 -> 3
            streakDays >= 3 -> 2
            streakDays >= 1 -> 1
            else -> 0
        }
        val rollBucket = todayCount.coerceIn(0, 5)
        val bg = if (isLive) p.cardLiveBg else p.cardBg
        val key = "${p.skinId}|$bg|${if (p.skinId == "poop_bristol") lastBristolType ?: 4 else 0}|$streakBucket|$rollBucket|${w}x$h"
        decorBitmapCache.get(key)?.takeIf { !it.isRecycled }?.let { return it }
        val bmp = renderExclusiveDecorBitmap(p, isLive, lastBristolType, streakDays, w, h, todayCount)
        decorBitmapCache.put(key, bmp)
        return bmp
    }

    /** 生成轻量化打卡专属皮肤背景装饰位图（严控避让中心文字/计时器/按钮热区，最大约 360×360×4）。 */
    private fun renderExclusiveDecorBitmap(
        p: PoopWidgetPalette,
        isLive: Boolean,
        lastBristolType: Int?,
        streakDays: Int,
        w: Int,
        h: Int,
        todayCount: Int,
    ): android.graphics.Bitmap {
        val bmp = android.graphics.Bitmap.createBitmap(w, h, android.graphics.Bitmap.Config.ARGB_8888)
        val c = android.graphics.Canvas(bmp)
        val wf = w.toFloat()
        val hf = h.toFloat()
        val rect = android.graphics.RectF(0f, 0f, wf, hf)
        val cornerPx = kotlin.math.min(w, h) * 0.14f
        val clip = android.graphics.Path().apply {
            addRoundRect(rect, cornerPx, cornerPx, android.graphics.Path.Direction.CW)
        }
        c.save()
        c.clipPath(clip)
        c.drawColor(if (isLive) p.cardLiveBg else p.cardBg)
        WidgetCraftPrimitives.drawGrainOverlay(c, wf, hf, WidgetCraftPrimitives.paperGrainShader, 0.14f)

        when (p.skinId) {
            "poop_roll" -> {
                // 暖米卷纸压花菱形淡纹 + 右侧边缘立体卷纸圆筒 + 动态展开撕痕齿线
                val embP = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(24, 152, 122, 92)
                    strokeWidth = 1.2f
                }
                var x = -hf
                while (x < wf + hf) {
                    c.drawLine(x, 0f, x + hf * 0.6f, hf, embP)
                    c.drawLine(x + hf * 0.6f, 0f, x, hf, embP)
                    x += 28f
                }
                val dashP = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(82, 138, 108, 78)
                    strokeWidth = 2f
                    pathEffect = android.graphics.DashPathEffect(floatArrayOf(6f, 5f), 0f)
                }
                val segments = todayCount.coerceIn(1, 5)
                for (i in 1..segments) {
                    val sy = hf * (i.toFloat() / (segments + 1))
                    c.drawLine(14f, sy, wf - 26f, sy, dashP)
                }
                // 右侧边缘立体卷纸圆筒侧影（带空心纸筒芯）
                val tubeW = kotlin.math.min(20f, wf * 0.085f)
                c.drawRect(
                    wf - tubeW, 0f, wf, hf,
                    android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                        shader = android.graphics.LinearGradient(
                            wf - tubeW, 0f, wf, 0f,
                            intArrayOf(Color.argb(72, 166, 138, 108), Color.argb(18, 255, 252, 245), Color.argb(95, 138, 112, 86)),
                            floatArrayOf(0f, 0.45f, 1f),
                            android.graphics.Shader.TileMode.CLAMP,
                        )
                    },
                )
                c.drawOval(
                    android.graphics.RectF(wf - tubeW + 2f, hf - tubeW * 0.9f, wf - 2f, hf - 4f),
                    android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(135, 162, 128, 96) },
                )
                c.drawOval(
                    android.graphics.RectF(wf - tubeW + 5f, hf - tubeW * 0.7f, wf - 5f, hf - 7f),
                    android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(185, 86, 66, 48) },
                )
            }
            "poop_bristol" -> {
                // 底部 7 格圆角药片健康色卡条（高亮当前 lastBristolType + 微小三角指示标）
                val bandColors = intArrayOf(
                    Color.parseColor("#8B5A2B"),
                    Color.parseColor("#9C6B32"),
                    Color.parseColor("#54A06B"),
                    Color.parseColor("#2E8555"),
                    Color.parseColor("#82B366"),
                    Color.parseColor("#D69E2E"),
                    Color.parseColor("#C05621"),
                )
                val padX = 12f
                val gap = 4f
                val segW = (wf - padX * 2f - gap * 6f) / 7f
                val activeIdx = ((lastBristolType ?: 4) - 1).coerceIn(0, 6)
                val baseBot = hf - 4f
                for (i in 0 until 7) {
                    val isAct = i == activeIdx
                    val segH = if (isAct) 12f else 7f
                    val sx = padX + i * (segW + gap)
                    val sr = android.graphics.RectF(sx, baseBot - segH, sx + segW, baseBot)
                    val baseC = bandColors[i]
                    val col = Color.argb(if (isAct) 240 else 108, Color.red(baseC), Color.green(baseC), Color.blue(baseC))
                    c.drawRoundRect(sr, 4f, 4f, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = col })
                    if (isAct) {
                        c.drawRoundRect(sr, 4f, 4f, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                            style = android.graphics.Paint.Style.STROKE; strokeWidth = 1.4f; color = Color.argb(220, 255, 255, 255)
                        })
                        val tri = android.graphics.Path().apply {
                            moveTo(sr.centerX(), sr.top - 5f)
                            lineTo(sr.centerX() - 4f, sr.top - 1f)
                            lineTo(sr.centerX() + 4f, sr.top - 1f)
                            close()
                        }
                        c.drawPath(tri, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = baseC })
                    }
                }
            }
            "poop_streak" -> {
                // 右上角柔和暖金光晕 + 分档矢量渐变火苗徽章（严格避让文字区）
                val fx = wf - 28f
                val fy = 26f
                c.drawCircle(
                    fx, fy, 42f,
                    android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                        shader = android.graphics.RadialGradient(
                            fx, fy, 42f,
                            Color.argb(if (streakDays >= 7) 105 else 62, 242, 178, 86),
                            Color.argb(0, 242, 178, 86),
                            android.graphics.Shader.TileMode.CLAMP,
                        )
                    },
                )
                val ringP = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(56, 242, 196, 120)
                    style = android.graphics.Paint.Style.STROKE
                    strokeWidth = 2f
                }
                c.drawCircle(fx, fy, 24f, ringP)
                if (streakDays >= 3) c.drawCircle(fx, fy, 36f, ringP)
                if (streakDays >= 7) c.drawCircle(fx, fy, 48f, ringP)
                val scale = when {
                    streakDays >= 30 -> 1.15f
                    streakDays >= 7 -> 1.02f
                    streakDays >= 3 -> 0.90f
                    streakDays >= 1 -> 0.78f
                    else -> 0.68f
                }
                val flamePath = android.graphics.Path().apply {
                    moveTo(fx, fy - 14f * scale)
                    cubicTo(fx + 11f * scale, fy - 2f * scale, fx + 12f * scale, fy + 10f * scale, fx, fy + 13f * scale)
                    cubicTo(fx - 12f * scale, fy + 10f * scale, fx - 11f * scale, fy - 2f * scale, fx, fy - 14f * scale)
                    close()
                }
                val outerColor = if (streakDays > 0) Color.rgb(238, 122, 46) else Color.argb(120, 148, 134, 118)
                val innerColor = if (streakDays > 0) Color.rgb(255, 212, 108) else Color.argb(95, 184, 170, 154)
                c.drawPath(flamePath, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = outerColor })
                val innerPath = android.graphics.Path().apply {
                    moveTo(fx, fy - 4f * scale)
                    cubicTo(fx + 6f * scale, fy + 2f * scale, fx + 6f * scale, fy + 9f * scale, fx, fy + 11f * scale)
                    cubicTo(fx - 6f * scale, fy + 9f * scale, fx - 6f * scale, fy + 2f * scale, fx, fy - 4f * scale)
                    close()
                }
                c.drawPath(innerPath, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = innerColor })
            }
            "poop_sticky" -> {
                // 暖黄便签淡横格线 + 顶部微倾半透明红格纹和纸胶带 + 右下微卷折角
                val lineP = android.graphics.Paint().apply { color = Color.argb(42, 160, 130, 65); strokeWidth = 1.4f }
                c.drawLine(14f, hf * 0.42f, wf - 14f, hf * 0.42f, lineP)
                c.drawLine(14f, hf * 0.62f, wf - 14f, hf * 0.62f, lineP)
                c.drawLine(14f, hf * 0.82f, wf - 28f, hf * 0.82f, lineP)
                // 顶部微倾红格纹和纸胶带
                c.save()
                c.translate(wf * 0.50f, 6f)
                c.rotate(-3f)
                val tapeW = wf * 0.30f
                c.drawRoundRect(
                    android.graphics.RectF(-tapeW / 2f, -10f, tapeW / 2f, 8f),
                    3f, 3f,
                    android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(145, 212, 108, 78) },
                )
                c.drawLine(-tapeW * 0.25f, -10f, -tapeW * 0.25f, 8f, android.graphics.Paint().apply { color = Color.argb(65, 255, 240, 224); strokeWidth = 3f })
                c.drawLine(tapeW * 0.15f, -10f, tapeW * 0.15f, 8f, android.graphics.Paint().apply { color = Color.argb(65, 255, 240, 224); strokeWidth = 3f })
                c.restore()
                // 右下角微卷折角三角与柔影
                val fold = 20f
                val shTri = android.graphics.Path().apply {
                    moveTo(wf - fold - 4f, hf); lineTo(wf, hf - fold - 4f); lineTo(wf, hf); close()
                }
                c.drawPath(shTri, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(46, 98, 76, 36) })
                val foldTri = android.graphics.Path().apply {
                    moveTo(wf - fold, hf); lineTo(wf - fold, hf - fold); lineTo(wf, hf - fold); close()
                }
                c.drawPath(foldTri, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(242, 222, 152) })
                val peelTri = android.graphics.Path().apply {
                    moveTo(wf - fold, hf); lineTo(wf, hf - fold); lineTo(wf, hf); close()
                }
                c.drawPath(peelTri, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(228, 206, 138) })
            }
        }
        c.restore()
        return bmp
    }

    /** 应用可着色主按钮底色（进行中使用高对比度 [PoopWidgetPalette.liveFill]，单调色板重载）。 */
    fun applyActionPill(
        views: RemoteViews,
        pillBgViewId: Int,
        palette: PoopWidgetPalette,
        isLive: Boolean,
    ) {
        applyActionPill(
            views = views,
            pillBgViewId = pillBgViewId,
            lightPalette = palette,
            darkPalette = palette,
            isCurrentlyDark = palette.isDark,
            isLive = isLive,
        )
    }

    /** 应用可着色主按钮底色（双模式原子着色，进行中使用高对比度 [PoopWidgetPalette.liveFill]）。 */
    fun applyActionPill(
        views: RemoteViews,
        pillBgViewId: Int,
        lightPalette: PoopWidgetPalette,
        darkPalette: PoopWidgetPalette,
        isCurrentlyDark: Boolean,
        isLive: Boolean,
    ) {
        applyTintedDrawable(
            views,
            pillBgViewId,
            R.drawable.bg_widget_pill_tintable,
            if (isLive) lightPalette.liveFill else lightPalette.brandFill,
            if (isLive) darkPalette.liveFill else darkPalette.brandFill,
            isCurrentlyDark,
        )
    }

    private fun parseColor(obj: JSONObject, key: String, fallback: String): Int {
        val fb = parseHexColor(fallback, 0xFF1A1613.toInt())
        val raw = obj.optString(key, "").takeIf { it.isNotEmpty() } ?: fallback
        return parseHexColor(raw, fb)
    }

    private fun blend(c1: Int, c2: Int, ratio: Float): Int {
        val r1 = (c1 ushr 16) and 0xFF
        val g1 = (c1 ushr 8) and 0xFF
        val b1 = c1 and 0xFF
        val r2 = (c2 ushr 16) and 0xFF
        val g2 = (c2 ushr 8) and 0xFF
        val b2 = c2 and 0xFF
        val r = (r1 + (r2 - r1) * ratio).toInt().coerceIn(0, 255)
        val g = (g1 + (g2 - g1) * ratio).toInt().coerceIn(0, 255)
        val b = (b1 + (b2 - b1) * ratio).toInt().coerceIn(0, 255)
        return (0xFF shl 24) or (r shl 16) or (g shl 8) or b
    }
}
