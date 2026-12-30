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
import android.graphics.BitmapRegionDecoder
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import androidx.core.content.FileProvider
import com.poopedyet.app.R
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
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

    private data class SkinPalette(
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

    private data class LiveMetrics(
        val primaryDays: Int,
        val dhDays: Int,
        val hours: Int,
        val directionLabel: String,
        val ymdText: String,
        val targetDate: String,
        val progressRatio: Double?,
        val nextMilestoneLabel: String,
        val nextMilestoneTarget: Int,
        val nextMilestoneLeft: Int,
        val nextMilestoneDate: String,
        val nextMilestoneProgress: Float,
        val lastMetDaysAgo: Int,
        val milestoneTargetDays: Int = 0,
        val milestoneElapsedDays: Int = 0,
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

    private fun cityAirportCode(city: String, fallback: String): String {
        val cleaned = city.trim().removeSuffix("市")
        return CITY_AIRPORT_CODES[cleaned] ?: fallback
    }

    /**
     * 统一按皮肤与尺寸计算右上角纯三点配置图标着色：
     * 深色背景及登机牌深海蓝顶带、撕页日历朱红顶带统一使用柔和纯白，其余浅底使用克制墨色。
     */
    private fun resolveConfigIconTint(
        context: Context,
        skinId: String,
        sizeMode: String,
        palette: SkinPalette,
        appTheme: JSONObject?,
    ): Int {
        val useLight = skinId == "starry" ||
            skinId == "photo" ||
            skinId == "love_vinyl" ||
            skinId == "milestone_odometer" ||
            (skinId == "ticket_boarding" && sizeMode != "lg") ||
            (skinId == "journal_calendar" && sizeMode != "wide") ||
            (skinId == "follow_app" && isNightMode(context, appTheme))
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
    ): SkinPalette = when (skinId) {
        "follow_app" -> {
            val dark = isNightMode(context, appTheme)
            val primaryHex = appTheme?.optString("primaryHex", "#A85F29")?.takeIf { it.isNotEmpty() } ?: "#A85F29"
            val accentBase = runCatching { Color.parseColor(primaryHex) }.getOrDefault(Color.parseColor("#A85F29"))
            val accent = if (dark) blendColor(accentBase, Color.WHITE, 0.28f) else accentBase
            val soft = Color.argb(if (dark) 62 else 40, Color.red(accent), Color.green(accent), Color.blue(accent))
            val track = Color.argb(if (dark) 56 else 48, Color.red(accent), Color.green(accent), Color.blue(accent))
            if (dark) {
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
        "rose" -> SkinPalette(
            bgResId = R.drawable.bg_time_skin_rose,
            bgStart = Color.parseColor("#FFF4F2"),
            bgEnd = Color.parseColor("#F8C9C9"),
            border = Color.parseColor("#F1B8B8"),
            ink = Color.parseColor("#451C24"),
            ink2 = Color.parseColor("#733A46"),
            accent = Color.parseColor("#942537"),
            accentSoft = Color.parseColor("#26942537"),
            badgeBg = Color.parseColor("#942537"),
            badgeText = Color.WHITE,
            track = Color.parseColor("#2E942537"),
            tape = Color.parseColor("#CCF29DA9"),
        )
        "matcha" -> SkinPalette(
            bgResId = R.drawable.bg_time_skin_matcha,
            bgStart = Color.parseColor("#F4FAF4"),
            bgEnd = Color.parseColor("#D4E7DA"),
            border = Color.parseColor("#C0DBC8"),
            ink = Color.parseColor("#1E3527"),
            ink2 = Color.parseColor("#3E5E49"),
            accent = Color.parseColor("#2E6645"),
            accentSoft = Color.parseColor("#242E6645"),
            badgeBg = Color.parseColor("#2E6645"),
            badgeText = Color.WHITE,
            track = Color.parseColor("#2E2E6645"),
            tape = Color.parseColor("#CC9BC4A8"),
        )
        "starry" -> SkinPalette(
            bgResId = R.drawable.bg_time_skin_starry,
            bgStart = Color.parseColor("#162033"),
            bgEnd = Color.parseColor("#2B3B5E"),
            border = Color.parseColor("#384D75"),
            ink = Color.parseColor("#F5F7FC"),
            ink2 = Color.parseColor("#C4D1EA"),
            accent = Color.parseColor("#F4BE78"),
            accentSoft = Color.parseColor("#33F4BE78"),
            badgeBg = Color.parseColor("#F4BE78"),
            badgeText = Color.parseColor("#1A2438"),
            track = Color.parseColor("#2EFFFFFF"),
            tape = Color.parseColor("#BB5A73A6"),
        )
        "glass" -> SkinPalette(
            bgResId = R.drawable.bg_time_skin_glass,
            bgStart = Color.parseColor("#C4EFF5FA"),
            bgEnd = Color.parseColor("#A6DCE7F2"),
            border = Color.parseColor("#EEFFFFFF"),
            ink = Color.parseColor("#1E242D"),
            ink2 = Color.parseColor("#475161"),
            accent = Color.parseColor("#2B5C7B"),
            accentSoft = Color.parseColor("#242B5C7B"),
            badgeBg = Color.parseColor("#2B5C7B"),
            badgeText = Color.WHITE,
            track = Color.parseColor("#2E2B5C7B"),
            tape = Color.parseColor("#BB82A4BE"),
        )
        "ticket_vintage" -> SkinPalette(
            bgResId = R.drawable.bg_time_skin_vintage,
            bgStart = Color.parseColor("#FDEFF0"),
            bgEnd = Color.parseColor("#F5D5D6"),
            border = Color.parseColor("#E2B5B6"),
            ink = Color.parseColor("#3B1815"),
            ink2 = Color.parseColor("#6E332C"),
            accent = Color.parseColor("#A82820"),
            accentSoft = Color.parseColor("#26A82820"),
            badgeBg = Color.parseColor("#A82820"),
            badgeText = Color.WHITE,
            track = Color.parseColor("#30A82820"),
            tape = Color.parseColor("#CCD98A82"),
        )
        "ticket_modern" -> SkinPalette(
            bgResId = R.drawable.bg_time_skin_modern,
            bgStart = Color.parseColor("#EBF7FE"),
            bgEnd = Color.parseColor("#CBE9F8"),
            border = Color.parseColor("#9ACCE6"),
            ink = Color.parseColor("#10283B"),
            ink2 = Color.parseColor("#2B4F6B"),
            accent = Color.parseColor("#125C94"),
            accentSoft = Color.parseColor("#24125C94"),
            badgeBg = Color.parseColor("#125C94"),
            badgeText = Color.WHITE,
            track = Color.parseColor("#30125C94"),
            tape = Color.parseColor("#CC72B4DB"),
        )
        "ticket_boarding" -> SkinPalette(
            bgResId = R.drawable.bg_time_skin_boarding,
            bgStart = Color.parseColor("#FFFFFF"),
            bgEnd = Color.parseColor("#F2F7FC"),
            border = Color.parseColor("#C8D9EB"),
            ink = Color.parseColor("#0D2238"),
            ink2 = Color.parseColor("#3D5A78"),
            accent = Color.parseColor("#134B84"),
            accentSoft = Color.parseColor("#1F134B84"),
            badgeBg = Color.parseColor("#134B84"),
            badgeText = Color.WHITE,
            track = Color.parseColor("#2E134B84"),
            tape = Color.parseColor("#CCD4A44A"),
        )
        "photo" -> SkinPalette(
            bgResId = R.drawable.bg_time_skin_photo,
            bgStart = Color.parseColor("#8E5163"),
            bgEnd = Color.parseColor("#2D3250"),
            border = Color.parseColor("#40FFFFFF"),
            ink = Color.WHITE,
            ink2 = Color.parseColor("#F0FFF8F0"),
            accent = Color.parseColor("#FFD093"),
            accentSoft = Color.parseColor("#44FFFFFF"),
            badgeBg = Color.parseColor("#66FFFFFF"),
            badgeText = Color.WHITE,
            track = Color.parseColor("#44FFFFFF"),
            tape = Color.parseColor("#99FFEBD0"),
        )
        "love_letter" -> SkinPalette(
            bgResId = R.drawable.bg_time_skin_paper,
            bgStart = Color.parseColor("#FDF8EF"),
            bgEnd = Color.parseColor("#F5E8D4"),
            border = Color.parseColor("#C4564E"),
            ink = Color.parseColor("#34221D"),
            ink2 = Color.parseColor("#7E6256"),
            accent = Color.parseColor("#A83832"),
            accentSoft = Color.parseColor("#24A83832"),
            badgeBg = Color.parseColor("#A83832"),
            badgeText = Color.WHITE,
            track = Color.parseColor("#E0C6BE"),
            tape = Color.parseColor("#CCC4564E"),
        )
        "love_vinyl" -> SkinPalette(
            bgResId = R.drawable.bg_time_skin_dark,
            bgStart = Color.parseColor("#4A2226"),
            bgEnd = Color.parseColor("#241418"),
            border = Color.parseColor("#6A3A3E"),
            ink = Color.parseColor("#FFF6F2"),
            ink2 = Color.parseColor("#D6B8B4"),
            accent = Color.parseColor("#E8B2A4"),
            accentSoft = Color.parseColor("#33E8B2A4"),
            badgeBg = Color.parseColor("#A63634"),
            badgeText = Color.WHITE,
            track = Color.parseColor("#40FFFFFF"),
            tape = Color.parseColor("#99E8B2A4"),
        )
        "journal_calendar" -> SkinPalette(
            bgResId = R.drawable.bg_time_skin_paper,
            bgStart = Color.parseColor("#FFFDF8"),
            bgEnd = Color.parseColor("#F6EFE2"),
            border = Color.parseColor("#DACEBE"),
            ink = Color.parseColor("#2A201D"),
            ink2 = Color.parseColor("#7A6C62"),
            accent = Color.parseColor("#B83B32"),
            accentSoft = Color.parseColor("#24B83B32"),
            badgeBg = Color.parseColor("#B83B32"),
            badgeText = Color.WHITE,
            track = Color.parseColor("#30B83B32"),
            tape = Color.parseColor("#CCB83B32"),
        )
        "milestone_odometer" -> SkinPalette(
            bgResId = R.drawable.bg_time_skin_dark,
            bgStart = Color.parseColor("#2C2621"),
            bgEnd = Color.parseColor("#181513"),
            border = Color.parseColor("#5C5248"),
            ink = Color.parseColor("#F5EFE6"),
            ink2 = Color.parseColor("#9E9286"),
            accent = Color.parseColor("#E59A4B"),
            accentSoft = Color.parseColor("#33E59A4B"),
            badgeBg = Color.parseColor("#E59A4B"),
            badgeText = Color.parseColor("#1C1814"),
            track = Color.parseColor("#4460564C"),
            tape = Color.parseColor("#99E59A4B"),
        )
        else -> SkinPalette(
            bgResId = R.drawable.bg_time_skin_paper,
            bgStart = Color.parseColor("#FFFDF8"),
            bgEnd = Color.parseColor("#F3E8D8"),
            border = Color.parseColor("#E6D8C3"),
            ink = Color.parseColor("#2E2622"),
            ink2 = Color.parseColor("#635447"),
            accent = Color.parseColor("#9A5219"),
            accentSoft = Color.parseColor("#F7E5D2"),
            badgeBg = Color.parseColor("#9A5219"),
            badgeText = Color.WHITE,
            track = Color.parseColor("#EADCC8"),
            tape = Color.parseColor("#D9E7C8A0"),
        )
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
     * 4. 四大专属艺术主题直接返回 [PreviewRenderTarget.DirectBitmap]，全程在后台线程完成绘制。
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
        val skinId = TimeWidgetContract.sanitizeSkin(template, rawSkinId, allowEmpty = false)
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

        // 分支 1：四大专属艺术主题直接复用 TimeSpecialThemeRenderer，0 偏差直出
        if (effectiveEntry != null && TimeWidgetContract.isSpecialArtSkin(skinId)) {
            val metrics = computeLiveMetrics(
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
            )
            // 注意：payload.avatar1/avatar2 由 WidgetAvatarHelper.bitmapCache 共享管理，严禁外部回收！
            val bmp = TimeSpecialThemeRenderer.renderPreviewBitmap(context, payload, showConfigButton)
            return PreviewRenderTarget.DirectBitmap(bmp)
        }

        // 分支 2：普通模板（含 2×2 / 4×2 / 4×4）构建纯内存 RemoteViews
        val palette = paletteOf(context, skinId, appTheme)
        val scrimOpacity = styleObj?.optDouble("scrimOpacity", 0.45)?.toFloat()?.coerceIn(0.15f, 0.85f) ?: 0.45f
        val bgPath = bgLocalPathOverride?.takeIf { it.isNotEmpty() }
            ?: effectiveEntry?.optString("bgLocalPath", "").orEmpty()
        val hasPhotoFile = skinId == "photo" && bgPath.isNotEmpty() && File(bgPath).exists()
        val wideCropArr = styleObj?.optJSONArray("bgCropRect")
        val squareCropArr = styleObj?.optJSONArray("bgCropRectSquare") ?: wideCropArr
        val activeCropArr = if (safeSizeMode == "wide") wideCropArr else squareCropArr
        val ownedBitmaps = mutableListOf<Bitmap>()

        if (safeSizeMode == "lg") {
            // 4×4 大卡使用通用 group_large_standard 布局而非票纸，因此 ticket + photo 也必须正常加载原图
            val photoBitmap = if (hasPhotoFile) {
                decodeCroppedOrientedBitmap(bgPath, activeCropArr, 600, 600)?.also { ownedBitmaps.add(it) }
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
            decodeCroppedOrientedBitmap(bgPath, activeCropArr, tw, th)?.also { ownedBitmaps.add(it) }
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
        val entry = findEntry(timeEntries, boundEntryId, template)
        val styleObj = entry?.optJSONObject("widgetStyle")

        val rawSkinId = cfg?.optString("skinId", "")?.takeIf { it.isNotEmpty() }
            ?: styleObj?.optString("skinId", "")?.takeIf { it.isNotEmpty() }
        val skinId = TimeWidgetContract.sanitizeSkin(template, rawSkinId, allowEmpty = false)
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
        val palette = paletteOf(context, skinId, appTheme)
        // 全局默认 + 单组件三态覆盖（follow / show / hide），兼容旧版 hideConfigBtn 布尔字段
        val globalShowConfigBtn = snapshot?.optBoolean("showWidgetConfigButton", true) ?: true
        val configBtnMode = cfg?.optString("configBtnMode", "")?.takeIf { it.isNotEmpty() }
            ?: if (cfg?.optBoolean("hideConfigBtn", false) == true) "hide" else "follow"
        val hideConfigBtn = when (configBtnMode) {
            "show" -> false
            "hide" -> true
            else -> !globalShowConfigBtn
        }
        val scrimOpacity = styleObj?.optDouble("scrimOpacity", 0.45)?.toFloat()?.coerceIn(0.15f, 0.85f) ?: 0.45f
        val bgPath = entry?.optString("bgLocalPath", "").orEmpty()
        val hasPhotoFile = skinId == "photo" && bgPath.isNotEmpty() && File(bgPath).exists()
        val wideCropArr = styleObj?.optJSONArray("bgCropRect")
        val squareCropArr = styleObj?.optJSONArray("bgCropRectSquare") ?: wideCropArr

        // 读取桌面尺寸（仅用于 API < 31 兼容回退；不再动态篡改 4×2 画布比例，防止部分 ROM 虚高 maxH 把 4×2 拉扁）
        val options = appWidgetManager.getAppWidgetOptions(widgetId)
        val optMinW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
        val optMaxH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0)
        val isSpecialArt = TimeWidgetContract.isSpecialArtSkin(skinId)

        val needWide = fixedIsWide != false
        val needSquare = fixedIsWide != true

        if (fixedIsWide == true) {
            val widePhotoUri = if (hasPhotoFile && template != "ticket") {
                preparePhotoUri(context, widgetId, "wide", bgPath, wideCropArr, targetW = 960, targetH = 462)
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
                preparePhotoUri(context, widgetId, "sq", bgPath, squareCropArr, targetW = 600, targetH = 600)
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
            preparePhotoUri(context, widgetId, "wide", bgPath, wideCropArr, targetW = 960, targetH = 462)
        } else {
            null
        }
        val squarePhotoUri = if (needSquare && hasPhotoFile && template != "ticket") {
            preparePhotoUri(context, widgetId, "sq", bgPath, squareCropArr, targetW = 600, targetH = 600)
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
            preparePhotoUri(context, widgetId, "lg", bgPath, squareCropArr, targetW = 600, targetH = 600)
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
        if (template == "ticket") {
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
                if (isWide) {
                    if (customTrain.isNotEmpty()) "$customTrain · BOARDING PASS" else "BOARDING PASS · 爱意航空"
                } else {
                    customTrain.ifEmpty { "CA520" }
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
                getOrCreateTicketPaperUri(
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
                val paperBmp = renderTicketPaperBitmap(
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
            views.setViewVisibility(R.id.iv_ticket_paper_bg, View.GONE)
            views.setInt(R.id.time_widget_root, "setBackgroundResource", palette.bgResId)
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
                    70000 + widgetId,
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
                    80000 + widgetId,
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

        val metrics = computeLiveMetrics(entry, entry.optJSONObject("computed"), template, targetDaysOverride)
        val title = entry.optString("title", "重要日子")
        // 统一按当前皮肤深浅及顶带色自适应右上角纯三点设置图标颜色（含登机牌蓝带/日历红带/暗色跟随主题）
        views.setInt(
            R.id.iv_time_config_icon,
            "setColorFilter",
            resolveConfigIconTint(context, skinId, if (isWide) "wide" else "sq", palette, appTheme),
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

    /** 绑定 4×4 大卡视图（支持四大专属艺术主题全幅直绘 + 普通皮肤舒展大卡）。 */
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
                WidgetRenderHelper.buildOpenAppPendingIntent(context, clickUri, 70000 + widgetId),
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
                    80000 + widgetId,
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
            return
        }

        val metrics = computeLiveMetrics(entry, entry.optJSONObject("computed"), template, targetDaysOverride)
        val title = entry.optString("title", "重要日子")
        // 统一按当前皮肤深浅与顶带色自适应右上角纯三点设置图标颜色
        views.setInt(
            R.id.iv_time_config_icon,
            "setColorFilter",
            resolveConfigIconTint(context, skinId, "lg", palette, appTheme),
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
        views.setViewVisibility(R.id.iv_ticket_paper_bg, View.GONE)
        views.setViewVisibility(R.id.group_large_standard, View.VISIBLE)
        views.setInt(R.id.time_widget_root, "setBackgroundResource", palette.bgResId)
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
            renderDisplayNumberBitmap(context, "${metrics.primaryDays}", palette.ink, (88 * density).roundToInt()),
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
            setTrackedBitmap(views, R.id.iv_lg_bar, renderProgressBarBitmap(ratio, palette.track, palette.accent), ownedBitmaps)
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

    /** 构造四大专属艺术主题的数据快照（桌面缓存下发与纯内存预览共用，确保字段 100% 一致）。 */
    private fun buildSpecialArtPayload(
        context: Context,
        sizeMode: String,
        skinId: String,
        title: String,
        m: LiveMetrics,
        displayFormat: String,
        entry: JSONObject,
        familyMembers: JSONArray?,
        canvasWidth: Int = 0,
        canvasHeight: Int = 0,
        hideConfigBtn: Boolean = false,
    ): TimeSpecialThemeRenderer.Payload {
        val memberIds = entry.optJSONArray("memberIds")
        val m1 = memberIds?.optString(0)?.let { WidgetRenderHelper.findMember(familyMembers, it) }
        val m2 = memberIds?.optString(1)?.let { WidgetRenderHelper.findMember(familyMembers, it) }
        val needAvatars = skinId == "love_letter" || skinId == "love_vinyl"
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
        )
    }

    /** 构造并下发四大专属艺术主题（情书邮戳 / 黑胶情歌 / 复古撕页日历 / 机械里程表）全幅高清 PNG。 */
    private fun applySpecialArtBitmap(
        context: Context,
        views: RemoteViews,
        widgetId: Int,
        sizeMode: String,
        skinId: String,
        title: String,
        m: LiveMetrics,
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
            grantUri = { ctx, u -> grantUriToAllLaunchers(ctx, u) },
            cleanupStale = { ctx, dir, prefix, keep -> cleanupStaleCachedFiles(ctx, dir, prefix, keep) },
        )
        if (uri != null) {
            views.setImageViewUri(R.id.iv_ticket_paper_bg, uri)
        } else {
            views.setImageViewBitmap(R.id.iv_ticket_paper_bg, TimeSpecialThemeRenderer.renderBitmap(payload))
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
        m: LiveMetrics,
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
            renderDisplayNumberBitmap(context, "${m.primaryDays}", p.ink, (42 * density).roundToInt()),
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
                    renderTextPillBitmap(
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
                    renderTwoLineCardBitmap(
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
                    renderProgressBarBitmap(m.nextMilestoneProgress, p.track, p.accent),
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
                        renderTwoLineCardBitmap(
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
        m: LiveMetrics,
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
            renderDisplayNumberBitmap(context, "${m.primaryDays}", p.ink, ((if (isWide) 60 else 50) * density).roundToInt()),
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
        m: LiveMetrics,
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
                renderTextPillBitmap(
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
                renderDisplayNumberBitmap(context, "${m.primaryDays}", p.ink, (48 * density).roundToInt()),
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
                renderTwoLineCardBitmap(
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
                renderProgressBarBitmap(progress, p.track, p.accent),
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
                renderProgressRingBitmap(context, "${m.primaryDays}", progress, p.track, p.accent, p.ink),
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
        m: LiveMetrics,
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
        val trainTag = when {
            customTrain.isNotEmpty() -> customTrain
            isVintage -> "K520次"
            isModern -> "G520"
            isBoarding -> "CA520"
            else -> "直达重逢"
        }
        val serial = when {
            isBoarding && customTrain.isNotEmpty() -> "$customTrain · BOARDING PASS"
            isBoarding -> "CA520 · 爱意航空"
            meetCount > 0 -> "NO.${meetCount.toString().padStart(4, '0')}"
            isVintage -> "C05201314"
            isModern -> "B05201314"
            else -> if (meetCount > 0) "第${meetCount}次重逢" else "NEXT MEETING"
        }
        val gateText = when {
            meetCount > 0 -> "第${meetCount}次重逢"
            isBoarding -> "登机口:520"
            else -> "检票口:520"
        }
        val seat = when {
            customSeat.isNotEmpty() -> customSeat
            isVintage -> "硬卧 · 爱意专属"
            isModern -> "二等座 · 靠窗"
            isBoarding -> "头等舱 · 05A 靠窗"
            else -> "记得带好心情"
        }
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
                setTrackedBitmap(views, R.id.iv_bp_route, renderFlightRouteBitmap(p.accent, density, widthDp = 42f), ownedBitmaps)
                views.setTextViewText(R.id.tv_bp_to_code, cityAirportCode(toStation, "抵达"))
                views.setTextViewText(R.id.tv_bp_to, toStation)
                views.setTextViewTextSize(R.id.tv_bp_to, TypedValue.COMPLEX_UNIT_SP, stationSp)
            } else {
                views.setViewVisibility(R.id.box_bp_route, View.GONE)
                views.setViewVisibility(R.id.box_bp_to, View.GONE)
            }

            views.setTextViewText(R.id.tv_bp_date, m.targetDate.ifEmpty { "待定" })
            views.setTextViewText(R.id.tv_bp_gate, if (meetCount > 0) "$meetCount" else "520")
            views.setTextViewText(R.id.tv_bp_seat, if (customSeat.isNotEmpty()) customSeat else "头等舱 05A")

            views.setTextViewText(R.id.tv_bp_dir, m.directionLabel)
            setTrackedBitmap(
                views,
                R.id.iv_bp_num,
                renderDisplayNumberBitmap(context, "${m.primaryDays}", p.ink, (38 * density).roundToInt()),
                ownedBitmaps,
            )
            views.setTextColor(R.id.tv_bp_unit, p.accent)
            setTrackedBitmap(
                views,
                R.id.iv_bp_btn_bg,
                renderRoundedPillBitmap(240, 72, p.badgeBg, 36f),
                ownedBitmaps,
            )
            views.setTextViewText(R.id.tv_bp_btn, TimeWidgetContract.meetingActionLabel(m.directionLabel))
            if (!previewMode) {
                views.setOnClickPendingIntent(
                    R.id.btn_bp_meeting_confirm,
                    WidgetRenderHelper.buildOpenAppPendingIntent(context, confirmUri, 87000 + widgetId),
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
                    renderFlightRouteBitmap(p.accent, density, widthDp = 34f),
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
                renderDisplayNumberBitmap(context, "${m.primaryDays}", p.ink, (38 * density).roundToInt()),
                ownedBitmaps,
            )
            views.setTextColor(R.id.tv_bpsq_unit, p.accent)
            setTrackedBitmap(
                views,
                R.id.iv_bpsq_btn_bg,
                renderRoundedPillBitmap(240, 56, p.badgeBg, 28f),
                ownedBitmaps,
            )
            views.setTextViewText(R.id.tv_bpsq_btn, TimeWidgetContract.meetingActionLabel(m.directionLabel))
            if (!previewMode) {
                views.setOnClickPendingIntent(
                    R.id.btn_bpsq_meeting_confirm,
                    WidgetRenderHelper.buildOpenAppPendingIntent(context, confirmUri, 87500 + widgetId),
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
                        renderFlightRouteBitmap(p.accent, density, widthDp = 44f)
                    } else {
                        renderRailwayArrowBitmap(p.ink, density)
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
                renderDisplayNumberBitmap(context, "${m.primaryDays}", p.ink, (44 * density).roundToInt()),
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
                renderRoundedPillBitmap(240, 72, p.badgeBg, 36f),
                ownedBitmaps,
            )
            views.setTextViewText(R.id.tv_train_btn, actionText)
            views.setTextColor(R.id.tv_train_btn, p.badgeText)
            if (!previewMode) {
                views.setOnClickPendingIntent(
                    R.id.btn_train_meeting_confirm,
                    WidgetRenderHelper.buildOpenAppPendingIntent(context, confirmUri, 86000 + widgetId),
                )
            }
            return
        }

        // ── 分支 B：通用手帐撕口票根 或 方卡微缩版 ──
        views.setViewVisibility(R.id.group_ticket, View.VISIBLE)
        views.setTextViewText(R.id.tv_ticket_tag, trainTag)
        views.setTextColor(R.id.tv_ticket_tag, if (!isWide && isBoarding) Color.WHITE else p.accent)

        setTrackedBitmap(
            views,
            R.id.iv_ticket_num,
            renderDisplayNumberBitmap(context, "${m.primaryDays}", p.ink, ((if (isWide) 44 else 46) * density).roundToInt()),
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
                    renderRailwayArrowBitmap(p.accent, density),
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
            renderRoundedPillBitmap(240, if (isWide) 72 else 58, p.badgeBg, if (isWide) 36f else 29f),
            ownedBitmaps,
        )
        views.setTextViewText(R.id.tv_ticket_btn, TimeWidgetContract.meetingActionLabel(m.directionLabel))
        views.setTextColor(R.id.tv_ticket_btn, p.badgeText)
        if (!previewMode) {
            views.setOnClickPendingIntent(
                R.id.btn_time_meeting_confirm,
                WidgetRenderHelper.buildOpenAppPendingIntent(context, confirmUri, 85000 + widgetId),
            )
        }
    }

    /**
     * 绘制带真实半圆撕口（真透明透出桌面壁纸）、垂直打孔虚线、
     * 老式红票菱形网纹/条形码、新式蓝票高铁色带/二维码的高清票纸底图。
     */
    private fun renderTicketPaperBitmap(
        skinId: String,
        p: SkinPalette,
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
            photoDrawn = drawCroppedPhoto(canvas, photoPath, w, h, cropArr)
            if (photoDrawn) {
                val topAlpha = (scrimOpacity * 0.65f * 255f).roundToInt().coerceIn(25, 220)
                val botAlpha = (scrimOpacity * 1.15f * 255f).roundToInt().coerceIn(45, 235)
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

        // 2. 专属火车票防伪纹理与装饰（完整圆角无撕口、无中缝虚线，1:1 致敬真实高铁蓝票 / 普快红票）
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
                // 顶右复古红线圆形「爱」印章（随 28dp 贴角三点图标瘦身后右移归位，视觉自然平衡）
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

                // 左下角真实可扫 Code 128C/B 条形码（无白底自然印在红纸上，编码 "5201314"）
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
                // 2×2 老式红票：底带上方居中迷你 Code 128 条码 + 底带小字「爱意专列」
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

                // 右下角真实可扫 QR Version 1-M 二维码（无白底直接印在高铁蓝票上，编码 "5201314"）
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
                // 2×2 新式蓝票：湖蓝底带居中纯白小字「重逢检票」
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
            // 真·登机牌：航空深海蓝渐变顶带 + 香槟金细线 + 67%/33% 撕联虚线 + 上下小缺口 + 主联底部无白底 Code 128 条形码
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
            // 极淡航空经纬弧线水印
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
                // 顶带左端纯白矢量小飞机剪影
                drawPlaneSilhouette(canvas, 44f, headerCy, 20f, Color.WHITE)

                // 顶带品牌文字与副联文字直接在 Canvas 与小飞机共用 headerCy 中线绘制，
                // 彻底消除不同手机 DPI / 中文字体 metrics / 桌面拉伸导致的偏上或偏下！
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

                // 67% 副联撕裂垂直虚线
                val dashP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(88, 19, 75, 132)
                    strokeWidth = 2.6f
                    pathEffect = DashPathEffect(floatArrayOf(10f, 8f), 0f)
                }
                canvas.drawLine(splitX, headerH + 8f, splitX, h - 18f, dashP)

                // 主联左下角真实可扫 Code 128C/B 条形码（无白底直接印在珍珠白卡纸上，编码 "5201314"）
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
                // 2×2 登机牌：深海蓝顶带居中直画纯白小飞机 + 航班号；底部淡虚线 + 居中迷你 Code 128 条码
                val headerCy = headerH * 0.50f
                drawPlaneSilhouette(canvas, 38f, headerCy, 18f, Color.WHITE)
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

        // 3. 仅通用手帐撕口票根（非真火车票且非空态）绘制中缝打孔垂直虚线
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

        // 5. 登机牌挖出真实透明上下副联小撕口；通用手帐撕口票根挖空左右半圆撕口 & 中缝小卡口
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

    private fun readExifOrientation(filePath: String): Int = runCatching {
        ExifInterface(filePath).getAttributeInt(
            ExifInterface.TAG_ORIENTATION,
            ExifInterface.ORIENTATION_NORMAL,
        )
    }.getOrDefault(ExifInterface.ORIENTATION_NORMAL)

    private fun isExifSwapped(orientation: Int): Boolean =
        orientation == ExifInterface.ORIENTATION_ROTATE_90 ||
            orientation == ExifInterface.ORIENTATION_ROTATE_270 ||
            orientation == ExifInterface.ORIENTATION_TRANSPOSE ||
            orientation == ExifInterface.ORIENTATION_TRANSVERSE

    /** 将「EXIF 扶正后」的归一化矩形 `[l, t, r, b]` 逆映射回原始未旋转像素矩形。 */
    private fun orientedNormRectToRawRect(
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
    private fun exifMatrix(orientation: Int): Matrix = Matrix().apply {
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
    private fun applyOrientationAndScale(src: Bitmap, orientation: Int, maxEdgePx: Int): Bitmap {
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

    /**
     * 高清局部解码 + EXIF 方向扶正（兼容手机竖拍与 3~5 倍放大特写裁剪）。
     *
     * 优先使用 `BitmapRegionDecoder` 直接按归一化裁剪框对原图做局部解码，
     * 避免先将整张 12MP~50MP 原图压缩再截取局部导致的严重发糊；
     * 对于不支持区域解码的格式（如部分 GIF/特殊 WebP）自动平滑降级为全图降采样 + EXIF 扶正。
     */
    private fun decodeCroppedOrientedBitmap(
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

        // 计算「扶正后」的归一化裁剪区域（先尊重用户裁剪框，再按目标宽高比居中 cover）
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

        // 优先走 BitmapRegionDecoder 高清局部解码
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

        // 兜底：全图降采样 + 扶正 + 内存裁切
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

    private fun drawCroppedPhoto(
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

    /**
     * 按文字真实测量宽度生成高清单行胶囊位图（彻底消除国产 ROM RemoteViews 测量错位与截断）。
     */
    private fun renderTextPillBitmap(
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

    /**
     * 按两行文字真实最大宽度生成高清圆角小卡片位图（右对齐展示里程碑摘要）。
     */
    private fun renderTwoLineCardBitmap(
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

    /** 生成精准纯色/半透明圆角胶囊位图（彻底消除部分国产 ROM 上 setColorFilter 吞色成透明的问题）。 */
    private fun renderRoundedPillBitmap(w: Int, h: Int, color: Int, radius: Float): Bitmap {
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

    /** 绘制经典中国铁路细长单边箭头位图，与 Flutter `_RailwayArrowPainter` 比例完全一致。 */
    private fun renderRailwayArrowBitmap(color: Int, density: Float): Bitmap {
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
    private fun renderFlightRouteBitmap(color: Int, density: Float, widthDp: Float = 54f): Bitmap {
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
    private fun drawPlaneSilhouette(canvas: Canvas, cx: Float, cy: Float, size: Float, color: Int) {
        val s = size / 24f
        val p = Path().apply {
            // 机头 -> 右上机身 -> 主翼 -> 尾翼 -> 尾部 -> 左下对称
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

    private fun renderDisplayNumberBitmap(
        context: Context,
        text: String,
        color: Int,
        targetHeightPx: Int,
    ): Bitmap {
        val h = max(32, targetHeightPx)
        val probeSize = h.toFloat()
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            typeface = displayTypeface(context)
            textSize = probeSize
        }
        // 先探测真实墨迹包围盒高度，压缩多余上下透明边，确保得意黑斜体数字饱满清晰且绝不削顶/削底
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

    private fun renderProgressBarBitmap(progress: Float, trackColor: Int, fillColor: Int): Bitmap {
        val w = 600
        val h = 24
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val r = h / 2f
        canvas.drawRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), r, r, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = trackColor })
        val fillW = max(h.toFloat(), w * progress.coerceIn(0f, 1f))
        if (progress > 0f) {
            canvas.drawRoundRect(RectF(0f, 0f, fillW, h.toFloat()), r, r, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = fillColor })
        }
        return bmp
    }

    private fun renderProgressRingBitmap(
        context: Context,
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
            typeface = displayTypeface(context)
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

    /** 向所有桌面及负一屏宿主授予临时 URI 读取权限（去掉 MATCH_DEFAULT_ONLY 避免多桌面背景空白）。 */
    private fun grantUriToAllLaunchers(context: Context, uri: Uri) {
        val homeIntent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        val launchers = context.packageManager.queryIntentActivities(homeIntent, 0)
        for (ri in launchers) {
            val pkg = ri.activityInfo?.packageName ?: continue
            runCatching { context.grantUriPermission(pkg, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION) }
        }
    }

    /** 清理指定前缀下非当前指纹的旧缓存文件，并先撤销 URI 授权防止授权项长期堆积。 */
    private fun cleanupStaleCachedFiles(context: Context, dir: File, prefix: String, keepName: String) {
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

    /**
     * 按内容与外观参数指纹缓存票纸底图 PNG：
     * 参数未变时直接复用既有文件与 URI（0 绘图、0 压缩、0 磁盘写入）；仅外观变化时重绘并回收旧授权。
     */
    private fun getOrCreateTicketPaperUri(
        context: Context,
        widgetId: Int,
        suffix: String,
        skinId: String,
        p: SkinPalette,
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
        grantUriToAllLaunchers(context, uri)
        cleanupStaleCachedFiles(context, dir, prefix, outFile.name)
        uri
    }.getOrNull()

    private fun preparePhotoUri(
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

    private fun computeLiveMetrics(
        entry: JSONObject,
        comp: JSONObject?,
        slotTemplate: String = "journal",
        targetDaysOverride: Int = 0,
    ): LiveMetrics {
        val kind = entry.optString("kind", "event")
        val includeStart = entry.optBoolean("includeStartDay", true)
        val sdf = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }
        val todayStr = SimpleDateFormat("yyyy-MM-dd", Locale.getDefault()).format(Date())
        val todayMs = runCatching { sdf.parse(todayStr)?.time }.getOrNull()
        val fallbackTarget = comp?.optString("targetDate", "").orEmpty()
        val anchorTimeStr = entry.optString("anchorTime", "")

        if (todayMs == null) {
            val fallbackDh = computeExactDh(fallbackTarget, anchorTimeStr)
            return LiveMetrics(
                primaryDays = comp?.optInt("primaryDays", 0) ?: 0,
                dhDays = fallbackDh?.first ?: (comp?.optInt("primaryDays", 0) ?: 0),
                hours = fallbackDh?.second ?: -1,
                directionLabel = comp?.optString("directionLabel", "已经") ?: "已经",
                ymdText = comp?.optString("ymdText", "").orEmpty(),
                targetDate = fallbackTarget,
                progressRatio = comp?.optDouble("progressRatio", Double.NaN)?.takeIf { !it.isNaN() },
                nextMilestoneLabel = comp?.optString("nextMilestoneLabel", "").orEmpty(),
                nextMilestoneTarget = 0,
                nextMilestoneLeft = 0,
                nextMilestoneDate = "",
                nextMilestoneProgress = 0f,
                lastMetDaysAgo = comp?.optInt("lastMetDaysAgo", -1) ?: -1,
            )
        }

        if (kind == "meeting") {
            val lastStr = entry.optString("lastMetDate", "")
            val lastMs = runCatching { sdf.parse(lastStr)?.time }.getOrNull()
            val rawAgo = if (lastMs != null) ((todayMs - lastMs) / 86_400_000L).toInt() else -1
            val lastAgo = if (rawAgo >= 0) rawAgo else -1
            val nextStr = entry.optString("nextMeetDate", "")
            val nextMs = runCatching { sdf.parse(nextStr)?.time }.getOrNull()
            if (nextMs != null && nextMs >= todayMs) {
                val diff = ((nextMs - todayMs) / 86_400_000L).toInt()
                return LiveMetrics(diff, diff, -1, if (diff == 0) "就是今天" else "距离重逢", formatYmd(todayStr, nextStr), nextStr, null, "", 0, 0, "", 0f, lastAgo)
            }
            val baseStr = lastStr.ifEmpty { entry.optString("anchorDate", todayStr) }
            val baseMs = runCatching { sdf.parse(baseStr)?.time }.getOrNull() ?: todayMs
            val passed = ((todayMs - baseMs) / 86_400_000L).toInt()
            return LiveMetrics(abs(passed), abs(passed), -1, if (passed >= 0) "上次见面已" else "还有", formatYmd(baseStr, todayStr), nextStr, null, "", 0, 0, "", 0f, lastAgo)
        }

        // 里程碑进度视角：支持绑定 `milestone` 或任意 `event`（优先小组件独立目标天数 > 条目 targetDays > 自动阶梯）
        if (slotTemplate == "milestone" || kind == "milestone") {
            val anchorStr = entry.optString("anchorDate", todayStr)
            val anchorMs = runCatching { sdf.parse(anchorStr)?.time }.getOrNull() ?: todayMs
            val elapsedRaw = ((todayMs - anchorMs) / 86_400_000L).toInt() + (if (includeStart) 1 else 0)
            val entryTarget = entry.optInt("targetDays", 0)
            val targetDays = when {
                targetDaysOverride > 0 -> targetDaysOverride.coerceIn(1, 365000)
                entryTarget > 0 -> entryTarget.coerceIn(1, 365000)
                else -> {
                    val posPresets = parseMilestonePresets(entry.optString("autoMilestonesJson", ""))
                        .filter { it > 0 }
                    val nextPreset = when {
                        elapsedRaw <= 0 -> posPresets.firstOrNull() ?: 100
                        else -> posPresets.firstOrNull { it > elapsedRaw }
                            ?: (((elapsedRaw / 1000) + 1) * 1000)
                    }
                    nextPreset.coerceIn(1, 365000)
                }
            }
            val offset = if (includeStart) targetDays - 1 else targetDays
            val targetMs = anchorMs + offset.toLong() * 86_400_000L
            val targetStr = sdf.format(Date(targetMs))
            val remaining = ((targetMs - todayMs) / 86_400_000L).toInt()
            val ratio = (elapsedRaw.toDouble() / targetDays.toDouble()).coerceIn(0.0, 1.0)
            val label = when { remaining > 0 -> "还剩"; remaining == 0 -> "就是今天"; else -> "已达成" }
            return LiveMetrics(
                primaryDays = abs(remaining),
                dhDays = abs(remaining),
                hours = -1,
                directionLabel = label,
                ymdText = formatYmd(todayStr, targetStr),
                targetDate = targetStr,
                progressRatio = ratio,
                nextMilestoneLabel = "",
                nextMilestoneTarget = targetDays,
                nextMilestoneLeft = max(0, remaining),
                nextMilestoneDate = targetStr,
                nextMilestoneProgress = ratio.toFloat(),
                lastMetDaysAgo = -1,
                milestoneTargetDays = targetDays,
                milestoneElapsedDays = elapsedRaw.coerceIn(0, targetDays),
            )
        }

        val upcoming = comp?.optJSONArray("upcomingTargetIsoDates")
        val repeatRule = entry.optString("repeatRule", "none")
        if (repeatRule != "none") {
            if (upcoming != null && upcoming.length() > 0) {
                for (i in 0 until upcoming.length()) {
                    val ds = upcoming.optString(i)
                    val ms = runCatching { sdf.parse(ds)?.time }.getOrNull() ?: continue
                    if (ms >= todayMs) {
                        val diff = ((ms - todayMs) / 86_400_000L).toInt()
                        val dh = computeExactDh(ds, anchorTimeStr)
                        return LiveMetrics(
                            primaryDays = diff,
                            dhDays = dh?.first ?: diff,
                            hours = dh?.second ?: -1,
                            directionLabel = if (diff == 0) "就是今天" else "还有",
                            ymdText = formatYmd(todayStr, ds),
                            targetDate = ds,
                            progressRatio = null,
                            nextMilestoneLabel = "",
                            nextMilestoneTarget = 0,
                            nextMilestoneLeft = 0,
                            nextMilestoneDate = "",
                            nextMilestoneProgress = 0f,
                            lastMetDaysAgo = -1,
                        )
                    }
                }
            }
            // 超出 5 年预计算表时的循环兜底：实时按公历年月推算下一个发生日，绝不错误穿透跌落到「已经 NNN 天」
            val fallbackBase = upcoming?.takeIf { it.length() > 0 }?.optString(upcoming.length() - 1)
                ?.takeIf { it.isNotEmpty() }
                ?: entry.optString("anchorDate", todayStr)
            val nextIso = nextRecurringSolarIso(todayStr, fallbackBase, repeatRule)
            val nextMs = runCatching { sdf.parse(nextIso)?.time }.getOrNull() ?: todayMs
            val diff = max(0, ((nextMs - todayMs) / 86_400_000L).toInt())
            val dh = computeExactDh(nextIso, anchorTimeStr)
            return LiveMetrics(
                primaryDays = diff,
                dhDays = dh?.first ?: diff,
                hours = dh?.second ?: -1,
                directionLabel = if (diff == 0) "就是今天" else "还有",
                ymdText = formatYmd(todayStr, nextIso),
                targetDate = nextIso,
                progressRatio = null,
                nextMilestoneLabel = "",
                nextMilestoneTarget = 0,
                nextMilestoneLeft = 0,
                nextMilestoneDate = "",
                nextMilestoneProgress = 0f,
                lastMetDaysAgo = -1,
            )
        }

        val anchorStr = entry.optString("anchorDate", todayStr)
        val anchorMs = runCatching { sdf.parse(anchorStr)?.time }.getOrNull() ?: todayMs
        val rawDiff = ((todayMs - anchorMs) / 86_400_000L).toInt()
        val exactDh = computeExactDh(anchorStr, anchorTimeStr)
        if (rawDiff > 0) {
            val primary = rawDiff + (if (includeStart) 1 else 0)
            // 优先使用条目自定义阶梯里程碑，与 Dart 侧 computeTimeEntry 严格一致
            val presets = parseMilestonePresets(entry.optString("autoMilestonesJson", ""))
            val nextIdx = presets.indexOfFirst { it > primary }
            val nextTarget = if (nextIdx >= 0) presets[nextIdx] else (((primary / 100) + 1) * 100)
            val prevTarget = if (nextIdx > 0) presets[nextIdx - 1] else ((primary / 100) * 100)
            val left = max(0, nextTarget - primary)
            val nextMs = anchorMs + (nextTarget - (if (includeStart) 1 else 0)).toLong() * 86_400_000L
            val nextDate = sdf.format(Date(nextMs))
            val span = max(1, nextTarget - prevTarget)
            val stageProgress = ((primary - prevTarget).toFloat() / span.toFloat()).coerceIn(0f, 1f)
            return LiveMetrics(
                primaryDays = primary,
                dhDays = exactDh?.first ?: primary,
                hours = exactDh?.second ?: -1,
                directionLabel = "已经",
                ymdText = formatYmd(anchorStr, todayStr),
                targetDate = anchorStr,
                progressRatio = null,
                nextMilestoneLabel = "距 $nextTarget 天还有 $left 天",
                nextMilestoneTarget = nextTarget,
                nextMilestoneLeft = left,
                nextMilestoneDate = nextDate,
                nextMilestoneProgress = stageProgress,
                lastMetDaysAgo = -1,
            )
        }
        val primary = if (rawDiff == 0) (if (includeStart) 1 else 0) else abs(rawDiff)
        return LiveMetrics(
            primaryDays = primary,
            dhDays = exactDh?.first ?: primary,
            hours = exactDh?.second ?: -1,
            directionLabel = if (rawDiff == 0) "就是今天" else "还有",
            ymdText = formatYmd(todayStr, anchorStr),
            targetDate = anchorStr,
            progressRatio = null,
            nextMilestoneLabel = "",
            nextMilestoneTarget = 0,
            nextMilestoneLeft = 0,
            nextMilestoneDate = "",
            nextMilestoneProgress = 0f,
            lastMetDaysAgo = -1,
        )
    }

    /**
     * 基于目标公历日与 `anchorTime`（`HH:mm`）按本地精确时间戳差值拆解 `(dhDays, hours)`，
     * 彻底修复跨日未借位多算 24 小时的问题。
     */
    private fun computeExactDh(dateIso: String, anchorTime: String): Pair<Int, Int>? {
        if (dateIso.isBlank() || anchorTime.isBlank()) return null
        val dParts = dateIso.split("-").mapNotNull { it.toIntOrNull() }
        val tParts = anchorTime.split(":")
        if (dParts.size != 3 || tParts.size < 2) return null
        val h = tParts[0].toIntOrNull() ?: return null
        val m = tParts[1].toIntOrNull() ?: return null
        if (h !in 0..23 || m !in 0..59) return null
        val targetMs = runCatching {
            Calendar.getInstance().apply {
                set(Calendar.YEAR, dParts[0])
                set(Calendar.MONTH, dParts[1] - 1)
                set(Calendar.DAY_OF_MONTH, dParts[2])
                set(Calendar.HOUR_OF_DAY, h)
                set(Calendar.MINUTE, m)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }.timeInMillis
        }.getOrNull() ?: return null
        val diffMin = abs(System.currentTimeMillis() - targetMs) / 60_000L
        return (diffMin / 1440L).toInt() to ((diffMin % 1440L) / 60L).toInt()
    }

    /** 解析自定义里程碑 JSON 数组，为空或非法时回退默认阶梯。 */
    private fun parseMilestonePresets(rawJson: String): IntArray {
        val defaultPresets = intArrayOf(0, 100, 200, 300, 520, 600, 1000, 1314, 2000, 3000, 5000, 10000)
        if (rawJson.isBlank()) return defaultPresets
        return runCatching {
            val arr = JSONArray(rawJson)
            val set = sortedSetOf(0)
            for (i in 0 until arr.length()) {
                val v = arr.optInt(i, -1)
                if (v > 0) set.add(v)
            }
            if (set.size <= 1) defaultPresets else set.toIntArray()
        }.getOrDefault(defaultPresets)
    }

    /** 当预计算表耗尽时，按公历规则推算下一个循环触发日（`yyyy-MM-dd`）。 */
    private fun nextRecurringSolarIso(todayIso: String, baseIso: String, repeatRule: String): String {
        val tp = todayIso.split("-").mapNotNull { it.toIntOrNull() }
        val bp = baseIso.split("-").mapNotNull { it.toIntOrNull() }
        if (tp.size != 3 || bp.size != 3) return todayIso
        fun safeDate(y: Int, m: Int, desiredD: Int): Calendar = Calendar.getInstance(TimeZone.getTimeZone("UTC")).apply {
            clear()
            set(Calendar.YEAR, y)
            set(Calendar.MONTH, m - 1)
            set(Calendar.DAY_OF_MONTH, 1)
            val maxD = getActualMaximum(Calendar.DAY_OF_MONTH)
            set(Calendar.DAY_OF_MONTH, desiredD.coerceIn(1, maxD))
        }
        val sdf = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }
        val todayCal = safeDate(tp[0], tp[1], tp[2])
        if (repeatRule == "monthly") {
            var y = tp[0]
            var m = tp[1]
            for (i in 0 until 13) {
                val c = safeDate(y, m, bp[2])
                if (!c.before(todayCal)) return sdf.format(c.time)
                m += 1
                if (m > 12) { m = 1; y += 1 }
            }
        }
        for (y in tp[0]..tp[0] + 2) {
            val c = safeDate(y, bp[1], bp[2])
            if (!c.before(todayCal)) return sdf.format(c.time)
        }
        return todayIso
    }

    private fun formatYmd(aStr: String, bStr: String): String {
        val pa = aStr.split("-").mapNotNull { it.toIntOrNull() }
        val pb = bStr.split("-").mapNotNull { it.toIntOrNull() }
        if (pa.size != 3 || pb.size != 3) return ""
        var sy = pa[0]; var sm = pa[1]; var sd = pa[2]
        var ey = pb[0]; var em = pb[1]; var ed = pb[2]
        if (sy > ey || (sy == ey && sm > em) || (sy == ey && sm == em && sd > ed)) {
            val ty = sy; val tm = sm; val td = sd
            sy = ey; sm = em; sd = ed
            ey = ty; em = tm; ed = td
        }
        var years = ey - sy; var months = em - sm; var days = ed - sd
        if (days < 0) {
            months -= 1
            val cal = Calendar.getInstance(TimeZone.getTimeZone("UTC"))
            cal.set(ey, em - 1, 0)
            days += cal.get(Calendar.DAY_OF_MONTH)
        }
        if (months < 0) { years -= 1; months += 12 }
        val sb = StringBuilder()
        if (years > 0) sb.append("${years}年")
        if (months > 0) sb.append("${months}个月")
        if (days > 0 || sb.isEmpty()) sb.append("${days}天")
        return sb.toString()
    }

    private fun findEntry(entries: JSONArray?, entryId: String, slotTemplate: String): JSONObject? {
        if (entries == null || entries.length() == 0) return null
        if (entryId.isNotEmpty()) {
            for (i in 0 until entries.length()) {
                val e = entries.optJSONObject(i) ?: continue
                if (e.optString("id") == entryId &&
                    TimeWidgetContract.entryMatchesTemplate(e, slotTemplate)
                ) {
                    return e
                }
            }
        }
        for (i in 0 until entries.length()) {
            val e = entries.optJSONObject(i) ?: continue
            if (!TimeWidgetContract.entryMatchesTemplate(e, slotTemplate)) continue
            val style = e.optJSONObject("widgetStyle")
            if (style?.optString("template") == slotTemplate) return e
        }
        for (i in 0 until entries.length()) {
            val e = entries.optJSONObject(i) ?: continue
            if (TimeWidgetContract.entryMatchesTemplate(e, slotTemplate)) return e
        }
        return null
    }
}
