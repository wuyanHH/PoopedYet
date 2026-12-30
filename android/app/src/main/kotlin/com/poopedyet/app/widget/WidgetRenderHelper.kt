package com.poopedyet.app.widget

import android.app.ActivityOptions
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import com.poopedyet.app.MainActivity
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** 某位成员此刻的「进行中」状态。 */
internal data class LiveState(
    val isLive: Boolean,
    val recordId: String,
    val startedAtMillis: Long,
)

/**
 * 三款桌面小组件共用的渲染查询与 PendingIntent 工厂。
 *
 * 将原本挂在 [SmallWidgetProvider] 伴生对象与顶层的共享方法收敛至此，
 * 彻底消除 Medium / Large 对 Small 的反向耦合。
 */
internal object WidgetRenderHelper {

    /** 返回当前设备日期键（`yyyy-MM-dd`），用于跨日判断。 */
    fun todayDateKey(now: Date = Date()): String =
        SimpleDateFormat("yyyy-MM-dd", Locale.US).format(now)

    /** 离屏预览模式下将进行中毫秒数格式化为静态计时文本（`MM:SS` 或 `H:MM:SS`）。 */
    fun formatElapsedForPreview(elapsedMs: Long): String {
        val totalSeconds = (elapsedMs.coerceAtLeast(0L) / 1000L)
        val hours = totalSeconds / 3600L
        val minutes = (totalSeconds % 3600L) / 60L
        val seconds = totalSeconds % 60L
        return if (hours > 0L) {
            String.format(Locale.US, "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            String.format(Locale.US, "%02d:%02d", minutes, seconds)
        }
    }

    /** 统一按 `widgetId * 100 + slot` 分配独立 requestCode，杜绝多实例覆盖碰撞。 */
    fun widgetRequestCode(widgetId: Int, slot: Int): Int =
        widgetId * 100 + (slot % 100)

    /** 把「多久之前」渲染成紧凑人话；未知时返回 null。 */
    fun relativeHoursText(hours: Int): String? = when {
        hours < 0 -> null
        hours == 0 -> "刚刚"
        hours < 24 -> "${hours}h前"
        else -> "${hours / 24}天前"
    }

    /** 优先根据 `lastStartedAtMillis` 按当前系统时间实时计算「距上次几小时」，缺失时回退快照静态字段。 */
    fun resolveHoursSinceLast(member: JSONObject?): Int {
        if (member != null && !member.isNull("lastStartedAtMillis")) {
            val ts = member.optLong("lastStartedAtMillis", 0L)
            if (ts > 0L) {
                return ((System.currentTimeMillis() - ts).coerceAtLeast(0L) / 3_600_000L).toInt()
            }
        }
        return member?.optInt("hoursSinceLast", -1) ?: -1
    }

    /** 在成员数组里按 id 查找成员对象；找不到返回 null。 */
    fun findMember(familyMembers: JSONArray?, pooperId: String?): JSONObject? {
        if (familyMembers == null || pooperId.isNullOrEmpty()) return null
        for (i in 0 until familyMembers.length()) {
            val member = familyMembers.optJSONObject(i) ?: continue
            if (member.optString("id", "") == pooperId) return member
        }
        return null
    }

    /**
     * 取出指定成员自己的「进行中」状态（绝不读顶层全家 `liveSession`）。
     */
    fun liveStateOf(familyMembers: JSONArray?, pooperId: String): LiveState {
        if (pooperId.isEmpty()) return LiveState(false, "", 0L)
        val member = findMember(familyMembers, pooperId) ?: return LiveState(false, "", 0L)
        return LiveState(
            isLive = member.optBoolean("isLive", false),
            recordId = member.optString("liveRecordId", ""),
            startedAtMillis = member.optLong("liveStartedAtMillis", 0L),
        )
    }

    /** 打开 App 内的某个 Deep Link 路由。 */
    fun buildOpenAppPendingIntent(
        context: Context,
        uri: String,
        requestCode: Int,
    ): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            data = Uri.parse(uri)
            // 配合 singleTask + CLEAR_TOP 复用唯一主界面实例，避免叠加多页
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /** 原地拉起「选择屙屎人」独立任务抽屉，不拉起主 App 任务栈。 */
    fun buildConfigPendingIntent(
        context: Context,
        widgetId: Int,
        slot: Int,
    ): PendingIntent {
        val intent = Intent(context, WidgetFloatConfigActivity::class.java).apply {
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_NO_ANIMATION
        }
        val options = ActivityOptions.makeCustomAnimation(context, 0, 0)
        return PendingIntent.getActivity(
            context,
            widgetRequestCode(widgetId, slot),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            options.toBundle(),
        )
    }

    /** 「开屙」后台写库广播。 */
    fun buildStartPendingIntent(
        context: Context,
        pooperId: String,
        widgetId: Int,
        slot: Int,
    ): PendingIntent {
        val intent = Intent(context, WidgetActionReceiver::class.java).apply {
            action = WidgetActionReceiver.ACTION_START
            putExtra(WidgetActionReceiver.EXTRA_POOPER_ID, pooperId)
        }
        return PendingIntent.getBroadcast(
            context,
            widgetRequestCode(widgetId, slot),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /** 「完成」后台写库广播。 */
    fun buildFinishPendingIntent(
        context: Context,
        recordId: String,
        widgetId: Int,
        slot: Int,
        pooperId: String = "",
    ): PendingIntent {
        val intent = Intent(context, WidgetActionReceiver::class.java).apply {
            action = WidgetActionReceiver.ACTION_FINISH
            putExtra(WidgetActionReceiver.EXTRA_RECORD_ID, recordId)
            putExtra(WidgetActionReceiver.EXTRA_POOPER_ID, pooperId)
        }
        return PendingIntent.getBroadcast(
            context,
            widgetRequestCode(widgetId, slot),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}
