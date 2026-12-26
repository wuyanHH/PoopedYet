package com.poopedyet.app

import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.os.Build
import android.os.Bundle
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import com.poopedyet.app.service.PoopLiveService
import com.poopedyet.app.widget.LargeWidgetProvider
import com.poopedyet.app.widget.MediumWidgetProvider
import com.poopedyet.app.widget.SmallWidgetProvider
import com.poopedyet.app.widget.WidgetActionRunner
import com.poopedyet.app.widget.WidgetChannelHandler
import com.poopedyet.app.widget.WidgetDataProvider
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

    /** 监听通知栏或桌面小组件后台引擎完成写库后的广播，实时通知前台 Flutter UI 刷新。 */
    private val widgetDataChangedReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == WidgetActionRunner.ACTION_WIDGET_DATA_CHANGED && dartReady) {
                methodChannel?.invokeMethod("onDeepLink", "poopedyet://sync")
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
            // 立即撤下系统原生 SplashScreen，消除默认退出缩放/淡出延迟，无缝呈现高清 Flutter 启动页
            splashScreen.setOnExitAnimationListener { splashScreenView ->
                splashScreenView.remove()
            }
        }
        PoopLiveService.createNotificationChannel(this)
        handleIntent(intent)
        ContextCompat.registerReceiver(
            this,
            widgetDataChangedReceiver,
            IntentFilter(WidgetActionRunner.ACTION_WIDGET_DATA_CHANGED),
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
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                        result.success(false)
                    } else {
                        val type = call.argument<String>("type") ?: "small"
                        val provider = when (type) {
                            "medium" -> ComponentName(this, MediumWidgetProvider::class.java)
                            "large" -> ComponentName(this, LargeWidgetProvider::class.java)
                            else -> ComponentName(this, SmallWidgetProvider::class.java)
                        }
                        val manager = AppWidgetManager.getInstance(this)
                        result.success(
                            manager.isRequestPinAppWidgetSupported &&
                                manager.requestPinAppWidget(provider, null, null),
                        )
                    }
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
