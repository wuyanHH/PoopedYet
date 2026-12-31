package com.poopedyet.app.widget

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.SharedPreferences
import android.util.Log
import com.poopedyet.app.service.PoopTileService
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicLong

/**
 * 桌面小组件跨进程数据与持久化管理（带内存级高速快照缓存）。
 *
 * 职责有两块：
 *  1. **快照存取** —— Flutter 侧算好的轻量 JSON 存进 SharedPreferences 并缓存到内存；
 *  2. **成员绑定** —— 每个已放置的小组件实例各自绑定一个屙屎人（可为空 = 跟随默认成员）。
 */
object WidgetDataProvider {
    private const val PREFS_NAME = "pooped_yet_widget_pref"
    private const val KEY_SNAPSHOT = "key_snapshot"
    private const val KEY_LIVE_NOTIFICATION_STYLE = "key_live_notification_style"

    const val STYLE_MESSAGING = "messaging"
    const val STYLE_CUSTOM = "custom"

    /** 单个小组件实例的成员绑定键前缀，后接 appWidgetId。 */
    private const val KEY_PREFIX_WIDGET_POOPER = "widget_pooper_"

    /** 单个打卡小组件实例的皮肤键前缀，后接 appWidgetId。 */
    private const val KEY_PREFIX_WIDGET_SKIN = "widget_skin_"

    /** 单个时光小组件实例的 JSON 配置键前缀，后接 appWidgetId。 */
    private const val KEY_PREFIX_TIME_CFG = "widget_time_cfg_"

    /** 应用内一键钉选时光小组件时的临时待绑定配置键前缀，后接 templateId。 */
    private const val KEY_PREFIX_TIME_PENDING_PIN = "widget_time_pending_pin_"

    private val snapshotLock = Any()
    private val widgetUpdateExecutor = Executors.newSingleThreadExecutor()

    @Volatile
    private var cachedSnapshot: JSONObject? = null

    /** 快照落盘版本号：每次 saveSnapshot 成功自增，用于判断后台动作是否已回推权威快照。 */
    private val snapshotVersionCounter = AtomicLong(0L)

    fun snapshotVersion(): Long = snapshotVersionCounter.get()

    // ───────────────────────────── 通知样式配置 ─────────────────────────────

    fun setLiveNotificationStyle(context: Context, style: String) {
        val normalized = if (style == STYLE_CUSTOM) STYLE_CUSTOM else STYLE_MESSAGING
        val sp: SharedPreferences = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        sp.edit().putString(KEY_LIVE_NOTIFICATION_STYLE, normalized).apply()
    }

    fun getLiveNotificationStyle(context: Context): String {
        val sp: SharedPreferences = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return sp.getString(KEY_LIVE_NOTIFICATION_STYLE, STYLE_MESSAGING) ?: STYLE_MESSAGING
    }

    // ───────────────────────────── 快照 ─────────────────────────────

    /** 落盘快照并返回已解析对象（供调用方复用，避免对 MB 级快照 JSON 重复解析）；解析失败返回 null。 */
    fun saveSnapshot(context: Context, jsonStr: String): JSONObject? {
        val parsed = try {
            JSONObject(jsonStr)
        } catch (e: Exception) {
            Log.e("WidgetDataProvider", "快照 JSON 解析失败，中止落盘", e)
            return null
        }

        val hasFollowUp = WidgetActionRunner.hasQueuedFollowUpAction()
        synchronized(snapshotLock) {
            // 若队列中已有后续的 Start/Finish 动作在等待，保留内存中的最新乐观态，避免旧动作快照覆盖闪回
            if (!hasFollowUp) {
                cachedSnapshot = parsed
            }
            snapshotVersionCounter.incrementAndGet()
        }

        val sp: SharedPreferences = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        sp.edit().putString(KEY_SNAPSHOT, jsonStr).apply()

        if (hasFollowUp) {
            return parsed
        }

        // 异步触发所有已安装小组件与控制中心快捷磁贴的主动刷新，避免主线程同步解码头像 Bitmap 引起掉帧
        val appContext = context.applicationContext
        widgetUpdateExecutor.execute {
            runCatching { triggerUpdateAll(appContext) }
                .onFailure { Log.e("WidgetDataProvider", "异步刷新小组件失败", it) }
            runCatching { PoopTileService.requestRefresh(appContext) }
        }
        return parsed
    }

    /**
     * 在内存中应用小组件动作的乐观状态，立即异步刷新桌面小组件（不覆写 SharedPreferences）。
     *
     * 用于消除冷启动 Dart 引擎 0.5~1.5s 期间桌面毫无反馈导致的重复连点问题。
     */
    fun applyOptimisticAction(context: Context, action: PendingWidgetAction) {
        val base = getSnapshot(context) ?: return
        val copy = runCatching { JSONObject(base.toString()) }.getOrNull() ?: return
        val familyMembers = copy.optJSONArray("familyMembers") ?: return
        var changed = false

        when (action) {
            is PendingWidgetAction.Start -> {
                val targetId = action.pooperId.ifEmpty {
                    copy.optJSONObject("defaultPooper")?.optString("id", "").orEmpty()
                }
                val member = WidgetRenderHelper.findMember(familyMembers, targetId)
                if (member != null && !member.optBoolean("isLive", false)) {
                    member.put("isLive", true)
                    // 留空表示正在落库启动中，Provider 会禁用完成按钮防误点
                    member.put("liveRecordId", "")
                    member.put("liveStartedAtMillis", System.currentTimeMillis())
                    changed = true
                }
            }
            is PendingWidgetAction.Finish -> {
                if (action.recordId.isNotEmpty() || action.pooperId.isNotEmpty()) {
                    for (i in 0 until familyMembers.length()) {
                        val member = familyMembers.optJSONObject(i) ?: continue
                        if (matchesFinish(member, action)) {
                            member.put("isLive", false)
                            member.put("liveRecordId", "")
                            member.put("liveStartedAtMillis", 0L)
                            changed = true
                            break
                        }
                    }
                    if (changed) {
                        // 检查是否还有其他成员正在进行中；若全部已结束，仅同步更新乐观快照中的 liveSession。
                        // 刻意不在此处提前停止 PoopLiveService：保留前台服务保活与后台网络白名单，
                        // 待 Dart 后台引擎完成极速云同步或看门狗收尾时统一调用 syncLiveServiceFromSnapshot 停止。
                        var anyOtherLive = false
                        for (i in 0 until familyMembers.length()) {
                            if (familyMembers.optJSONObject(i)?.optBoolean("isLive", false) == true) {
                                anyOtherLive = true
                                break
                            }
                        }
                        if (!anyOtherLive) {
                            copy.optJSONObject("liveSession")?.put("isLive", false)
                        }
                    }
                }
            }
            PendingWidgetAction.SyncOnly -> return
        }

        if (!changed) return
        synchronized(snapshotLock) {
            cachedSnapshot = copy
        }
        val appContext = context.applicationContext
        widgetUpdateExecutor.execute {
            runCatching { triggerUpdateAll(appContext) }
                .onFailure { Log.e("WidgetDataProvider", "乐观刷新小组件失败", it) }
        }
    }

    /**
     * 回滚乐观状态：清空内存缓存（下次读取将回退至 SharedPreferences 中的真实持久化快照），
     * 并异步刷新桌面小组件。
     */
    fun rollbackOptimisticSnapshot(context: Context) {
        synchronized(snapshotLock) {
            cachedSnapshot = null
        }
        val appContext = context.applicationContext
        widgetUpdateExecutor.execute {
            runCatching { triggerUpdateAll(appContext) }
                .onFailure { Log.e("WidgetDataProvider", "回滚小组件快照失败", it) }
        }
    }

    /** 乐观「结束」的成员匹配：优先按 recordId；记录尚在落库（recordId 为空）时按成员 id 匹配进行中的那位。 */
    private fun matchesFinish(member: JSONObject, action: PendingWidgetAction.Finish): Boolean {
        if (action.recordId.isNotEmpty()) {
            return member.optString("liveRecordId", "") == action.recordId
        }
        return member.optBoolean("isLive", false) &&
            member.optString("id", "") == action.pooperId
    }

    fun getSnapshot(context: Context): JSONObject? {
        synchronized(snapshotLock) {
            val memoryCache = cachedSnapshot
            if (memoryCache != null) {
                return memoryCache
            }
        }

        val sp: SharedPreferences = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = sp.getString(KEY_SNAPSHOT, null) ?: return null
        return try {
            val parsed = JSONObject(raw)
            synchronized(snapshotLock) {
                cachedSnapshot = parsed
            }
            parsed
        } catch (e: Exception) {
            Log.w("WidgetDataProvider", "读取持久化快照损坏，已清理", e)
            sp.edit().remove(KEY_SNAPSHOT).apply()
            null
        }
    }

    fun triggerUpdateAll(context: Context) {
        val appWidgetManager = AppWidgetManager.getInstance(context)

        val smallComponent = ComponentName(context, SmallWidgetProvider::class.java)
        val smallIds = appWidgetManager.getAppWidgetIds(smallComponent)
        if (smallIds.isNotEmpty()) {
            SmallWidgetProvider.updateWidgets(context, appWidgetManager, smallIds)
        }

        val mediumComponent = ComponentName(context, MediumWidgetProvider::class.java)
        val mediumIds = appWidgetManager.getAppWidgetIds(mediumComponent)
        if (mediumIds.isNotEmpty()) {
            MediumWidgetProvider.updateWidgets(context, appWidgetManager, mediumIds)
        }

        val largeComponent = ComponentName(context, LargeWidgetProvider::class.java)
        val largeIds = appWidgetManager.getAppWidgetIds(largeComponent)
        if (largeIds.isNotEmpty()) {
            LargeWidgetProvider.updateWidgets(context, appWidgetManager, largeIds)
        }

        val quickIds = appWidgetManager.getAppWidgetIds(ComponentName(context, QuickStartWidgetProvider::class.java))
        if (quickIds.isNotEmpty()) {
            QuickStartWidgetProvider.updateWidgets(context, appWidgetManager, quickIds)
        }

        val heatIds = appWidgetManager.getAppWidgetIds(ComponentName(context, WeekHeatWidgetProvider::class.java))
        if (heatIds.isNotEmpty()) {
            WeekHeatWidgetProvider.updateWidgets(context, appWidgetManager, heatIds)
        }

        // 同步刷新 8 款时光手帐主题桌面小组件（全部响应式，拖大拖小自动切换宽卡/方卡）
        val timeProviders = listOf(
            TimeLoveWidgetProvider::class.java to "love",
            TimeLoveSquareWidgetProvider::class.java to "love",
            TimeJournalWidgetProvider::class.java to "journal",
            TimeJournalWideWidgetProvider::class.java to "journal",
            TimeMilestoneWidgetProvider::class.java to "milestone",
            TimeMilestoneSquareWidgetProvider::class.java to "milestone",
            TimeTicketWidgetProvider::class.java to "ticket",
            TimeTicketSquareWidgetProvider::class.java to "ticket",
        )
        val snapshot = getSnapshot(context)
        for ((clazz, template) in timeProviders) {
            val ids = appWidgetManager.getAppWidgetIds(ComponentName(context, clazz))
            for (id in ids) {
                BaseTimeWidgetProvider.updateOne(context, appWidgetManager, id, template, snapshot, null)
            }
        }
    }

    /** 仅精准刷新指定小组件实例，避免桌面其他小组件无谓重绘引起闪烁。 */
    fun triggerUpdateWidget(context: Context, appWidgetId: Int) {
        val appWidgetManager = AppWidgetManager.getInstance(context)
        val info = appWidgetManager.getAppWidgetInfo(appWidgetId)
        val className = info?.provider?.className
        when (className) {
            SmallWidgetProvider::class.java.name ->
                SmallWidgetProvider.updateWidgets(context, appWidgetManager, intArrayOf(appWidgetId))
            MediumWidgetProvider::class.java.name ->
                MediumWidgetProvider.updateWidgets(context, appWidgetManager, intArrayOf(appWidgetId))
            LargeWidgetProvider::class.java.name ->
                LargeWidgetProvider.updateWidgets(context, appWidgetManager, intArrayOf(appWidgetId))
            QuickStartWidgetProvider::class.java.name ->
                QuickStartWidgetProvider.updateWidgets(context, appWidgetManager, intArrayOf(appWidgetId))
            WeekHeatWidgetProvider::class.java.name ->
                WeekHeatWidgetProvider.updateWidgets(context, appWidgetManager, intArrayOf(appWidgetId))
            TimeLoveWidgetProvider::class.java.name,
            TimeLoveSquareWidgetProvider::class.java.name ->
                BaseTimeWidgetProvider.updateOne(context, appWidgetManager, appWidgetId, "love", getSnapshot(context), null)
            TimeJournalWidgetProvider::class.java.name,
            TimeJournalWideWidgetProvider::class.java.name ->
                BaseTimeWidgetProvider.updateOne(context, appWidgetManager, appWidgetId, "journal", getSnapshot(context), null)
            TimeMilestoneWidgetProvider::class.java.name,
            TimeMilestoneSquareWidgetProvider::class.java.name ->
                BaseTimeWidgetProvider.updateOne(context, appWidgetManager, appWidgetId, "milestone", getSnapshot(context), null)
            TimeTicketWidgetProvider::class.java.name,
            TimeTicketSquareWidgetProvider::class.java.name ->
                BaseTimeWidgetProvider.updateOne(context, appWidgetManager, appWidgetId, "ticket", getSnapshot(context), null)
            else -> triggerUpdateAll(context)
        }
    }

    /**
     * 安全提取 JSONObject 中的可空字符串，彻底规避 JSONObject.NULL 返回字面量 "null" 的问题
     */
    fun optNullableString(json: JSONObject?, key: String): String? {
        if (json == null || json.isNull(key)) return null
        val v = json.optString(key, "")
        return if (v.isEmpty() || v.equals("null", ignoreCase = true)) null else v
    }

    // ───────────────────────── 成员绑定读写 ─────────────────────────

    /**
     * 获取指定小组件独立绑定的屙屎人 ID。
     *
     * 返回 `null` 表示「跟随默认成员」—— 这是新装小组件的初始状态。
     */
    fun getWidgetPooperId(context: Context, appWidgetId: Int): String? {
        val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = sp.getString(KEY_PREFIX_WIDGET_POOPER + appWidgetId, null)
        return if (raw.isNullOrBlank() || raw.equals("null", ignoreCase = true)) null else raw
    }

    /** 为特定小组件绑定指定的屙屎人。 */
    fun setWidgetPooperId(context: Context, appWidgetId: Int, pooperId: String) {
        val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        sp.edit().putString(KEY_PREFIX_WIDGET_POOPER + appWidgetId, pooperId).apply()
    }

    /** 清除绑定，让该小组件回退到「跟随默认成员」。 */
    fun clearWidgetPooperId(context: Context, appWidgetId: Int) {
        val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        sp.edit().remove(KEY_PREFIX_WIDGET_POOPER + appWidgetId).apply()
    }

    /**
     * 获取指定打卡小组件实例的皮肤 ID。
     * 未显式配置时默认返回 `classic`（老用户升级后外观零变化）。
     */
    fun getWidgetSkin(context: Context, appWidgetId: Int): String {
        val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return sp.getString(KEY_PREFIX_WIDGET_SKIN + appWidgetId, "classic")
            ?.takeIf { it.isNotBlank() } ?: "classic"
    }

    /** 设置指定打卡小组件实例的皮肤 ID。 */
    fun setWidgetSkin(context: Context, appWidgetId: Int, skinId: String) {
        val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        sp.edit().putString(KEY_PREFIX_WIDGET_SKIN + appWidgetId, skinId).apply()
    }

    /** 清理指定打卡小组件实例的皮肤配置（删除组件或迁移后调用，防止 SP 键泄漏，B4）。 */
    fun clearWidgetSkin(context: Context, appWidgetId: Int) {
        val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        sp.edit().remove(KEY_PREFIX_WIDGET_SKIN + appWidgetId).apply()
    }

    /** 小组件尺寸类型标识，与 Flutter 侧管理页展示一一对应。 */
    private fun typeOf(provider: ComponentName): Pair<String, String> = when (provider.className) {
        SmallWidgetProvider::class.java.name -> "small" to "撕历打卡 (2×2)"
        MediumWidgetProvider::class.java.name -> "medium" to "手帐周历 (4×2)"
        QuickStartWidgetProvider::class.java.name -> "quick" to "快捷胶囊 (2×1)"
        WeekHeatWidgetProvider::class.java.name -> "week_heat" to "本周热力条 (4×1)"
        else -> "large" to "家庭看板 (4×4)"
    }

    /**
     * 枚举桌面上所有已放置的小组件实例及其成员绑定。
     *
     * 供 Flutter 侧「桌面小组件」管理页使用 —— 用户不必删掉组件重加就能换人。
     */
    fun buildBindingsJson(context: Context): JSONArray {
        val appWidgetManager = AppWidgetManager.getInstance(context)
        val snapshot = getSnapshot(context)
        val familyMembers = snapshot?.optJSONArray("familyMembers")
        val defaultPooper = snapshot?.optJSONObject("defaultPooper")

        val providers = listOf(
            ComponentName(context, SmallWidgetProvider::class.java),
            ComponentName(context, MediumWidgetProvider::class.java),
            ComponentName(context, LargeWidgetProvider::class.java),
            ComponentName(context, QuickStartWidgetProvider::class.java),
            ComponentName(context, WeekHeatWidgetProvider::class.java),
        )

        val result = JSONArray()
        for (provider in providers) {
            val (type, label) = typeOf(provider)
            val ids = appWidgetManager.getAppWidgetIds(provider)
            for (id in ids) {
                val boundId = getWidgetPooperId(context, id)
                val boundMember = WidgetRenderHelper.findMember(familyMembers, boundId)
                val effective = boundMember ?: defaultPooper

                result.put(
                    JSONObject().apply {
                        put("widgetId", id)
                        put("type", type)
                        put("typeLabel", label)
                        put("pooperId", boundId ?: JSONObject.NULL)
                        put("pooperName", effective?.optString("name", "我") ?: "我")
                        put("isFollowingDefault", boundId == null)
                        put("skinId", getWidgetSkin(context, id))
                    },
                )
            }
        }
        return result
    }

    // ───────────────────── 时光手帐小组件配置读写 ─────────────────────

    fun getTimeWidgetConfig(context: Context, appWidgetId: Int): JSONObject? {
        val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = sp.getString(KEY_PREFIX_TIME_CFG + appWidgetId, null) ?: return null
        return runCatching { JSONObject(raw) }.getOrNull()
    }

    fun setTimeWidgetConfig(context: Context, appWidgetId: Int, cfg: JSONObject) {
        val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        sp.edit().putString(KEY_PREFIX_TIME_CFG + appWidgetId, cfg.toString()).apply()
    }

    fun clearTimeWidgetConfig(context: Context, appWidgetId: Int) {
        val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        sp.edit().remove(KEY_PREFIX_TIME_CFG + appWidgetId).apply()
    }

    fun savePendingTimePinConfig(context: Context, template: String, cfg: JSONObject) {
        val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        sp.edit().putString(KEY_PREFIX_TIME_PENDING_PIN + template, cfg.toString()).apply()
    }

    fun consumePendingTimePinConfig(context: Context, template: String): JSONObject? {
        val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val key = KEY_PREFIX_TIME_PENDING_PIN + template
        val raw = sp.getString(key, null) ?: return null
        sp.edit().remove(key).apply()
        return runCatching { JSONObject(raw) }.getOrNull()
    }

    fun buildTimeBindingsJson(context: Context): JSONArray {
        val appWidgetManager = AppWidgetManager.getInstance(context)
        val snapshot = getSnapshot(context)
        val timeEntries = snapshot?.optJSONArray("timeEntries")
        val providers = listOf(
            Triple(TimeLoveWidgetProvider::class.java, "love", "相恋时光 (4×2)"),
            Triple(TimeLoveSquareWidgetProvider::class.java, "love", "相恋时光 (2×2)"),
            Triple(TimeJournalWidgetProvider::class.java, "journal", "手帐倒数 (2×2)"),
            Triple(TimeJournalWideWidgetProvider::class.java, "journal", "手帐倒数 (4×2)"),
            Triple(TimeMilestoneWidgetProvider::class.java, "milestone", "里程碑进度 (4×2)"),
            Triple(TimeMilestoneSquareWidgetProvider::class.java, "milestone", "里程碑进度 (2×2)"),
            Triple(TimeTicketWidgetProvider::class.java, "ticket", "见面票根 (4×2)"),
            Triple(TimeTicketSquareWidgetProvider::class.java, "ticket", "见面票根 (2×2)"),
        )
        val out = JSONArray()
        for ((clazz, template, label) in providers) {
            val ids = appWidgetManager.getAppWidgetIds(ComponentName(context, clazz))
            for (id in ids) {
                val cfg = getTimeWidgetConfig(context, id)
                // 允许用户随时切换组件类型（优先取用户配置中的合法 template，未配置则回落 Provider 默认槽位）
                val configuredTpl = cfg?.optString("template", "").orEmpty()
                val effectiveTemplate = if (configuredTpl in setOf("love", "journal", "milestone", "ticket")) {
                    configuredTpl
                } else {
                    template
                }
                val entryId = cfg?.optString("entryId", "").orEmpty()
                var entryTitle = ""
                if (timeEntries != null && entryId.isNotEmpty()) {
                    for (i in 0 until timeEntries.length()) {
                        val item = timeEntries.optJSONObject(i) ?: continue
                        if (item.optString("id") == entryId &&
                            TimeWidgetContract.entryMatchesTemplate(item, effectiveTemplate)
                        ) {
                            entryTitle = item.optString("title", "")
                            break
                        }
                    }
                }
                val safeSkin = TimeWidgetContract.sanitizeSkin(
                    effectiveTemplate,
                    cfg?.optString("skinId", ""),
                    allowEmpty = true,
                )
                val rawBtnMode = cfg?.optString("configBtnMode", "").orEmpty()
                val configBtnMode = when {
                    rawBtnMode in setOf("follow", "show", "hide") -> rawBtnMode
                    cfg?.optBoolean("hideConfigBtn", false) == true -> "hide"
                    else -> "follow"
                }
                out.put(
                    JSONObject().apply {
                        put("widgetId", id)
                        put("template", effectiveTemplate)
                        put("templateLabel", TimeWidgetContract.templateLabel(effectiveTemplate))
                        put("entryId", if (entryTitle.isNotEmpty()) entryId else "")
                        put("entryTitle", entryTitle)
                        put("skinId", safeSkin)
                        put("configBtnMode", configBtnMode)
                        put(
                            "displayFormat",
                            if (TimeWidgetContract.supportsDisplayFormat(effectiveTemplate)) {
                                cfg?.optString("displayFormat", "") ?: ""
                            } else {
                                ""
                            },
                        )
                        put(
                            "targetDays",
                            if (TimeWidgetContract.supportsTargetDaysOverride(effectiveTemplate)) {
                                (cfg?.optInt("targetDays", 0) ?: 0).coerceAtLeast(0)
                            } else {
                                0
                            },
                        )
                    },
                )
            }
        }
        return out
    }

    /**
     * 查询单个时光小组件实例当前生效的完整配置（供从桌面点进详情页时 100% 同步预览效果）。
     */
    fun buildSingleTimeBindingJson(context: Context, appWidgetId: Int): JSONObject? {
        val appWidgetManager = AppWidgetManager.getInstance(context)
        val info = runCatching { appWidgetManager.getAppWidgetInfo(appWidgetId) }.getOrNull() ?: return null
        val defaultTemplate = TimeWidgetContract.templateFromProviderClass(info.provider?.className)
            ?: return null
        val cfg = getTimeWidgetConfig(context, appWidgetId)
        val configuredTpl = cfg?.optString("template", "").orEmpty()
        val effectiveTemplate = if (configuredTpl in setOf("love", "journal", "milestone", "ticket")) {
            configuredTpl
        } else {
            defaultTemplate
        }
        val entryId = cfg?.optString("entryId", "").orEmpty()
        val safeSkin = TimeWidgetContract.sanitizeSkin(
            effectiveTemplate,
            cfg?.optString("skinId", ""),
            allowEmpty = true,
        )
        val snapshot = getSnapshot(context)
        val globalShowConfigBtn = snapshot?.optBoolean("showWidgetConfigButton", true) ?: true
        val rawBtnMode = cfg?.optString("configBtnMode", "").orEmpty()
        val configBtnMode = when {
            rawBtnMode in setOf("follow", "show", "hide") -> rawBtnMode
            cfg?.optBoolean("hideConfigBtn", false) == true -> "hide"
            else -> "follow"
        }
        val effectiveShowConfigBtn = when (configBtnMode) {
            "show" -> true
            "hide" -> false
            else -> globalShowConfigBtn
        }
        // 按桌面实际分配的 dp 宽度与高度推断当前处于 sq / wide / lg 哪一档
        val options = appWidgetManager.getAppWidgetOptions(appWidgetId)
        val minW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
        val maxH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0)
        val sizeMode = when {
            minW >= 230 && maxH >= 230 -> "lg"
            minW >= 195 -> "wide"
            minW > 0 -> "sq"
            defaultTemplate != "journal" -> "wide"
            else -> "sq"
        }
        return JSONObject().apply {
            put("widgetId", appWidgetId)
            put("template", effectiveTemplate)
            put("entryId", entryId)
            put("skinId", safeSkin)
            put("configBtnMode", configBtnMode)
            put("showConfigButton", effectiveShowConfigBtn)
            put("sizeMode", sizeMode)
            put(
                "displayFormat",
                if (TimeWidgetContract.supportsDisplayFormat(effectiveTemplate)) {
                    cfg?.optString("displayFormat", "") ?: ""
                } else {
                    ""
                },
            )
            put(
                "targetDays",
                if (TimeWidgetContract.supportsTargetDaysOverride(effectiveTemplate)) {
                    (cfg?.optInt("targetDays", 0) ?: 0).coerceAtLeast(0)
                } else {
                    0
                },
            )
        }
    }
}
