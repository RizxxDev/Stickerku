package com.stikerku.stikerku

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.stikerku.stikerku/native"
        private const val ADD_PACK_REQUEST_CODE = 2001
        private const val WHATSAPP_CONSUMER_PACKAGE = "com.whatsapp"
        private const val WHATSAPP_BUSINESS_PACKAGE = "com.whatsapp.w4b"
        private const val ACTION_ENABLE_STICKER_PACK =
            "com.whatsapp.intent.action.ENABLE_STICKER_PACK"
    }

    private val workerExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingAddPackResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getStickerPacksDir" -> {
                        val dir = File(filesDir, "sticker_packs")
                        dir.mkdirs()
                        result.success(dir.absolutePath)
                    }

                    "encodeStaticWebP" -> {
                        val inputPath = call.argument<String>("inputPath")
                        val outputPath = call.argument<String>("outputPath")
                        if (inputPath == null || outputPath == null) {
                            result.error("INVALID_ARGS", "inputPath dan outputPath wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        workerExecutor.execute {
                            try {
                                val size = WebpEncoder.encodeStaticWebP(inputPath, outputPath)
                                mainHandler.post { result.success(size) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("ENCODE_STATIC_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    "createTrayIcon" -> {
                        val inputPath = call.argument<String>("inputPath")
                        val outputPath = call.argument<String>("outputPath")
                        if (inputPath == null || outputPath == null) {
                            result.error("INVALID_ARGS", "inputPath dan outputPath wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        workerExecutor.execute {
                            try {
                                val size = WebpEncoder.createTrayIcon(inputPath, outputPath)
                                mainHandler.post { result.success(size) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("TRAY_ICON_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    "encodeAnimatedWebP" -> {
                        val framePaths = call.argument<List<String>>("framePaths")
                        val frameDurationMs = call.argument<Int>("frameDurationMs") ?: 100
                        val outputPath = call.argument<String>("outputPath")
                        if (framePaths.isNullOrEmpty() || outputPath == null) {
                            result.error("INVALID_ARGS", "framePaths dan outputPath wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        workerExecutor.execute {
                            try {
                                val size = WebpEncoder.encodeAnimatedWebP(
                                    framePaths = framePaths,
                                    frameDurationMs = frameDurationMs,
                                    outputPath = outputPath
                                )
                                mainHandler.post { result.success(size) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("ENCODE_ANIMATED_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    "extractVideoFrames" -> {
                        val videoPath = call.argument<String>("videoPath")
                        val startMs = (call.argument<Number>("startMs") ?: 0).toLong()
                        val endMs = (call.argument<Number>("endMs") ?: 4000).toLong()
                        val fps = call.argument<Int>("fps") ?: 8
                        val outputDir = call.argument<String>("outputDir")
                        if (videoPath == null || outputDir == null) {
                            result.error("INVALID_ARGS", "videoPath dan outputDir wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        workerExecutor.execute {
                            try {
                                val frames = VideoMediaHelper.extractVideoFrames(
                                    videoPath = videoPath,
                                    startMs = startMs,
                                    endMs = endMs,
                                    fps = fps,
                                    outputDirPath = outputDir
                                )
                                mainHandler.post { result.success(frames) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("EXTRACT_FRAMES_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    "extractAudioFromVideo" -> {
                        val videoPath = call.argument<String>("videoPath")
                        val startMs = (call.argument<Number>("startMs") ?: 0).toLong()
                        val endMs = (call.argument<Number>("endMs") ?: 5000).toLong()
                        val outputPath = call.argument<String>("outputPath")
                        if (videoPath == null || outputPath == null) {
                            result.error("INVALID_ARGS", "videoPath dan outputPath wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        workerExecutor.execute {
                            try {
                                val extracted = VideoMediaHelper.extractAudioFromVideo(
                                    videoPath = videoPath,
                                    startMs = startMs,
                                    endMs = endMs,
                                    outputPath = outputPath
                                )
                                mainHandler.post { result.success(extracted) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("EXTRACT_AUDIO_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    "createLoopingMp4WithAudio" -> {
                        val framePaths = call.argument<List<String>>("framePaths")
                        val frameDurationMs = call.argument<Int>("frameDurationMs") ?: 100
                        val audioPath = call.argument<String>("audioPath")
                        val outputPath = call.argument<String>("outputPath")
                        if (framePaths.isNullOrEmpty() || audioPath == null || outputPath == null) {
                            result.error("INVALID_ARGS", "Parameter MP4 tidak lengkap", null)
                            return@setMethodCallHandler
                        }
                        workerExecutor.execute {
                            try {
                                val mp4Path = VideoMediaHelper.createLoopingMp4WithAudio(
                                    framePaths = framePaths,
                                    frameDurationMs = frameDurationMs,
                                    audioPath = audioPath,
                                    outputPath = outputPath
                                )
                                mainHandler.post { result.success(mp4Path) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("MP4_MUX_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    "isWhatsAppInstalled" -> {
                        val consumer = isPackageInstalled(WHATSAPP_CONSUMER_PACKAGE)
                        val business = isPackageInstalled(WHATSAPP_BUSINESS_PACKAGE)
                        result.success(
                            mapOf(
                                "whatsapp" to consumer,
                                "whatsappBusiness" to business,
                                "any" to (consumer || business)
                            )
                        )
                    }

                    "addStickerPackToWhatsApp" -> {
                        val identifier = call.argument<String>("identifier")
                        val packName = call.argument<String>("name")
                        if (identifier.isNullOrEmpty() || packName.isNullOrEmpty()) {
                            result.error("INVALID_ARGS", "identifier dan name wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        launchAddStickerPackIntent(identifier, packName, result)
                    }

                    "shareFileToWhatsApp" -> {
                        val filePath = call.argument<String>("filePath")
                        val mimeType = call.argument<String>("mimeType") ?: "video/mp4"
                        val caption = call.argument<String>("caption") ?: ""
                        if (filePath == null) {
                            result.error("INVALID_ARGS", "filePath wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        shareFileToWhatsApp(filePath, mimeType, caption, result)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun isPackageInstalled(packageName: String): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(
                    packageName,
                    PackageManager.PackageInfoFlags.of(0)
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(packageName, 0)
            }
            true
        } catch (_: PackageManager.NameNotFoundException) {
            false
        }
    }

    private fun launchAddStickerPackIntent(
        identifier: String,
        packName: String,
        result: MethodChannel.Result
    ) {
        val authority = "$packageName.stickercontentprovider"
        val intent = Intent(ACTION_ENABLE_STICKER_PACK).apply {
            putExtra("sticker_pack_id", identifier)
            putExtra("sticker_pack_authority", authority)
            putExtra("sticker_pack_name", packName)
        }

        val targetPkg = when {
            isPackageInstalled(WHATSAPP_CONSUMER_PACKAGE) -> WHATSAPP_CONSUMER_PACKAGE
            isPackageInstalled(WHATSAPP_BUSINESS_PACKAGE) -> WHATSAPP_BUSINESS_PACKAGE
            else -> null
        }

        if (targetPkg == null) {
            result.error(
                "WHATSAPP_NOT_INSTALLED",
                "WhatsApp atau WhatsApp Business tidak ditemukan di perangkat ini.",
                null
            )
            return
        }

        intent.setPackage(targetPkg)
        try {
            pendingAddPackResult = result
            @Suppress("DEPRECATION")
            startActivityForResult(intent, ADD_PACK_REQUEST_CODE)
        } catch (e: Exception) {
            pendingAddPackResult = null
            result.error("ADD_PACK_FAILED", e.message, null)
        }
    }

    private fun shareFileToWhatsApp(
        filePath: String,
        mimeType: String,
        caption: String,
        result: MethodChannel.Result
    ) {
        try {
            val file = File(filePath)
            if (!file.exists()) {
                result.error("FILE_NOT_FOUND", "File ekspor tidak ditemukan", null)
                return
            }
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.stikerkufileprovider",
                file
            )
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                putExtra(Intent.EXTRA_STREAM, uri)
                if (caption.isNotEmpty()) {
                    putExtra(Intent.EXTRA_TEXT, caption)
                }
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val targetPkg = when {
                isPackageInstalled(WHATSAPP_CONSUMER_PACKAGE) -> WHATSAPP_CONSUMER_PACKAGE
                isPackageInstalled(WHATSAPP_BUSINESS_PACKAGE) -> WHATSAPP_BUSINESS_PACKAGE
                else -> null
            }
            if (targetPkg != null) {
                intent.setPackage(targetPkg)
                startActivity(intent)
            } else {
                startActivity(Intent.createChooser(intent, "Bagikan Stiker Bersuara"))
            }
            result.success(true)
        } catch (e: Exception) {
            result.error("SHARE_FAILED", e.message, null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == ADD_PACK_REQUEST_CODE) {
            val pending = pendingAddPackResult
            pendingAddPackResult = null
            if (pending != null) {
                if (resultCode == Activity.RESULT_CANCELED) {
                    val validationError = data?.getStringExtra("validation_error")
                    if (!validationError.isNullOrEmpty()) {
                        pending.error("WHATSAPP_VALIDATION_ERROR", validationError, null)
                    } else {
                        pending.success(mapOf("added" to false, "cancelled" to true))
                    }
                } else {
                    pending.success(mapOf("added" to true, "cancelled" to false))
                }
            }
        }
    }

    override fun onDestroy() {
        workerExecutor.shutdown()
        super.onDestroy()
    }
}
