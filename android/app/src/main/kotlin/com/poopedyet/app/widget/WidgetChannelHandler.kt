package com.poopedyet.app.widget

import android.content.Context
import com.poopedyet.app.SecureStoreHelper
import com.poopedyet.app.service.PoopLiveService
import com.poopedyet.app.service.SyncRetryJobService
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/**
 * `com.poopedyet.app/widget` 通道里几个「任何宿主都必须会处理」的方法。
 *
 * 抽出来的原因：这条通道现在有两个宿主 ——
 *  1. 主 App 的 `MainActivity`；
 *  2. 点小组件按钮时临时拉起的**无界面 FlutterEngine**（见 [WidgetActionRunner]）。
 *
 * 两边都必须能接收 `updateSnapshot` / 读写绑定，否则「后台点一下开屙」之后
 * 快照推不出去，桌面上那个组件会一直停在旧状态。
 */
object WidgetChannelHandler {

    /** 小组件主通道名，两个宿主共用。 */
    const val CHANNEL = "com.poopedyet.app/widget"

    /**
     * 尝试处理一个调用。
     *
     * @return `true` 表示已被处理，宿主不必再走自己的分支。
     */
    fun handle(context: Context, call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {
            "updateSnapshot" -> {
                val jsonStr = call.argument<String>("snapshotJson")
                if (jsonStr == null) {
                    result.error("INVALID_ARG", "snapshotJson is null", null)
                    return true
                }
                val deferStopLive = call.argument<Boolean>("deferStopLiveService") ?: false
                // 复用 saveSnapshot 的解析结果，主线程上少解析一遍整份快照（含 base64 头像）
                val parsed = WidgetDataProvider.saveSnapshot(context, jsonStr)
                if (parsed != null) syncLiveService(context, parsed, deferStopLive)
                result.success(true)
                return true
            }

            "scheduleBackgroundSyncRetry" -> {
                SyncRetryJobService.schedule(context)
                result.success(true)
                return true
            }

            "cancelBackgroundSyncRetry" -> {
                SyncRetryJobService.cancel(context)
                result.success(true)
                return true
            }

            "listWidgetBindings" -> {
                result.success(WidgetDataProvider.buildBindingsJson(context).toString())
                return true
            }

            "setWidgetPooper" -> {
                val widgetId = call.argument<Int>("widgetId")
                if (widgetId == null) {
                    result.error("INVALID_ARG", "widgetId is null", null)
                    return true
                }
                val pooperId = call.argument<String>("pooperId")
                if (pooperId.isNullOrBlank()) {
                    WidgetDataProvider.clearWidgetPooperId(context, widgetId)
                } else {
                    WidgetDataProvider.setWidgetPooperId(context, widgetId, pooperId)
                }
                WidgetDataProvider.triggerUpdateAll(context)
                result.success(true)
                return true
            }

            "setWidgetSkin" -> {
                val widgetId = call.argument<Int>("widgetId")
                val skinId = call.argument<String>("skinId")?.takeIf { it.isNotBlank() } ?: "classic"
                if (widgetId == null) {
                    result.error("INVALID_ARG", "widgetId is null", null)
                    return true
                }
                WidgetDataProvider.setWidgetSkin(context, widgetId, skinId)
                WidgetDataProvider.triggerUpdateWidget(context, widgetId)
                result.success(true)
                return true
            }

            "getDeviceCaps" -> {
                result.success(
                    mapOf(
                        "sdkInt" to android.os.Build.VERSION.SDK_INT,
                        "supportsMaterialYou" to (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.S),
                    ),
                )
                return true
            }

            "listTimeWidgetBindings" -> {
                result.success(WidgetDataProvider.buildTimeBindingsJson(context).toString())
                return true
            }

            "getTimeWidgetConfig" -> {
                val widgetId = call.argument<Int>("widgetId")
                if (widgetId == null) {
                    result.error("INVALID_ARG", "widgetId is null", null)
                    return true
                }
                result.success(WidgetDataProvider.buildSingleTimeBindingJson(context, widgetId)?.toString())
                return true
            }

            "setTimeWidgetConfig" -> {
                val widgetId = call.argument<Int>("widgetId")
                val entryId = call.argument<String>("entryId") ?: ""
                val template = call.argument<String>("template") ?: "journal"
                val skinId = call.argument<String>("skinId") ?: ""
                val displayFormat = call.argument<String>("displayFormat") ?: ""
                val targetDays = (call.argument<Number>("targetDays")?.toInt() ?: 0).coerceAtLeast(0)
                val configBtnMode = call.argument<String>("configBtnMode").orEmpty()
                if (widgetId == null) {
                    result.error("INVALID_ARG", "widgetId is null", null)
                    return true
                }
                val safeSkin = TimeWidgetContract.sanitizeSkin(template, skinId, allowEmpty = true)
                val cfg = JSONObject().apply {
                    put("entryId", entryId)
                    put("template", template)
                    if (safeSkin.isNotEmpty()) put("skinId", safeSkin)
                    if (TimeWidgetContract.supportsDisplayFormat(template) && displayFormat.isNotEmpty()) {
                        put("displayFormat", displayFormat)
                    }
                    if (TimeWidgetContract.supportsTargetDaysOverride(template) && targetDays > 0) {
                        put("targetDays", targetDays)
                    }
                    if (configBtnMode == "show" || configBtnMode == "hide") {
                        put("configBtnMode", configBtnMode)
                    }
                }
                WidgetDataProvider.setTimeWidgetConfig(context, widgetId, cfg)
                WidgetDataProvider.triggerUpdateWidget(context, widgetId)
                result.success(true)
                return true
            }

            "scheduleTimeReminders" -> {
                val remindersJson = call.argument<String>("remindersJson") ?: "[]"
                TimeReminderScheduler.rescheduleAll(context, remindersJson)
                result.success(true)
                return true
            }

            "pinTimeWidget" -> {
                // 兼容旧调用：仍返回 bool；新代码请改用 requestPinWidget(type = time_xxx) 拿结构化结果
                val template = call.argument<String>("template") ?: "journal"
                val entryId = call.argument<String>("entryId") ?: ""
                val r = WidgetPinHelper.request(context, "time_$template", entryId)
                result.success(r["supported"] == true && r["requested"] == true)
                return true
            }

            "encryptSecret" -> {
                val value = call.argument<String>("value") ?: ""
                result.success(SecureStoreHelper.encrypt(value))
                return true
            }

            "decryptSecret" -> {
                val value = call.argument<String>("value") ?: ""
                result.success(SecureStoreHelper.decrypt(value))
                return true
            }

            else -> return false
        }
    }

    /**
     * 从最新持久化快照对齐前台计时服务状态（不暂缓停止），
     * 供后台小组件引擎在云同步完成或超时收尾时统一关闭已完成会话的前台通知。
     */
    fun syncLiveServiceFromSnapshot(context: Context) {
        val snapshot = WidgetDataProvider.getSnapshot(context) ?: return
        syncLiveService(context, snapshot, deferStopLive = false)
    }

    /**
     * 按快照里的进行中状态，起停前台计时服务（状态栏胶囊 / 锁屏计时）。
     *
     * 名字取的是**实际开屙的那位**，不是默认成员 —— 家里两个人都可能开着计时，
     * 通知栏显示成默认成员会让人以为记错了人。
     *
     * [deferStopLive] 为 `true` 时，即便已无进行中记录也暂缓停止 `PoopLiveService`，
     * 以便后台「完成打卡」动作在云同步期间继续享有前台服务保活与网络白名单。
     */
    private fun syncLiveService(
        context: Context,
        json: JSONObject,
        deferStopLive: Boolean = false,
    ) {
        try {
            val liveSession = json.optJSONObject("liveSession")
            val isLive = liveSession?.optBoolean("isLive", false) ?: false

            if (!isLive) {
                if (!deferStopLive) {
                    PoopLiveService.stop(context)
                }
                return
            }

            val recordId = liveSession?.optString("recordId", "") ?: ""
            val startedAt = liveSession?.optLong("startedAtMillis", System.currentTimeMillis())
                ?: System.currentTimeMillis()
            val defaultPooper = json.optJSONObject("defaultPooper")
            val pooperId = WidgetDataProvider.optNullableString(liveSession, "pooperId")
                ?: WidgetDataProvider.optNullableString(defaultPooper, "id")
                ?: ""
            val pooperName = WidgetDataProvider.optNullableString(liveSession, "pooperName")
                ?: WidgetDataProvider.optNullableString(defaultPooper, "name")
                ?: "我"
            val isIncognito = json.optBoolean("isIncognito", false)

            PoopLiveService.start(context, recordId, pooperName, startedAt, isIncognito, pooperId)
        } catch (e: Exception) {
            // 快照已经落库了，前台服务起不来不影响数据，仅记录告警便于排障。
            android.util.Log.w("WidgetChannelHandler", "同步前台实时服务状态失败", e)
        }
    }
}
