package com.cgh.cgh_app

import android.content.ContentValues
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "cgh/downloader"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveDownload" -> {
                        val src = call.argument<String>("src")
                        val name = call.argument<String>("name")
                        val subDir = call.argument<String>("subDir") ?: ""
                        if (src.isNullOrEmpty() || name.isNullOrEmpty()) {
                            result.error("ARG", "缺少 src 或 name 参数", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(saveToDownloads(src, name, subDir))
                        } catch (e: Exception) {
                            result.error("ERR", e.message, null)
                        }
                    }
                    "installApk" -> {
                        val src = call.argument<String>("src")
                        val name = call.argument<String>("name") ?: "SourceModel.apk"
                        if (src.isNullOrEmpty()) {
                            result.error("ARG", "缺少 src 参数", null)
                            return@setMethodCallHandler
                        }
                        try {
                            installApk(src, name)
                            result.success(true)
                        } catch (e: SecurityException) {
                            result.error("PERMISSION", e.message, null)
                        } catch (e: Exception) {
                            result.error("ERR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /// 目录名清洗：去掉绝对路径 / 上级跳转 / 反斜杠，避免写到 Download 之外
    private fun sanitizeDir(raw: String): String {
        val parts = raw.replace('\\', '/').split('/')
            .map { it.trim() }
            .filter { it.isNotEmpty() && it != "." && it != ".." }
        return parts.joinToString("/")
    }

    /// 把临时文件保存到系统「下载」目录：
    /// API 29+ 走 MediaStore.Downloads（无需存储权限），可用 RELATIVE_PATH 保留目录结构；
    /// API 26-28 直接写公共 Download（需 WRITE 权限）。
    private fun saveToDownloads(src: String, displayName: String, subDir: String): Map<String, Any> {
        val temp = File(src)
        if (!temp.exists()) throw IllegalStateException("临时文件不存在：$src")
        val dir = sanitizeDir(subDir)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, displayName)
                put(MediaStore.Downloads.MIME_TYPE, guessMime(displayName))
                if (dir.isNotEmpty()) {
                    put(MediaStore.Downloads.RELATIVE_PATH, "Download/$dir/")
                }
            }
            val resolver = applicationContext.contentResolver
            val uri: Uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("MediaStore 插入失败")
            resolver.openOutputStream(uri)!!.use { os ->
                temp.inputStream().use { it.copyTo(os) }
            }
            temp.delete()
            val location = if (dir.isEmpty()) "Download/$displayName" else "Download/$dir/$displayName"
            return mapOf("location" to location, "uri" to uri.toString())
        } else {
            @Suppress("DEPRECATION")
            val root = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            val targetDir = if (dir.isEmpty()) root else File(root, dir)
            if (!targetDir.exists()) targetDir.mkdirs()
            var target = File(targetDir, displayName)
            var n = 1
            while (target.exists()) {
                val dot = displayName.lastIndexOf('.')
                target = if (dot > 0) {
                    File(targetDir, "${displayName.substring(0, dot)}($n)${displayName.substring(dot)}")
                } else {
                    File(targetDir, "$displayName($n)")
                }
                n++
            }
            temp.copyTo(target, overwrite = false)
            temp.delete()
            MediaScannerConnection.scanFile(applicationContext, arrayOf(target.absolutePath), null, null)
            return mapOf("location" to target.absolutePath, "uri" to Uri.fromFile(target).toString())
        }
    }

    /// 调起系统安装器安装应用内下载的 APK。
    /// Android 8+ 若未允许「安装未知应用」，先跳到本应用的授权页，
    /// 返回后 Flutter 侧可用同一个缓存文件再次调用（无需重新下载）。
    private fun installApk(src: String, name: String) {
        val file = File(src)
        if (!file.exists()) throw IllegalStateException("安装包不存在：$src")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            val settings = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName")
            )
            settings.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(settings)
            throw SecurityException("请先允许「安装未知应用」，返回后再次点击安装")
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
    }

    private fun guessMime(name: String): String = when {
        name.endsWith(".zip", true) -> "application/zip"
        name.endsWith(".json", true) -> "application/json"
        name.endsWith(".txt", true) || name.endsWith(".md", true) -> "text/plain"
        else -> "application/octet-stream"
    }
}
