package dev.mossglyph.nmbxd

import android.app.Activity
import android.content.ComponentName
import android.content.ContentValues
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.database.Cursor
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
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
    private var pendingPickerResult: MethodChannel.Result? = null
    private var pendingPickerIsDirectory = false

    companion object {
        private const val REQUEST_PICK_FILE = 7101
        private const val REQUEST_PICK_DIRECTORY = 7102

        // 谷歌选择器包名，OS 委托时排除，失败才回退给它们
        private val GOOGLE_PICKER_PACKAGES = setOf(
            "com.android.documentsui",
            "com.android.photopicker",
            "com.google.android.documentsui",
            "com.google.android.photopicker",
            "com.android.providers.media.module",
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 状态栏颜色由 Dart 按外观模式设置（手动黑夜时系统仍是白天，
        // values/styles.xml 的粉红会盖住 Flutter 的 overlay 样式）
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "system_ui",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "setStatusBarColor" -> {
                    val color = (call.argument<Number>("color"))?.toInt()
                    if (color != null) {
                        @Suppress("DEPRECATION")
                        window.statusBarColor = color
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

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
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "os_file_picker",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "pickFile" -> {
                    val extensions =
                        call.argument<List<String>>("allowedExtensions")
                    startOsPicker(result, isDirectory = false, extensions)
                }
                "pickDirectory" -> startOsPicker(result, isDirectory = true, null)
                else -> result.notImplemented()
            }
        }
    }

    /// 优先委托 OS 文件管理器选择文件/文件夹：
    /// 查询能处理该 Intent 的系统应用，排除谷歌选择器后显式指定组件启动；
    /// 没有 OS 候选或启动失败时报错，由 Dart 侧回退谷歌选择器。
    private fun startOsPicker(
        result: MethodChannel.Result,
        isDirectory: Boolean,
        extensions: List<String>?,
    ) {
        if (pendingPickerResult != null) {
            result.error("PICKER_BUSY", "picker already open", null)
            return
        }
        val intent = if (isDirectory) {
            // 选文件夹必须用 OPEN_DOCUMENT_TREE：之前用 OPEN_DOCUMENT +
            // 目录 MIME 委托 OS 文件管理器，在 vivo 上会被当成选文件。
            // OS 没有能处理目录树的应用时报错，Dart 侧回退谷歌选择器。
            Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
        } else {
            Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                val mimeTypes = extensions?.mapNotNull { ext ->
                    MimeTypeMap.getSingleton()
                        .getMimeTypeFromExtension(ext.lowercase())
                }?.distinct().orEmpty()
                when {
                    mimeTypes.isEmpty() -> type = "*/*"
                    mimeTypes.size == 1 -> type = mimeTypes[0]
                    else -> {
                        type = "*/*"
                        putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes.toTypedArray())
                    }
                }
            }
        }
        val candidates = packageManager.queryIntentActivities(
            intent, PackageManager.MATCH_DEFAULT_ONLY,
        ).filter { info ->
            val pkg = info.activityInfo.packageName
            pkg !in GOOGLE_PICKER_PACKAGES &&
                (info.activityInfo.applicationInfo.flags and
                    ApplicationInfo.FLAG_SYSTEM) != 0
        }
        val target = candidates.firstOrNull()
        if (target == null) {
            result.error("NO_OS_PICKER", "no OS file picker available", null)
            return
        }
        intent.component = ComponentName(
            target.activityInfo.packageName, target.activityInfo.name,
        )
        intent.addFlags(
            Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION,
        )
        pendingPickerResult = result
        pendingPickerIsDirectory = isDirectory
        try {
            startActivityForResult(
                intent,
                if (isDirectory) REQUEST_PICK_DIRECTORY else REQUEST_PICK_FILE,
            )
        } catch (e: Exception) {
            pendingPickerResult = null
            result.error("OS_PICKER_FAILED", e.message, null)
        }
    }

    override fun onActivityResult(
        requestCode: Int,
        resultCode: Int,
        data: Intent?,
    ) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_PICK_FILE &&
            requestCode != REQUEST_PICK_DIRECTORY
        ) {
            return
        }
        val result = pendingPickerResult ?: return
        pendingPickerResult = null
        if (resultCode != Activity.RESULT_OK) {
            // 用户取消不回退谷歌
            result.success(mapOf("cancelled" to true))
            return
        }
        val uri = data?.data
        if (uri == null) {
            result.error("NO_URI", "picker returned no uri", null)
            return
        }
        try {
            if (pendingPickerIsDirectory) {
                result.success(mapOf("path" to treeUriToPath(uri)))
            } else {
                result.success(copyUriToCache(uri))
            }
        } catch (e: Exception) {
            result.error("PICK_FAILED", e.message, null)
        }
    }

    private fun treeUriToPath(uri: Uri): String {
        val docId = try {
            DocumentsContract.getTreeDocumentId(uri)
        } catch (e: Exception) {
            DocumentsContract.getDocumentId(uri)
        }
        val parts = docId.split(":", limit = 2)
        return if (parts.size == 2 && parts[0] == "primary") {
            "/storage/emulated/0/${parts[1]}"
        } else {
            uri.toString()
        }
    }

    private fun copyUriToCache(uri: Uri): Map<String, String> {
        var name = "picked_file"
        val cursor: Cursor? = contentResolver.query(
            uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null,
        )
        cursor?.use {
            if (it.moveToFirst()) {
                val index = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index >= 0) {
                    it.getString(index)?.let { displayName -> name = displayName }
                }
            }
        }
        val dir = File(cacheDir, "os_picked").apply { mkdirs() }
        val file = File(dir, name)
        contentResolver.openInputStream(uri)?.use { input ->
            file.outputStream().use { output -> input.copyTo(output) }
        } ?: throw IllegalStateException("cannot open picked file")
        return mapOf("path" to file.absolutePath, "name" to name)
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
