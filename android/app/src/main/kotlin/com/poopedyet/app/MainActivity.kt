package com.poopedyet.app

import android.app.PendingIntent
import android.app.StatusBarManager
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.service.quicksettings.TileService
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import com.poopedyet.app.service.PoopLiveService
import com.poopedyet.app.service.PoopTileService
import com.poopedyet.app.widget.LargeWidgetProvider
import com.poopedyet.app.widget.MediumWidgetProvider
import com.poopedyet.app.widget.SmallWidgetProvider
import com.poopedyet.app.widget.WidgetActionRunner
import com.poopedyet.app.widget.WidgetChannelHandler
import com.poopedyet.app.widget.WidgetDataProvider
import com.poopedyet.app.widget.WidgetPinReceiver
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 屙了么 · Android 主宿主 Activity。
 *
 * APK 安装跳转、备份文件分享/选取与通知权限管理已分别拆至
 * [ApkInstallHelper]、[BackupChannelHandler] 与 [NotificationPermissionHelper]。
 */
class MainActivity : FlutterActivity() {

    private val widgetChannelName = "com.poopedyet.app/widget"
    private val backupChannelName = "com.poopedyet.app/backup"
    private var methodChannel: MethodChannel? = null
    private var backupChannel: MethodChannel? = null
    private var pendingDeepLink: String? = null
    private var dartReady = false
    private var startupPermChecked = false

    private val notificationHelperDelegate = lazy { NotificationPermissionHelper(this) }
    private val notificationHelper by notificationHelperDelegate
    private val backupHandlerDelegate = lazy { BackupChannelHandler(this) }
    private val backupHandler by backupHandlerDelegate

    /** 监听通知栏/小组件后台引擎写库广播，以及系统一键添加小组件成功回执广播。 */
    private val widgetDataChangedReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (!dartReady || intent == null) return
            when (intent.action) {
                WidgetActionRunner.ACTION_WIDGET_DATA_CHANGED -> {
                    methodChannel?.invokeMethod("onDeepLink", "poopedyet://sync")
                }
                WidgetPinReceiver.ACTION_WIDGET_PINNED -> {
                    methodChannel?.invokeMethod(
                        "onWidgetPinned",
                        mapOf(
                            "widgetId" to intent.getIntExtra(
                                AppWidgetManager.EXTRA_APPWIDGET_ID,
                                AppWidgetManager.INVALID_APPWIDGET_ID,
                            ),
                            "type" to (intent.getStringExtra(WidgetPinReceiver.EXTRA_WIDGET_TYPE) ?: ""),
                        ),
                    )
                }
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        super.onCreate(savedInstanceState)
        // 防止通过安装包「打开」或外部入口启动后再点击桌面图标时叠出第二个 MainActivity
        if (!isTaskRoot &&
            intent?.hasCategory(Intent.CATEGORY_LAUNCHER) == true &&
            intent?.action == Intent.ACTION_MAIN
        ) {
            finish()
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // 首帧就绪立即撤下系统纯色启动底，无缝进入主页
            splashScreen.setOnExitAnimationListener { splashScreenView ->
                splashScreenView.remove()
            }
        }
        PoopLiveService.createNotificationChannel(this)
        handleIntent(intent)
        ContextCompat.registerReceiver(
            this,
            widgetDataChangedReceiver,
            IntentFilter().apply {
                addAction(WidgetActionRunner.ACTION_WIDGET_DATA_CHANGED)
                addAction(WidgetPinReceiver.ACTION_WIDGET_PINNED)
            },
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
    }

    override fun onDestroy() {
        runCatching { unregisterReceiver(widgetDataChangedReceiver) }
        if (backupHandlerDelegate.isInitialized()) {
            backupHandler.clearPending()
        }
        if (notificationHelperDelegate.isInitialized()) {
            notificationHelper.clearPending()
        }
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        backupChannel?.setMethodCallHandler(null)
        backupChannel = null
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        notificationHelper.onRequestPermissionsResult(requestCode, grantResults)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        backupHandler.onActivityResult(requestCode, resultCode, data)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    private fun handleIntent(intent: Intent?) {
        // 长按控制中心快捷磁贴：直达应用内「新建记录（开屙）」界面
        if (intent?.action == TileService.ACTION_QS_TILE_PREFERENCES) {
            pushDeepLink("poopedyet://action/create_new")
            return
        }
        val uri: Uri? = intent?.data
        if (uri != null && uri.scheme == "poopedyet") {
            pushDeepLink(uri.toString())
        }
    }

    /** 采用拉取式握手投递 Deep Link，避免冷启动 Dart 尚未挂上 handler 时丢消息。 */
    private fun pushDeepLink(link: String) {
        val channel = methodChannel
        if (channel != null && dartReady) {
            channel.invokeMethod("onDeepLink", link)
        } else {
            pendingDeepLink = link
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        dartReady = false

        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, widgetChannelName)
        methodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getPendingDeepLink" -> {
                    dartReady = true
                    if (!startupPermChecked) {
                        startupPermChecked = true
                        // 仅在 Flutter 退出启动页并挂载主页后温和延迟申请通知权限，避免首次冷启动抢跑打断启动页
                        window.decorView.postDelayed({
                            if (!isFinishing && !isDestroyed) {
                                notificationHelper.checkAndRequestOnStartup()
                            }
                        }, 350L)
                    }
                    val link = pendingDeepLink
                    pendingDeepLink = null
                    result.success(link)
                }
                "requestPinWidget" -> {
                    val type = call.argument<String>("type") ?: "small"
                    val manufacturer = Build.MANUFACTURER.orEmpty()
                    val launcherPackage = runCatching {
                        val homeIntent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
                        packageManager.resolveActivity(homeIntent, PackageManager.MATCH_DEFAULT_ONLY)
                            ?.activityInfo
                            ?.packageName
                            .orEmpty()
                    }.getOrDefault("")
                    val lowerTag = "${manufacturer.lowercase()} ${launcherPackage.lowercase()}"
                    // vivo OriginOS 限制未接入原子组件开放平台的应用直接 pin，与「桌面快捷方式」权限无关
                    val isVivoOriginOs = listOf("vivo", "iqoo", "bbk").any { lowerTag.contains(it) }
                    val mayNeedShortcutPermission = listOf(
                        "xiaomi", "redmi", "poco", "miui",
                        "oppo", "oneplus", "realme", "heytap",
                        "huawei", "honor", "meizu",
                    ).any { lowerTag.contains(it) }

                    fun pinResult(supported: Boolean, requested: Boolean) = mapOf(
                        "supported" to supported,
                        "requested" to requested,
                        "manufacturer" to manufacturer,
                        "launcherPackage" to launcherPackage,
                        "isVivoOriginOs" to isVivoOriginOs,
                        "mayNeedShortcutPermission" to mayNeedShortcutPermission,
                    )

                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                        result.success(pinResult(supported = false, requested = false))
                    } else {
                        try {
                            val manager = AppWidgetManager.getInstance(this)
                            if (!manager.isRequestPinAppWidgetSupported) {
                                result.success(pinResult(supported = false, requested = false))
                            } else {
                                val provider = when (type) {
                                    "medium" -> ComponentName(this, MediumWidgetProvider::class.java)
                                    "large" -> ComponentName(this, LargeWidgetProvider::class.java)
                                    else -> ComponentName(this, SmallWidgetProvider::class.java)
                                }
                                // Android 14+ 要求与 FLAG_MUTABLE 搭配的 PendingIntent 必须是显式 Intent，
                                // 否则直接抛 IllegalArgumentException；FLAG_MUTABLE 用于接收系统回填的 EXTRA_APPWIDGET_ID。
                                val callbackIntent = Intent(this, WidgetPinReceiver::class.java).apply {
                                    `package` = packageName
                                    action = WidgetPinReceiver.ACTION_SYSTEM_PIN_SUCCESS
                                    putExtra(WidgetPinReceiver.EXTRA_WIDGET_TYPE, type)
                                }
                                val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                                } else {
                                    PendingIntent.FLAG_UPDATE_CURRENT
                                }
                                val requestCode = when (type) {
                                    "medium" -> 2002
                                    "large" -> 2003
                                    else -> 2001
                                }
                                val successCallback = PendingIntent.getBroadcast(
                                    this,
                                    requestCode,
                                    callbackIntent,
                                    piFlags,
                                )
                                // extras 传 null，避免定制 ROM 的 ConfirmActivity 解析手构 RemoteViews Parcelable 失败；
                                // 预览直接交由 XML 中声明的 android:previewLayout 与 android:previewImage 提供。
                                val requested = manager.requestPinAppWidget(provider, null, successCallback)
                                result.success(pinResult(supported = true, requested = requested))
                            }
                        } catch (_: Exception) {
                            result.success(pinResult(supported = false, requested = false))
                        }
                    }
                }
                "goToHomeScreen" -> {
                    val opened = runCatching {
                        startActivity(
                            Intent(Intent.ACTION_MAIN).apply {
                                addCategory(Intent.CATEGORY_HOME)
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            },
                        )
                        true
                    }.getOrDefault(false)
                    result.success(opened)
                }
                "openAppDetailsSettings" -> {
                    val opened = runCatching {
                        startActivity(
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.fromParts("package", packageName, null),
                            ).apply {
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            },
                        )
                        true
                    }.getOrDefault(false)
                    result.success(opened)
                }
                "requestNotificationPermission" -> notificationHelper.requestInteractive(result)
                "stopLiveIsland" -> {
                    PoopLiveService.stop(this)
                    result.success(true)
                }
                "setLiveNotificationStyle" -> {
                    val style = call.argument<String>("style") ?: WidgetDataProvider.STYLE_MESSAGING
                    WidgetDataProvider.setLiveNotificationStyle(this, style)
                    result.success(true)
                }
                "isNotificationEnabled" -> {
                    result.success(NotificationManagerCompat.from(this).areNotificationsEnabled())
                }
                "openNotificationSettings" -> notificationHelper.openNotificationSettings(result)
                "getDeviceAbi" -> result.success(ApkInstallHelper.getDeviceAbi())
                "openUrl" -> {
                    val urlStr = call.argument<String>("url")?.trim()
                    if (!urlStr.isNullOrBlank()) {
                        try {
                            val uri = Uri.parse(urlStr)
                            val scheme = uri.scheme?.lowercase()
                            if (scheme != "http" && scheme != "https") {
                                result.error("INVALID_SCHEME", "仅允许打开 http 或 https 链接", null)
                                return@setMethodCallHandler
                            }
                            startActivity(Intent(Intent.ACTION_VIEW, uri).apply {
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            })
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OPEN_URL_FAILED", "无法唤起浏览器打开链接: ${e.message}", null)
                        }
                    } else {
                        result.error("INVALID_ARG", "url is null or empty", null)
                    }
                }
                "canInstallApk" -> result.success(ApkInstallHelper.canInstallApk(this))
                "installApk" -> ApkInstallHelper.installApk(this, call.argument<String>("filePath"), result)
                "openInstallPermissionSettings" -> ApkInstallHelper.openInstallPermissionSettings(this, result)
                "requestAddQuickSettingsTile" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                        result.success("unsupported")
                    } else {
                        val sbm = getSystemService(StatusBarManager::class.java)
                        if (sbm == null) {
                            result.success("error")
                        } else {
                            var replied = false
                            sbm.requestAddTileService(
                                ComponentName(this, PoopTileService::class.java),
                                getString(R.string.qs_tile_label),
                                Icon.createWithResource(this, R.drawable.ic_live_notification),
                                ContextCompat.getMainExecutor(this),
                            ) { code ->
                                if (replied || isFinishing || isDestroyed) return@requestAddTileService
                                replied = true
                                val status = when (code) {
                                    StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED -> "added"
                                    StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED -> "already_added"
                                    StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_NOT_ADDED -> "dismissed"
                                    else -> "error"
                                }
                                runCatching { result.success(status) }
                            }
                        }
                    }
                }
                else -> {
                    if (WidgetChannelHandler.handle(context, call, result)) {
                        return@setMethodCallHandler
                    }
                    result.notImplemented()
                }
            }
        }

        backupChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, backupChannelName)
        backupChannel?.setMethodCallHandler { call, result ->
            backupHandler.handle(call, result)
        }
    }
}
