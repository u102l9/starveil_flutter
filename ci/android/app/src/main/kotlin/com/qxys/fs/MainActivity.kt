package com.qxys.fs

import android.content.ContentValues
import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import java.io.File
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 手机端原生能力桥。
 *
 * - cast / rewardedAd：原 Kotlin 工程里的投屏与激励视频模块接入点（桌面端不编译本文件）；
 * - consumeIntentLink：取出外部拉起的 qxys:// 或 share.html 链接，交给 Flutter 解析分享码；
 * - sharePng：把生成的海报 PNG 交给系统分享（无需额外插件 / FileProvider）。
 */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "cast" -> result.success(false)       // TODO 接原 Cast 模块
                    "rewardedAd" -> result.success(false) // TODO 接原 TradPlus 模块
                    "consumeIntentLink" -> {
                        result.success(consumeIntentLink())
                    }
                    "sharePng" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val name = call.argument<String>("name") ?: "旗星影视海报"
                        result.success(if (bytes == null) false else sharePng(bytes, name))
                    }
                    "pickImagePath" -> {
                        pendingPick = result
                        pickImage()
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** 冷启动 intent 或 onNewIntent 带来的链接，取一次即清，避免回前台重复导航。 */
    private fun consumeIntentLink(): String? {
        val link = intent?.dataString
        if (link != null) {
            intent?.data = null
        }
        return link
    }

    /** 从相册选二维码图片：拿 content:// 复制成 App 缓存里的普通文件。 */
    private var pendingPick: MethodChannel.Result? = null

    private fun pickImage() {
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "image/*"
            }
            @Suppress("DEPRECATION")
            startActivityForResult(Intent.createChooser(intent, "选择二维码图片"), REQ_PICK)
        } catch (e: Exception) {
            pendingPick?.success(null)
            pendingPick = null
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_PICK) return
        val uri = if (resultCode == RESULT_OK) data?.data else null
        val path = uri?.let { copyToCache(it) }
        pendingPick?.success(path)
        pendingPick = null
    }

    private fun copyToCache(uri: Uri): String? = try {
        val file = File(cacheDir, "qr_pick_${System.currentTimeMillis()}.img")
        contentResolver.openInputStream(uri)?.use { input ->
            file.outputStream().use { output -> input.copyTo(output) }
        }
        if (file.length() > 0) file.absolutePath else null
    } catch (e: Exception) {
        null
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    /** 海报写入相册并 ACTION_SEND；全部异常都只回 false，不影响页面。 */
    private fun sharePng(bytes: ByteArray, name: String): Boolean {
        return try {
            val uri: Uri? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, "$name.png")
                    put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                    put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/旗星影视")
                }
                val inserted = contentResolver
                    .insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                inserted?.let { u ->
                    contentResolver.openOutputStream(u)?.use { it.write(bytes) }
                }
                inserted
            } else {
                @Suppress("DEPRECATION")
                val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                @Suppress("DEPRECATION")
                val path = MediaStore.Images.Media.insertImage(
                    contentResolver, bitmap, name, "旗星影视 · 分享海报")
                path?.let { Uri.parse(it) }
            }
            if (uri == null) return false
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "image/png"
                putExtra(Intent.EXTRA_STREAM, uri)
                putExtra(Intent.EXTRA_TEXT, "旗星影视 · 好片，随时开场")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(send, "分享海报"))
            true
        } catch (e: Exception) {
            false
        }
    }

    companion object {
        private const val CHANNEL = "com.qxys.fs/native"
        private const val REQ_PICK = 1001
    }
}
