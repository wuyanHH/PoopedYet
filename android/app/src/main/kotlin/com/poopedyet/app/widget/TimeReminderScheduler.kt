package com.poopedyet.app.widget

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import org.json.JSONArray
import java.util.Calendar

/**
 * 时光手帐本地精准提醒调度器（复用系统 AlarmManager，零三方插件膨胀）。
 *
 * 持久化未来 30 天提醒列表到 SharedPreferences，支持开机完成（BOOT_COMPLETED）、
 * 覆盖升级（MY_PACKAGE_REPLACED）及修改系统时间/时区后自动恢复。
 */
internal object TimeReminderScheduler {

    private const val PREFS_NAME = "pooped_yet_time_reminders"
    private const val KEY_REMINDERS_JSON = "reminders_json"
    private const val KEY_ACTIVE_IDS = "active_ids"

    fun rescheduleAll(context: Context, remindersJson: String) {
        val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return

        // 1. 先取消历史已注册的 PendingIntent，避免重复提醒
        val oldIds = runCatching {
            val raw = sp.getString(KEY_ACTIVE_IDS, "[]") ?: "[]"
            JSONArray(raw)
        }.getOrDefault(JSONArray())
        for (i in 0 until oldIds.length()) {
            val reqId = oldIds.optInt(i, -1)
            if (reqId < 0) continue
            val cancelIntent = Intent(context, TimeReminderReceiver::class.java)
            val pi = PendingIntent.getBroadcast(
                context,
                reqId,
                cancelIntent,
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
            )
            if (pi != null) {
                runCatching { am.cancel(pi) }
                runCatching { pi.cancel() }
            }
        }

        // 2. 注册未来新提醒并持久化
        val now = System.currentTimeMillis()
        val arr = runCatching { JSONArray(remindersJson) }.getOrDefault(JSONArray())
        val nextIds = JSONArray()
        for (i in 0 until arr.length()) {
            val item = arr.optJSONObject(i) ?: continue
            val id = item.optInt("id", -1)
            val fallbackTriggerMs = item.optLong("triggerAtMs", 0L)
            // 若携带本地日历日与时/分，则按设备当前最新本地时区重算触发毫秒（兼容跨时区出行）
            val triggerAtMs = resolveTriggerAtMs(
                fireDateIso = item.optString("fireDateIso", ""),
                hour = if (item.has("hour") && !item.isNull("hour")) item.optInt("hour", -1) else -1,
                minute = if (item.has("minute") && !item.isNull("minute")) item.optInt("minute", -1) else -1,
                fallbackMs = fallbackTriggerMs,
            )
            if (id < 0 || triggerAtMs <= now) continue
            val intent = Intent(context, TimeReminderReceiver::class.java).apply {
                putExtra("notif_id", id)
                putExtra("entry_id", item.optString("entryId", ""))
                putExtra("title", item.optString("title", "时光手帐提醒"))
                putExtra("body", item.optString("body", "有一个重要的日子要来啦"))
            }
            val pi = PendingIntent.getBroadcast(
                context,
                id,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            runCatching {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
                nextIds.put(id)
            }
        }

        sp.edit()
            .putString(KEY_REMINDERS_JSON, remindersJson)
            .putString(KEY_ACTIVE_IDS, nextIds.toString())
            .apply()
    }

    /** 供开机/覆盖升级/时区变化接收器一键恢复尚未过期的提醒。 */
    fun restoreFromStorage(context: Context) {
        val sp = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = sp.getString(KEY_REMINDERS_JSON, null) ?: return
        if (raw.isNotBlank()) {
            rescheduleAll(context, raw)
        }
    }

    /** 按设备当前本地时区把 `fireDateIso` + `hour:minute` 重合成为 epoch 毫秒。 */
    private fun resolveTriggerAtMs(
        fireDateIso: String,
        hour: Int,
        minute: Int,
        fallbackMs: Long,
    ): Long {
        if (fireDateIso.isBlank() || hour !in 0..23 || minute !in 0..59) {
            return fallbackMs
        }
        val parts = fireDateIso.split("-")
        if (parts.size != 3) return fallbackMs
        val y = parts[0].toIntOrNull() ?: return fallbackMs
        val m = parts[1].toIntOrNull() ?: return fallbackMs
        val d = parts[2].toIntOrNull() ?: return fallbackMs
        if (m !in 1..12 || d !in 1..31) return fallbackMs
        return runCatching {
            Calendar.getInstance().apply {
                set(Calendar.YEAR, y)
                set(Calendar.MONTH, m - 1)
                set(Calendar.DAY_OF_MONTH, d)
                set(Calendar.HOUR_OF_DAY, hour)
                set(Calendar.MINUTE, minute)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }.timeInMillis
        }.getOrDefault(fallbackMs)
    }
}
