package com.poopedyet.app.widget

import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.MotionEvent
import android.view.VelocityTracker
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import android.view.ViewTreeObserver
import android.view.animation.AccelerateInterpolator
import android.view.animation.DecelerateInterpolator
import android.view.animation.PathInterpolator
import android.text.Editable
import android.text.TextWatcher
import android.widget.EditText
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher
import androidx.core.content.ContextCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import com.poopedyet.app.R
import org.json.JSONObject

/**
 * 桌面时光手帐小组件 · 现代贴底配置抽屉。
 *
 * 与 [WidgetConfigActivity]（「选择屙屎人」）保持 100% 一致的体验与视觉规范：
 * 1. 全屏透明窗口 + 同步淡入遮罩 + 顶部 26dp 圆角贴底抽屉 + 顶部拖拽把手下滑关闭；
 * 2. 权威通过 `AppWidgetManager.getAppWidgetInfo` 反查 Provider 类名识别槽位模板；
 * 3. 条目列表使用 `MaxHeightScrollView` 自适应高度（1 条紧贴 1 行，多条滚动）；
 * 4. 清晰分区展示「火车票专属主题（真车票版面）」与「通用氛围皮肤（带双色预览圆点）」。
 */
open class TimeWidgetConfigActivity : Activity() {

    private var appWidgetId: Int = AppWidgetManager.INVALID_APPWIDGET_ID
    private var slotTemplate: String = "journal"
    private var selectedEntryId: String = ""
    private var selectedSkinId: String = ""
    private var selectedFormat: String = ""
    private var selectedTargetDays: Int = 0
    /** 三态角落编辑按钮策略：`"follow"`（跟随系统）/ `"show"`（始终显示）/ `"hide"`（隐藏）。 */
    private var selectedConfigBtnMode: String = "follow"
    private var suppressTargetTextWatcher: Boolean = false

    private var enterAnimationPlayed = false
    private var isDismissing = false
    private var hasEligibleEntries = false
    private var backCallback: Any? = null

    private val entryRowViews = mutableListOf<Triple<String, View, ImageView>>()
    private val eligibleEntriesById = mutableMapOf<String, JSONObject>()
    private val templateChipViews = mutableListOf<Pair<String, TextView>>()
    private val trainSkinViews = mutableListOf<Pair<String, View>>()
    private val generalSkinViews = mutableListOf<Pair<String, View>>()
    private val formatViews = mutableListOf<Pair<String, TextView>>()
    private val targetDayViews = mutableListOf<Pair<Int, TextView>>()
    private val configBtnModeViews = mutableListOf<Pair<String, TextView>>()

    private val sheetEnterInterpolator = PathInterpolator(0.22f, 1.0f, 0.36f, 1.0f)
    private val sheetExitInterpolator = AccelerateInterpolator(1.35f)
    private val scrimInterpolator = DecelerateInterpolator(1.4f)

    companion object {
        const val EXTRA_TEMPLATE = "extra_time_template"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        disableOpenSystemTransition()
        WindowCompat.setDecorFitsSystemWindows(window, false)
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED)

        setContentView(R.layout.widget_time_config)
        applySystemBarInsets()
        setupDragToDismiss()
        registerBackHandler()

        findViewById<View>(R.id.time_config_scrim).setOnClickListener { dismissWithAnimation() }
        findViewById<View>(R.id.time_config_btn_cancel).setOnClickListener { dismissWithAnimation() }
        findViewById<View>(R.id.time_config_btn_save).setOnClickListener { saveAndFinish() }
        findViewById<View>(R.id.time_config_btn_open_studio)?.setOnClickListener {
            val targetId = selectedEntryId
            if (targetId.isEmpty()) return@setOnClickListener
            dismissWithAnimation {
                runCatching {
                    val uri = android.net.Uri.parse("poopedyet://time_studio?id=$targetId&widgetId=$appWidgetId")
                    val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                        setPackage(packageName)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    }
                    startActivity(intent)
                }
            }
        }

        if (!loadFromIntent(intent)) return
        renderContent()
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
        isDismissing = false
        setIntent(intent)
        if (loadFromIntent(intent)) {
            renderContent()
        }
    }

    private fun loadFromIntent(srcIntent: Intent?): Boolean {
        appWidgetId = srcIntent?.getIntExtra(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        if (appWidgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finishImmediately()
            return false
        }

        // 优先取用户已保存的合法 template（支持随时在 相恋/倒数/进度/票根 间自由切换），
        // 仅当尚未配置时才回落 AppWidgetManager 反查的 Provider 默认槽位。
        val providerClass = runCatching {
            AppWidgetManager.getInstance(this).getAppWidgetInfo(appWidgetId)?.provider?.className
        }.getOrNull()
        val existing = WidgetDataProvider.getTimeWidgetConfig(this, appWidgetId)
        val savedTemplate = existing?.optString("template", "").orEmpty()
        slotTemplate = if (savedTemplate in setOf("love", "journal", "milestone", "ticket")) {
            savedTemplate
        } else {
            TimeWidgetContract.templateFromProviderClass(providerClass)
                ?: srcIntent?.getStringExtra(EXTRA_TEMPLATE)
                ?: "journal"
        }

        selectedEntryId = existing?.optString("entryId", "").orEmpty()
        selectedSkinId = TimeWidgetContract.sanitizeSkin(
            slotTemplate,
            existing?.optString("skinId", ""),
            allowEmpty = true,
        )
        selectedFormat = if (TimeWidgetContract.supportsDisplayFormat(slotTemplate)) {
            existing?.optString("displayFormat", "").orEmpty()
        } else {
            ""
        }
        selectedTargetDays = if (TimeWidgetContract.supportsTargetDaysOverride(slotTemplate)) {
            (existing?.optInt("targetDays", 0) ?: 0).coerceIn(0, 365000)
        } else {
            0
        }
        val rawMode = existing?.optString("configBtnMode", "").orEmpty()
        selectedConfigBtnMode = when {
            rawMode in setOf("follow", "show", "hide") -> rawMode
            existing?.optBoolean("hideConfigBtn", false) == true -> "hide"
            else -> "follow"
        }
        return true
    }

    private fun entryHasPhoto(entryId: String): Boolean {
        val item = eligibleEntriesById[entryId] ?: return false
        val path = item.optString("bgLocalPath", "")
        return path.isNotEmpty() && java.io.File(path).exists()
    }

    private fun promptPickPhotoForEntry(entryId: String) {
        if (entryId.isEmpty()) return
        android.app.AlertDialog.Builder(this)
            .setTitle("尚未设置原图背景")
            .setMessage("该日子还未设置原图背景，需先在应用内挑选并裁剪 4×2 / 2×2 原图，桌面才会生效。")
            .setPositiveButton("去设置原图") { _, _ ->
                dismissWithAnimation {
                    runCatching {
                        val uri = android.net.Uri.parse(
                            "poopedyet://time_studio?id=$entryId&pickPhoto=1&widgetId=$appWidgetId",
                        )
                        val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                            setPackage(packageName)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                        }
                        startActivity(intent)
                    }
                }
            }
            .setNegativeButton("取消", null)
            .show()
    }

    private fun renderContent() {
        entryRowViews.clear()
        eligibleEntriesById.clear()
        templateChipViews.clear()
        trainSkinViews.clear()
        generalSkinViews.clear()
        formatViews.clear()
        targetDayViews.clear()
        configBtnModeViews.clear()

        val dp = resources.displayMetrics.density
        fun px(v: Int) = (v * dp).toInt()
        val ink = ContextCompat.getColor(this, R.color.widget_ink)
        val ink2 = ContextCompat.getColor(this, R.color.widget_ink_2)
        val ink3 = ContextCompat.getColor(this, R.color.widget_ink_3)

        findViewById<TextView>(R.id.tv_time_config_title).text =
            "配置${TimeWidgetContract.templateLabel(slotTemplate)}"
        findViewById<TextView>(R.id.tv_time_config_subtitle).text = when (slotTemplate) {
            "ticket" -> "选择见面记录，并搭配真火车票或撕口票根皮肤"
            "love" -> "选择重要日子，自定义外观与展示格式"
            "milestone" -> "选择重要日子或第N天目标，可独立设定目标天数"
            else -> "选择要倒数或正数的日子与氛围皮肤"
        }

        // 外层主体上限屏幕 66%，内嵌条目列表上限 176dp（1 条时紧贴 1 行，绝不空出一大片）
        findViewById<MaxHeightScrollView>(R.id.time_config_body_scroll).maxHeightPx =
            (resources.displayMetrics.heightPixels * 0.66f).toInt()
        findViewById<MaxHeightScrollView>(R.id.time_config_entry_scroll).maxHeightPx = px(176)

        // 0. 组件风格（类型）自由切换行：相恋 / 倒数 / 进度 / 票根
        val tplRow = findViewById<LinearLayout>(R.id.time_config_template_row)
        tplRow.removeAllViews()
        val tplOptions = listOf(
            "love" to "相恋",
            "journal" to "倒数",
            "milestone" to "进度",
            "ticket" to "票根",
        )
        for ((idx, pair) in tplOptions.withIndex()) {
            val (tid, tname) = pair
            val chip = TextView(this).apply {
                text = tname
                textSize = 12.5f
                gravity = Gravity.CENTER
                paint.isFakeBoldText = true
                setPadding(px(4), px(9), px(4), px(9))
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                    if (idx < tplOptions.lastIndex) marginEnd = px(6)
                }
                setOnClickListener {
                    if (slotTemplate == tid) return@setOnClickListener
                    slotTemplate = tid
                    selectedSkinId = TimeWidgetContract.sanitizeSkin(slotTemplate, selectedSkinId, allowEmpty = true)
                    if (!TimeWidgetContract.supportsDisplayFormat(slotTemplate)) {
                        selectedFormat = ""
                    }
                    if (!TimeWidgetContract.supportsTargetDaysOverride(slotTemplate)) {
                        selectedTargetDays = 0
                    }
                    renderContent()
                }
            }
            templateChipViews.add(tid to chip)
            tplRow.addView(chip)
        }

        // 1. 条目列表
        val entryList = findViewById<LinearLayout>(R.id.time_config_entry_list)
        entryList.removeAllViews()
        val snapshot = WidgetDataProvider.getSnapshot(this)
        val rawEntries = snapshot?.optJSONArray("timeEntries")
        val eligible = mutableListOf<JSONObject>()
        if (rawEntries != null) {
            for (i in 0 until rawEntries.length()) {
                val item = rawEntries.optJSONObject(i) ?: continue
                if (TimeWidgetContract.entryMatchesTemplate(item, slotTemplate)) {
                    eligible.add(item)
                }
            }
        }

        hasEligibleEntries = eligible.isNotEmpty()
        val saveBtn = findViewById<TextView>(R.id.time_config_btn_save)
        saveBtn.text = when {
            hasEligibleEntries -> "保存生效"
            isSystemPlacement() -> "先放到桌面"
            else -> "去时光手帐添加"
        }

        for (item in eligible) {
            val id = item.optString("id")
            if (id.isNotEmpty()) eligibleEntriesById[id] = item
        }

        if (eligible.isEmpty()) {
            selectedEntryId = ""
            entryList.addView(TextView(this).apply {
                text = TimeWidgetContract.emptyGuideForTemplate(slotTemplate)
                textSize = 13f
                setTextColor(ink3)
                setPadding(px(14), px(12), px(14), px(12))
                background = GradientDrawable().apply {
                    setColor(ContextCompat.getColor(this@TimeWidgetConfigActivity, R.color.widget_surface_2))
                    cornerRadius = px(14).toFloat()
                }
            })
        } else {
            if (selectedEntryId.isEmpty() || eligible.none { it.optString("id") == selectedEntryId }) {
                selectedEntryId = eligible.first().optString("id").orEmpty()
            }
            // 初始加载二次防呆：若原配置为 photo 但条目原图已删除或缺失，自动回退默认装扮
            if (selectedSkinId == "photo" && !entryHasPhoto(selectedEntryId)) {
                selectedSkinId = ""
            }
            for ((idx, item) in eligible.withIndex()) {
                val id = item.optString("id")
                val title = item.optString("title", "重要日子")
                val comp = item.optJSONObject("computed")
                val days = comp?.optInt("primaryDays", 0) ?: 0
                val dirLabel = comp?.optString("directionLabel", "") ?: ""
                val loc = item.optString("locationNote", "").trim()
                val sub = when {
                    slotTemplate == "ticket" && loc.isNotEmpty() -> "$loc · $dirLabel $days 天"
                    slotTemplate == "milestone" -> {
                        val td = item.optInt("targetDays", 0)
                        val suffix = if (td > 0) " · ${td}天目标" else " · 自动里程碑"
                        "基准 ${item.optString("anchorDate", "")}$suffix"
                    }
                    else -> "${item.optString("anchorDate", "")} · $dirLabel $days 天"
                }

                val row = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(px(14), px(11), px(14), px(11))
                    layoutParams = LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.WRAP_CONTENT,
                    ).apply { if (idx < eligible.lastIndex) bottomMargin = px(8) }
                    setOnClickListener {
                        selectedEntryId = id
                        if (selectedSkinId == "photo" && !entryHasPhoto(id)) {
                            selectedSkinId = ""
                            android.widget.Toast.makeText(
                                this@TimeWidgetConfigActivity,
                                "该日子未设置原图，已切回默认装扮",
                                android.widget.Toast.LENGTH_SHORT,
                            ).show()
                        }
                        refreshSelectionStyles()
                    }
                }
                val textCol = LinearLayout(this).apply {
                    orientation = LinearLayout.VERTICAL
                    layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                }
                textCol.addView(TextView(this).apply {
                    text = title
                    textSize = 14.5f
                    setTextColor(ink)
                    paint.isFakeBoldText = true
                    maxLines = 1
                })
                textCol.addView(TextView(this).apply {
                    text = sub
                    textSize = 11.5f
                    setTextColor(ink3)
                    setPadding(0, px(2), 0, 0)
                    maxLines = 1
                })
                val check = ImageView(this).apply {
                    setImageResource(R.drawable.ic_widget_check)
                    layoutParams = LinearLayout.LayoutParams(px(20), px(20)).apply { marginStart = px(10) }
                }
                row.addView(textCol)
                row.addView(check)
                entryRowViews.add(Triple(id, row, check))
                entryList.addView(row)
            }
        }

        // 2. 专属主题大卡片（按模板动态展示全量 17 款，2 列自适应网格）
        val trainSection = findViewById<View>(R.id.section_train_skins)
        val specialTitle = findViewById<TextView>(R.id.tv_section_special_skins)
        val trainRow = findViewById<LinearLayout>(R.id.time_config_train_skin_row)
        trainRow.removeAllViews()
        val specials: List<Triple<String, String, String>> = when (slotTemplate) {
            "love" -> listOf(
                Triple("love_letter", "情书邮戳", "航空信笺火漆"),
                Triple("love_vinyl", "黑胶情歌", "唱片与播放条"),
                Triple("love_constellation", "双星星图", "星盘星轨连线"),
                Triple("love_film", "胶片三帧", "35mm 复古胶卷"),
            )
            "journal" -> listOf(
                Triple("journal_calendar", "撕页日历", "金属双环 · 内嵌月历"),
                Triple("journal_polaroid", "拍立得", "相纸边框 · 可载照片"),
                Triple("journal_chalk", "黑板粉笔", "墨绿木框手写风"),
            )
            "milestone" -> listOf(
                Triple("milestone_odometer", "机械里程表", "翻页滚轮 · 百格灯阵"),
                Triple("milestone_sprout", "植物生长", "5 阶段开花成长"),
                Triple("milestone_summit", "登山海拔", "雪山步道与登顶旗"),
                Triple("milestone_stamps", "集章手帐册", "复古双环朱红圆章"),
            )
            "ticket" -> listOf(
                Triple("ticket_modern", "新式蓝票", "G520 高铁蓝"),
                Triple("ticket_vintage", "老式红票", "K520 复古红"),
                Triple("ticket_boarding", "登机牌", "CA520 航线码"),
                Triple("ticket_cinema", "电影票", "复古影院双框"),
                Triple("ticket_concert", "演唱会", "霓虹舞台与声波"),
                Triple("ticket_metro", "地铁卡", "城轨线路与芯片"),
            )
            else -> emptyList()
        }
        if (specials.isNotEmpty()) {
            trainSection.visibility = View.VISIBLE
            specialTitle.text = when (slotTemplate) {
                "love" -> "相恋时光专属主题（兼容 2×2 / 4×2 / 4×4）"
                "journal" -> "手帐倒数专属主题（兼容 2×2 / 4×2 / 4×4）"
                "milestone" -> "里程碑专属主题（兼容 2×2 / 4×2 / 4×4）"
                "ticket" -> "交通票根专属主题 · 车票与票根"
                else -> "专属主题（推荐）"
            }
            findViewById<TextView>(R.id.tv_section_general_skins).text =
                if (slotTemplate == "ticket") "或切换手帐撕口票根皮肤" else "或切换通用氛围皮肤"
            for ((rIdx, rowItems) in specials.chunked(2).withIndex()) {
                val gridRow = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    if (rIdx > 0) setPadding(0, px(7), 0, 0)
                }
                for ((cIdx, sp) in rowItems.withIndex()) {
                    val (sid, sname, sdesc) = sp
                    val card = LinearLayout(this).apply {
                        orientation = LinearLayout.VERTICAL
                        setPadding(px(10), px(9), px(10), px(9))
                        layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                            if (cIdx == 0) marginEnd = px(6)
                        }
                        setOnClickListener {
                            selectedSkinId = sid
                            refreshSelectionStyles()
                        }
                    }
                    val top = LinearLayout(this).apply {
                        orientation = LinearLayout.HORIZONTAL
                        gravity = Gravity.CENTER_VERTICAL
                    }
                    val (c1, c2) = TimeWidgetContract.skinPreviewColors(sid)
                    top.addView(View(this).apply {
                        layoutParams = LinearLayout.LayoutParams(px(14), px(14)).apply { marginEnd = px(6) }
                        background = GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(c1, c2)).apply {
                            shape = GradientDrawable.OVAL
                            setStroke(px(1), Color.argb(36, 0, 0, 0))
                        }
                    })
                    top.addView(TextView(this).apply {
                        text = sname
                        textSize = 12.5f
                        setTextColor(ink)
                        paint.isFakeBoldText = true
                        maxLines = 1
                    })
                    card.addView(top)
                    card.addView(TextView(this).apply {
                        text = sdesc
                        textSize = 10f
                        setTextColor(ink3)
                        setPadding(0, px(3), 0, 0)
                        maxLines = 1
                    })
                    trainSkinViews.add(sid to card)
                    gridRow.addView(card)
                }
                // 奇数末行补透明权重占位视图，防止单张卡片被拉成通栏变形
                if (rowItems.size < 2) {
                    gridRow.addView(View(this).apply {
                        layoutParams = LinearLayout.LayoutParams(0, 1, 1f)
                    })
                }
                trainRow.addView(gridRow)
            }
        } else {
            trainSection.visibility = View.GONE
            findViewById<TextView>(R.id.tv_section_general_skins).text = "氛围皮肤"
        }

        // 3. 通用氛围皮肤（首行「跟随事件默认装扮」 + 下方宽松 4 列双色圆点网格）
        val generalContainer = findViewById<LinearLayout>(R.id.time_config_general_skin_container)
        generalContainer.removeAllViews()

        val followRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(12), px(9), px(12), px(9))
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { bottomMargin = px(8) }
            setOnClickListener {
                selectedSkinId = ""
                refreshSelectionStyles()
            }
        }
        followRow.addView(TextView(this).apply {
            text = "跟随事件默认装扮"
            textSize = 12.5f
            paint.isFakeBoldText = true
            setTextColor(ink)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        })
        followRow.addView(TextView(this).apply {
            text = "随装扮台自动同步"
            textSize = 11f
            setTextColor(ink3)
        })
        generalSkinViews.add("" to followRow)
        generalContainer.addView(followRow)

        // 通用皮肤按设备 API 过滤动态取色（Android 12+ 才支持 material_you）
        val availableGeneralSkins = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            TimeWidgetContract.generalSkins
        } else {
            TimeWidgetContract.generalSkins.filterNot { it == "material_you" }
        }
        val generalRows = availableGeneralSkins.chunked(4)
        for ((rIdx, items) in generalRows.withIndex()) {
            val rowLayout = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                if (rIdx > 0) setPadding(0, px(7), 0, 0)
            }
            for ((cIdx, sid) in items.withIndex()) {
                val chip = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER
                    setPadding(px(4), px(8), px(4), px(8))
                    layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                        if (cIdx < 3) marginEnd = px(6)
                    }
                    setOnClickListener {
                        if (sid == "photo" && !entryHasPhoto(selectedEntryId)) {
                            promptPickPhotoForEntry(selectedEntryId)
                            return@setOnClickListener
                        }
                        selectedSkinId = sid
                        refreshSelectionStyles()
                    }
                }
                val (c1, c2) = TimeWidgetContract.skinPreviewColors(sid)
                chip.addView(View(this).apply {
                    layoutParams = LinearLayout.LayoutParams(px(11), px(11)).apply { marginEnd = px(4) }
                    background = GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(c1, c2)).apply {
                        shape = GradientDrawable.OVAL
                        setStroke(px(1), Color.argb(38, 0, 0, 0))
                    }
                })
                chip.addView(TextView(this).apply {
                    text = TimeWidgetContract.skinDisplayName(sid).removePrefix("经典").removePrefix("玫瑰").removePrefix("通透")
                        .let { short ->
                            when (sid) {
                                "follow_app" -> "跟随"
                                "paper" -> "暖纸"
                                "rose" -> "晚霞"
                                "matcha" -> "抹茶"
                                "starry" -> "星夜"
                                "glass" -> "磨砂"
                                "material_you" -> "动态"
                                "photo" -> "原图"
                                else -> short
                            }
                        }
                    textSize = 11.5f
                    paint.isFakeBoldText = true
                    setTextColor(ink2)
                    maxLines = 1
                })
                generalSkinViews.add(sid to chip)
                rowLayout.addView(chip)
            }
            for (k in 0 until (4 - items.size)) {
                rowLayout.addView(View(this).apply {
                    layoutParams = LinearLayout.LayoutParams(0, 1, 1f).apply {
                        if (k < 4 - items.size - 1) marginEnd = px(6)
                    }
                })
            }
            generalContainer.addView(rowLayout)
        }

        // 追加「节日与季节限定」4 列芯片行，纳入 generalSkinViews 复用统一选中态与保存链路
        if (TimeSkins.seasonalSkins.isNotEmpty()) {
            generalContainer.addView(TextView(this).apply {
                text = "节日与季节限定"
                textSize = 11.5f
                paint.isFakeBoldText = true
                setTextColor(ink3)
                setPadding(0, px(12), 0, px(7))
            })
            val seasonRows = TimeSkins.seasonalSkins.chunked(4)
            for ((rIdx, items) in seasonRows.withIndex()) {
                val seasonRow = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    if (rIdx > 0) setPadding(0, px(7), 0, 0)
                }
                for ((cIdx, sid) in items.withIndex()) {
                    val chip = LinearLayout(this).apply {
                        orientation = LinearLayout.HORIZONTAL
                        gravity = Gravity.CENTER
                        setPadding(px(4), px(8), px(4), px(8))
                        layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                            if (cIdx < 3) marginEnd = px(6)
                        }
                        setOnClickListener {
                            selectedSkinId = sid
                            refreshSelectionStyles()
                        }
                    }
                    val (c1, c2) = TimeWidgetContract.skinPreviewColors(sid)
                    chip.addView(View(this).apply {
                        layoutParams = LinearLayout.LayoutParams(px(11), px(11)).apply { marginEnd = px(4) }
                        background = GradientDrawable(GradientDrawable.Orientation.TL_BR, intArrayOf(c1, c2)).apply {
                            shape = GradientDrawable.OVAL
                            setStroke(px(1), Color.argb(38, 0, 0, 0))
                        }
                    })
                    chip.addView(TextView(this).apply {
                        text = when (sid) {
                            "season_spring_festival" -> "春节"
                            "season_mid_autumn" -> "中秋"
                            "season_christmas" -> "圣诞"
                            "season_sakura" -> "樱花"
                            else -> TimeWidgetContract.skinDisplayName(sid)
                        }
                        textSize = 11.5f
                        paint.isFakeBoldText = true
                        setTextColor(ink2)
                        maxLines = 1
                    })
                    generalSkinViews.add(sid to chip)
                    seasonRow.addView(chip)
                }
                for (k in 0 until (4 - items.size)) {
                    seasonRow.addView(View(this).apply {
                        layoutParams = LinearLayout.LayoutParams(0, 1, 1f).apply {
                            if (k < 4 - items.size - 1) marginEnd = px(6)
                        }
                    })
                }
                generalContainer.addView(seasonRow)
            }
        }

        // 4. 展示格式（仅 love / journal 槽位显现）
        val fmtSection = findViewById<View>(R.id.section_display_format)
        val fmtRow = findViewById<LinearLayout>(R.id.time_config_format_row)
        fmtRow.removeAllViews()
        if (TimeWidgetContract.supportsDisplayFormat(slotTemplate)) {
            fmtSection.visibility = View.VISIBLE
            val formats = listOf(
                "" to "跟随事件",
                "days" to "纯天数",
                "ymd" to "年·月·天",
                "dh" to "天+小时",
            )
            for ((idx, pair) in formats.withIndex()) {
                val (fid, fname) = pair
                val chip = TextView(this).apply {
                    text = fname
                    textSize = 11.5f
                    gravity = Gravity.CENTER
                    paint.isFakeBoldText = true
                    setPadding(px(4), px(8), px(4), px(8))
                    layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                        if (idx < formats.lastIndex) marginEnd = px(6)
                    }
                    setOnClickListener {
                        selectedFormat = fid
                        refreshSelectionStyles()
                    }
                }
                formatViews.add(fid to chip)
                fmtRow.addView(chip)
            }
        } else {
            fmtSection.visibility = View.GONE
        }

        // 5. 目标天数独立覆写（仅 milestone 槽位显现，支持 2 行 3 列预设芯片 + 自定义数字输入框）
        val targetSection = findViewById<View>(R.id.section_target_days)
        val targetContainer = findViewById<LinearLayout>(R.id.time_config_target_days_container)
        val targetInput = findViewById<EditText>(R.id.et_time_config_target_days)
        targetContainer.removeAllViews()
        if (TimeWidgetContract.supportsTargetDaysOverride(slotTemplate)) {
            targetSection.visibility = View.VISIBLE
            val presets = listOf(
                0 to "跟随默认",
                520 to "520天",
                1000 to "1000天",
                1314 to "1314天",
                10000 to "10000天",
                30000 to "30000天",
            )
            for ((rIdx, rowItems) in presets.chunked(3).withIndex()) {
                val rowLayout = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    if (rIdx > 0) setPadding(0, px(7), 0, 0)
                }
                for ((cIdx, pair) in rowItems.withIndex()) {
                    val (valDays, label) = pair
                    val chip = TextView(this).apply {
                        text = label
                        textSize = 11.5f
                        gravity = Gravity.CENTER
                        paint.isFakeBoldText = true
                        setPadding(px(4), px(8), px(4), px(8))
                        layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                            if (cIdx < rowItems.lastIndex) marginEnd = px(6)
                        }
                        setOnClickListener {
                            selectedTargetDays = valDays
                            suppressTargetTextWatcher = true
                            targetInput.setText(if (valDays > 0) valDays.toString() else "")
                            targetInput.setSelection(targetInput.text.length)
                            suppressTargetTextWatcher = false
                            refreshSelectionStyles()
                        }
                    }
                    targetDayViews.add(valDays to chip)
                    rowLayout.addView(chip)
                }
                targetContainer.addView(rowLayout)
            }
            suppressTargetTextWatcher = true
            targetInput.setText(if (selectedTargetDays > 0) selectedTargetDays.toString() else "")
            suppressTargetTextWatcher = false
            // 仅绑定一次 TextWatcher，防止重绘时重复注册
            if (targetInput.tag != true) {
                targetInput.tag = true
                targetInput.addTextChangedListener(object : TextWatcher {
                    override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) = Unit
                    override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) = Unit
                    override fun afterTextChanged(s: Editable?) {
                        if (suppressTargetTextWatcher) return
                        val parsed = s?.toString()?.trim()?.toIntOrNull() ?: 0
                        selectedTargetDays = parsed.coerceIn(0, 365000)
                        refreshSelectionStyles()
                    }
                })
            }
        } else {
            targetSection.visibility = View.GONE
        }

        // 6. 角落设置按钮（三点入口）三态策略：跟随系统 / 始终显示 / 隐藏
        val globalShow = snapshot?.optBoolean("showWidgetConfigButton", true) ?: true
        findViewById<TextView>(R.id.tv_config_btn_mode_hint).text =
            "当前系统默认：${if (globalShow) "显示" else "隐藏"} · 隐藏后可长按小组件编辑"
        val modeRow = findViewById<LinearLayout>(R.id.time_config_btn_mode_row)
        modeRow.removeAllViews()
        val modeOptions = listOf(
            "follow" to "跟随系统",
            "show" to "始终显示",
            "hide" to "隐藏",
        )
        for ((idx, pair) in modeOptions.withIndex()) {
            val (mid, mlabel) = pair
            val chip = TextView(this).apply {
                text = mlabel
                textSize = 12f
                gravity = Gravity.CENTER
                paint.isFakeBoldText = true
                setPadding(px(4), px(8), px(4), px(8))
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                    if (idx < modeOptions.lastIndex) marginEnd = px(6)
                }
                setOnClickListener {
                    selectedConfigBtnMode = mid
                    refreshSelectionStyles()
                }
            }
            configBtnModeViews.add(mid to chip)
            modeRow.addView(chip)
        }

        refreshSelectionStyles()
    }

    private fun refreshSelectionStyles() {
        val dp = resources.displayMetrics.density
        fun px(v: Int) = (v * dp).toInt()
        val surface2 = ContextCompat.getColor(this, R.color.widget_surface_2)
        val line = ContextCompat.getColor(this, R.color.widget_line)
        val brandFill = ContextCompat.getColor(this, R.color.widget_brand_fill)
        val brandSoft = ContextCompat.getColor(this, R.color.widget_brand_soft)
        val brandInk = ContextCompat.getColor(this, R.color.widget_brand_ink)
        val onBrand = ContextCompat.getColor(this, R.color.widget_on_brand)
        val ink = ContextCompat.getColor(this, R.color.widget_ink)

        for ((tid, chip) in templateChipViews) {
            val active = tid == slotTemplate
            chip.setTextColor(if (active) onBrand else ink)
            chip.background = GradientDrawable().apply {
                setColor(if (active) brandFill else surface2)
                cornerRadius = px(12).toFloat()
                if (!active) setStroke(px(1), line)
            }
        }

        for ((id, row, check) in entryRowViews) {
            val active = id == selectedEntryId
            row.setBackgroundResource(if (active) R.drawable.bg_member_row_selected else R.drawable.bg_member_row)
            check.visibility = if (active) View.VISIBLE else View.INVISIBLE
        }
        // 仅当选中了有效条目时展示直达装扮台入口
        findViewById<View>(R.id.time_config_btn_open_studio)?.visibility =
            if (hasEligibleEntries && selectedEntryId.isNotEmpty()) View.VISIBLE else View.GONE

        for ((sid, card) in trainSkinViews) {
            val active = sid == selectedSkinId
            card.background = GradientDrawable().apply {
                setColor(if (active) brandSoft else surface2)
                cornerRadius = px(14).toFloat()
                setStroke(px(if (active) 2 else 1), if (active) brandFill else line)
            }
            if (card is ViewGroup && card.childCount > 0) {
                val topRow = card.getChildAt(0) as? ViewGroup
                if (topRow != null) {
                    for (i in 0 until topRow.childCount) {
                        val tv = topRow.getChildAt(i) as? TextView ?: continue
                        tv.setTextColor(if (active) brandInk else ink)
                    }
                }
            }
        }

        val hasPhotoForSelected = entryHasPhoto(selectedEntryId)
        for ((sid, chip) in generalSkinViews) {
            val active = sid == selectedSkinId
            val isMissingPhoto = sid == "photo" && !hasPhotoForSelected
            chip.alpha = if (isMissingPhoto) 0.62f else 1.0f
            chip.background = GradientDrawable().apply {
                setColor(if (active) brandSoft else surface2)
                cornerRadius = px(12).toFloat()
                setStroke(px(if (active) 2 else 1), if (active) brandFill else line)
            }
            if (chip is ViewGroup) {
                for (i in 0 until chip.childCount) {
                    val child = chip.getChildAt(i)
                    if (child is TextView && i == chip.childCount - 1 && sid.isNotEmpty()) {
                        if (sid == "photo") {
                            child.text = if (hasPhotoForSelected) "原图" else "原图(未设)"
                        }
                        child.setTextColor(if (active) brandInk else ink)
                    } else if (child is TextView && i == 0 && sid.isEmpty()) {
                        child.setTextColor(if (active) brandInk else ink)
                    }
                }
            }
        }

        for ((fid, chip) in formatViews) {
            val active = fid == selectedFormat
            chip.setTextColor(if (active) onBrand else ink)
            chip.background = GradientDrawable().apply {
                setColor(if (active) brandFill else surface2)
                cornerRadius = px(99).toFloat()
                if (!active) setStroke(px(1), line)
            }
        }

        for ((valDays, chip) in targetDayViews) {
            val active = valDays == selectedTargetDays
            chip.setTextColor(if (active) onBrand else ink)
            chip.background = GradientDrawable().apply {
                setColor(if (active) brandFill else surface2)
                cornerRadius = px(99).toFloat()
                if (!active) setStroke(px(1), line)
            }
        }

        // 同步角落三点编辑按钮三态芯片选中样式
        for ((mid, chip) in configBtnModeViews) {
            val active = mid == selectedConfigBtnMode
            chip.setTextColor(if (active) onBrand else ink)
            chip.background = GradientDrawable().apply {
                setColor(if (active) brandFill else surface2)
                cornerRadius = px(99).toFloat()
                if (!active) setStroke(px(1), line)
            }
        }
    }

    /** 是否由系统「添加小组件」流程拉起（区别于桌面点击已放置组件触发的重配置浮层）。 */
    private fun isSystemPlacement(): Boolean =
        intent?.action == AppWidgetManager.ACTION_APPWIDGET_CONFIGURE

    private fun saveAndFinish() {
        if (!hasEligibleEntries) {
            if (isSystemPlacement()) {
                // 系统「添加小组件」流程：没有可用条目也必须返回 RESULT_OK，
                // 否则系统会判定配置取消，组件永远放不上桌面。先以空态落地，
                // 之后点击组件即可进入时光手帐创建条目，再回来换绑。
                setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId))
                WidgetDataProvider.setTimeWidgetConfig(
                    this,
                    appWidgetId,
                    JSONObject().apply {
                        put("entryId", "")
                        put("template", slotTemplate)
                        if (selectedConfigBtnMode != "follow") put("configBtnMode", selectedConfigBtnMode)
                    },
                )
                android.widget.Toast.makeText(
                    this,
                    "已放到桌面，点击组件可去时光手帐添加条目",
                    android.widget.Toast.LENGTH_LONG,
                ).show()
                dismissWithAnimation { WidgetDataProvider.triggerUpdateWidget(this, appWidgetId) }
                return
            }
            dismissWithAnimation {
                runCatching {
                    val intent = Intent(Intent.ACTION_VIEW, android.net.Uri.parse("poopedyet://time_journal")).apply {
                        setPackage(packageName)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    }
                    startActivity(intent)
                }
            }
            return
        }
        var safeSkin = TimeWidgetContract.sanitizeSkin(slotTemplate, selectedSkinId, allowEmpty = true)
        // 保存前二次防呆：避免原图被删除时仍将 photo 写入桌面实例配置
        if (safeSkin == "photo" && !entryHasPhoto(selectedEntryId)) {
            safeSkin = ""
            android.widget.Toast.makeText(
                this,
                "该日子尚未设置原图，已自动切回默认装扮",
                android.widget.Toast.LENGTH_SHORT,
            ).show()
        }
        val cfg = JSONObject().apply {
            put("entryId", selectedEntryId)
            put("template", slotTemplate)
            if (safeSkin.isNotEmpty()) put("skinId", safeSkin)
            if (TimeWidgetContract.supportsDisplayFormat(slotTemplate) && selectedFormat.isNotEmpty()) {
                put("displayFormat", selectedFormat)
            }
            if (TimeWidgetContract.supportsTargetDaysOverride(slotTemplate) && selectedTargetDays > 0) {
                put("targetDays", selectedTargetDays)
            }
            if (selectedConfigBtnMode != "follow") {
                put("configBtnMode", selectedConfigBtnMode)
            }
        }
        WidgetDataProvider.setTimeWidgetConfig(this, appWidgetId, cfg)
        setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId))
        dismissWithAnimation {
            WidgetDataProvider.triggerUpdateWidget(this, appWidgetId)
        }
    }

    // ─────────────────── 与 WidgetConfigActivity 同源的贴底抽屉动效 ───────────────────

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

    private fun applySystemBarInsets() {
        val root = findViewById<View>(R.id.time_config_root) ?: return
        val card = findViewById<View>(R.id.time_config_card) ?: return
        val basePaddingBottom = card.paddingBottom

        val applyBottom: (Int) -> Unit = { navBottom ->
            val targetBottom = basePaddingBottom + navBottom
            if (card.paddingBottom != targetBottom) {
                card.setPadding(card.paddingLeft, card.paddingTop, card.paddingRight, targetBottom)
            }
        }

        ViewCompat.getRootWindowInsets(root)?.let {
            applyBottom(it.getInsets(WindowInsetsCompat.Type.systemBars()).bottom)
        }
        ViewCompat.setOnApplyWindowInsetsListener(root) { _, insets ->
            applyBottom(insets.getInsets(WindowInsetsCompat.Type.systemBars()).bottom)
            insets
        }
        ViewCompat.requestApplyInsets(root)
    }

    private fun prepareAndPlayEnterAnimation() {
        if (enterAnimationPlayed) return
        val card = findViewById<View>(R.id.time_config_card) ?: return
        val scrim = findViewById<View>(R.id.time_config_scrim) ?: return

        scrim.alpha = 0f
        card.visibility = View.INVISIBLE
        card.viewTreeObserver.addOnPreDrawListener(object : ViewTreeObserver.OnPreDrawListener {
            override fun onPreDraw(): Boolean {
                if (!card.viewTreeObserver.isAlive) return true
                card.viewTreeObserver.removeOnPreDrawListener(this)
                if (enterAnimationPlayed || isFinishing || isDestroyed) return true
                enterAnimationPlayed = true

                val sheetHeight = card.height.toFloat()
                    .coerceAtLeast(280f * resources.displayMetrics.density)
                card.translationY = sheetHeight
                card.visibility = View.VISIBLE

                scrim.animate().alpha(1f).setDuration(240L).setInterpolator(scrimInterpolator).start()
                card.animate().translationY(0f).setDuration(300L).setInterpolator(sheetEnterInterpolator).start()
                return false
            }
        })
    }

    private fun dismissWithAnimation(onAfterDismiss: (() -> Unit)? = null) {
        if (isDismissing || isFinishing || isDestroyed) return
        isDismissing = true
        val card = findViewById<View>(R.id.time_config_card)
        val scrim = findViewById<View>(R.id.time_config_scrim)
        if (card == null || scrim == null) {
            onAfterDismiss?.invoke()
            finishImmediately()
            return
        }

        val targetY = card.height.toFloat()
            .coerceAtLeast(280f * resources.displayMetrics.density)
        scrim.animate().cancel()
        card.animate().cancel()
        scrim.animate().alpha(0f).setDuration(190L).setInterpolator(scrimInterpolator).start()
        card.animate()
            .translationY(targetY)
            .setDuration(210L)
            .setInterpolator(sheetExitInterpolator)
            .setListener(object : AnimatorListenerAdapter() {
                override fun onAnimationEnd(animation: Animator) {
                    onAfterDismiss?.invoke()
                    finishImmediately()
                }
            })
            .start()
    }

    private fun setupDragToDismiss() {
        val dragArea = findViewById<View>(R.id.time_config_drag_area) ?: return
        val card = findViewById<View>(R.id.time_config_card) ?: return
        val scrim = findViewById<View>(R.id.time_config_scrim) ?: return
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
                            scrim.animate().alpha(1f).setDuration(200L).setInterpolator(scrimInterpolator).start()
                            card.animate().translationY(0f).setDuration(220L).setInterpolator(sheetEnterInterpolator).start()
                        }
                    }
                    dragging = false
                    true
                }
                else -> false
            }
        }
    }
}
