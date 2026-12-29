package com.poopedyet.app

import android.app.Activity
import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.lang.ref.WeakReference

/**
 * 本地备份文件分享与外部 JSON 选取处理器。
 *
 * 仅保存 `applicationContext` 与 `WeakReference<Activity>`，且主线程回调辅助方法置于
 * `companion object` 中，彻底切断后台线程到 `Activity` 的任何隐式强引用链。
 */
internal class BackupChannelHandler(activity: Activity) {

    companion object {
        // 保持高段独特请求码，避免与三方插件冲突
        const val REQUEST_CODE_PICK_FILE = 10086
        private const val MAX_PICK_BYTES = 32 * 1024 * 1024
        private const val CACHE_EXPIRE_MS = 60 * 60 * 1000L

        private fun finishResult(
            inFlightResults: MutableSet<MethodChannel.Result>,
            result: MethodChannel.Result,
            block: (MethodChannel.Result) -> Unit,
        ) {
            val stillTracked = synchronized(inFlightResults) { inFlightResults.remove(result) }
            if (stillTracked) {
                block(result)
            }
        }

        private fun postIfAlive(
            mainHandler: Handler,
            inFlightResults: MutableSet<MethodChannel.Result>,
            activityRef: WeakReference<Activity>,
            result: MethodChannel.Result,
            onDead: (() -> Unit)? = null,
            block: (Activity, MethodChannel.Result) -> Unit,
        ) {
            mainHandler.post {
                val host = activityRef.get()
                if (host == null || host.isDestroyed || host.isFinishing) {
                    synchronized(inFlightResults) { inFlightResults.remove(result) }
                    onDead?.invoke()
                    return@post
                }
                finishResult(inFlightResults, result) { cb -> block(host, cb) }
            }
        }
    }

    private val appCtx = activity.applicationContext
    private val activityRef = WeakReference(activity)
    private var pendingFilePickerResult: MethodChannel.Result? = null
    private val inFlightResults = mutableSetOf<MethodChannel.Result>()
    private val mainHandler = Handler(Looper.getMainLooper())

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "shareFile" -> shareFile(
                filePath = call.argument<String>("filePath"),
                title = call.argument<String>("title") ?: "分享备份文件",
                mimeType = call.argument<String>("mimeType") ?: "application/json",
                result = result,
            )
            "pickFile" -> pickFile(result)
            "saveImageToGallery" -> saveImageToGallery(
                filePath = call.argument<String>("path"),
                displayName = call.argument<String>("displayName") ?: "poopedyet_poster.png",
                result = result,
            )
            else -> result.notImplemented()
        }
    }

    fun clearPending() {
        pendingFilePickerResult = null
        synchronized(inFlightResults) {
            inFlightResults.clear()
        }
    }

    private fun trackResult(result: MethodChannel.Result) {
        synchronized(inFlightResults) {
            inFlightResults.add(result)
        }
    }

    private fun saveImageToGallery(
        filePath: String?,
        displayName: String,
        result: MethodChannel.Result,
    ) {
        if (filePath.isNullOrBlank()) {
            result.error("INVALID_ARG", "path is null", null)
            return
        }
        val localAppCtx = appCtx
        trackResult(result)
        Thread {
            try {
                val src = File(filePath)
                if (!src.exists()) {
                    mainHandler.post {
                        finishResult(inFlightResults, result) { it.error("NOT_FOUND", "图片文件不存在", null) }
                    }
                    return@Thread
                }
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, displayName)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        put(
                            MediaStore.Images.Media.RELATIVE_PATH,
                            "${Environment.DIRECTORY_PICTURES}/PoopedYet",
                        )
                        put(MediaStore.Images.Media.IS_PENDING, 1)
                    }
                }
                val resolver = localAppCtx.contentResolver
                val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                    ?: throw IllegalStateException("无法创建相册条目")
                resolver.openOutputStream(uri)?.use { out ->
                    src.inputStream().use { inp -> inp.copyTo(out) }
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    values.clear()
                    values.put(MediaStore.Images.Media.IS_PENDING, 0)
                    resolver.update(uri, values, null, null)
                }
                mainHandler.post {
                    finishResult(inFlightResults, result) { it.success(true) }
                }
            } catch (e: Exception) {
                mainHandler.post {
                    finishResult(inFlightResults, result) {
                        it.error("SAVE_FAILED", e.message ?: "保存相册失败", null)
                    }
                }
            }
        }.start()
    }

    private fun shareFile(
        filePath: String?,
        title: String,
        mimeType: String,
        result: MethodChannel.Result,
    ) {
        if (filePath == null) {
            result.error("INVALID_ARG", "filePath is null", null)
            return
        }
        val localAppCtx = appCtx
        val localActivityRef = activityRef
        val localMainHandler = mainHandler
        val localInFlightResults = inFlightResults
        // MethodChannel.Result 必须保持强引用，防止大文件 IO 触发 GC 时被提前回收导致 Dart await 永久挂起
        trackResult(result)

        Thread {
            var tempCopiedFile: File? = null
            try {
                val originalFile = File(filePath)
                if (!originalFile.exists()) {
                    postIfAlive(localMainHandler, localInFlightResults, localActivityRef, result) { _, cb ->
                        cb.error("NOT_FOUND", "备份文件不存在: $filePath", null)
                    }
                    return@Thread
                }

                val authority = "${localAppCtx.packageName}.fileprovider"
                val contentUri: Uri = try {
                    FileProvider.getUriForFile(localAppCtx, authority, originalFile)
                } catch (_: Exception) {
                    val shareCacheDir = File(localAppCtx.cacheDir, "backups").apply {
                        if (!exists()) mkdirs()
                        val expireBefore = System.currentTimeMillis() - CACHE_EXPIRE_MS
                        listFiles()?.forEach { f ->
                            if (f.isFile && f.lastModified() < expireBefore) {
                                runCatching { f.delete() }
                            }
                        }
                    }
                    val cachedFile = File(shareCacheDir, originalFile.name)
                    // 拷贝前先登记临时文件路径，确保复制途中磁盘满异常也能清理半残副本
                    tempCopiedFile = cachedFile
                    originalFile.copyTo(cachedFile, overwrite = true)
                    FileProvider.getUriForFile(localAppCtx, authority, cachedFile)
                }

                val shareIntent = Intent(Intent.ACTION_SEND).apply {
                    type = mimeType.ifBlank { "application/json" }
                    putExtra(Intent.EXTRA_STREAM, contentUri)
                    clipData = ClipData.newRawUri("export", contentUri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }

                val chooser = Intent.createChooser(shareIntent, title).apply {
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }

                // 针对实际 shareIntent（而非 chooser）授予临时 URI 读权限
                val resInfoList = localAppCtx.packageManager.queryIntentActivities(
                    shareIntent,
                    PackageManager.MATCH_DEFAULT_ONLY,
                )
                for (resolveInfo in resInfoList) {
                    val targetPkg = resolveInfo.activityInfo.packageName
                    localAppCtx.grantUriPermission(targetPkg, contentUri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }

                val copiedToCleanOnFail = tempCopiedFile
                postIfAlive(
                    localMainHandler,
                    localInFlightResults,
                    localActivityRef,
                    result,
                    onDead = { copiedToCleanOnFail?.let { runCatching { it.delete() } } },
                ) { host, cb ->
                    runCatching {
                        host.startActivity(chooser)
                        cb.success(true)
                    }.onFailure { err ->
                        // 调起分享失败时立即回收本次新建的临时副本
                        copiedToCleanOnFail?.let { runCatching { it.delete() } }
                        cb.error("SHARE_ERROR", "调起分享失败: ${err.message}", null)
                    }
                }
            } catch (e: Throwable) {
                tempCopiedFile?.let { runCatching { it.delete() } }
                postIfAlive(localMainHandler, localInFlightResults, localActivityRef, result) { _, cb ->
                    cb.error("SHARE_ERROR", "调起分享失败: ${e.message}", null)
                }
            }
        }.start()
    }

    private fun pickFile(result: MethodChannel.Result) {
        val host = activityRef.get()
        if (host == null || host.isDestroyed || host.isFinishing) {
            result.error("ACTIVITY_UNAVAILABLE", "当前界面已关闭", null)
            return
        }
        if (pendingFilePickerResult != null) {
            result.error("PICK_IN_PROGRESS", "已有文件选择正在进行中", null)
            return
        }
        try {
            pendingFilePickerResult = result
            val pickIntent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(
                    Intent.EXTRA_MIME_TYPES,
                    arrayOf("application/json", "text/plain", "application/octet-stream"),
                )
            }
            host.startActivityForResult(pickIntent, REQUEST_CODE_PICK_FILE)
        } catch (_: Exception) {
            try {
                val fallbackIntent = Intent(Intent.ACTION_GET_CONTENT).apply {
                    type = "*/*"
                    addCategory(Intent.CATEGORY_OPENABLE)
                }
                host.startActivityForResult(fallbackIntent, REQUEST_CODE_PICK_FILE)
            } catch (e2: Exception) {
                pendingFilePickerResult = null
                result.error("PICK_ERROR", "无法调起系统文件管理器: ${e2.message}", null)
            }
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CODE_PICK_FILE) return false
        val callback = pendingFilePickerResult
        pendingFilePickerResult = null
        if (resultCode == Activity.RESULT_OK && data?.data != null) {
            val fileUri = data.data!!
            val localAppCtx = appCtx
            val localActivityRef = activityRef
            val localMainHandler = mainHandler
            val localInFlightResults = inFlightResults
            val resultCb = callback ?: return true
            trackResult(resultCb)
            Thread {
                try {
                    val inputStream = localAppCtx.contentResolver.openInputStream(fileUri)
                    if (inputStream != null) {
                        val out = ByteArrayOutputStream()
                        val buf = ByteArray(16 * 1024)
                        var total = 0
                        var exceeded = false
                        inputStream.use { stream ->
                            while (true) {
                                val n = stream.read(buf)
                                if (n < 0) break
                                total += n
                                if (total > MAX_PICK_BYTES) {
                                    exceeded = true
                                    break
                                }
                                out.write(buf, 0, n)
                            }
                        }
                        if (exceeded) {
                            postIfAlive(localMainHandler, localInFlightResults, localActivityRef, resultCb) { _, cb ->
                                cb.error("FILE_TOO_LARGE", "所选文件超过 32 MB，请选择有效的 JSON 备份文件", null)
                            }
                        } else {
                            val content = out.toString(Charsets.UTF_8.name())
                            postIfAlive(localMainHandler, localInFlightResults, localActivityRef, resultCb) { _, cb ->
                                cb.success(content)
                            }
                        }
                    } else {
                        postIfAlive(localMainHandler, localInFlightResults, localActivityRef, resultCb) { _, cb ->
                            cb.error("READ_FAIL", "无法打开所选文件数据流", null)
                        }
                    }
                } catch (e: Throwable) {
                    val msg = if (e is OutOfMemoryError) "文件过大导致内存不足" else "读取文件失败: ${e.message}"
                    postIfAlive(localMainHandler, localInFlightResults, localActivityRef, resultCb) { _, cb ->
                        cb.error("READ_ERROR", msg, null)
                    }
                }
            }.start()
        } else {
            callback?.success(null)
        }
        return true
    }
}
