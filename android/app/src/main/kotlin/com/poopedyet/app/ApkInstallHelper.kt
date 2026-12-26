package com.poopedyet.app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel
import java.io.File
import androidx.core.content.FileProvider

/**
 * APK 未知来源安装与授权页跳转辅助工具。
 *
 * 从 [MainActivity] 中解耦出来，集中管理 Android 7+ FileProvider 授权、
 * Android 8+ 未知来源安装权限检查与系统设置页兜底跳转。
 */
internal object ApkInstallHelper {

    fun canInstallApk(activity: Activity): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            activity.packageManager.canRequestPackageInstalls()
        } else {
            true
        }

    fun installFailure(code: String): Map<String, Any?> =
        mapOf("ok" to false, "code" to code)

    fun installApk(activity: Activity, filePath: String?, result: MethodChannel.Result) {
        if (filePath.isNullOrBlank()) {
            result.success(installFailure("INVALID_ARG"))
            return
        }
        if (!canInstallApk(activity)) {
            result.success(installFailure("NEED_PERMISSION"))
            return
        }
        val apkFile = File(filePath)
        if (!apkFile.exists() || apkFile.length() <= 0L) {
            result.success(installFailure("NOT_FOUND"))
            return
        }
        try {
            val apkUri = FileProvider.getUriForFile(
                activity,
                "${activity.applicationContext.packageName}.fileprovider",
                apkFile,
            )
            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(apkUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            if (installIntent.resolveActivity(activity.packageManager) == null) {
                result.success(installFailure("NO_INSTALLER"))
                return
            }
            activity.startActivity(installIntent)
            result.success(mapOf("ok" to true))
        } catch (e: Exception) {
            result.success(
                installFailure("FAILED").toMutableMap().apply {
                    put("message", e.message ?: "")
                }
            )
        }
    }

    fun openInstallPermissionSettings(activity: Activity, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            result.success(true)
            return
        }
        try {
            val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                data = Uri.fromParts("package", activity.packageName, null)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
            }
            activity.startActivity(intent)
            result.success(true)
        } catch (_: Exception) {
            try {
                // 个别定制 ROM 收起了该页面，退回应用详情页
                val fallback = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.fromParts("package", activity.packageName, null)
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK
                }
                activity.startActivity(fallback)
                result.success(true)
            } catch (_: Exception) {
                result.success(false)
            }
        }
    }

    fun getDeviceAbi(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            Build.SUPPORTED_ABIS.firstOrNull() ?: "universal"
        } else {
            @Suppress("DEPRECATION")
            Build.CPU_ABI ?: "universal"
        }
}
