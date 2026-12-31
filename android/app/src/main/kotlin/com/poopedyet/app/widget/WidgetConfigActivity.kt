package com.poopedyet.app.widget

import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.LayoutInflater
import android.view.MotionEvent
import android.view.VelocityTracker
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import android.view.ViewTreeObserver
import android.view.animation.AccelerateInterpolator
import android.view.animation.DecelerateInterpolator
import android.view.animation.PathInterpolator
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import com.poopedyet.app.R
import org.json.JSONObject

/**
 * 屙了么 · 桌面小组件「选择屙屎人」底部抽屉。
 *
 * 同一套界面服务两个入口：
 * 1. 添加到桌面时的系统配置流程（[WidgetConfigActivity]）；
 * 2. 点击已放置小组件的成员区（[WidgetFloatConfigActivity]，独立 taskAffinity 隔离运行）。
 *
 * 动效与样式设计：
 * - 窗口背景设为完全透明并禁用系统默认缩放转场，避免系统先闪灰块再放动画的割裂感；
 * - 遮罩（`config_scrim_touch`）与贴底抽屉（`config_card`）在首帧测量完成后
 *   严格同步入场（遮罩淡入 + 抽屉自底部平滑滑出）；
 * - 关闭时（点遮罩、点取消、返回键、下滑手势或选完成员）同步播放反向退场动画后再 finish。
 */
open class WidgetConfigActivity : Activity() {

    /** 当前正在配置的小组件实例 ID。 */
    private var appWidgetId = AppWidgetManager.INVALID_APPWIDGET_ID

    /** 入场动画只播一次：onNewIntent 换人时不该重播。 */
    private var enterAnimationPlayed = false

    /** 防止退场动画期间重复触发 finish。 */
    private var isDismissing = false

    private var backCallback: Any? = null

    private val sheetEnterInterpolator = PathInterpolator(0.22f, 1.0f, 0.36f, 1.0f)
    private val sheetExitInterpolator = AccelerateInterpolator(1.35f)
    private val scrimInterpolator = DecelerateInterpolator(1.4f)

    override fun onCreate(savedInstanceState: Bundle?) {
        disableOpenSystemTransition()
        WindowCompat.setDecorFitsSystemWindows(window, false)
        super.onCreate(savedInstanceState)

        // 系统约定：配置未成功前一律按「取消」处理，避免留下未配置的空组件。
        setResult(RESULT_CANCELED)

        val id = intent?.extras?.getInt(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID

        if (id == AppWidgetManager.INVALID_APPWIDGET_ID) {
            Toast.makeText(this, "无法识别小组件实例，请重新添加", Toast.LENGTH_SHORT).show()
            finishImmediately()
            return
        }
        appWidgetId = id

        setContentView(R.layout.widget_config)
        applySystemBarInsets()
        setupDragToDismiss()
        registerBackHandler()

        findViewById<TextView>(R.id.config_btn_cancel).setOnClickListener {
            dismissWithAnimation()
        }
        findViewById<View>(R.id.config_scrim_touch).setOnClickListener {
            dismissWithAnimation()
        }

        renderMemberList()
        renderSkinRow()
        prepareAndPlayEnterAnimation()
    }

    override fun onDestroy() {
        unregisterBackHandler()
        super.onDestroy()
    }

    @Deprecated("Deprecated in Java")
    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        dismissWithAnimation()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)

        val id = intent.extras?.getInt(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        if (id == AppWidgetManager.INVALID_APPWIDGET_ID) return

        appWidgetId = id
        renderMemberList()
        renderSkinRow()
    }

    /** 禁用系统默认的半透明 Activity 开屏过渡（防止缩放与闪灰）。 */
    @Suppress("DEPRECATION")
    private fun disableOpenSystemTransition() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            overrideActivityTransition(OVERRIDE_TRANSITION_OPEN, 0, 0)
            overrideActivityTransition(OVERRIDE_TRANSITION_CLOSE, 0, 0)
        } else {
            overridePendingTransition(0, 0)
        }
    }

    @Suppress("DEPRECATION")
    private fun finishImmediately() {
        super.finish()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            overrideActivityTransition(OVERRIDE_TRANSITION_CLOSE, 0, 0)
        } else {
            overridePendingTransition(0, 0)
        }
    }

    private fun registerBackHandler() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val cb = OnBackInvokedCallback { dismissWithAnimation() }
            backCallback = cb
            onBackInvokedDispatcher.registerOnBackInvokedCallback(
                OnBackInvokedDispatcher.PRIORITY_DEFAULT,
                cb,
            )
        }
    }

    private fun unregisterBackHandler() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val cb = backCallback as? OnBackInvokedCallback ?: return
            onBackInvokedDispatcher.unregisterOnBackInvokedCallback(cb)
            backCallback = null
        }
    }

    /**
     * 抽屉底部叠加系统手势条/导航栏 inset，让白底/深底无缝铺满最底端，
     * 同时保证「取消」按钮稳稳位于安全区上方。
     */
    private fun applySystemBarInsets() {
        val root = findViewById<View>(R.id.config_root) ?: return
        val card = findViewById<View>(R.id.config_card) ?: return
        val basePaddingBottom = card.paddingBottom

        // 同步读取当前已知的底部导航栏 inset，避免首帧入场动画途中因异步 inset 到达产生高度跳变
        val initialInsets = ViewCompat.getRootWindowInsets(root)
        if (initialInsets != null) {
            val navBottom = initialInsets
                .getInsets(androidx.core.view.WindowInsetsCompat.Type.systemBars())
                .bottom
            val targetBottom = basePaddingBottom + navBottom
            if (card.paddingBottom != targetBottom) {
                card.setPadding(
                    card.paddingLeft,
                    card.paddingTop,
                    card.paddingRight,
                    targetBottom,
                )
            }
        }

        ViewCompat.setOnApplyWindowInsetsListener(root) { _, insets ->
            val navBottom = insets
                .getInsets(androidx.core.view.WindowInsetsCompat.Type.systemBars())
                .bottom
            val targetBottom = basePaddingBottom + navBottom
            if (card.paddingBottom != targetBottom) {
                card.setPadding(
                    card.paddingLeft,
                    card.paddingTop,
                    card.paddingRight,
                    targetBottom,
                )
            }
            insets
        }
        ViewCompat.requestApplyInsets(root)
    }

    /** 在首帧绘制前把抽屉藏到底部，再同步播放遮罩淡入 + 抽屉丝滑上滑。 */
    private fun prepareAndPlayEnterAnimation() {
        if (enterAnimationPlayed) return
        val card = findViewById<View>(R.id.config_card) ?: return
        val scrim = findViewById<View>(R.id.config_scrim_touch) ?: return

        scrim.alpha = 0f
        card.visibility = View.INVISIBLE

        card.viewTreeObserver.addOnPreDrawListener(object : ViewTreeObserver.OnPreDrawListener {
            override fun onPreDraw(): Boolean {
                if (!card.viewTreeObserver.isAlive) return true
                card.viewTreeObserver.removeOnPreDrawListener(this)
                if (enterAnimationPlayed || isFinishing || isDestroyed) return true
                enterAnimationPlayed = true

                val sheetHeight = card.height.toFloat()
                    .coerceAtLeast(240f * resources.displayMetrics.density)
                card.translationY = sheetHeight
                card.visibility = View.VISIBLE

                scrim.animate()
                    .alpha(1f)
                    .setDuration(240L)
                    .setInterpolator(scrimInterpolator)
                    .start()

                card.animate()
                    .translationY(0f)
                    .setDuration(300L)
                    .setInterpolator(sheetEnterInterpolator)
                    .start()

                return false
            }
        })
    }

    /** 统一的丝滑退场动画：遮罩同步淡出，抽屉向下滑回底部后关闭 Activity 并执行收尾回调。 */
    private fun dismissWithAnimation(onAfterDismiss: (() -> Unit)? = null) {
        if (isDismissing || isFinishing || isDestroyed) return
        isDismissing = true

        val card = findViewById<View>(R.id.config_card)
        val scrim = findViewById<View>(R.id.config_scrim_touch)

        if (card == null || scrim == null) {
            onAfterDismiss?.invoke()
            finishImmediately()
            return
        }

        val targetY = card.height.toFloat()
            .coerceAtLeast(240f * resources.displayMetrics.density)

        scrim.animate().cancel()
        card.animate().cancel()

        scrim.animate()
            .alpha(0f)
            .setDuration(190L)
            .setInterpolator(scrimInterpolator)
            .start()

        card.animate()
            .translationY(targetY)
            .setDuration(210L)
            .setInterpolator(sheetExitInterpolator)
            .setListener(object : AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: Animator) {
                    // 等退场动画完全结束后再刷新桌面小组件，彻底消除遮罩下方的桌面闪烁抖动
                    onAfterDismiss?.invoke()
                    finishImmediately()
                }
            })
            .start()
    }

    /** 支持在抽屉顶部把手与标题区下滑收起。 */
    private fun setupDragToDismiss() {
        val dragArea = findViewById<View>(R.id.config_drag_area) ?: return
        val card = findViewById<View>(R.id.config_card) ?: return
        val scrim = findViewById<View>(R.id.config_scrim_touch) ?: return
        val touchSlop = ViewConfiguration.get(this).scaledTouchSlop
        val dismissDistancePx = 72f * resources.displayMetrics.density

        var downRawY = 0f
        var dragging = false
        var velocityTracker: VelocityTracker? = null

        dragArea.setOnTouchListener { _, event ->
            if (isDismissing) return@setOnTouchListener false

            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downRawY = event.rawY
                    dragging = false
                    velocityTracker?.recycle()
                    velocityTracker = VelocityTracker.obtain().apply { addMovement(event) }
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    velocityTracker?.addMovement(event)
                    val dy = event.rawY - downRawY
                    if (!dragging && dy > touchSlop) {
                        dragging = true
                        card.animate().cancel()
                        scrim.animate().cancel()
                    }
                    if (dragging) {
                        val clamped = dy.coerceAtLeast(0f)
                        card.translationY = clamped
                        val h = card.height.toFloat().coerceAtLeast(1f)
                        scrim.alpha = (1f - (clamped / h)).coerceIn(0f, 1f)
                    }
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    velocityTracker?.addMovement(event)
                    velocityTracker?.computeCurrentVelocity(1000)
                    val vy = velocityTracker?.yVelocity ?: 0f
                    velocityTracker?.recycle()
                    velocityTracker = null

                    if (dragging) {
                        val shouldDismiss = event.actionMasked == MotionEvent.ACTION_UP &&
                            (card.translationY > dismissDistancePx || vy > 700f)
                        if (shouldDismiss) {
                            dismissWithAnimation()
                        } else {
                            // 弹性回弹复位
                            scrim.animate()
                                .alpha(1f)
                                .setDuration(200L)
                                .setInterpolator(scrimInterpolator)
                                .start()
                            card.animate()
                                .translationY(0f)
                                .setDuration(220L)
                                .setInterpolator(sheetEnterInterpolator)
                                .start()
                        }
                    }
                    dragging = false
                    true
                }
                else -> false
            }
        }
    }

    /**
     * 渲染成员选择列表。
     *
     * 数据来自 Flutter 侧同步过来的跨进程快照（`familyMembers`）；
     * 快照为空时不报错、不阻塞，只把「跟随默认成员」这条路留通。
     */
    private fun renderMemberList() {
        val listContainer = findViewById<LinearLayout>(R.id.config_member_list)
        val inflater = LayoutInflater.from(this)

        listContainer.removeAllViews()

        findViewById<MaxHeightScrollView>(R.id.config_scroll)?.maxHeightPx =
            (resources.displayMetrics.heightPixels * 0.44f).toInt()

        val snapshot = WidgetDataProvider.getSnapshot(this)
        val isIncognito = snapshot?.optBoolean("isIncognito", false) ?: false
        val familyMembers = snapshot?.optJSONArray("familyMembers")
        val defaultPooper = snapshot?.optJSONObject("defaultPooper")
        val boundPooperId = WidgetDataProvider.getWidgetPooperId(this, appWidgetId)

        // 职场隐身模式下标题同步改为克制文案，避免弹层穿帮
        findViewById<TextView>(R.id.config_title)?.text =
            if (isIncognito) "选择成员" else "选择屙屎人"

        val hint = findViewById<TextView>(R.id.config_hint)

        // ① 「跟随默认成员」—— 绑定为 null，运行时回退到 App 里的默认屙屎人。
        val defaultName = defaultPooper?.optString("name", "")?.takeIf { it.isNotBlank() }
        val followDesc = if (defaultName != null) {
            "跟随 App 设置 · 当前是「$defaultName」"
        } else {
            "跟随 App 里设置的默认成员"
        }
        listContainer.addView(
            buildMemberRow(
                inflater = inflater,
                parent = listContainer,
                member = null,
                name = "跟随默认成员",
                desc = followDesc,
                selected = boundPooperId == null,
            ) {
                WidgetDataProvider.clearWidgetPooperId(this, appWidgetId)
                finishWithSuccess()
            },
        )

        // ② 具体的家庭成员：仅当归档成员正好是当前绑定者时才保留并置灰。
        var rendered = 0
        if (familyMembers != null && familyMembers.length() > 0) {
            for (i in 0 until familyMembers.length()) {
                val member = familyMembers.optJSONObject(i) ?: continue
                val id = member.optString("id", "")
                if (id.isEmpty()) continue

                val isArchived = member.optBoolean("isArchived", false)
                if (isArchived && id != boundPooperId) continue

                val todayCount = member.optInt("todayCount", 0)
                val lastTime = WidgetDataProvider.optNullableString(member, "lastTimeStr")
                val desc = if (isArchived) {
                    "已归档 · 换选上方或下方任意成员即可替换"
                } else {
                    when {
                        todayCount > 0 && lastTime != null -> "今日 $todayCount 次 · 上次 $lastTime"
                        todayCount > 0 -> "今日 $todayCount 次"
                        lastTime != null -> "今天还没有 · 上次 $lastTime"
                        else -> "还没有任何记录"
                    }
                }

                listContainer.addView(
                    buildMemberRow(
                        inflater = inflater,
                        parent = listContainer,
                        member = member,
                        name = member.optString("name", "我"),
                        desc = desc,
                        selected = id == boundPooperId,
                        archived = isArchived,
                    ) {
                        WidgetDataProvider.setWidgetPooperId(this, appWidgetId, id)
                        finishWithSuccess()
                    },
                )
                rendered++
            }
        }

        if (rendered == 0) {
            hint.visibility = View.VISIBLE
            val appName = if (isIncognito) "应用" else "屙了么"
            hint.text = "还没读到可用的家庭成员。先选「跟随默认成员」也能正常用；" +
                "打开一次${appName}之后，这里就会列出全部成员。"
        } else {
            hint.visibility = View.GONE
        }
    }

    /** 渲染打卡小组件「外观皮肤」快速切换胶囊行（API 31+ 额外展示动态取色）。 */
    private fun renderSkinRow() {
        val row = findViewById<LinearLayout>(R.id.config_skin_row) ?: return
        row.removeAllViews()
        val currentSkin = PoopWidgetStyler.normalizeSkinId(
            WidgetDataProvider.getWidgetSkin(this, appWidgetId),
        )
        val isIncognito = WidgetDataProvider.getSnapshot(this)?.optBoolean("isIncognito", false) ?: false
        val skins = PoopWidgetStyler.availableSkinsForDevice()
        val density = resources.displayMetrics.density
        skins.forEachIndexed { index, skinId ->
            val selected = skinId == currentSkin
            val btn = TextView(this).apply {
                text = if (isIncognito && skinId == "poop_roll") {
                    "纸卷手帐"
                } else {
                    PoopWidgetStyler.skinLabel(skinId)
                }
                textSize = 12f
                gravity = android.view.Gravity.CENTER
                isSingleLine = true
                setTypeface(null, if (selected) android.graphics.Typeface.BOLD else android.graphics.Typeface.NORMAL)
                setTextColor(
                    androidx.core.content.ContextCompat.getColor(
                        context,
                        if (selected) R.color.widget_brand_ink else R.color.widget_ink_2,
                    ),
                )
                setBackgroundResource(
                    if (selected) R.drawable.bg_member_row_selected else R.drawable.bg_member_row,
                )
                val padH = (10f * density).toInt()
                val padV = (9f * density).toInt()
                setPadding(padH, padV, padH, padV)
                setOnClickListener {
                    WidgetDataProvider.setWidgetSkin(this@WidgetConfigActivity, appWidgetId, skinId)
                    renderSkinRow()
                    WidgetDataProvider.triggerUpdateWidget(this@WidgetConfigActivity, appWidgetId)
                }
            }
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply {
                if (index > 0) marginStart = (8f * density).toInt()
            }
            btn.minWidth = (64f * density).toInt()
            row.addView(btn, lp)
        }
    }

    /** 构建一行成员选择项（含头像、姓名、今日状态、选中勾）。 */
    private fun buildMemberRow(
        inflater: LayoutInflater,
        parent: ViewGroup,
        member: JSONObject?,
        name: String,
        desc: String,
        selected: Boolean,
        archived: Boolean = false,
        onClick: () -> Unit,
    ): View {
        val row = inflater.inflate(R.layout.item_widget_config_member, parent, false)

        row.setBackgroundResource(
            if (selected) R.drawable.bg_member_row_selected else R.drawable.bg_member_row,
        )

        val avatar = row.findViewById<ImageView>(R.id.item_member_avatar)
        if (member != null) {
            bindAvatar(avatar, member)
        } else {
            avatar.setImageResource(R.drawable.ic_widget_avatar_placeholder)
        }

        row.findViewById<TextView>(R.id.item_member_name).text = name
        row.findViewById<TextView>(R.id.item_member_desc).text = desc
        row.findViewById<ImageView>(R.id.item_member_check).visibility =
            if (selected) View.VISIBLE else View.INVISIBLE

        if (archived) {
            row.alpha = 0.52f
        }

        row.setOnClickListener { onClick() }
        return row
    }

    private fun bindAvatar(avatar: ImageView, member: JSONObject) {
        avatar.setImageResource(R.drawable.ic_widget_avatar_placeholder)
        WidgetAvatarHelper.loadAvatarAsync(this, member, 44) { bitmap ->
            if (isFinishing || isDestroyed) return@loadAvatarAsync
            avatar.setImageBitmap(bitmap)
        }
    }

    /** 保存完成：立即设定返回结果，待丝滑收起动画结束后精准更新当前小组件实例并退出。 */
    private fun finishWithSuccess() {
        setResult(
            RESULT_OK,
            Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId),
        )
        dismissWithAnimation {
            WidgetDataProvider.triggerUpdateWidget(this, appWidgetId)
        }
    }
}
