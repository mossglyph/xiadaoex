package dev.mossglyph.nmbxd

import android.content.ContentValues
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "media_scanner",
        ).setMethodCallHandler { call, result ->
            if (call.method == "refreshGallery") {
                val path = call.argument<String>("path")
                if (path.isNullOrEmpty()) {
                    result.error("INVALID_PATH", "path is null or empty", null)
                    return@setMethodCallHandler
                }
                try {
                    val file = File(path)
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                        @Suppress("DEPRECATION")
                        applicationContext.sendBroadcast(
                            Intent(Intent.ACTION_MEDIA_SCANNER_SCAN_FILE, Uri.fromFile(file)),
                        )
                    } else {
                        MediaScannerConnection.scanFile(
                            applicationContext,
                            arrayOf(file.toString()),
                            arrayOf(file.name),
                            null,
                        )
                    }
                    result.success("Success show image $path in Gallery")
                } catch (e: Exception) {
                    result.error("SCAN_FAILED", e.message, null)
                }
            } else if (call.method == "saveToGallery") {
                val fileName = call.argument<String>("fileName")
                val relativePath =
                    call.argument<String>("relativePath") ?: "Pictures/xdnmb"
                val sourcePath = call.argument<String>("sourcePath")
                val bytes = call.argument<ByteArray>("bytes")
                if (fileName.isNullOrEmpty() ||
                    (sourcePath.isNullOrEmpty() && bytes == null)
                ) {
                    result.error("INVALID_ARGS", "fileName/source missing", null)
                    return@setMethodCallHandler
                }
                try {
                    val data = bytes ?: File(sourcePath!!).readBytes()
                    result.success(saveToGallery(data, fileName, relativePath))
                } catch (e: Exception) {
                    result.error("SAVE_FAILED", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }
    }

    /// 通过 MediaStore 把图片写入公共相册目录（如 Pictures/xdnmb），
    /// Android 10+ 无需存储权限，文件管理器与相册都能直接打开。
    private fun saveToGallery(
        data: ByteArray,
        fileName: String,
        relativePath: String,
    ): Boolean {
        val mimeType = when (fileName.substringAfterLast('.', "").lowercase()) {
            "png" -> "image/png"
            "gif" -> "image/gif"
            "webp" -> "image/webp"
            "bmp" -> "image/bmp"
            else -> "image/jpeg"
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                put(MediaStore.Images.Media.MIME_TYPE, mimeType)
                put(MediaStore.Images.Media.RELATIVE_PATH, relativePath)
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val resolver = applicationContext.contentResolver
            val uri = resolver.insert(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values,
            ) ?: return false
            try {
                resolver.openOutputStream(uri)?.use { it.write(data) }
                    ?: return false
                values.clear()
                values.put(MediaStore.Images.Media.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
                return true
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
        }
        @Suppress("DEPRECATION")
        val dir = File(
            Environment.getExternalStoragePublicDirectory(
                Environment.DIRECTORY_PICTURES,
            ),
            relativePath.removePrefix("Pictures/"),
        )
        if (!dir.exists()) dir.mkdirs()
        val file = File(dir, fileName)
        file.writeBytes(data)
        MediaScannerConnection.scanFile(
            applicationContext, arrayOf(file.toString()), arrayOf(mimeType), null,
        )
        return true
    }

    override fun onPostResume() {
        super.onPostResume()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            WindowCompat.setDecorFitsSystemWindows(window, false)
        }
    }
}
