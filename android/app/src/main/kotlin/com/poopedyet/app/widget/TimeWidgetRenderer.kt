package com.poopedyet.app.widget

import android.app.ActivityOptions
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import com.poopedyet.app.R
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * 4 款时光主题桌面小组件的原生响应式 `RemoteViews` 渲染引擎。
 *
 * 核心特性：
 * 1. 普通模板由原生 `RemoteViews` 承载 `match_parent × match_parent` + `24dp` 圆角皮肤背景，100% 贴满桌面格；
 * 2. 见面票根（`ticket`）模板底层铺设透明画布绘制的真实票纸底图：左右半圆撕口 + 上下打孔小卡口 + 垂直虚线，
 *    并内置「老式红票（K520 普快 + 菱形防伪网纹 + 条形码）」与「新式蓝票（G520 复兴号 + 湖蓝高铁带 + 迷你二维码）」；
 * 3. 相恋时光卡（`love`）采用高信息密度 3 层结构（双头像+始于胶囊 / 超大天数+下个里程碑小卡 / 阶段进度条+达成日）；
 * 4. API 31+ 通过 `RemoteViews(Map<SizeF, RemoteViews>)` 自动在方卡与宽卡间无缝切换。
 */
internal object TimeWidgetRenderer {

    @Volatile
    private var cachedDisplayTypeface: Typeface? = null

    internal data class SkinPalette(
        val bgResId: Int,
        val bgStart: Int,
        val bgEnd: Int,
        val border: Int,
        val ink: Int,
        val ink2: Int,
        val accent: Int,
        val accentSoft: Int,
        val badgeBg: Int,
        val badgeText: Int,
        val track: Int,
        val tape: Int,
    )

    private val CITY_AIRPORT_CODES = mapOf(
        "北京" to "PEK", "上海" to "SHA", "广州" to "CAN", "深圳" to "SZX",
        "成都" to "CTU", "杭州" to "HGH", "重庆" to "CKG", "西安" to "XIY",
        "昆明" to "KMG", "南京" to "NKG", "武汉" to "WUH", "长沙" to "CSX",
        "厦门" to "XMN", "青岛" to "TAO", "大连" to "DLC", "三亚" to "SYX",
        "海口" to "HAK", "郑州" to "CGO", "沈阳" to "SHE", "哈尔滨" to "HRB",
        "天津" to "TSN", "贵阳" to "KWE", "南宁" to "NNG", "福州" to "FOC",
        "合肥" to "HFE", "济南" to "TNA", "太原" to "TYN", "南昌" to "KHN",
        "长春" to "CGQ", "兰州" to "LHW", "拉萨" to "LXA", "乌鲁木齐" to "URC",
        "珠海" to "ZUH", "宁波" to "NGB", "无锡" to "WUX", "温州" to "WNZ",
        "丽江" to "LJG", "大理" to "DLU", "西双版纳" to "JHG", "桂林" to "KWL",
        "张家界" to "DYG", "泉州" to "JJN", "佛山" to "FUO", "惠州" to "HUZ",
        "扬州" to "YTY", "徐州" to "XUZ", "烟台" to "YNT", "威海" to "WEH",
        "常州" to "CZX", "南通" to "NTG", "盐城" to "YNZ", "义乌" to "YIW",
        "台州" to "HYN", "舟山" to "HSN", "赣州" to "KOW", "宜昌" to "YIH",
        "襄阳" to "XFN", "遵义" to "ZYI", "绵阳" to "MIG", "宜宾" to "YBP",
        "泸州" to "LZO", "湛江" to "ZHA", "揭阳" to "SWA", "呼和浩特" to "HET",
        "银川" to "INC", "西宁" to "XNN", "喀什" to "KHG",
        "香港" to "HKG", "澳门" to "MFM", "台北" to "TPE", "东京" to "TYO",
        "首尔" to "SEL", "新加坡" to "SIN", "伦敦" to "LON", "纽约" to "NYC",
        "巴黎" to "PAR",
    )

    private val railTrainRegex = Regex("^[GDCTZKgdctzk]\\d{1,5}次?$")
    private val flightNoRegex = Regex("^[A-Za-z]{2}\\d{3,4}$")
    private val railSeatKeywords = listOf("二等座", "一等座", "商务座", "硬卧", "软卧", "硬座", "无座")
    private val flightSeatKeywords = listOf("头等舱", "经济舱", "公务舱")

    /**
     * 针对当前票根皮肤对自定义车次/航班号做浪漫 `520` 语义适配，避免跨皮肤串味：
     * - 老式红票默认 `K520次`（遇到航空号或默认高铁 `G520` 自动回落）；
     * - 新式蓝票默认 `G520`（遇到航空号或默认普快 `K520` 自动回落）；
     * - 登机牌默认 `CA520`（遇到铁路车次如 `G520`/`G1314` 自动提取数字转为同号航班 `CA520`/`CA1314`）。
     */
    private fun resolveTicketBrandNo(skinId: String, customTrain: String): String {
        val raw = customTrain.trim()
        val isVintage = skinId == "ticket_vintage"
        val isModern = skinId == "ticket_modern"
        val isBoarding = skinId == "ticket_boarding"
        return when {
            isBoarding -> {
                if (raw.isEmpty()) {
                    "CA520"
                } else if (railTrainRegex.matches(raw)) {
                    val digits = raw.filter { it.isDigit() }
                    if (digits.isNotEmpty()) "CA$digits" else "CA520"
                } else {
                    raw
                }
            }
            isVintage -> {
                when {
                    raw.isEmpty() -> "K520次"
                    flightNoRegex.matches(raw) -> "K520次"
                    raw.equals("G520", ignoreCase = true) -> "K520次"
                    else -> raw
                }
            }
            isModern -> {
                when {
                    raw.isEmpty() -> "G520"
                    flightNoRegex.matches(raw) -> "G520"
                    raw.equals("K520", ignoreCase = true) || raw.equals("K520次", ignoreCase = true) -> "G520"
                    else -> raw
                }
            }
            else -> if (raw.isNotEmpty()) raw else "520次 · 直达重逢"
        }
    }

    /** 针对当前票根皮肤适配席别/舱位文案，防止头等舱出现在火车票或二等座出现在登机牌上。 */
    private fun resolveTicketSeatNote(skinId: String, customSeat: String, compactBoarding: Boolean = false): String {
        val raw = customSeat.trim()
        val hasRailKw = railSeatKeywords.any { raw.contains(it) }
        val hasFlightKw = flightSeatKeywords.any { raw.contains(it) }
        return when (skinId) {
            "ticket_boarding" -> {
                if (raw.isEmpty() || hasRailKw) {
                    if (compactBoarding) "头等舱 05A" else "头等舱 · 05A 靠窗"
                } else {
                    raw
                }
            }
            "ticket_vintage" -> if (raw.isEmpty() || hasFlightKw) "硬卧 · 爱意专属" else raw
            "ticket_modern" -> if (raw.isEmpty() || hasFlightKw) "二等座 · 靠窗" else raw
            else -> raw.ifEmpty { "记得带好心情" }
        }
    }

    private fun cityAirportCode(city: String, fallback: String): String {
        val cleaned = city.trim().removeSuffix("市")
        return CITY_AIRPORT_CODES[cleaned] ?: fallback
    }

    /**
     * 时光手帐小组件专用的 PendingIntent requestCode 高位基址。
     * 与打卡小组件 `widgetId * 100 + slot` 彻底隔离，避免长期增删后出现碰撞。
     */
    private const val REQ_TIME_BASE = 100_000_000
    private const val REQ_TIME_OPEN = REQ_TIME_BASE + 1_000_000
    private const val REQ_TIME_CFG = REQ_TIME_BASE + 2_000_000
    private const val REQ_TIME_TICKET = REQ_TIME_BASE + 3_000_000
    private const val REQ_TIME_TRAIN = REQ_TIME_BASE + 4_000_000
    private const val REQ_TIME_BP = REQ_TIME_BASE + 5_000_000
    private const val REQ_TIME_BP_SQ = REQ_TIME_BASE + 6_000_000

    /**
     * 统一按皮肤与尺寸计算右上角纯三点配置图标着色：
     * 深色背景（含深色节日皮肤、自动暗夜态）及深海蓝/朱红/深青顶带统一使用柔和纯白，其余浅底使用克制墨色。
     * 与预览引擎 [TimeSpecialThemeRenderer] 共用 [TimeSpecialThemeExtrasRenderer.usesLightConfigIcon] 单一来源。
     */
    private fun resolveConfigIconTint(
        context: Context,
        skinId: String,
        sizeMode: String,
        palette: SkinPalette,
        appTheme: JSONObject?,
        autoDark: Boolean = false,
    ): Int {
        val useLight = skinId == "starry" ||
            skinId == "photo" ||
            skinId == "love_vinyl" ||
            skinId == "milestone_odometer" ||
            TimeSpecialThemeExtrasRenderer.usesLightConfigIcon(skinId) ||
            (skinId == "ticket_boarding" && sizeMode != "lg") ||
            (skinId == "journal_calendar" && sizeMode != "wide") ||
            ((skinId == "follow_app" || (autoDark && skinId in setOf("paper", "rose", "matcha", "glass"))) &&
                isNightMode(context, appTheme))
        return if (useLight) {
            Color.argb(225, 255, 252, 248)
        } else {
            Color.argb(140, Color.red(palette.ink), Color.green(palette.ink), Color.blue(palette.ink))
        }
    }

    private fun formatGroupedInt(value: Int): String =
        String.format(Locale.US, "%,d", value)

    private fun formatLoveTopPill(entry: JSONObject): String {
        val anchorDate = entry.optString("anchorDate", "")
        val repeatRule = entry.optString("repeatRule", "none")
        val calType = entry.optString("calendarType", "solar")
        if (calType == "lunar") {
            val m = entry.optInt("lunarMonth", 0)
            val d = entry.optInt("lunarDay", 0)
            if (m in 1..12 && d in 1..30) {
                val monthNames = arrayOf(
                    "正月", "二月", "三月", "四月", "五月", "六月",
                    "七月", "八月", "九月", "十月", "冬月", "腊月",
                )
                val dayNames = arrayOf(
                    "初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十",
                    "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十",
                    "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十",
                )
                val leap = if (entry.optBoolean("lunarIsLeap", false)) "闰" else ""
                return "农历 $leap${monthNames[m - 1]}${dayNames[d - 1]}"
            }
        }
        if (repeatRule == "yearly" && anchorDate.length >= 10) {
            return "每年 · ${anchorDate.substring(5, 10)}"
        }
        if (repeatRule == "monthly" && anchorDate.length >= 10) {
            return "每月 · ${anchorDate.substring(8, 10)}日"
        }
        return anchorDate
    }

    private fun isNightMode(context: Context, appTheme: JSONObject?): Boolean {
        val mode = appTheme?.optString("themeMode", "system") ?: "system"
        return when (mode) {
            "dark" -> true
            "light" -> false
            else -> (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
                Configuration.UI_MODE_NIGHT_YES
        }
    }

    private fun paletteOf(
        context: Context,
        skinId: String,
        appTheme: JSONObject? = null,
        skinAutoDark: Boolean = false,
    ): SkinPalette {
        val systemDark = isNightMode(context, appTheme)
        if (skinId == "material_you") {
            return if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.S) {
                PoopWidgetStyler.resolveTimeMaterialYouPalette(context, systemDark)
            } else {
                paletteOf(context, "follow_app", appTheme, skinAutoDark)
            }
        }
        if (skinId == "follow_app") {
            val tokensObj = if (systemDark) {
                appTheme?.optJSONObject("tokensDark") ?: appTheme?.optJSONObject("tokens")
            } else {
                appTheme?.optJSONObject("tokensLight") ?: appTheme?.optJSONObject("tokens")
            }
            if (tokensObj != null) {
                fun tokColor(key: String, fallback: String): Int {
                    val raw = tokensObj.optString(key, "").takeIf { it.isNotEmpty() } ?: fallback
                    return runCatching { Color.parseColor(raw) }.getOrDefault(Color.parseColor(fallback))
                }
                val accent = tokColor("brandInk", if (systemDark) "#F09A55" else "#9A5219")
                val badgeBg = tokColor("brandFill", "#A85F29")
                val soft = tokColor("brandSoft", if (systemDark) "#3D2717" else "#F7E5D2")
                val track = Color.argb(if (systemDark) 56 else 48, Color.red(accent), Color.green(accent), Color.blue(accent))
                return SkinPalette(
                    bgResId = if (systemDark) R.drawable.bg_time_skin_dark else R.drawable.bg_time_skin_paper,
                    bgStart = tokColor("surface", if (systemDark) "#231E1B" else "#FFFDF8"),
                    bgEnd = tokColor("paperDeep", if (systemDark) "#1A1613" else "#F3E8D8"),
                    border = tokColor("line", if (systemDark) "#3D332B" else "#E6D8C3"),
                    ink = tokColor("ink", if (systemDark) "#F1EAE0" else "#2E2622"),
                    ink2 = tokColor("ink2", if (systemDark) "#C2B4A4" else "#6B5B4E"),
                    accent = accent,
                    accentSoft = soft,
                    badgeBg = badgeBg,
                    badgeText = Color.WHITE,
                    track = track,
                    tape = Color.argb(if (systemDark) 190 else 200, Color.red(accent), Color.green(accent), Color.blue(accent)),
                )
            }
            val primaryHex = appTheme?.optString("primaryHex", "#A85F29")?.takeIf { it.isNotEmpty() } ?: "#A85F29"
            val accentBase = runCatching { Color.parseColor(primaryHex) }.getOrDefault(Color.parseColor("#A85F29"))
            val accent = if (systemDark) blendColor(accentBase, Color.WHITE, 0.28f) else accentBase
            val soft = Color.argb(if (systemDark) 62 else 40, Color.red(accent), Color.green(accent), Color.blue(accent))
            val track = Color.argb(if (systemDark) 56 else 48, Color.red(accent), Color.green(accent), Color.blue(accent))
            return if (systemDark) {
                SkinPalette(
                    bgResId = R.drawable.bg_time_skin_dark,
                    bgStart = Color.parseColor("#1D1916"),
                    bgEnd = Color.parseColor("#2A231E"),
                    border = Color.parseColor("#3D332B"),
                    ink = Color.parseColor("#F1EAE0"),
                    ink2 = Color.parseColor("#C2B4A4"),
                    accent = accent,
                    accentSoft = soft,
                    badgeBg = accentBase,
                    badgeText = Color.WHITE,
                    track = track,
                    tape = Color.argb(190, Color.red(accent), Color.green(accent), Color.blue(accent)),
                )
            } else {
                SkinPalette(
                    bgResId = R.drawable.bg_time_skin_paper,
                    bgStart = Color.parseColor("#FFFDF8"),
                    bgEnd = Color.parseColor("#F3E8D8"),
                    border = Color.parseColor("#E6D8C3"),
                    ink = Color.parseColor("#2E2622"),
                    ink2 = Color.parseColor("#6B5B4E"),
                    accent = accent,
                    accentSoft = soft,
                    badgeBg = accentBase,
                    badgeText = Color.WHITE,
                    track = track,
                    tape = Color.argb(200, Color.red(accent), Color.green(accent), Color.blue(accent)),
                )
            }
        }
        // 所有内置与专属皮肤色板均来自 TimeSkins.g.kt（由 assets/skins/skins.json 单一生成）
        val useDark = skinAutoDark && systemDark
        val base = TimeSkins.paletteOrNull(skinId, dark = useDark)
            ?: TimeSkins.paletteOrNull("paper", dark = false)!!
        return if (useDark) base.copy(bgResId = R.drawable.bg_time_skin_dark) else base
    }

    /** 是否需要在底层 iv_ticket_paper_bg 绘制动态渐变底图（涵盖新材质、动态取色与自动暗色）。 */
    private fun needsDynamicGradientFill(
        skinId: String,
        appTheme: JSONObject?,
        skinAutoDark: Boolean,
        context: Context,
    ): Boolean {
        if (skinId == "material_you" || skinId == "follow_app") return true
        return skinAutoDark && isNightMode(context, appTheme) &&
            skinId in setOf("paper", "rose", "matcha", "glass")
    }

    private fun blendColor(c1: Int, c2: Int, ratio: Float): Int {
        val r = (Color.red(c1) + (Color.red(c2) - Color.red(c1)) * ratio).roundToInt()
        val g = (Color.green(c1) + (Color.green(c2) - Color.green(c1)) * ratio).roundToInt()
        val b = (Color.blue(c1) + (Color.blue(c2) - Color.blue(c1)) * ratio).roundToInt()
        return Color.rgb(r, g, b)
    }

    private fun displayTypeface(context: Context): Typeface {
        cachedDisplayTypeface?.let { return it }
        val loaded = runCatching {
            Typeface.createFromAsset(context.assets, "flutter_assets/assets/fonts/SmileySans-Oblique.ttf")
        }.getOrElse {
            Typeface.create(Typeface.DEFAULT, Typeface.BOLD_ITALIC)
        }
        cachedDisplayTypeface = loaded
        return loaded
    }

    /** 预览渲染目标：专属艺术主题直出离屏位图，普通模板返回纯内存 RemoteViews。 */
    internal sealed class PreviewRenderTarget {
        data class DirectBitmap(val bitmap: Bitmap) : PreviewRenderTarget()
        data class OffscreenRemoteViews(
            val views: RemoteViews,
            val dpWidth: Int,
            val dpHeight: Int,
            val clipRoundCornerDp: Float,
            val ownedBitmaps: List<Bitmap>,
        ) : PreviewRenderTarget()
    }

    /** 统一在预览模式下追踪所有动态生成的位图，待主线程 draw 完毕后统一 recycle 防泄漏。 */
    private fun setTrackedBitmap(
        views: RemoteViews,
        viewId: Int,
        bitmap: Bitmap,
        ownedBitmaps: MutableList<Bitmap>?,
    ) {
        ownedBitmaps?.add(bitmap)
        views.setImageViewBitmap(viewId, bitmap)
    }

    /**
     * 供 App 内预览页调用的纯内存零副作用构建入口。
     *
     * 铁律：
     * 1. 严禁写入 `cacheDir/time_widgets`，严禁调用 `cleanupStaleCachedFiles` 与 `grantUriPermission`；
     * 2. 严禁读取 `WidgetDataProvider.getTimeWidgetConfig`，完全基于传入的草稿参数渲染；
     * 3. 严禁分配无用的 `PendingIntent`；
     * 4. 专属艺术主题直接返回 [PreviewRenderTarget.DirectBitmap]，全程在后台线程完成绘制。
     */
    internal fun buildPreviewTarget(
        context: Context,
        entry: JSONObject?,
        styleOverride: JSONObject?,
        sizeMode: String,
        bgLocalPathOverride: String?,
        targetDaysOverride: Int,
        showConfigButton: Boolean,
        familyMembers: JSONArray?,
        appTheme: JSONObject?,
    ): PreviewRenderTarget {
        val safeSizeMode = when (sizeMode) {
            "wide", "lg" -> sizeMode
            else -> "sq"
        }
        val styleObj = styleOverride ?: entry?.optJSONObject("widgetStyle")
        val rawTemplate = styleObj?.optString("template", "").orEmpty()
        val template = if (rawTemplate in setOf("love", "journal", "milestone", "ticket")) {
            rawTemplate
        } else {
            "journal"
        }
        val rawSkinId = styleObj?.optString("skinId", "")?.takeIf { it.isNotEmpty() }
        val baseSkinId = TimeWidgetContract.sanitizeSkin(template, rawSkinId, allowEmpty = false)
        val extrasObj = styleObj?.optJSONObject("extras")
        val seasonalAuto = extrasObj?.optBoolean("seasonalAuto", false) ?: false
        val skinId = SeasonResolver.resolveEffectiveSkinId(
            baseSkinId = baseSkinId,
            seasonalAuto = seasonalAuto,
            seasonCalendar = WidgetDataProvider.getSnapshot(context)?.optJSONArray("seasonCalendar"),
        )
        val displayFormat = if (TimeWidgetContract.supportsDisplayFormat(template)) {
            entry?.optString("displayFormat", "days")?.takeIf { it.isNotEmpty() } ?: "days"
        } else {
            "days"
        }
        val effectiveTargetOverride = if (TimeWidgetContract.supportsTargetDaysOverride(template)) {
            targetDaysOverride.coerceAtLeast(0)
        } else {
            0
        }

        // 将草稿样式合并回 entry 副本，确保 bindTicket / 票纸渲染读取到最新未保存的 extras
        val effectiveEntry = if (entry != null && styleObj != null) {
            JSONObject(entry.toString()).apply { put("widgetStyle", styleObj) }
        } else {
            entry
        }

        val title = effectiveEntry?.optString("title", "重要日子").orEmpty().ifEmpty { "重要日子" }

        // 分支 1：专属艺术主题直接复用 TimeSpecialThemeRenderer，0 偏差直出
        if (effectiveEntry != null && TimeWidgetContract.isSpecialArtSkin(skinId)) {
            val metrics = TimeLiveMetrics.computeLiveMetrics(
                effectiveEntry,
                effectiveEntry.optJSONObject("computed"),
                template,
                effectiveTargetOverride,
            )
            val payload = buildSpecialArtPayload(
                context = context,
                sizeMode = safeSizeMode,
                skinId = skinId,
                title = title,
                m = metrics,
                displayFormat = displayFormat,
                entry = effectiveEntry,
                familyMembers = familyMembers,
                hideConfigBtn = !showConfigButton,
                bgLocalPathOverride = bgLocalPathOverride,
            )
            // 注意：payload.avatar1/avatar2 由 WidgetAvatarHelper.bitmapCache 共享管理，严禁外部回收！
            val bmp = TimeSpecialThemeRenderer.renderPreviewBitmap(context, payload, showConfigButton)
            return PreviewRenderTarget.DirectBitmap(bmp)
        }

        // 分支 2：普通模板（含 2×2 / 4×2 / 4×4）构建纯内存 RemoteViews
        val skinAutoDark = extrasObj?.optBoolean("skinAutoDark", false) ?: false
        val scrimAuto = extrasObj?.optBoolean("scrimAuto", false) ?: false
        val palette = paletteOf(context, skinId, appTheme, skinAutoDark = skinAutoDark)
        val rawScrimOpacity = styleObj?.optDouble("scrimOpacity", 0.45)?.toFloat()?.coerceIn(0.15f, 0.85f) ?: 0.45f
        val bgPath = bgLocalPathOverride?.takeIf { it.isNotEmpty() }
            ?: effectiveEntry?.optString("bgLocalPath", "").orEmpty()
        val hasPhotoFile = skinId == "photo" && bgPath.isNotEmpty() && File(bgPath).exists()
        val wideCropArr = styleObj?.optJSONArray("bgCropRect")
        val squareCropArr = styleObj?.optJSONArray("bgCropRectSquare") ?: wideCropArr
        val activeCropArr = if (safeSizeMode == "wide") wideCropArr else squareCropArr
        val scrimOpacity = if (hasPhotoFile && scrimAuto) {
            WidgetBitmapKit.resolveAutoScrimOpacity(bgPath, activeCropArr, rawScrimOpacity)
        } else {
            rawScrimOpacity
        }
        val ownedBitmaps = mutableListOf<Bitmap>()

        if (safeSizeMode == "lg") {
            // 4×4 大卡使用通用 group_large_standard 布局而非票纸，因此 ticket + photo 也必须正常加载原图
            val photoBitmap = if (hasPhotoFile) {
                WidgetBitmapKit.decodeCroppedOrientedBitmap(bgPath, activeCropArr, 600, 600)?.also { ownedBitmaps.add(it) }
            } else {
                null
            }
            val largeViews = RemoteViews(context.packageName, R.layout.widget_time_large)
            bindLargeContent(
                context = context,
                views = largeViews,
                widgetId = 0,
                defaultTemplate = template,
                template = template,
                skinId = skinId,
                palette = palette,
                photoUri = null,
                scrimOpacity = scrimOpacity,
                displayFormat = displayFormat,
                targetDaysOverride = effectiveTargetOverride,
                entry = effectiveEntry,
                familyMembers = familyMembers,
                previewMode = true,
                showConfigButton = showConfigButton,
                photoBitmap = photoBitmap,
                ownedBitmaps = ownedBitmaps,
                appTheme = appTheme,
            )
            return PreviewRenderTarget.OffscreenRemoteViews(
                views = largeViews,
                dpWidth = 316,
                dpHeight = 316,
                clipRoundCornerDp = 24f,
                ownedBitmaps = ownedBitmaps,
            )
        }

        val isWide = safeSizeMode == "wide"
        val photoBitmap = if (hasPhotoFile && template != "ticket") {
            val tw = if (isWide) 960 else 600
            val th = if (isWide) 462 else 600
            WidgetBitmapKit.decodeCroppedOrientedBitmap(bgPath, activeCropArr, tw, th)?.also { ownedBitmaps.add(it) }
        } else {
            null
        }
        val layoutRes = if (isWide) R.layout.widget_time_wide else R.layout.widget_time_square
        val views = RemoteViews(context.packageName, layoutRes)
        bindContent(
            context = context,
            views = views,
            isWide = isWide,
            widgetId = 0,
            defaultTemplate = template,
            template = template,
            skinId = skinId,
            palette = palette,
            photoUri = null,
            photoPath = if (hasPhotoFile) bgPath else null,
            cropArr = activeCropArr,
            scrimOpacity = scrimOpacity,
            displayFormat = displayFormat,
            targetDaysOverride = effectiveTargetOverride,
            entry = effectiveEntry,
            boundEntryId = effectiveEntry?.optString("id", "").orEmpty(),
            familyMembers = familyMembers,
            previewMode = true,
            showConfigButton = showConfigButton,
            photoBitmap = photoBitmap,
            ownedBitmaps = ownedBitmaps,
            appTheme = appTheme,
        )
        // 票根自带半圆撕口透明通道，不做外框圆角裁切以防破坏撕口边缘
        val clipDp = if (template == "ticket") 0f else 24f
        return PreviewRenderTarget.OffscreenRemoteViews(
            views = views,
            dpWidth = if (isWide) 316 else 168,
            dpHeight = if (isWide) 152 else 168,
            clipRoundCornerDp = clipDp,
            ownedBitmaps = ownedBitmaps,
        )
    }

    /**
     * 构建原生 `RemoteViews`。
     *
     * - 当 [fixedIsWide] 非空（4 款新增固定规格 Provider）时，仅构建并裁剪对应单尺寸视图，
     *   节省 50% 内存、裁剪开销与跨进程 Binder 体积；
     * - 当 [fixedIsWide] 为空（兼容原有 4 款 Provider）时，API 31+ 同时提交方卡与宽卡布局，
     *   系统按真实尺寸自动匹配。
     */
    fun buildResponsiveRemoteViews(
        context: Context,
        appWidgetManager: AppWidgetManager,
        widgetId: Int,
        defaultTemplate: String,
        snapshot: JSONObject?,
        fixedIsWide: Boolean? = null,
    ): RemoteViews {
        val timeEntries = snapshot?.optJSONArray("timeEntries")
        val familyMembers = snapshot?.optJSONArray("familyMembers")
        val cfg = WidgetDataProvider.getTimeWidgetConfig(context, widgetId)
        val boundEntryId = cfg?.optString("entryId", "").orEmpty()
        // 允许用户随时切换组件类型（优先取用户配置中的合法 template，未配置或非法则回退 Provider 默认槽位）
        val configuredTpl = cfg?.optString("template", "").orEmpty()
        val template = if (configuredTpl in setOf("love", "journal", "milestone", "ticket")) {
            configuredTpl
        } else {
            defaultTemplate
        }
        val entry = TimeLiveMetrics.findEntry(timeEntries, boundEntryId, template)
        val styleObj = entry?.optJSONObject("widgetStyle")

        val rawSkinId = cfg?.optString("skinId", "")?.takeIf { it.isNotEmpty() }
            ?: styleObj?.optString("skinId", "")?.takeIf { it.isNotEmpty() }
        val baseSkinId = TimeWidgetContract.sanitizeSkin(template, rawSkinId, allowEmpty = false)
        val displayFormat = if (TimeWidgetContract.supportsDisplayFormat(template)) {
            cfg?.optString("displayFormat", "")?.takeIf { it.isNotEmpty() }
                ?: entry?.optString("displayFormat", "days")?.takeIf { it.isNotEmpty() }
                ?: "days"
        } else {
            "days"
        }
        val targetDaysOverride = if (TimeWidgetContract.supportsTargetDaysOverride(template)) {
            (cfg?.optInt("targetDays", 0) ?: 0).coerceAtLeast(0)
        } else {
            0
        }

        val appTheme = snapshot?.optJSONObject("appTheme")
        val extrasObj = styleObj?.optJSONObject("extras")
        val skinAutoDark = extrasObj?.optBoolean("skinAutoDark", false) ?: false
        val scrimAuto = extrasObj?.optBoolean("scrimAuto", false) ?: false
        val seasonalAuto = extrasObj?.optBoolean("seasonalAuto", false) ?: false
        val skinId = SeasonResolver.resolveEffectiveSkinId(
            baseSkinId = baseSkinId,
            seasonalAuto = seasonalAuto,
            seasonCalendar = snapshot?.optJSONArray("seasonCalendar"),
        )
        val palette = paletteOf(context, skinId, appTheme, skinAutoDark = skinAutoDark)
        // 全局默认 + 单组件三态覆盖（follow / show / hide），兼容旧版 hideConfigBtn 布尔字段
        val globalShowConfigBtn = snapshot?.optBoolean("showWidgetConfigButton", true) ?: true
        val configBtnMode = cfg?.optString("configBtnMode", "")?.takeIf { it.isNotEmpty() }
            ?: if (cfg?.optBoolean("hideConfigBtn", false) == true) "hide" else "follow"
        val hideConfigBtn = when (configBtnMode) {
            "show" -> false
            "hide" -> true
            else -> !globalShowConfigBtn
        }
        val rawScrimOpacity = styleObj?.optDouble("scrimOpacity", 0.45)?.toFloat()?.coerceIn(0.15f, 0.85f) ?: 0.45f
        val bgPath = entry?.optString("bgLocalPath", "").orEmpty()
        val hasPhotoFile = skinId == "photo" && bgPath.isNotEmpty() && File(bgPath).exists()
        val wideCropArr = styleObj?.optJSONArray("bgCropRect")
        val squareCropArr = styleObj?.optJSONArray("bgCropRectSquare") ?: wideCropArr
        val scrimOpacity = if (hasPhotoFile && scrimAuto) {
            WidgetBitmapKit.resolveAutoScrimOpacity(
                bgPath,
                if (fixedIsWide == false) squareCropArr else wideCropArr,
                rawScrimOpacity,
            )
        } else {
            rawScrimOpacity
        }

        // 读取桌面尺寸（仅用于 API < 31 兼容回退；不再动态篡改 4×2 画布比例，防止部分 ROM 虚高 maxH 把 4×2 拉扁）
        val options = appWidgetManager.getAppWidgetOptions(widgetId)
        val optMinW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
        val optMaxH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0)
        val isSpecialArt = TimeWidgetContract.isSpecialArtSkin(skinId)

        val needWide = fixedIsWide != false
        val needSquare = fixedIsWide != true

        if (fixedIsWide == true) {
            val widePhotoUri = if (hasPhotoFile && template != "ticket") {
                WidgetBitmapKit.preparePhotoUri(context, widgetId, "wide", bgPath, wideCropArr, targetW = 960, targetH = 462)
            } else {
                null
            }
            val wideViews = RemoteViews(context.packageName, R.layout.widget_time_wide)
            bindContent(
                context = context,
                views = wideViews,
                isWide = true,
                widgetId = widgetId,
                defaultTemplate = defaultTemplate,
                template = template,
                skinId = skinId,
                palette = palette,
                photoUri = widePhotoUri,
                photoPath = if (hasPhotoFile) bgPath else null,
                cropArr = wideCropArr,
                scrimOpacity = scrimOpacity,
                displayFormat = displayFormat,
                targetDaysOverride = targetDaysOverride,
                entry = entry,
                boundEntryId = boundEntryId,
                familyMembers = familyMembers,
                appTheme = appTheme,
                hideConfigBtn = hideConfigBtn,
                artCanvasWidth = 0,
                artCanvasHeight = 0,
            )
            return wideViews
        }

        if (fixedIsWide == false) {
            val squarePhotoUri = if (hasPhotoFile && template != "ticket") {
                WidgetBitmapKit.preparePhotoUri(context, widgetId, "sq", bgPath, squareCropArr, targetW = 600, targetH = 600)
            } else {
                null
            }
            val squareViews = RemoteViews(context.packageName, R.layout.widget_time_square)
            bindContent(
                context = context,
                views = squareViews,
                isWide = false,
                widgetId = widgetId,
                defaultTemplate = defaultTemplate,
                template = template,
                skinId = skinId,
                palette = palette,
                photoUri = squarePhotoUri,
                photoPath = if (hasPhotoFile) bgPath else null,
                cropArr = squareCropArr,
                scrimOpacity = scrimOpacity,
                displayFormat = displayFormat,
                targetDaysOverride = targetDaysOverride,
                entry = entry,
                boundEntryId = boundEntryId,
                familyMembers = familyMembers,
                appTheme = appTheme,
                hideConfigBtn = hideConfigBtn,
                artCanvasWidth = 0,
                artCanvasHeight = 0,
            )
            return squareViews
        }

        val widePhotoUri = if (needWide && hasPhotoFile && template != "ticket") {
            WidgetBitmapKit.preparePhotoUri(context, widgetId, "wide", bgPath, wideCropArr, targetW = 960, targetH = 462)
        } else {
            null
        }
        val squarePhotoUri = if (needSquare && hasPhotoFile && template != "ticket") {
            WidgetBitmapKit.preparePhotoUri(context, widgetId, "sq", bgPath, squareCropArr, targetW = 600, targetH = 600)
        } else {
            null
        }

        val wideViews = RemoteViews(context.packageName, R.layout.widget_time_wide)
        val squareViews = RemoteViews(context.packageName, R.layout.widget_time_square)
        val largeViews = RemoteViews(context.packageName, R.layout.widget_time_large)

        bindContent(
            context = context,
            views = wideViews,
            isWide = true,
            widgetId = widgetId,
            defaultTemplate = defaultTemplate,
            template = template,
            skinId = skinId,
            palette = palette,
            photoUri = widePhotoUri,
            photoPath = if (hasPhotoFile) bgPath else null,
            cropArr = wideCropArr,
            scrimOpacity = scrimOpacity,
            displayFormat = displayFormat,
            targetDaysOverride = targetDaysOverride,
            entry = entry,
            boundEntryId = boundEntryId,
            familyMembers = familyMembers,
            appTheme = appTheme,
            hideConfigBtn = hideConfigBtn,
            artCanvasWidth = 0,
            artCanvasHeight = 0,
        )
        bindContent(
            context = context,
            views = squareViews,
            isWide = false,
            widgetId = widgetId,
            defaultTemplate = defaultTemplate,
            template = template,
            skinId = skinId,
            palette = palette,
            photoUri = squarePhotoUri,
            photoPath = if (hasPhotoFile) bgPath else null,
            cropArr = squareCropArr,
            scrimOpacity = scrimOpacity,
            displayFormat = displayFormat,
            targetDaysOverride = targetDaysOverride,
            entry = entry,
            boundEntryId = boundEntryId,
            familyMembers = familyMembers,
            appTheme = appTheme,
            hideConfigBtn = hideConfigBtn,
            artCanvasWidth = 0,
            artCanvasHeight = 0,
        )
        // 专属艺术皮肤额外生成一份 3×2 紧凑宽卡 (720×462, 1.56:1)，
        // 让桌面 4×2 稳定命中 960×462 (2.08:1)、3×2 命中 720×462 (1.56:1)，彻底根治拉伸与压扁
        val compactWideViews = if (isSpecialArt) {
            RemoteViews(context.packageName, R.layout.widget_time_wide).also { cv ->
                bindContent(
                    context = context,
                    views = cv,
                    isWide = true,
                    widgetId = widgetId,
                    defaultTemplate = defaultTemplate,
                    template = template,
                    skinId = skinId,
                    palette = palette,
                    photoUri = null,
                    photoPath = null,
                    cropArr = null,
                    scrimOpacity = scrimOpacity,
                    displayFormat = displayFormat,
                    targetDaysOverride = targetDaysOverride,
                    entry = entry,
                    boundEntryId = boundEntryId,
                    familyMembers = familyMembers,
                    appTheme = appTheme,
                    hideConfigBtn = hideConfigBtn,
                    artCanvasWidth = 720,
                    artCanvasHeight = 462,
                )
            }
        } else {
            null
        }
        // 4×4 大卡使用通用 group_large_standard 而非票纸，ticket + photo 场景也必须提供原图 URI
        val largePhotoUri = squarePhotoUri ?: widePhotoUri ?: if (hasPhotoFile) {
            WidgetBitmapKit.preparePhotoUri(context, widgetId, "lg", bgPath, squareCropArr, targetW = 600, targetH = 600)
        } else {
            null
        }
        bindLargeContent(
            context = context,
            views = largeViews,
            widgetId = widgetId,
            defaultTemplate = defaultTemplate,
            template = template,
            skinId = skinId,
            palette = palette,
            photoUri = largePhotoUri,
            scrimOpacity = scrimOpacity,
            displayFormat = displayFormat,
            targetDaysOverride = targetDaysOverride,
            entry = entry,
            familyMembers = familyMembers,
            appTheme = appTheme,
            hideConfigBtn = hideConfigBtn,
            artCanvasWidth = 0,
            artCanvasHeight = 0,
        )

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // 专属艺术皮肤上报 4 档：2×2 (600×600) / 3×2 (720×462) / 4×2 (960×462) / 4×4 (900×900)
            val sizeMap = if (compactWideViews != null) {
                mapOf(
                    SizeF(110f, 110f) to squareViews,
                    SizeF(195f, 110f) to compactWideViews,
                    SizeF(265f, 110f) to wideViews,
                    SizeF(230f, 230f) to largeViews,
                )
            } else {
                mapOf(
                    SizeF(110f, 110f) to squareViews,
                    SizeF(195f, 110f) to wideViews,
                    SizeF(230f, 230f) to largeViews,
                )
            }
            return RemoteViews(sizeMap)
        }

        if (optMinW >= 230 && optMaxH >= 230) return largeViews
        return when {
            optMinW >= 265 -> wideViews
            optMinW >= 195 -> compactWideViews ?: wideViews
            optMinW > 0 -> squareViews
            defaultTemplate != "journal" -> wideViews
            else -> squareViews
        }
    }

    private fun bindContent(
        context: Context,
        views: RemoteViews,
        isWide: Boolean,
        widgetId: Int,
        defaultTemplate: String,
        template: String,
        skinId: String,
        palette: SkinPalette,
        photoUri: Uri?,
        photoPath: String?,
        cropArr: JSONArray?,
        scrimOpacity: Float,
        displayFormat: String,
        targetDaysOverride: Int,
        entry: JSONObject?,
        boundEntryId: String,
        familyMembers: JSONArray?,
        previewMode: Boolean = false,
        showConfigButton: Boolean = true,
        photoBitmap: Bitmap? = null,
        ownedBitmaps: MutableList<Bitmap>? = null,
        appTheme: JSONObject? = null,
        hideConfigBtn: Boolean = false,
        artCanvasWidth: Int = 0,
        artCanvasHeight: Int = 0,
    ) {
        val showBtn = if (previewMode) showConfigButton else !hideConfigBtn
        views.setViewVisibility(R.id.btn_time_config, if (showBtn) View.VISIBLE else View.GONE)
        val density = context.resources.displayMetrics.density.coerceIn(2.0f, 3.5f)
        // 动态回收顶行避让边距：隐藏设置按钮时将右上角空间完整归还给卡片内容
        val topRightPadPx = if (showBtn) ((if (isWide) 18 else 16) * density).roundToInt() else 0
        if (isWide) {
            views.setViewPadding(R.id.row_love_top_wide, 0, 0, topRightPadPx, 0)
            views.setViewPadding(R.id.row_ms_top_wide, 0, 0, topRightPadPx, 0)
            views.setViewPadding(R.id.row_train_header, 0, 0, topRightPadPx, 0)
        } else {
            views.setViewPadding(R.id.row_love_top_sq, 0, 0, topRightPadPx, 0)
        }
        if (template == "ticket" && !TimeWidgetContract.isSpecialArtSkin(skinId)) {
            // 票根模式：桌面走 FileProvider URI 下发；预览模式纯内存直传 Bitmap，严禁写盘与清理缓存！
            views.setInt(R.id.time_widget_root, "setBackgroundResource", android.R.color.transparent)
            views.setViewVisibility(R.id.iv_time_bg_photo, View.GONE)
            views.setViewVisibility(R.id.v_time_photo_scrim, View.GONE)
            views.setViewVisibility(R.id.iv_ticket_paper_bg, View.VISIBLE)
            val suffix = if (isWide) "wide" else "sq"
            val extras = entry?.optJSONObject("widgetStyle")?.optJSONObject("extras")
            val customTrain = extras?.optString("trainNo", "").orEmpty().trim()
            val meetCount = (extras?.optInt("meetingBaseCount", 0) ?: 0) +
                (extras?.optJSONArray("meetingHistory")?.length() ?: 0)
            val bpBrandText = if (skinId == "ticket_boarding" && entry != null) {
                val adaptedFlight = resolveTicketBrandNo(skinId, customTrain)
                if (isWide) {
                    if (adaptedFlight.isNotEmpty() && adaptedFlight != "CA520") "$adaptedFlight · BOARDING PASS" else "CA520 · 爱意航空"
                } else {
                    adaptedFlight
                }
            } else {
                ""
            }
            val bpStubTopText = if (isWide && skinId == "ticket_boarding" && entry != null) {
                if (meetCount > 0) "第${meetCount}次" else "登机口 520"
            } else {
                ""
            }
            val paperUri = if (previewMode) {
                null
            } else {
                TicketPaperRenderer.getOrCreateTicketPaperUri(
                    context = context,
                    widgetId = widgetId,
                    suffix = suffix,
                    skinId = skinId,
                    p = palette,
                    isWide = isWide,
                    photoPath = photoPath,
                    cropArr = cropArr,
                    scrimOpacity = scrimOpacity,
                    isEmpty = entry == null,
                    bpBrandText = bpBrandText,
                    bpStubTopText = bpStubTopText,
                )
            }
            if (paperUri != null) {
                views.setImageViewUri(R.id.iv_ticket_paper_bg, paperUri)
            } else {
                val paperBmp = TicketPaperRenderer.renderTicketPaperBitmap(
                    skinId = skinId,
                    p = palette,
                    isWide = isWide,
                    photoPath = photoPath,
                    cropArr = cropArr,
                    scrimOpacity = scrimOpacity,
                    isEmpty = entry == null,
                    bpBrandText = bpBrandText,
                    bpStubTopText = bpStubTopText,
                )
                setTrackedBitmap(views, R.id.iv_ticket_paper_bg, paperBmp, ownedBitmaps)
            }
        } else {
            val useSkinAutoDark = entry?.optJSONObject("widgetStyle")?.optJSONObject("extras")?.optBoolean("skinAutoDark", false) ?: false
            val effSkinId = SeasonResolver.resolveEffectiveSkinId(
                baseSkinId = skinId,
                seasonalAuto = entry?.optJSONObject("widgetStyle")?.optJSONObject("extras")?.optBoolean("seasonalAuto", false) ?: false,
                seasonCalendar = WidgetDataProvider.getSnapshot(context)?.optJSONArray("seasonCalendar"),
            )
            views.setInt(R.id.time_widget_root, "setBackgroundResource", palette.bgResId)
            if (effSkinId.startsWith("season_")) {
                val seasonSizeMode = if (isWide) TimeSpecialThemeRenderer.SIZE_WIDE else TimeSpecialThemeRenderer.SIZE_SQUARE
                val seasonUri = if (previewMode) {
                    null
                } else {
                    SeasonDecorRenderer.getOrCreateSeasonUri(
                        context = context,
                        widgetId = widgetId,
                        skinId = effSkinId,
                        sizeMode = seasonSizeMode,
                        bgStart = palette.bgStart,
                        bgEnd = palette.bgEnd,
                        grantUri = { ctx, uri -> WidgetBitmapKit.grantUriToAllLaunchers(ctx, uri) },
                        cleanupStale = { ctx, dir, prefix, keep -> WidgetBitmapKit.cleanupStaleCachedFiles(ctx, dir, prefix, keep) },
                    )
                }
                if (seasonUri != null) {
                    views.setViewVisibility(R.id.iv_ticket_paper_bg, View.VISIBLE)
                    views.setImageViewUri(R.id.iv_ticket_paper_bg, seasonUri)
                } else {
                    val seasonBmp = SeasonDecorRenderer.getOrRenderBitmap(
                        skinId = effSkinId,
                        sizeMode = seasonSizeMode,
                        bgStart = palette.bgStart,
                        bgEnd = palette.bgEnd,
                    )
                    views.setViewVisibility(R.id.iv_ticket_paper_bg, View.VISIBLE)
                    views.setImageViewBitmap(R.id.iv_ticket_paper_bg, seasonBmp)
                }
            } else if (needsDynamicGradientFill(effSkinId, appTheme, useSkinAutoDark, context)) {
                val fillBmp = WidgetBitmapKit.renderLinearGradientFill(
                    if (isWide) 96 else 64,
                    if (isWide) 48 else 64,
                    palette.bgStart,
                    palette.bgEnd,
                )
                views.setViewVisibility(R.id.iv_ticket_paper_bg, View.VISIBLE)
                setTrackedBitmap(views, R.id.iv_ticket_paper_bg, fillBmp, ownedBitmaps)
            } else {
                views.setViewVisibility(R.id.iv_ticket_paper_bg, View.GONE)
            }
            if (previewMode && photoBitmap != null) {
                views.setViewVisibility(R.id.iv_time_bg_photo, View.VISIBLE)
                views.setImageViewBitmap(R.id.iv_time_bg_photo, photoBitmap)
                views.setViewVisibility(R.id.v_time_photo_scrim, View.VISIBLE)
                views.setInt(R.id.v_time_photo_scrim, "setImageAlpha", (scrimOpacity * 255f).roundToInt().coerceIn(38, 220))
            } else if (photoUri != null) {
                views.setViewVisibility(R.id.iv_time_bg_photo, View.VISIBLE)
                views.setImageViewUri(R.id.iv_time_bg_photo, photoUri)
                views.setViewVisibility(R.id.v_time_photo_scrim, View.VISIBLE)
                views.setInt(R.id.v_time_photo_scrim, "setImageAlpha", (scrimOpacity * 255f).roundToInt().coerceIn(38, 220))
            } else {
                views.setViewVisibility(R.id.iv_time_bg_photo, View.GONE)
                views.setViewVisibility(R.id.v_time_photo_scrim, View.GONE)
            }
        }

        // 和纸胶带仅在 journal 模板显现
        if (template == "journal") {
            views.setViewVisibility(R.id.iv_time_tape, View.VISIBLE)
            views.setInt(R.id.iv_time_tape, "setColorFilter", palette.tape)
        } else {
            views.setViewVisibility(R.id.iv_time_tape, View.GONE)
        }

        if (!previewMode) {
            val entryIdForLink = entry?.optString("id", "").orEmpty()
            val clickUri = if (entryIdForLink.isNotEmpty()) {
                if (widgetId > 0) "poopedyet://time_entry?id=$entryIdForLink&widgetId=$widgetId" else "poopedyet://time_entry?id=$entryIdForLink"
            } else {
                "poopedyet://time_journal"
            }
            views.setOnClickPendingIntent(
                R.id.time_widget_root,
                WidgetRenderHelper.buildOpenAppPendingIntent(
                    context,
                    clickUri,
                    REQ_TIME_OPEN + widgetId,
                ),
            )
            val cfgIntent = Intent(context, TimeWidgetFloatConfigActivity::class.java).apply {
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
                putExtra(TimeWidgetConfigActivity.EXTRA_TEMPLATE, defaultTemplate)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_NO_ANIMATION
            }
            // 显式传零动画 ActivityOptions，禁止 vivo / 国产 ROM 桌面叠加应用级页面切换动画
            val cfgAnimOptions = ActivityOptions.makeCustomAnimation(context, 0, 0).toBundle()
            views.setOnClickPendingIntent(
                R.id.btn_time_config,
                PendingIntent.getActivity(
                    context,
                    REQ_TIME_CFG + widgetId,
                    cfgIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                    cfgAnimOptions,
                ),
            )
        }

        views.setViewVisibility(R.id.group_love, View.GONE)
        views.setViewVisibility(R.id.group_journal, View.GONE)
        views.setViewVisibility(R.id.group_milestone, View.GONE)
        views.setViewVisibility(R.id.group_ticket, View.GONE)
        if (isWide) {
            views.setViewVisibility(R.id.group_train_ticket, View.GONE)
            views.setViewVisibility(R.id.group_boarding_pass, View.GONE)
        } else {
            views.setViewVisibility(R.id.group_boarding_pass_sq, View.GONE)
        }
        views.setViewVisibility(R.id.group_empty, View.GONE)

        val entryAutoDark = entry?.optJSONObject("widgetStyle")?.optJSONObject("extras")?.optBoolean("skinAutoDark", false) ?: false
        if (entry == null) {
            views.setViewVisibility(R.id.group_empty, View.VISIBLE)
            views.setTextColor(R.id.tv_empty_title, palette.ink)
            views.setTextColor(R.id.tv_empty_sub, palette.ink2)
            views.setTextViewText(R.id.tv_empty_title, TimeWidgetContract.templateLabel(template))
            views.setTextViewText(R.id.tv_empty_sub, TimeWidgetContract.emptyGuideForTemplate(template))
            views.setInt(
                R.id.iv_time_config_icon,
                "setColorFilter",
                resolveConfigIconTint(context, skinId, if (isWide) "wide" else "sq", palette, appTheme),
            )
            return
        }

        val metrics = TimeLiveMetrics.computeLiveMetrics(entry, entry.optJSONObject("computed"), template, targetDaysOverride)
        val title = entry.optString("title", "重要日子")
        // 统一按当前皮肤深浅及顶带色自适应右上角纯三点设置图标颜色（含登机牌蓝带/日历红带/暗色跟随主题/自动暗夜）
        views.setInt(
            R.id.iv_time_config_icon,
            "setColorFilter",
            resolveConfigIconTint(context, skinId, if (isWide) "wide" else "sq", palette, appTheme, entryAutoDark),
        )

        // 四大全新专属艺术主题（情书邮戳 / 黑胶情歌 / 复古撕页日历 / 机械里程表）：
        // 提前拦截并直接 return，彻底跳过普通模板的冗余位图渲染以减轻 Binder IPC 压力
        if (TimeWidgetContract.isSpecialArtSkin(skinId)) {
            views.setViewVisibility(R.id.iv_time_bg_photo, View.GONE)
            views.setViewVisibility(R.id.v_time_photo_scrim, View.GONE)
            views.setViewVisibility(R.id.iv_time_tape, View.GONE)
            views.setInt(R.id.time_widget_root, "setBackgroundResource", android.R.color.transparent)
            views.setViewVisibility(R.id.iv_ticket_paper_bg, View.VISIBLE)
            applySpecialArtBitmap(
                context = context,
                views = views,
                widgetId = widgetId,
                sizeMode = if (isWide) TimeSpecialThemeRenderer.SIZE_WIDE else TimeSpecialThemeRenderer.SIZE_SQUARE,
                skinId = skinId,
                title = title,
                m = metrics,
                displayFormat = displayFormat,
                entry = entry,
                familyMembers = familyMembers,
                canvasWidth = artCanvasWidth,
                canvasHeight = artCanvasHeight,
                hideConfigBtn = !showBtn,
            )
            return
        }

        when (template) {
            "love" -> bindLove(context, views, isWide, density, palette, title, metrics, displayFormat, entry, familyMembers, ownedBitmaps)
            "milestone" -> bindMilestone(context, views, isWide, density, palette, title, metrics, entry, ownedBitmaps)
            "ticket" -> bindTicket(context, views, isWide, widgetId, density, skinId, palette, title, metrics, entry, boundEntryId, previewMode, ownedBitmaps)
            else -> bindJournal(context, views, isWide, density, palette, title, metrics, displayFormat, entry, ownedBitmaps)
        }
    }

    /** 绑定 4×4 大卡视图（支持专属艺术主题全幅直绘 + 普通皮肤舒展大卡）。 */
    private fun bindLargeContent(
        context: Context,
        views: RemoteViews,
        widgetId: Int,
        defaultTemplate: String,
        template: String,
        skinId: String,
        palette: SkinPalette,
        photoUri: Uri?,
        scrimOpacity: Float,
        displayFormat: String,
        targetDaysOverride: Int,
        entry: JSONObject?,
        familyMembers: JSONArray?,
        previewMode: Boolean = false,
        showConfigButton: Boolean = true,
        photoBitmap: Bitmap? = null,
        ownedBitmaps: MutableList<Bitmap>? = null,
        appTheme: JSONObject? = null,
        hideConfigBtn: Boolean = false,
        artCanvasWidth: Int = 0,
        artCanvasHeight: Int = 0,
    ) {
        val showBtn = if (previewMode) showConfigButton else !hideConfigBtn
        views.setViewVisibility(R.id.btn_time_config, if (showBtn) View.VISIBLE else View.GONE)
        val density = context.resources.displayMetrics.density.coerceIn(2.0f, 3.5f)
        views.setViewPadding(R.id.row_lg_top, 0, 0, if (showBtn) (18 * density).roundToInt() else 0, 0)
        if (!previewMode) {
            val entryIdForLink = entry?.optString("id", "").orEmpty()
            val clickUri = if (entryIdForLink.isNotEmpty()) {
                if (widgetId > 0) "poopedyet://time_entry?id=$entryIdForLink&widgetId=$widgetId" else "poopedyet://time_entry?id=$entryIdForLink"
            } else {
                "poopedyet://time_journal"
            }
            views.setOnClickPendingIntent(
                R.id.time_widget_root,
                WidgetRenderHelper.buildOpenAppPendingIntent(context, clickUri, REQ_TIME_OPEN + widgetId),
            )
            val cfgIntent = Intent(context, TimeWidgetFloatConfigActivity::class.java).apply {
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
                putExtra(TimeWidgetConfigActivity.EXTRA_TEMPLATE, defaultTemplate)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_NO_ANIMATION
            }
            // 显式传零动画 ActivityOptions，禁止桌面叠加应用级页面切换动画
            val cfgAnimOptions = ActivityOptions.makeCustomAnimation(context, 0, 0).toBundle()
            views.setOnClickPendingIntent(
                R.id.btn_time_config,
                PendingIntent.getActivity(
                    context,
                    REQ_TIME_CFG + widgetId,
                    cfgIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                    cfgAnimOptions,
                ),
            )
        }

        if (entry == null) {
            views.setViewVisibility(R.id.iv_ticket_paper_bg, View.GONE)
            views.setViewVisibility(R.id.group_large_standard, View.GONE)
            views.setViewVisibility(R.id.group_empty, View.VISIBLE)
            views.setInt(R.id.time_widget_root, "setBackgroundResource", palette.bgResId)
            views.setTextColor(R.id.tv_empty_title, palette.ink)
            views.setTextColor(R.id.tv_empty_sub, palette.ink2)
            views.setTextViewText(R.id.tv_empty_title, TimeWidgetContract.templateLabel(template))
            views.setTextViewText(R.id.tv_empty_sub, TimeWidgetContract.emptyGuideForTemplate(template))
            // 空态同样需要给右上角三点配置图标着色
            views.setInt(
                R.id.iv_time_config_icon,
                "setColorFilter",
                resolveConfigIconTint(context, skinId, "lg", palette, appTheme),
            )
            return
        }

        val metrics = TimeLiveMetrics.computeLiveMetrics(entry, entry.optJSONObject("computed"), template, targetDaysOverride)
        val title = entry.optString("title", "重要日子")
        val lgEntryAutoDark = entry.optJSONObject("widgetStyle")?.optJSONObject("extras")?.optBoolean("skinAutoDark", false) ?: false
        // 统一按当前皮肤深浅与顶带色自适应右上角纯三点设置图标颜色
        views.setInt(
            R.id.iv_time_config_icon,
            "setColorFilter",
            resolveConfigIconTint(context, skinId, "lg", palette, appTheme, lgEntryAutoDark),
        )
        views.setViewVisibility(R.id.group_empty, View.GONE)

        if (TimeWidgetContract.isSpecialArtSkin(skinId)) {
            views.setViewVisibility(R.id.group_large_standard, View.GONE)
            views.setViewVisibility(R.id.iv_time_bg_photo, View.GONE)
            views.setViewVisibility(R.id.v_time_photo_scrim, View.GONE)
            views.setViewVisibility(R.id.iv_time_tape, View.GONE)
            views.setInt(R.id.time_widget_root, "setBackgroundResource", android.R.color.transparent)
            views.setViewVisibility(R.id.iv_ticket_paper_bg, View.VISIBLE)
            applySpecialArtBitmap(
                context = context,
                views = views,
                widgetId = widgetId,
                sizeMode = TimeSpecialThemeRenderer.SIZE_LARGE,
                skinId = skinId,
                title = title,
                m = metrics,
                displayFormat = displayFormat,
                entry = entry,
                familyMembers = familyMembers,
                canvasWidth = artCanvasWidth,
                canvasHeight = artCanvasHeight,
                hideConfigBtn = !showBtn,
            )
            return
        }

        // 普通氛围皮肤拉成 4×4 时的舒展大卡排版
        val lgSkinAutoDark = entry.optJSONObject("widgetStyle")?.optJSONObject("extras")?.optBoolean("skinAutoDark", false) ?: false
        val lgEffSkinId = SeasonResolver.resolveEffectiveSkinId(
            baseSkinId = skinId,
            seasonalAuto = entry.optJSONObject("widgetStyle")?.optJSONObject("extras")?.optBoolean("seasonalAuto", false) ?: false,
            seasonCalendar = WidgetDataProvider.getSnapshot(context)?.optJSONArray("seasonCalendar"),
        )
        views.setViewVisibility(R.id.group_large_standard, View.VISIBLE)
        views.setInt(R.id.time_widget_root, "setBackgroundResource", palette.bgResId)
        if (lgEffSkinId.startsWith("season_")) {
            val seasonUri = if (previewMode) {
                null
            } else {
                SeasonDecorRenderer.getOrCreateSeasonUri(
                    context = context,
                    widgetId = widgetId,
                    skinId = lgEffSkinId,
                    sizeMode = TimeSpecialThemeRenderer.SIZE_LARGE,
                    bgStart = palette.bgStart,
                    bgEnd = palette.bgEnd,
                    grantUri = { ctx, uri -> WidgetBitmapKit.grantUriToAllLaunchers(ctx, uri) },
                    cleanupStale = { ctx, dir, prefix, keep -> WidgetBitmapKit.cleanupStaleCachedFiles(ctx, dir, prefix, keep) },
                )
            }
            if (seasonUri != null) {
                views.setViewVisibility(R.id.iv_ticket_paper_bg, View.VISIBLE)
                views.setImageViewUri(R.id.iv_ticket_paper_bg, seasonUri)
            } else {
                val seasonBmp = SeasonDecorRenderer.getOrRenderBitmap(
                    skinId = lgEffSkinId,
                    sizeMode = TimeSpecialThemeRenderer.SIZE_LARGE,
                    bgStart = palette.bgStart,
                    bgEnd = palette.bgEnd,
                )
                views.setViewVisibility(R.id.iv_ticket_paper_bg, View.VISIBLE)
                views.setImageViewBitmap(R.id.iv_ticket_paper_bg, seasonBmp)
            }
        } else if (needsDynamicGradientFill(lgEffSkinId, appTheme, lgSkinAutoDark, context)) {
            val fillBmp = WidgetBitmapKit.renderLinearGradientFill(64, 64, palette.bgStart, palette.bgEnd)
            views.setViewVisibility(R.id.iv_ticket_paper_bg, View.VISIBLE)
            setTrackedBitmap(views, R.id.iv_ticket_paper_bg, fillBmp, ownedBitmaps)
        } else {
            views.setViewVisibility(R.id.iv_ticket_paper_bg, View.GONE)
        }
        if (previewMode && photoBitmap != null) {
            views.setViewVisibility(R.id.iv_time_bg_photo, View.VISIBLE)
            views.setImageViewBitmap(R.id.iv_time_bg_photo, photoBitmap)
            views.setViewVisibility(R.id.v_time_photo_scrim, View.VISIBLE)
            views.setInt(R.id.v_time_photo_scrim, "setImageAlpha", (scrimOpacity * 255f).roundToInt().coerceIn(38, 220))
        } else if (photoUri != null) {
            views.setViewVisibility(R.id.iv_time_bg_photo, View.VISIBLE)
            views.setImageViewUri(R.id.iv_time_bg_photo, photoUri)
            views.setViewVisibility(R.id.v_time_photo_scrim, View.VISIBLE)
            views.setInt(R.id.v_time_photo_scrim, "setImageAlpha", (scrimOpacity * 255f).roundToInt().coerceIn(38, 220))
        } else {
            views.setViewVisibility(R.id.iv_time_bg_photo, View.GONE)
            views.setViewVisibility(R.id.v_time_photo_scrim, View.GONE)
        }
        if (template == "journal") {
            views.setViewVisibility(R.id.iv_time_tape, View.VISIBLE)
            views.setInt(R.id.iv_time_tape, "setColorFilter", palette.tape)
        } else {
            views.setViewVisibility(R.id.iv_time_tape, View.GONE)
        }

        val memberIds = entry.optJSONArray("memberIds")
        val m1 = memberIds?.optString(0)?.let { WidgetRenderHelper.findMember(familyMembers, it) }
        val m2 = memberIds?.optString(1)?.let { WidgetRenderHelper.findMember(familyMembers, it) }
        if (template == "love" && m1 != null) {
            views.setViewVisibility(R.id.iv_lg_avatar1, View.VISIBLE)
            // 头像由 WidgetAvatarHelper.bitmapCache 共享管理，严禁纳入 ownedBitmaps 回收
            views.setImageViewBitmap(R.id.iv_lg_avatar1, WidgetAvatarHelper.createAvatarBitmap(context, m1, 44, circleCrop = true))
        } else {
            views.setViewVisibility(R.id.iv_lg_avatar1, View.GONE)
        }
        if (template == "love" && m2 != null) {
            views.setViewVisibility(R.id.iv_lg_avatar2, View.VISIBLE)
            views.setImageViewBitmap(R.id.iv_lg_avatar2, WidgetAvatarHelper.createAvatarBitmap(context, m2, 44, circleCrop = true))
            views.setViewVisibility(R.id.iv_lg_heart, View.VISIBLE)
            views.setInt(R.id.iv_lg_heart, "setColorFilter", palette.accent)
        } else {
            views.setViewVisibility(R.id.iv_lg_avatar2, View.GONE)
            views.setViewVisibility(R.id.iv_lg_heart, View.GONE)
        }

        views.setTextViewText(R.id.tv_lg_title, title)
        views.setTextColor(R.id.tv_lg_title, palette.ink)
        views.setTextViewText(R.id.tv_lg_dir, metrics.directionLabel)
        views.setTextColor(R.id.tv_lg_dir, palette.accent)
        setTrackedBitmap(
            views,
            R.id.iv_lg_num,
            WidgetBitmapKit.renderDisplayNumberBitmap(displayTypeface(context), "${metrics.primaryDays}", palette.ink, (88 * density).roundToInt()),
            ownedBitmaps,
        )
        views.setTextColor(R.id.tv_lg_unit, palette.accent)
        val subTxt = when {
            displayFormat == "dh" && metrics.hours >= 0 -> "${metrics.dhDays}天 ${metrics.hours}小时"
            metrics.ymdText.isNotEmpty() && metrics.ymdText.replace(" ", "") != "${metrics.primaryDays}天" -> metrics.ymdText
            else -> entry.optString("anchorDate", "")
        }
        views.setTextViewText(R.id.tv_lg_sub, subTxt)
        views.setTextColor(R.id.tv_lg_sub, palette.ink2)

        val ratio = when {
            template == "milestone" && metrics.progressRatio != null -> metrics.progressRatio.toFloat().coerceIn(0f, 1f)
            metrics.nextMilestoneTarget > 0 -> metrics.nextMilestoneProgress.coerceIn(0f, 1f)
            else -> null
        }
        if (ratio != null) {
            views.setViewVisibility(R.id.iv_lg_bar, View.VISIBLE)
            setTrackedBitmap(views, R.id.iv_lg_bar, WidgetBitmapKit.renderProgressBarBitmap(ratio, palette.track, palette.accent), ownedBitmaps)
            val pct = String.format(Locale.US, "%.1f%%", ratio * 100f)
            val leftTxt = if (template == "milestone") "已完成 $pct" else "距 ${metrics.nextMilestoneTarget} 天 · $pct"
            val rightTxt = if (template == "milestone") {
                if (metrics.targetDate.isNotEmpty()) "${metrics.targetDate} 达成" else ""
            } else {
                if (metrics.nextMilestoneDate.isNotEmpty()) "${metrics.nextMilestoneDate} 达成" else ""
            }
            views.setTextViewText(R.id.tv_lg_foot_left, leftTxt)
            views.setTextViewText(R.id.tv_lg_foot_right, rightTxt)
        } else {
            views.setViewVisibility(R.id.iv_lg_bar, View.GONE)
            views.setTextViewText(R.id.tv_lg_foot_left, entry.optString("anchorDate", ""))
            views.setTextViewText(R.id.tv_lg_foot_right, metrics.targetDate)
        }
        views.setTextColor(R.id.tv_lg_foot_left, palette.accent)
        views.setTextColor(R.id.tv_lg_foot_right, palette.ink2)
    }

    /** 构造专属艺术主题的数据快照（桌面缓存下发与纯内存预览共用，确保字段 100% 一致）。 */
    private fun buildSpecialArtPayload(
        context: Context,
        sizeMode: String,
        skinId: String,
        title: String,
        m: TimeLiveMetrics.LiveMetrics,
        displayFormat: String,
        entry: JSONObject,
        familyMembers: JSONArray?,
        canvasWidth: Int = 0,
        canvasHeight: Int = 0,
        hideConfigBtn: Boolean = false,
        bgLocalPathOverride: String? = null,
    ): TimeSpecialThemeRenderer.Payload {
        val memberIds = entry.optJSONArray("memberIds")
        val m1 = memberIds?.optString(0)?.let { WidgetRenderHelper.findMember(familyMembers, it) }
        val m2 = memberIds?.optString(1)?.let { WidgetRenderHelper.findMember(familyMembers, it) }
        // 统一复用 usesDualAvatars 单一来源，确保 love_constellation / love_film 也能拿到双人头像
        val needAvatars = TimeSpecialThemeExtrasRenderer.usesDualAvatars(skinId)
        val av1 = if (needAvatars && m1 != null) WidgetAvatarHelper.createAvatarBitmap(context, m1, 64, circleCrop = true) else null
        val av2 = if (needAvatars && m2 != null) WidgetAvatarHelper.createAvatarBitmap(context, m2, 64, circleCrop = true) else null
        val dhText = if (displayFormat == "dh" && m.hours >= 0) "${m.dhDays}天 ${m.hours}小时" else ""
        val lunarText = if (entry.optString("calendarType", "solar") == "lunar") {
            formatLoveTopPill(entry)
        } else {
            ""
        }
        val ratio = when {
            m.progressRatio != null -> m.progressRatio.toFloat().coerceIn(0f, 1f)
            m.nextMilestoneTarget > 0 -> m.nextMilestoneProgress.coerceIn(0f, 1f)
            else -> 0f
        }
        // 显式区分 null（未覆盖）与空串 ""（预览主动清除照片，不回落 entry 旧值）
        val bgLocalPath = bgLocalPathOverride ?: entry.optString("bgLocalPath", "")
        val styleObj = entry.optJSONObject("widgetStyle")
        val extrasObj = styleObj?.optJSONObject("extras")
        val cropKey = if (sizeMode == TimeSpecialThemeRenderer.SIZE_WIDE) "bgCropRect" else "bgCropRectSquare"
        val bgCropRectJson = (styleObj?.optJSONArray(cropKey) ?: styleObj?.optJSONArray("bgCropRect"))?.toString().orEmpty()
        val trainNo = extrasObj?.optString("trainNo", "").orEmpty().trim()
        val seatNote = extrasObj?.optString("seatNote", "").orEmpty().trim()
        // 与登机牌统一口径：meetingBaseCount + meetingHistory.length()
        val meetingCount = (extrasObj?.optInt("meetingBaseCount", 0) ?: 0) +
            (extrasObj?.optJSONArray("meetingHistory")?.length() ?: 0)
        val locationNote = entry.optString("locationNote", "").trim()
        return TimeSpecialThemeRenderer.Payload(
            skinId = skinId,
            sizeMode = sizeMode,
            title = title,
            primaryDays = m.primaryDays,
            directionLabel = m.directionLabel,
            ymdText = m.ymdText,
            dhText = dhText,
            anchorDate = entry.optString("anchorDate", ""),
            targetDate = m.targetDate,
            lunarText = lunarText,
            repeatRule = entry.optString("repeatRule", "none"),
            hasMilestone = m.nextMilestoneTarget > 0,
            nextMilestoneTarget = m.nextMilestoneTarget,
            nextMilestoneLeft = m.nextMilestoneLeft,
            nextMilestoneDate = m.nextMilestoneDate,
            nextMilestoneProgress = m.nextMilestoneProgress,
            progressRatio = ratio,
            milestoneTargetDays = m.milestoneTargetDays,
            milestoneElapsedDays = m.milestoneElapsedDays,
            avatar1 = av1,
            avatar2 = av2,
            avatarFingerprint = if (needAvatars) TimeSpecialThemeRenderer.buildAvatarFingerprint(m1, m2) else "",
            displayTypeface = displayTypeface(context),
            canvasWidth = canvasWidth,
            canvasHeight = canvasHeight,
            hideConfigBtn = hideConfigBtn,
            bgLocalPath = bgLocalPath,
            bgCropRectJson = bgCropRectJson,
            trainNo = trainNo,
            seatNote = seatNote,
            meetingCount = meetingCount,
            locationNote = locationNote,
        )
    }

    /** 构造并下发专属艺术主题（含情书邮戳 / 黑胶情歌 / 复古撕页日历 / 机械里程表等）全幅高清 PNG。 */
    private fun applySpecialArtBitmap(
        context: Context,
        views: RemoteViews,
        widgetId: Int,
        sizeMode: String,
        skinId: String,
        title: String,
        m: TimeLiveMetrics.LiveMetrics,
        displayFormat: String,
        entry: JSONObject,
        familyMembers: JSONArray?,
        canvasWidth: Int = 0,
        canvasHeight: Int = 0,
        hideConfigBtn: Boolean = false,
    ) {
        val payload = buildSpecialArtPayload(
            context = context,
            sizeMode = sizeMode,
            skinId = skinId,
            title = title,
            m = m,
            displayFormat = displayFormat,
            entry = entry,
            familyMembers = familyMembers,
            canvasWidth = canvasWidth,
            canvasHeight = canvasHeight,
            hideConfigBtn = hideConfigBtn,
        )
        val uri = TimeSpecialThemeRenderer.getOrCreateArtUri(
            context = context,
            widgetId = widgetId,
            payload = payload,
            grantUri = { ctx, u -> WidgetBitmapKit.grantUriToAllLaunchers(ctx, u) },
            cleanupStale = { ctx, dir, prefix, keep -> WidgetBitmapKit.cleanupStaleCachedFiles(ctx, dir, prefix, keep) },
        )
        if (uri != null) {
            views.setImageViewUri(R.id.iv_ticket_paper_bg, uri)
        } else {
            // 磁盘异常导致 URI 为空时，将位图降采样至 ≤600KB 后再塞进 RemoteViews，防止 Binder 超限崩溃
            val safeBmp = runCatching {
                val raw = TimeSpecialThemeRenderer.renderBitmap(payload)
                val scaled = WidgetBitmapKit.downsampleToMaxBytes(raw, 600 * 1024)
                if (scaled !== raw) raw.recycle()
                scaled
            }.getOrNull()
            if (safeBmp != null) {
                views.setImageViewBitmap(R.id.iv_ticket_paper_bg, safeBmp)
            } else {
                views.setInt(R.id.iv_ticket_paper_bg, "setBackgroundColor", Color.TRANSPARENT)
            }
        }
        // 注意：payload.avatar1/avatar2 由 WidgetAvatarHelper.bitmapCache 共享管理，严禁外部回收！
    }

    private fun bindLove(
        context: Context,
        views: RemoteViews,
        isWide: Boolean,
        density: Float,
        p: SkinPalette,
        title: String,
        m: TimeLiveMetrics.LiveMetrics,
        displayFormat: String,
        entry: JSONObject,
        familyMembers: JSONArray?,
        ownedBitmaps: MutableList<Bitmap>? = null,
    ) {
        views.setViewVisibility(R.id.group_love, View.VISIBLE)
        val memberIds = entry.optJSONArray("memberIds")
        val m1 = memberIds?.optString(0)?.let { WidgetRenderHelper.findMember(familyMembers, it) }
        val m2 = memberIds?.optString(1)?.let { WidgetRenderHelper.findMember(familyMembers, it) }
        // 头像位图尺寸与布局 XML 一一对应：宽卡 40dp（面积翻倍）、方卡 36dp（舒展均衡且避让三点按钮）
        val avatarDp = if (isWide) 40 else 36

        if (m1 != null) {
            views.setViewVisibility(R.id.iv_love_avatar1, View.VISIBLE)
            // 头像由 WidgetAvatarHelper.bitmapCache 共享管理，严禁纳入 ownedBitmaps 回收
            views.setImageViewBitmap(
                R.id.iv_love_avatar1,
                WidgetAvatarHelper.createAvatarBitmap(context, m1, avatarDp, circleCrop = true),
            )
        } else {
            views.setViewVisibility(R.id.iv_love_avatar1, View.GONE)
        }
        if (m2 != null) {
            views.setViewVisibility(R.id.iv_love_avatar2, View.VISIBLE)
            views.setImageViewBitmap(
                R.id.iv_love_avatar2,
                WidgetAvatarHelper.createAvatarBitmap(context, m2, avatarDp, circleCrop = true),
            )
        } else {
            views.setViewVisibility(R.id.iv_love_avatar2, View.GONE)
        }
        if (m1 != null && m2 != null) {
            views.setViewVisibility(R.id.iv_love_heart, View.VISIBLE)
            views.setInt(R.id.iv_love_heart, "setColorFilter", p.accent)
        } else {
            views.setViewVisibility(R.id.iv_love_heart, View.GONE)
        }

        views.setTextViewText(R.id.tv_love_title, title)
        views.setTextColor(R.id.tv_love_title, p.ink)

        val anchorDate = entry.optString("anchorDate", "")
        val repeatRule = entry.optString("repeatRule", "none")
        val hasMilestone = m.nextMilestoneTarget > 0

        val subText = when {
            displayFormat == "dh" && m.hours >= 0 -> "${m.dhDays}天 ${m.hours}小时"
            hasMilestone && m.ymdText.isNotEmpty() && m.ymdText.replace(" ", "") != "${m.primaryDays}天" -> m.ymdText
            else -> ""
        }
        if (subText.isNotEmpty()) {
            views.setViewVisibility(R.id.tv_love_sub, View.VISIBLE)
            views.setTextViewText(R.id.tv_love_sub, subText)
            views.setTextColor(R.id.tv_love_sub, p.ink2)
        } else {
            views.setViewVisibility(R.id.tv_love_sub, View.GONE)
        }

        setTrackedBitmap(
            views,
            R.id.iv_love_num,
            WidgetBitmapKit.renderDisplayNumberBitmap(displayTypeface(context), "${m.primaryDays}", p.ink, (42 * density).roundToInt()),
            ownedBitmaps,
        )
        views.setTextColor(R.id.tv_love_unit, p.accent)

        if (isWide) {
            // 状态标签紧贴大数字正上方（还有 / 已经 / 就是今天）
            views.setTextViewText(R.id.tv_love_dir, m.directionLabel)
            views.setTextColor(R.id.tv_love_dir, p.accent)

            // 顶行：纯净日期 / 农历 / 循环周期胶囊（彻底去掉生硬的「始于」二字）
            val topPill = formatLoveTopPill(entry)
            if (topPill.isNotEmpty()) {
                views.setViewVisibility(R.id.iv_love_since_pill, View.VISIBLE)
                setTrackedBitmap(
                    views,
                    R.id.iv_love_since_pill,
                    WidgetBitmapKit.renderTextPillBitmap(
                        text = topPill,
                        bgColor = p.accentSoft,
                        textColor = p.accent,
                        textSizeSp = 11.5f,
                        heightDp = 24f,
                        padHDp = 8f,
                        density = density,
                    ),
                    ownedBitmaps,
                )
            } else {
                views.setViewVisibility(R.id.iv_love_since_pill, View.GONE)
            }

            // 中右：正数纪念日显示「下个里程碑」；循环/倒数日显示「下次日期 / 目标日期」，避免留白与重复
            if (hasMilestone) {
                views.setViewVisibility(R.id.iv_love_milestone_card, View.VISIBLE)
                setTrackedBitmap(
                    views,
                    R.id.iv_love_milestone_card,
                    WidgetBitmapKit.renderTwoLineCardBitmap(
                        topText = "下个里程碑 · ${m.nextMilestoneTarget}天",
                        bottomText = "还剩 ${m.nextMilestoneLeft} 天",
                        bgColor = p.accentSoft,
                        topColor = p.ink2,
                        bottomColor = p.accent,
                        heightDp = 48f,
                        density = density,
                    ),
                    ownedBitmaps,
                )

                // 底行：仅存在阶梯进度条时展示
                views.setViewVisibility(R.id.iv_love_bar, View.VISIBLE)
                views.setViewVisibility(R.id.row_love_footer, View.VISIBLE)
                setTrackedBitmap(
                    views,
                    R.id.iv_love_bar,
                    WidgetBitmapKit.renderProgressBarBitmap(m.nextMilestoneProgress, p.track, p.accent),
                    ownedBitmaps,
                )
                val pct = String.format(Locale.US, "%.1f%%", m.nextMilestoneProgress * 100f)
                views.setTextViewText(R.id.tv_love_progress_pct, "距 ${m.nextMilestoneTarget} 天 · $pct")
                views.setTextColor(R.id.tv_love_progress_pct, p.accent)
                views.setTextViewText(
                    R.id.tv_love_next_date,
                    if (m.nextMilestoneDate.isNotEmpty()) "${m.nextMilestoneDate} 达成" else "",
                )
                views.setTextColor(R.id.tv_love_next_date, p.ink2)
            } else {
                if (m.targetDate.isNotEmpty()) {
                    views.setViewVisibility(R.id.iv_love_milestone_card, View.VISIBLE)
                    setTrackedBitmap(
                        views,
                        R.id.iv_love_milestone_card,
                        WidgetBitmapKit.renderTwoLineCardBitmap(
                            topText = if (repeatRule != "none") "下次日期" else "目标日期",
                            bottomText = m.targetDate,
                            bgColor = p.accentSoft,
                            topColor = p.ink2,
                            bottomColor = p.accent,
                            heightDp = 48f,
                            density = density,
                        ),
                        ownedBitmaps,
                    )
                } else {
                    views.setViewVisibility(R.id.iv_love_milestone_card, View.GONE)
                }
                // 无阶梯进度条时彻底收起底行，消除莫名其妙的「还有」与重复日期
                views.setViewVisibility(R.id.iv_love_bar, View.GONE)
                views.setViewVisibility(R.id.row_love_footer, View.GONE)
            }
        } else {
            if (m.nextMilestoneTarget > 0) {
                views.setViewVisibility(R.id.tv_love_next_sq, View.VISIBLE)
                views.setTextViewText(R.id.tv_love_next_sq, "距 ${m.nextMilestoneTarget} 天还剩 ${m.nextMilestoneLeft} 天")
                views.setTextColor(R.id.tv_love_next_sq, p.accent)
            } else {
                views.setViewVisibility(R.id.tv_love_next_sq, View.GONE)
            }
            // 方卡补齐方向词（已经 / 还有 / 就是今天），让正数与倒数一目了然
            views.setTextViewText(R.id.tv_love_dir_sq, m.directionLabel)
            views.setTextColor(R.id.tv_love_dir_sq, p.accent)
        }
    }

    private fun bindJournal(
        context: Context,
        views: RemoteViews,
        isWide: Boolean,
        density: Float,
        p: SkinPalette,
        title: String,
        m: TimeLiveMetrics.LiveMetrics,
        displayFormat: String,
        entry: JSONObject,
        ownedBitmaps: MutableList<Bitmap>? = null,
    ) {
        views.setViewVisibility(R.id.group_journal, View.VISIBLE)
        views.setTextViewText(R.id.tv_journal_title, title)
        views.setTextColor(R.id.tv_journal_title, p.ink)
        views.setTextViewText(R.id.tv_journal_dir, m.directionLabel)
        views.setTextColor(R.id.tv_journal_dir, if (isWide) p.accent else p.ink2)

        val dateText = when {
            displayFormat == "dh" && m.hours >= 0 -> "${m.dhDays}天 ${m.hours}小时"
            displayFormat == "ymd" && m.ymdText.isNotEmpty() -> m.ymdText
            else -> m.targetDate.ifEmpty { entry.optString("anchorDate", "") }
        }
        views.setTextViewText(R.id.tv_journal_date, dateText)
        views.setTextColor(R.id.tv_journal_date, p.ink2)

        // 宽卡左侧补充农历或年月日跨度副信息，避免左栏偏空
        if (isWide) {
            val lunarLabel = if (entry.optString("calendarType", "solar") == "lunar") {
                formatLoveTopPill(entry)
            } else {
                ""
            }
            val subInfo = when {
                lunarLabel.isNotEmpty() && lunarLabel != dateText -> lunarLabel
                displayFormat != "ymd" && m.ymdText.isNotEmpty() && m.ymdText.replace(" ", "") != "${m.primaryDays}天" && m.ymdText != dateText -> m.ymdText
                else -> ""
            }
            if (subInfo.isNotEmpty()) {
                views.setViewVisibility(R.id.tv_journal_sub, View.VISIBLE)
                views.setTextViewText(R.id.tv_journal_sub, subInfo)
                views.setTextColor(R.id.tv_journal_sub, p.ink2)
            } else {
                views.setViewVisibility(R.id.tv_journal_sub, View.GONE)
            }
        }

        setTrackedBitmap(
            views,
            R.id.iv_journal_num,
            WidgetBitmapKit.renderDisplayNumberBitmap(displayTypeface(context), "${m.primaryDays}", p.ink, ((if (isWide) 60 else 50) * density).roundToInt()),
            ownedBitmaps,
        )
        views.setTextColor(R.id.tv_journal_unit, p.accent)
    }

    private fun bindMilestone(
        context: Context,
        views: RemoteViews,
        isWide: Boolean,
        density: Float,
        p: SkinPalette,
        title: String,
        m: TimeLiveMetrics.LiveMetrics,
        entry: JSONObject,
        ownedBitmaps: MutableList<Bitmap>? = null,
    ) {
        views.setViewVisibility(R.id.group_milestone, View.VISIBLE)
        val progress = (m.progressRatio ?: 0.0).coerceIn(0.0, 1.0).toFloat()
        val pctStr = String.format(Locale.US, "%.1f%%", progress * 100f)
        val anchorDate = entry.optString("anchorDate", "")

        views.setTextViewText(R.id.tv_ms_title, title)
        views.setTextColor(R.id.tv_ms_title, p.ink)

        if (isWide) {
            // 顶右百分比胶囊
            setTrackedBitmap(
                views,
                R.id.iv_ms_pct_pill,
                WidgetBitmapKit.renderTextPillBitmap(
                    text = if (progress >= 1f) "已达成 100%" else "已完成 $pctStr",
                    bgColor = p.accentSoft,
                    textColor = p.accent,
                    textSizeSp = 11.5f,
                    heightDp = 24f,
                    padHDp = 10f,
                    density = density,
                ),
                ownedBitmaps,
            )
            // 中左状态紧贴大数字正上方（消除底部孤立的「还剩」）
            views.setTextViewText(R.id.tv_ms_dir, m.directionLabel)
            views.setTextColor(R.id.tv_ms_dir, p.accent)
            views.setTextColor(R.id.tv_ms_unit, p.accent)
            setTrackedBitmap(
                views,
                R.id.iv_ms_num,
                WidgetBitmapKit.renderDisplayNumberBitmap(displayTypeface(context), "${m.primaryDays}", p.ink, (48 * density).roundToInt()),
                ownedBitmaps,
            )
            // 中右「已走 X 天 / 共 Y 天」小卡（消除「基准」与截断）
            val elapsedTop = if (m.milestoneElapsedDays > 0) {
                "已走 ${formatGroupedInt(m.milestoneElapsedDays)} 天"
            } else {
                "尚未开始"
            }
            setTrackedBitmap(
                views,
                R.id.iv_ms_summary_card,
                WidgetBitmapKit.renderTwoLineCardBitmap(
                    topText = elapsedTop,
                    bottomText = "共 ${formatGroupedInt(m.milestoneTargetDays)} 天",
                    bgColor = p.accentSoft,
                    topColor = p.ink2,
                    bottomColor = p.accent,
                    heightDp = 48f,
                    density = density,
                ),
                ownedBitmaps,
            )
            // 底行全宽进度条 + 起止日期
            setTrackedBitmap(
                views,
                R.id.iv_ms_bar,
                WidgetBitmapKit.renderProgressBarBitmap(progress, p.track, p.accent),
                ownedBitmaps,
            )
            views.setTextViewText(R.id.tv_ms_base, if (anchorDate.isNotEmpty()) "$anchorDate 起" else "")
            views.setTextColor(R.id.tv_ms_base, p.ink2)
            views.setTextViewText(R.id.tv_ms_target, if (m.targetDate.isNotEmpty()) "${m.targetDate} 达成" else "")
            views.setTextColor(R.id.tv_ms_target, p.ink2)
        } else {
            views.setTextColor(R.id.tv_ms_pct, p.accent)
            views.setTextViewText(R.id.tv_ms_pct, if (progress >= 1f) "已达成 100%" else "已完成 $pctStr")
            setTrackedBitmap(
                views,
                R.id.iv_ms_ring,
                WidgetBitmapKit.renderProgressRingBitmap(displayTypeface(context), "${m.primaryDays}", progress, p.track, p.accent, p.ink),
                ownedBitmaps,
            )
        }
    }

    private fun bindTicket(
        context: Context,
        views: RemoteViews,
        isWide: Boolean,
        widgetId: Int,
        density: Float,
        skinId: String,
        p: SkinPalette,
        title: String,
        m: TimeLiveMetrics.LiveMetrics,
        entry: JSONObject,
        boundEntryId: String,
        previewMode: Boolean = false,
        ownedBitmaps: MutableList<Bitmap>? = null,
    ) {
        val rawLoc = entry.optString("locationNote", "").trim()
        val hasRoute = rawLoc.contains("⇄")
        val fromStation = when {
            hasRoute -> rawLoc.split("⇄").first().trim()
            rawLoc.isNotEmpty() -> rawLoc
            else -> title
        }
        val toStation = if (hasRoute) rawLoc.split("⇄").drop(1).joinToString("⇄").trim() else ""

        val isVintage = skinId == "ticket_vintage"
        val isModern = skinId == "ticket_modern"
        val isBoarding = skinId == "ticket_boarding"
        val isTrainStyle = TimeWidgetContract.isTrainTicketSkin(skinId)
        val extras = entry.optJSONObject("widgetStyle")?.optJSONObject("extras")
        val customTrain = extras?.optString("trainNo", "").orEmpty().trim()
        val customSeat = extras?.optString("seatNote", "").orEmpty().trim()
        val meetCount = (extras?.optInt("meetingBaseCount", 0) ?: 0) +
            (extras?.optJSONArray("meetingHistory")?.length() ?: 0)
        val trainTag = resolveTicketBrandNo(skinId, customTrain)
        val serial = when {
            isBoarding -> if (trainTag != "CA520") "$trainTag · BOARDING PASS" else "CA520 · 爱意航空"
            // 老式红票与新式蓝票票号永久保留 05201314 浪漫编码，不再被 meetCount 覆盖
            isVintage -> "C05201314"
            isModern -> "B05201314"
            else -> if (meetCount > 0) "第${meetCount}次重逢" else "NEXT MEETING"
        }
        val gateText = when {
            meetCount > 0 -> "第${meetCount}次重逢"
            isBoarding -> "登机口:520"
            else -> "检票口:520"
        }
        val seat = resolveTicketSeatNote(skinId, customSeat)
        val serialColor = when {
            isBoarding -> Color.WHITE
            isVintage -> Color.parseColor("#B82D26")
            isModern -> Color.parseColor("#C6362F")
            else -> p.accent
        }
        val confirmId = boundEntryId.ifEmpty { entry.optString("id", "") }
        val confirmUri = if (confirmId.isNotEmpty()) {
            "poopedyet://time_meeting_confirm?id=$confirmId"
        } else {
            "poopedyet://time_journal"
        }
        val isCountingFuture = m.targetDate.isNotEmpty() && m.directionLabel == "距离重逢"
        val lastMetText = when {
            m.lastMetDaysAgo > 0 -> "上次 ${m.lastMetDaysAgo}天前"
            m.lastMetDaysAgo == 0 && !isCountingFuture -> "上次见面：今天"
            else -> ""
        }
        val dateSuffix = if (isBoarding) "起飞" else "开"
        val meta = when {
            lastMetText.isNotEmpty() && m.targetDate.isNotEmpty() -> "${m.targetDate} $dateSuffix · $lastMetText"
            lastMetText.isNotEmpty() -> lastMetText
            m.targetDate.isNotEmpty() -> "${m.targetDate} $dateSuffix"
            else -> "等待约定下次见面"
        }
        val maxCityLen = max(fromStation.length, toStation.length)

        // ── 分支 A0：宽卡 + 登机牌 → 独立真·登机牌双联版面（67% 主联 + 33% 副联存根） ──
        if (isWide && isBoarding) {
            views.setViewVisibility(R.id.group_boarding_pass, View.VISIBLE)
            val stationSp = when {
                maxCityLen <= 2 -> 24f
                maxCityLen == 3 -> 20f
                else -> 16.5f
            }
            // 顶带文字已由票纸底图 Canvas 与小飞机共用同一中线精准直画，此处仅清空避免重影
            views.setTextViewText(R.id.tv_bp_brand, "")
            views.setTextViewText(R.id.tv_bp_stub_top, "")
            views.setTextViewText(R.id.tv_bp_from_code, cityAirportCode(fromStation, "出发"))
            views.setTextViewText(R.id.tv_bp_from, fromStation)
            views.setTextViewTextSize(R.id.tv_bp_from, TypedValue.COMPLEX_UNIT_SP, stationSp)

            if (hasRoute && toStation.isNotEmpty()) {
                views.setViewVisibility(R.id.box_bp_route, View.VISIBLE)
                views.setViewVisibility(R.id.box_bp_to, View.VISIBLE)
                views.setTextViewText(R.id.tv_bp_flight, trainTag)
                setTrackedBitmap(views, R.id.iv_bp_route, WidgetBitmapKit.renderFlightRouteBitmap(p.accent, density, widthDp = 42f), ownedBitmaps)
                views.setTextViewText(R.id.tv_bp_to_code, cityAirportCode(toStation, "抵达"))
                views.setTextViewText(R.id.tv_bp_to, toStation)
                views.setTextViewTextSize(R.id.tv_bp_to, TypedValue.COMPLEX_UNIT_SP, stationSp)
            } else {
                views.setViewVisibility(R.id.box_bp_route, View.GONE)
                views.setViewVisibility(R.id.box_bp_to, View.GONE)
            }

            views.setTextViewText(R.id.tv_bp_date, m.targetDate.ifEmpty { "待定" })
            views.setTextViewText(R.id.tv_bp_gate, if (meetCount > 0) "$meetCount" else "520")
            views.setTextViewText(R.id.tv_bp_seat, resolveTicketSeatNote(skinId, customSeat, compactBoarding = true))

            views.setTextViewText(R.id.tv_bp_dir, m.directionLabel)
            setTrackedBitmap(
                views,
                R.id.iv_bp_num,
                WidgetBitmapKit.renderDisplayNumberBitmap(displayTypeface(context), "${m.primaryDays}", p.ink, (38 * density).roundToInt()),
                ownedBitmaps,
            )
            views.setTextColor(R.id.tv_bp_unit, p.accent)
            setTrackedBitmap(
                views,
                R.id.iv_bp_btn_bg,
                WidgetBitmapKit.renderRoundedPillBitmap(240, 72, p.badgeBg, 36f),
                ownedBitmaps,
            )
            views.setTextViewText(R.id.tv_bp_btn, TimeWidgetContract.meetingActionLabel(m.directionLabel))
            if (!previewMode) {
                views.setOnClickPendingIntent(
                    R.id.btn_bp_meeting_confirm,
                    WidgetRenderHelper.buildOpenAppPendingIntent(context, confirmUri, REQ_TIME_BP + widgetId),
                )
            }
            return
        }

        // ── 分支 A1：方卡（2×2）+ 登机牌 → 专属紧凑登机牌版面（严格隔离 18.5% 深蓝顶带与 81.5% 白底主体） ──
        if (!isWide && isBoarding) {
            views.setViewVisibility(R.id.group_boarding_pass_sq, View.VISIBLE)
            val sqStationSp = when {
                maxCityLen <= 2 -> 15f
                maxCityLen == 3 -> 13f
                else -> 11.5f
            }
            views.setTextViewText(R.id.tv_bpsq_from, fromStation)
            views.setTextViewTextSize(R.id.tv_bpsq_from, TypedValue.COMPLEX_UNIT_SP, sqStationSp)
            if (hasRoute && toStation.isNotEmpty()) {
                views.setViewVisibility(R.id.iv_bpsq_route, View.VISIBLE)
                views.setViewVisibility(R.id.tv_bpsq_to, View.VISIBLE)
                setTrackedBitmap(
                    views,
                    R.id.iv_bpsq_route,
                    WidgetBitmapKit.renderFlightRouteBitmap(p.accent, density, widthDp = 34f),
                    ownedBitmaps,
                )
                views.setTextViewText(R.id.tv_bpsq_to, toStation)
                views.setTextViewTextSize(R.id.tv_bpsq_to, TypedValue.COMPLEX_UNIT_SP, sqStationSp)
            } else {
                views.setViewVisibility(R.id.iv_bpsq_route, View.GONE)
                views.setViewVisibility(R.id.tv_bpsq_to, View.GONE)
            }
            views.setTextViewText(R.id.tv_bpsq_dir, m.directionLabel)
            setTrackedBitmap(
                views,
                R.id.iv_bpsq_num,
                WidgetBitmapKit.renderDisplayNumberBitmap(displayTypeface(context), "${m.primaryDays}", p.ink, (38 * density).roundToInt()),
                ownedBitmaps,
            )
            views.setTextColor(R.id.tv_bpsq_unit, p.accent)
            setTrackedBitmap(
                views,
                R.id.iv_bpsq_btn_bg,
                WidgetBitmapKit.renderRoundedPillBitmap(240, 56, p.badgeBg, 28f),
                ownedBitmaps,
            )
            views.setTextViewText(R.id.tv_bpsq_btn, TimeWidgetContract.meetingActionLabel(m.directionLabel))
            if (!previewMode) {
                views.setOnClickPendingIntent(
                    R.id.btn_bpsq_meeting_confirm,
                    WidgetRenderHelper.buildOpenAppPendingIntent(context, confirmUri, REQ_TIME_BP_SQ + widgetId),
                )
            }
            return
        }

        // ── 分支 A：宽卡 + 火车票专属皮肤 → 真车票 3 段垂直均布版面（无撕口无虚线） ──
        if (isWide && isTrainStyle) {
            views.setViewVisibility(R.id.group_train_ticket, View.VISIBLE)
            val stationSp = when {
                maxCityLen <= 2 -> 28f
                maxCityLen == 3 -> 23f
                else -> 19f
            }
            views.setViewPadding(
                R.id.tv_train_serial,
                if (isBoarding) (22 * density).roundToInt() else 0,
                if (isBoarding) (1 * density).roundToInt() else 0,
                0,
                0,
            )
            views.setTextViewText(
                R.id.tv_train_serial,
                if (isBoarding || (hasRoute && toStation.isNotEmpty())) serial else "$serial · $trainTag",
            )
            views.setTextColor(R.id.tv_train_serial, serialColor)
            if (isVintage) {
                // 老式红票右上角直接由底图复古红线「爱」圆章收尾，绝不与文字或三点图标碰撞
                views.setViewVisibility(R.id.tv_train_gate, View.INVISIBLE)
            } else {
                views.setViewVisibility(R.id.tv_train_gate, View.VISIBLE)
                views.setTextViewText(R.id.tv_train_gate, gateText)
                views.setTextColor(R.id.tv_train_gate, if (isBoarding) Color.WHITE else p.ink2)
                views.setViewPadding(
                    R.id.tv_train_gate,
                    0,
                    if (isBoarding) (1 * density).roundToInt() else 0,
                    0,
                    0,
                )
            }

            views.setTextViewText(R.id.tv_train_from, fromStation)
            views.setTextViewTextSize(R.id.tv_train_from, TypedValue.COMPLEX_UNIT_SP, stationSp)
            views.setTextColor(R.id.tv_train_from, p.ink)
            if (hasRoute && toStation.isNotEmpty()) {
                views.setViewVisibility(R.id.box_train_arrow, View.VISIBLE)
                views.setViewVisibility(R.id.tv_train_to, View.VISIBLE)
                views.setTextViewText(R.id.tv_train_no, trainTag)
                views.setTextColor(R.id.tv_train_no, p.accent)
                setTrackedBitmap(
                    views,
                    R.id.iv_train_arrow,
                    if (isBoarding) {
                        WidgetBitmapKit.renderFlightRouteBitmap(p.accent, density, widthDp = 44f)
                    } else {
                        WidgetBitmapKit.renderRailwayArrowBitmap(p.ink, density)
                    },
                    ownedBitmaps,
                )
                views.setTextViewText(R.id.tv_train_to, toStation)
                views.setTextViewTextSize(R.id.tv_train_to, TypedValue.COMPLEX_UNIT_SP, stationSp)
                views.setTextColor(R.id.tv_train_to, p.ink)
            } else {
                views.setViewVisibility(R.id.box_train_arrow, View.GONE)
                views.setViewVisibility(R.id.tv_train_to, View.GONE)
            }

            views.setTextViewText(R.id.tv_train_dir, m.directionLabel)
            views.setTextColor(R.id.tv_train_dir, p.ink2)
            setTrackedBitmap(
                views,
                R.id.iv_train_num,
                WidgetBitmapKit.renderDisplayNumberBitmap(displayTypeface(context), "${m.primaryDays}", p.ink, (44 * density).roundToInt()),
                ownedBitmaps,
            )
            views.setTextColor(R.id.tv_train_unit, p.accent)

            // 底行：老式红票左下文字抬高避开无白底 Code 128 条码；蓝票/机票右侧避开无白底 QR 二维码
            views.setViewPadding(
                R.id.box_train_meta,
                0,
                0,
                0,
                if (isVintage) (18 * density).roundToInt() else (4 * density).roundToInt(),
            )
            views.setViewPadding(
                R.id.row_train_bottom,
                0,
                0,
                when {
                    isModern -> (54 * density).roundToInt()
                    isBoarding -> (52 * density).roundToInt()
                    else -> 0
                },
                if (isModern || isBoarding) (4 * density).roundToInt() else (2 * density).roundToInt(),
            )
            views.setTextViewText(R.id.tv_train_meta, meta)
            views.setTextColor(R.id.tv_train_meta, p.ink)
            views.setTextViewText(R.id.tv_train_seat, seat)
            views.setTextColor(R.id.tv_train_seat, p.ink2)

            val actionText = TimeWidgetContract.meetingActionLabel(m.directionLabel)
            setTrackedBitmap(
                views,
                R.id.iv_train_btn_bg,
                WidgetBitmapKit.renderRoundedPillBitmap(240, 72, p.badgeBg, 36f),
                ownedBitmaps,
            )
            views.setTextViewText(R.id.tv_train_btn, actionText)
            views.setTextColor(R.id.tv_train_btn, p.badgeText)
            if (!previewMode) {
                views.setOnClickPendingIntent(
                    R.id.btn_train_meeting_confirm,
                    WidgetRenderHelper.buildOpenAppPendingIntent(context, confirmUri, REQ_TIME_TRAIN + widgetId),
                )
            }
            return
        }

        // ── 分支 B：通用手帐撕口票根 或 方卡微缩版 ──
        views.setViewVisibility(R.id.group_ticket, View.VISIBLE)
        views.setTextViewText(
            R.id.tv_ticket_tag,
            if (!isWide && customTrain.isEmpty() && !isTrainStyle) "520次" else trainTag,
        )
        views.setTextColor(R.id.tv_ticket_tag, if (!isWide && isBoarding) Color.WHITE else p.accent)

        setTrackedBitmap(
            views,
            R.id.iv_ticket_num,
            WidgetBitmapKit.renderDisplayNumberBitmap(displayTypeface(context), "${m.primaryDays}", p.ink, ((if (isWide) 44 else 46) * density).roundToInt()),
            ownedBitmaps,
        )
        views.setTextColor(R.id.tv_ticket_unit, p.accent)

        if (isWide) {
            views.setTextViewText(R.id.tv_ticket_serial, if (meetCount > 0) "第${meetCount}次重逢" else "NEXT MEETING")
            views.setTextColor(R.id.tv_ticket_serial, serialColor)
            views.setViewVisibility(R.id.tv_ticket_gate, View.GONE)

            val stationSp = when {
                maxCityLen <= 2 -> 26f
                maxCityLen == 3 -> 21f
                else -> 18f
            }
            views.setTextViewText(R.id.tv_ticket_from, fromStation)
            views.setTextViewTextSize(R.id.tv_ticket_from, TypedValue.COMPLEX_UNIT_SP, stationSp)
            views.setTextColor(R.id.tv_ticket_from, p.ink)
            if (hasRoute && toStation.isNotEmpty()) {
                views.setViewVisibility(R.id.box_ticket_arrow, View.VISIBLE)
                views.setViewVisibility(R.id.tv_ticket_to, View.VISIBLE)
                setTrackedBitmap(
                    views,
                    R.id.iv_ticket_arrow,
                    WidgetBitmapKit.renderRailwayArrowBitmap(p.accent, density),
                    ownedBitmaps,
                )
                views.setTextViewText(R.id.tv_ticket_to, toStation)
                views.setTextViewTextSize(R.id.tv_ticket_to, TypedValue.COMPLEX_UNIT_SP, stationSp)
                views.setTextColor(R.id.tv_ticket_to, p.ink)
            } else {
                views.setViewVisibility(R.id.box_ticket_arrow, View.GONE)
                views.setViewVisibility(R.id.tv_ticket_to, View.GONE)
            }

            views.setTextViewText(R.id.tv_ticket_meta, meta)
            views.setTextColor(R.id.tv_ticket_meta, p.ink2)
            views.setTextViewText(R.id.tv_ticket_seat, seat)
            views.setTextColor(R.id.tv_ticket_seat, p.ink2)
            views.setTextViewText(R.id.tv_ticket_dir, m.directionLabel)
            views.setTextColor(R.id.tv_ticket_dir, p.ink2)
        } else {
            views.setTextViewText(
                R.id.tv_ticket_route,
                if (hasRoute && toStation.isNotEmpty()) "$fromStation → $toStation" else fromStation,
            )
            views.setTextColor(R.id.tv_ticket_route, p.ink)
        }

        setTrackedBitmap(
            views,
            R.id.iv_ticket_btn_bg,
            WidgetBitmapKit.renderRoundedPillBitmap(240, if (isWide) 72 else 58, p.badgeBg, if (isWide) 36f else 29f),
            ownedBitmaps,
        )
        views.setTextViewText(R.id.tv_ticket_btn, TimeWidgetContract.meetingActionLabel(m.directionLabel))
        views.setTextColor(R.id.tv_ticket_btn, p.badgeText)
        if (!previewMode) {
            views.setOnClickPendingIntent(
                R.id.btn_time_meeting_confirm,
                WidgetRenderHelper.buildOpenAppPendingIntent(context, confirmUri, REQ_TIME_TICKET + widgetId),
            )
        }
    }
}
