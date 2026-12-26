package com.poopedyet.app.service

import android.content.ComponentName
import android.content.Context
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.util.Log
import com.poopedyet.app.R
import com.poopedyet.app.widget.PendingWidgetAction
import com.poopedyet.app.widget.WidgetActionRunner
import com.poopedyet.app.widget.WidgetDataProvider
import com.poopedyet.app.widget.WidgetRenderHelper
import java.lang.ref.WeakReference
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Android 下拉控制中心快捷磁贴（Quick Settings TileService）。
 *
 * 复用现有 `WidgetDataProvider` 快照与 `WidgetActionRunner` 无界面写库引擎：
 * - 空闲时点击 → 为默认成员一键开屙并亮起实时灵动胶囊；
 * - 进行中时点击 → 一键结束默认成员当前记录并同步桌面小组件与云端；
 * - 支持「防社死暗号模式」文案自动切换。
 */
class PoopTileService : TileService() {

    companion object {
        private const val TAG = "PoopTileService"
        private val mainHandler = Handler(Looper.getMainLooper())

        /** 跨实例防连点标记，避免用户在后台引擎尚在写库时重复触发开/关动作。 */
        private val actionInFlight = AtomicBoolean(false)

        /** 记录当前处于 listening 窗口的活跃磁贴实例，用于在控制中心未收起时原地即时刷新。 */
        @Volatile
        private var activeInstanceRef: WeakReference<PoopTileService>? = null

        /** 通知系统刷新控制中心快捷磁贴状态（数据快照更新或动作完成时调用）。 */
        fun requestRefresh(context: Context) {
            val active = activeInstanceRef?.get()
            if (active != null) {
                mainHandler.post {
                    runCatching { active.refreshTile() }
                }
            }
            runCatching {
                val component = ComponentName(context, PoopTileService::class.java)
                requestListeningState(context.applicationContext, component)
            }
        }
    }

    override fun onStartListening() {
        super.onStartListening()
        activeInstanceRef = WeakReference(this)
        refreshTile()
    }

    override fun onStopListening() {
        if (activeInstanceRef?.get() === this) {
            activeInstanceRef = null
        }
        super.onStopListening()
    }

    override fun onClick() {
        super.onClick()
        if (!actionInFlight.compareAndSet(false, true)) {
            Log.d(TAG, "已有快捷磁贴动作执行中，忽略重复点击")
            return
        }

        val snapshot = WidgetDataProvider.getSnapshot(this)
        val defaultPooper = snapshot?.optJSONObject("defaultPooper")
        val familyMembers = snapshot?.optJSONArray("familyMembers")
        val defaultPooperId = WidgetDataProvider.optNullableString(defaultPooper, "id").orEmpty()
        val isIncognito = snapshot?.optBoolean("isIncognito", false) ?: false

        val liveState = WidgetRenderHelper.liveStateOf(familyMembers, defaultPooperId)
        val action: PendingWidgetAction
        val optimisticActive: Boolean

        if (liveState.isLive && liveState.recordId.isNotEmpty()) {
            action = PendingWidgetAction.Finish(liveState.recordId)
            optimisticActive = false
        } else {
            action = PendingWidgetAction.Start(defaultPooperId)
            optimisticActive = true
        }

        // 乐观更新磁贴状态，给予用户即时视觉反馈
        qsTile?.let { tile ->
            tile.icon = Icon.createWithResource(this, R.drawable.ic_live_notification)
            tile.state = if (optimisticActive) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
            tile.label = if (isIncognito) {
                if (optimisticActive) "进行中" else "打卡"
            } else {
                if (optimisticActive) "正在屙" else "开屙"
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                tile.subtitle = if (optimisticActive) "正在开启…" else "正在结束…"
            }
            tile.updateTile()
        }

        val appCtx = applicationContext
        WidgetActionRunner.enqueue(this, action) {
            actionInFlight.set(false)
            requestRefresh(appCtx)
        }
    }

    private fun refreshTile() {
        val tile = qsTile ?: return
        val snapshot = WidgetDataProvider.getSnapshot(this)
        val isIncognito = snapshot?.optBoolean("isIncognito", false) ?: false
        val todaySummary = snapshot?.optJSONObject("todaySummary")
        val defaultPooper = snapshot?.optJSONObject("defaultPooper")
        val familyMembers = snapshot?.optJSONArray("familyMembers")
        val defaultPooperId = WidgetDataProvider.optNullableString(defaultPooper, "id").orEmpty()
        val defaultName = WidgetDataProvider.optNullableString(defaultPooper, "name") ?: "我"
        val memberObj = WidgetRenderHelper.findMember(familyMembers, defaultPooperId)

        // 跨日归零保护：若持久化快照日期已非今日，避免隔天继续展示昨天的「今日 N 次」
        val snapDateStr = todaySummary?.optString("dateStr", "").orEmpty()
        val isSameDay = snapDateStr.isEmpty() || snapDateStr == WidgetRenderHelper.todayDateKey()
        val todayCount = if (isSameDay) (memberObj?.optInt("todayCount", 0) ?: 0) else 0
        val liveState = WidgetRenderHelper.liveStateOf(familyMembers, defaultPooperId)

        tile.icon = Icon.createWithResource(this, R.drawable.ic_live_notification)
        tile.state = if (liveState.isLive) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE

        if (isIncognito) {
            tile.label = if (liveState.isLive) "进行中" else "打卡"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                tile.subtitle = if (liveState.isLive) "点按结束" else "点按开始"
            }
        } else {
            tile.label = if (liveState.isLive) "正在屙" else "开屙"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                tile.subtitle = if (liveState.isLive) {
                    "$defaultName · 点按结束"
                } else if (snapshot != null) {
                    "$defaultName · 今日 $todayCount 次"
                } else {
                    "点按开始计时"
                }
            }
        }

        tile.updateTile()
    }
}
