package com.poopedyet.app.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import org.json.JSONObject

/**
 * 「应用内一键添加桌面小组件」统一入口（打卡 5 款 + 时光主题 8 款共用）。
 *
 * 职责：
 * 1. 把 [type]（`small` / `medium` / `large` / `time_love` / `time_journal` /
 *    `time_milestone` / `time_ticket`）映射到对应 Provider 并调用 `requestPinAppWidget`；
 * 2. 识别设备品牌 / 桌面，供 Flutter 侧在「被系统静默拦截」时给出针对性的手动添加引导；
 * 3. 对时光主题组件，在发起请求前预存待绑定配置，新组件落地后自动消费。
 *
 * 注意：`requestPinAppWidget` 返回 true 只代表「请求已递交给桌面」，并不保证桌面一定弹窗
 * （例如 vivo OriginOS 对未接入原子组件平台的应用会静默忽略）。是否真正落地，
 * 由 [WidgetPinReceiver] 的系统回执或 Flutter 侧的「前后台切换 + 新增 ID 比对」判定。
 */
object WidgetPinHelper {

    /** 品牌标识（与 Flutter 侧 `WidgetPinRequestResult.brand` 约定一致）。 */
    const val BRAND_VIVO = "vivo"
    const val BRAND_XIAOMI = "xiaomi"
    const val BRAND_OPPO = "oppo"
    const val BRAND_HUAWEI = "huawei"
    const val BRAND_HONOR = "honor"
    const val BRAND_MEIZU = "meizu"
    const val BRAND_SAMSUNG = "samsung"
    const val BRAND_OTHER = "other"

    /** 时光主题组件类型前缀。 */
    private const val TIME_PREFIX = "time_"

    /** 解析设备品牌：优先看厂商 / 品牌名，其次看默认桌面包名（兼容改包名的海外版与子品牌）。 */
    fun detectBrand(context: Context): String {
        val manufacturer = Build.MANUFACTURER.orEmpty().lowercase()
        val brand = Build.BRAND.orEmpty().lowercase()
        val launcher = defaultLauncherPackage(context).lowercase()
        val tag = "$manufacturer $brand $launcher"
        return when {
            listOf("vivo", "iqoo", "bbk").any { tag.contains(it) } -> BRAND_VIVO
            listOf("xiaomi", "redmi", "poco", "miui", "blackshark").any { tag.contains(it) } -> BRAND_XIAOMI
            listOf("honor").any { tag.contains(it) } -> BRAND_HONOR
            listOf("huawei").any { tag.contains(it) } -> BRAND_HUAWEI
            listOf("oppo", "oneplus", "realme", "heytap", "coloros").any { tag.contains(it) } -> BRAND_OPPO
            listOf("meizu").any { tag.contains(it) } -> BRAND_MEIZU
            listOf("samsung").any { tag.contains(it) } -> BRAND_SAMSUNG
            else -> BRAND_OTHER
        }
    }

    /** 当前默认桌面包名；查询失败时返回空串。 */
    fun defaultLauncherPackage(context: Context): String = runCatching {
        val homeIntent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        context.packageManager
            .resolveActivity(homeIntent, PackageManager.MATCH_DEFAULT_ONLY)
            ?.activityInfo
            ?.packageName
            .orEmpty()
    }.getOrDefault("")

    /** 把类型标识映射为 Provider 组件；未知类型回退到小号打卡组件。 */
    private fun providerOf(context: Context, type: String): ComponentName = when (type) {
        "medium" -> ComponentName(context, MediumWidgetProvider::class.java)
        "large" -> ComponentName(context, LargeWidgetProvider::class.java)
        "quick" -> ComponentName(context, QuickStartWidgetProvider::class.java)
        "week_heat" -> ComponentName(context, WeekHeatWidgetProvider::class.java)
        "time_love" -> ComponentName(context, TimeLoveWidgetProvider::class.java)
        "time_love_sq" -> ComponentName(context, TimeLoveSquareWidgetProvider::class.java)
        "time_journal" -> ComponentName(context, TimeJournalWidgetProvider::class.java)
        "time_journal_wide" -> ComponentName(context, TimeJournalWideWidgetProvider::class.java)
        "time_milestone" -> ComponentName(context, TimeMilestoneWidgetProvider::class.java)
        "time_milestone_sq" -> ComponentName(context, TimeMilestoneSquareWidgetProvider::class.java)
        "time_ticket" -> ComponentName(context, TimeTicketWidgetProvider::class.java)
        "time_ticket_sq" -> ComponentName(context, TimeTicketSquareWidgetProvider::class.java)
        else -> ComponentName(context, SmallWidgetProvider::class.java)
    }

    /** 每种类型使用独立 requestCode，避免不同组件的 PendingIntent 互相覆盖。 */
    private fun requestCodeOf(type: String): Int = when (type) {
        "small" -> 2001
        "medium" -> 2002
        "large" -> 2003
        "quick" -> 2004
        "week_heat" -> 2005
        "time_love" -> 2011
        "time_journal" -> 2012
        "time_milestone" -> 2013
        "time_ticket" -> 2014
        "time_love_sq" -> 2021
        "time_journal_wide" -> 2022
        "time_milestone_sq" -> 2023
        "time_ticket_sq" -> 2024
        else -> 2099
    }

    /**
     * 发起一键添加请求，并返回结构化结果（直接作为 MethodChannel 返回值）。
     *
     * @param entryId 仅时光主题组件使用：预绑定的条目 ID，可为空。
     */
    fun request(context: Context, type: String, entryId: String? = null): Map<String, Any> {
        val appContext = context.applicationContext ?: context
        val brand = detectBrand(appContext)
        val launcher = defaultLauncherPackage(appContext)

        fun result(supported: Boolean, requested: Boolean) = mapOf<String, Any>(
            "supported" to supported,
            "requested" to requested,
            "brand" to brand,
            "manufacturer" to Build.MANUFACTURER.orEmpty(),
            "launcherPackage" to launcher,
            // 以下两个键为旧版 Flutter 侧兼容字段
            "isVivoOriginOs" to (brand == BRAND_VIVO),
            "mayNeedShortcutPermission" to
                (brand in setOf(BRAND_XIAOMI, BRAND_OPPO, BRAND_HUAWEI, BRAND_HONOR, BRAND_MEIZU)),
        )

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return result(supported = false, requested = false)
        }
        return try {
            val manager = AppWidgetManager.getInstance(appContext)
            if (!manager.isRequestPinAppWidgetSupported) {
                return result(supported = false, requested = false)
            }

            // 时光主题组件：先预存待绑定配置，新组件落地时由 Provider 自动消费。
            // 去掉 _sq / _wide 规格后缀得到标准 template，只写 entryId 与 template，保证装扮改动后桌面实时联动。
            if (type.startsWith(TIME_PREFIX)) {
                val template = type
                    .removePrefix(TIME_PREFIX)
                    .removeSuffix("_sq")
                    .removeSuffix("_wide")
                val cfg = JSONObject().apply {
                    if (!entryId.isNullOrEmpty()) put("entryId", entryId)
                    put("template", template)
                }
                WidgetDataProvider.savePendingTimePinConfig(appContext, template, cfg)
            }

            // Android 14+ 要求 FLAG_MUTABLE 的 PendingIntent 必须是显式 Intent；
            // FLAG_MUTABLE 用于接收系统回填的 EXTRA_APPWIDGET_ID。
            val callbackIntent = Intent(appContext, WidgetPinReceiver::class.java).apply {
                `package` = appContext.packageName
                action = WidgetPinReceiver.ACTION_SYSTEM_PIN_SUCCESS
                putExtra(WidgetPinReceiver.EXTRA_WIDGET_TYPE, type)
            }
            val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val successCallback = PendingIntent.getBroadcast(
                appContext,
                requestCodeOf(type),
                callbackIntent,
                piFlags,
            )
            // extras 传 null：避免定制 ROM 的确认页解析手构 RemoteViews 失败，预览交给 XML 声明
            val requested = manager.requestPinAppWidget(providerOf(appContext, type), null, successCallback)
            result(supported = true, requested = requested)
        } catch (_: Exception) {
            result(supported = false, requested = false)
        }
    }
}
