package com.poopedyet.app.service

import com.poopedyet.app.widget.WidgetDataProvider
import com.poopedyet.app.widget.WidgetRenderHelper
import org.json.JSONObject

/** 单条进行中实时会话的展示模型。 */
internal data class LiveSessionItem(
    val recordId: String,
    val pooperId: String,
    val pooperName: String,
    val startedAtMillis: Long,
    val todayCount: Int,
    val memberJson: JSONObject? = null,
)

/** 签名计算所需的纯成员视觉指纹（无 Android / org.json 依赖，便于 JVM 单测）。 */
internal data class LiveSessionFingerprint(
    val recordId: String,
    val pooperId: String,
    val pooperName: String,
    val startedAtMillis: Long,
    val todayCount: Int,
    val avatarRaw: String = "",
    val iconKey: String = "",
    val colorBg: String = "",
    val colorFg: String = "",
)

/**
 * 实时通知会话解析与幂等签名工具。
 *
 * 将会话提取、排序、回退与签名逻辑从 [PoopLiveService] 中解耦，
 * 既简化前台服务代码，也便于针对纯函数编写单元测试。
 */
internal object LiveSessionResolver {

    const val SHORTCUT_PREFIX = "pooper_live_"

    /** 生成动态捷径 ID。 */
    fun shortcutIdFor(item: LiveSessionItem): String =
        "$SHORTCUT_PREFIX${item.pooperId.ifEmpty { item.recordId }}"

    /** 为多位并发成员分配不冲突且严格落在 `[memberNotifBase, memberNotifBase + 0x8000)` 区间内的稳定通知 ID。 */
    fun assignMemberNotifId(
        item: LiveSessionItem,
        summaryNotifId: Int,
        memberNotifBase: Int,
        usedIds: Set<Int>,
    ): Int {
        val span = 0x8000
        var offset = (item.pooperId.ifEmpty { item.recordId }).hashCode() and (span - 1)
        repeat(span) {
            val candidate = memberNotifBase + offset
            if (candidate != summaryNotifId && !usedIds.contains(candidate)) {
                return candidate
            }
            offset = (offset + 1) and (span - 1)
        }
        return memberNotifBase + ((item.pooperId.ifEmpty { item.recordId }).hashCode() and (span - 1))
    }

    /** 按开始时间倒序排列并在空列表时按 fallback 构造兜底会话（纯 Kotlin 可直接单测）。 */
    fun sortAndFallbackSessions(
        liveItems: List<LiveSessionItem>,
        fallbackRecordId: String,
        fallbackPooperId: String,
        fallbackPooperName: String,
        fallbackStartedAt: Long,
        fallbackTodayCount: Int = 0,
        fallbackMemberJson: JSONObject? = null,
    ): List<LiveSessionItem> {
        val sorted = liveItems.sortedByDescending { it.startedAtMillis }
        if (sorted.isNotEmpty() || fallbackRecordId.isEmpty()) {
            return sorted
        }
        return listOf(
            LiveSessionItem(
                recordId = fallbackRecordId,
                pooperId = fallbackPooperId,
                pooperName = fallbackPooperName,
                startedAtMillis = fallbackStartedAt,
                todayCount = fallbackTodayCount,
                memberJson = fallbackMemberJson,
            )
        )
    }

    /** 从快照 JSON 中解析全部进行中的成员会话。 */
    fun resolveFromSnapshot(
        snapshot: JSONObject?,
        fallbackRecordId: String,
        fallbackPooperId: String,
        fallbackPooperName: String,
        fallbackStartedAt: Long,
    ): List<LiveSessionItem> {
        val liveSessionObj = snapshot?.optJSONObject("liveSession")
        // 当快照显式声明关闭实时通知（如总开关关闭或全部记录已结束）时，直接返回空列表
        if (snapshot != null && liveSessionObj != null && !liveSessionObj.optBoolean("isLive", false)) {
            return emptyList()
        }

        val items = mutableListOf<LiveSessionItem>()
        val familyMembers = snapshot?.optJSONArray("familyMembers")
        if (familyMembers != null) {
            for (i in 0 until familyMembers.length()) {
                val m = familyMembers.optJSONObject(i) ?: continue
                if (!m.optBoolean("isLive", false)) continue
                val recordId = WidgetDataProvider.optNullableString(m, "liveRecordId") ?: continue
                val pooperId = WidgetDataProvider.optNullableString(m, "id") ?: ""
                val pooperName = WidgetDataProvider.optNullableString(m, "name") ?: "我"
                val startedAt = m.optLong("liveStartedAtMillis", 0L)
                    .let { if (it > 0L) it else fallbackStartedAt }
                val todayCount = m.optInt("todayCount", 0)
                items.add(
                    LiveSessionItem(
                        recordId = recordId,
                        pooperId = pooperId,
                        pooperName = pooperName,
                        startedAtMillis = startedAt,
                        todayCount = todayCount,
                        memberJson = m,
                    )
                )
            }
        }

        val fallbackMember = if (items.isEmpty() && fallbackRecordId.isNotEmpty()) {
            resolveMemberJson(snapshot, fallbackPooperId)
        } else {
            null
        }
        return sortAndFallbackSessions(
            liveItems = items,
            fallbackRecordId = fallbackRecordId,
            fallbackPooperId = fallbackPooperId,
            fallbackPooperName = fallbackPooperName,
            fallbackStartedAt = fallbackStartedAt,
            fallbackTodayCount = fallbackMember?.optInt("todayCount", 0) ?: 0,
            fallbackMemberJson = fallbackMember,
        )
    }

    /** 查找成员 JSON，找不到时回退到默认成员。 */
    fun resolveMemberJson(snapshot: JSONObject?, pooperId: String): JSONObject? {
        if (snapshot == null) return null
        val familyMembers = snapshot.optJSONArray("familyMembers")
        if (pooperId.isNotEmpty()) {
            WidgetRenderHelper.findMember(familyMembers, pooperId)?.let { return it }
        }
        val defaultPooper = snapshot.optJSONObject("defaultPooper")
        val defaultId = defaultPooper?.optString("id", "").orEmpty()
        if (defaultId.isNotEmpty()) {
            WidgetRenderHelper.findMember(familyMembers, defaultId)?.let { return it }
        }
        return defaultPooper
    }

    /** 生成幂等签名，用于跳过内容未变化的重复通知更新。 */
    fun computeSignature(
        notifStyle: String,
        sessions: List<LiveSessionItem>,
        isIncognito: Boolean,
    ): String {
        val fingerprints = sessions.map { item ->
            val m = item.memberJson
            LiveSessionFingerprint(
                recordId = item.recordId,
                pooperId = item.pooperId,
                pooperName = item.pooperName,
                startedAtMillis = item.startedAtMillis,
                todayCount = item.todayCount,
                avatarRaw = WidgetDataProvider.optNullableString(m, "avatarBlobBase64")
                    ?: WidgetDataProvider.optNullableString(m, "avatarBase64")
                    ?: "",
                iconKey = WidgetDataProvider.optNullableString(m, "iconKey") ?: "",
                colorBg = WidgetDataProvider.optNullableString(m, "colorBg") ?: "",
                colorFg = WidgetDataProvider.optNullableString(m, "colorFg") ?: "",
            )
        }
        return computeSignatureFromFingerprints(notifStyle, fingerprints, isIncognito)
    }

    /** 纯 Kotlin 签名计算（便于 JVM 单元测试）。 */
    fun computeSignatureFromFingerprints(
        notifStyle: String,
        sessions: List<LiveSessionFingerprint>,
        isIncognito: Boolean,
    ): String = buildString {
        append(notifStyle).append('|').append(isIncognito)
        for (item in sessions) {
            append('|')
            append(item.recordId).append(':')
            append(item.pooperId).append(':')
            append(item.pooperName).append(':')
            append(item.startedAtMillis).append(':')
            append(item.todayCount).append(':')
            // 纳入头像指纹（长度 + 哈希），确保修改头像或配色后立即刷新通知
            append(item.avatarRaw.length).append('#').append(item.avatarRaw.hashCode()).append(':')
            append(item.iconKey).append(':').append(item.colorBg).append(':').append(item.colorFg)
        }
    }
}
