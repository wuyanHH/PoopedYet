package com.poopedyet.app

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import com.poopedyet.app.service.PoopLiveService
import io.flutter.plugin.common.MethodChannel

/**
 * 通知权限申请与系统通知渠道设置跳转辅助类。
 */
internal class NotificationPermissionHelper(private val activity: Activity) {

    companion object {
        // 保持高段独特请求码，避免与三方插件冲突
        const val REQUEST_CODE_NOTIFICATION = 10087
        private const val PREF_NAME = "pooped_yet_perm_pref"
        private const val KEY_ASKED = "asked_notifications"
    }

    private var pendingPermResult: MethodChannel.Result? = null

    fun clearPending() {
        pendingPermResult = null
    }

    fun checkAndRequestOnStartup() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                val sp = activity.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
                val requested = sp.getBoolean(KEY_ASKED, false)
                if (!requested || activity.shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)) {
                    sp.edit().putBoolean(KEY_ASKED, true).apply()
                    activity.requestPermissions(
                        arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                        REQUEST_CODE_NOTIFICATION,
                    )
                }
            }
        }
    }

    /** 设置页主动申请通知权限：等待系统弹窗回调后再向 Flutter 返回真实授权结果。 */
    fun requestInteractive(result: MethodChannel.Result) {
        if (NotificationManagerCompat.from(activity).areNotificationsEnabled()) {
            result.success(true)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(false)
            return
        }
        if (activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
            result.success(NotificationManagerCompat.from(activity).areNotificationsEnabled())
            return
        }
        val sp = activity.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
        val requested = sp.getBoolean(KEY_ASKED, false)
        // 若已被系统设为「不再询问」，直接返回 false 由 Flutter 引导至系统设置页
        if (requested && !activity.shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)) {
            result.success(false)
            return
        }
        if (pendingPermResult != null) {
            result.success(false)
            return
        }
        pendingPermResult = result
        sp.edit().putBoolean(KEY_ASKED, true).apply()
        activity.requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            REQUEST_CODE_NOTIFICATION,
        )
    }

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != REQUEST_CODE_NOTIFICATION) return false
        val cb = pendingPermResult
        pendingPermResult = null
        if (cb != null) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED &&
                NotificationManagerCompat.from(activity).areNotificationsEnabled()
            cb.success(granted)
        }
        return true
    }

    fun openNotificationSettings(result: MethodChannel.Result) {
        val channelIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                putExtra(Settings.EXTRA_CHANNEL_ID, PoopLiveService.CHANNEL_ID)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
            }
        } else null

        try {
            if (channelIntent != null && channelIntent.resolveActivity(activity.packageManager) != null) {
                activity.startActivity(channelIntent)
                result.success(true)
                return
            }
        } catch (_: Exception) {}

        try {
            val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
            }
            activity.startActivity(intent)
            result.success(true)
        } catch (_: Exception) {
            try {
                val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.fromParts("package", activity.packageName, null)
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK
                }
                activity.startActivity(intent)
                result.success(true)
            } catch (e2: Exception) {
                result.error("OPEN_SETTINGS_FAILED", e2.message, null)
            }
        }
    }
}
