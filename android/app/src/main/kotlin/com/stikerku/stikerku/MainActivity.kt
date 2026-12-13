package com.stikerku.stikerku

import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import wabridge.Wabridge
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.ExecutionException
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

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
    private val transcodeExecutor = Executors.newSingleThreadExecutor()
    private val waExecutor = Executors.newCachedThreadPool()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingAddPackResult: MethodChannel.Result? = null
    private var methodChannel: MethodChannel? = null
    private var pendingIncomingFile: Map<String, String>? = null

    @Synchronized
    private fun ensureWaBridgeInit() {
        val dbPath = File(filesDir, "wa_session.db").absolutePath
        Wabridge.init(dbPath)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIncomingIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel = channel
        channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getStickerPacksDir" -> {
                        val dir = File(filesDir, "sticker_packs")
                        dir.mkdirs()
                        result.success(dir.absolutePath)
                    }

                    "encodeStaticWebP" -> {
                        val inputPath = call.argument<String>("inputPath")
                        val outputPath = call.argument<String>("outputPath")
                        val exifMetadata = call.argument<Map<String, Any?>>("exifMetadata")
                        if (inputPath == null || outputPath == null) {
                            result.error("INVALID_ARGS", "inputPath dan outputPath wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        workerExecutor.execute {
                            try {
                                val size = WebpEncoder.encodeStaticWebP(
                                    inputPath = inputPath,
                                    outputPath = outputPath,
                                    exifMetadata = exifMetadata
                                )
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
                        val exifMetadata = call.argument<Map<String, Any?>>("exifMetadata")
                        val maxBytes = call.argument<Number>("maxBytes")?.toInt() ?: (495 * 1024)
                        if (framePaths.isNullOrEmpty() || outputPath == null) {
                            result.error("INVALID_ARGS", "framePaths dan outputPath wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        workerExecutor.execute {
                            try {
                                val size = WebpEncoder.encodeAnimatedWebP(
                                    framePaths = framePaths,
                                    frameDurationMs = frameDurationMs,
                                    outputPath = outputPath,
                                    exifMetadata = exifMetadata,
                                    maxBytes = maxBytes
                                )
                                mainHandler.post { result.success(size) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("ENCODE_ANIMATED_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    "renderFirstFrameToPng" -> {
                        val inputPath = call.argument<String>("inputPath")
                        val outputPath = call.argument<String>("outputPath")
                        if (inputPath == null || outputPath == null) {
                            result.error("INVALID_ARGS", "inputPath dan outputPath wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        workerExecutor.execute {
                            try {
                                val out = WebpEncoder.renderFirstFrameToPng(inputPath, outputPath)
                                mainHandler.post { result.success(out) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("RENDER_FRAME_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    "getAudioDurationMs" -> {
                        val audioPath = call.argument<String>("audioPath")
                        if (audioPath == null) {
                            result.error("INVALID_ARGS", "audioPath wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        workerExecutor.execute {
                            val duration = VideoMediaHelper.getAudioDurationMs(audioPath)
                            mainHandler.post { result.success(duration.toInt()) }
                        }
                    }

                    "trimAudioForSticker" -> {
                        val inputPath = call.argument<String>("inputPath")
                        val startMs = (call.argument<Number>("startMs") ?: 0).toLong()
                        val endMs = (call.argument<Number>("endMs") ?: 5000).toLong()
                        val outputBasePath = call.argument<String>("outputBasePath")
                        if (inputPath == null || outputBasePath == null) {
                            result.error("INVALID_ARGS", "inputPath dan outputBasePath wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        workerExecutor.execute {
                            try {
                                val res = VideoMediaHelper.trimAudioForSticker(
                                    inputPath = inputPath,
                                    startMs = startMs,
                                    endMs = endMs,
                                    outputBasePath = outputBasePath
                                )
                                mainHandler.post { result.success(res) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("TRIM_AUDIO_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    "extractAudioWaveform" -> {
                        val audioPath = call.argument<String>("audioPath")
                        val sampleCount = call.argument<Int>("sampleCount") ?: 48
                        if (audioPath == null) {
                            result.error("INVALID_ARGS", "audioPath wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        workerExecutor.execute {
                            val bars = VideoMediaHelper.extractAudioWaveform(audioPath, sampleCount)
                            mainHandler.post { result.success(bars) }
                        }
                    }

                    "saveFileToDownloads" -> {
                        val sourcePath = call.argument<String>("sourcePath")
                        val fileName = call.argument<String>("fileName")
                        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                        val subFolder = call.argument<String>("subFolder") ?: "StikerKu"
                        if (sourcePath == null || fileName == null) {
                            result.error("INVALID_ARGS", "sourcePath dan fileName wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        workerExecutor.execute {
                            try {
                                val savedLabel = saveFileToDownloads(sourcePath, fileName, mimeType, subFolder)
                                mainHandler.post { result.success(savedLabel) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("SAVE_DOWNLOADS_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    "saveSoundStickerClipToGallery" -> {
                        val framePaths = call.argument<List<String>>("framePaths")
                        val frameDurationMs = call.argument<Int>("frameDurationMs") ?: 110
                        val audioPath = call.argument<String>("audioPath")
                        val fileName = call.argument<String>("fileName") ?: "StikerKu_Sound.mp4"
                        if (framePaths.isNullOrEmpty() || audioPath == null) {
                            result.error("INVALID_ARGS", "framePaths dan audioPath wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        workerExecutor.execute {
                            try {
                                val tempMp4 = File(cacheDir, "wa_sound_${System.currentTimeMillis()}.mp4")
                                VideoMediaHelper.createLoopingMp4WithAudio(
                                    framePaths = framePaths,
                                    frameDurationMs = frameDurationMs,
                                    audioPath = audioPath,
                                    outputPath = tempMp4.absolutePath
                                )
                                val savedLabel = saveVideoToGallery(tempMp4, fileName)
                                tempMp4.delete()
                                mainHandler.post { result.success(savedLabel) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("SAVE_GALLERY_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    "openWhatsApp" -> {
                        result.success(launchWhatsAppHome())
                    }

                    "consumePendingIncomingFile" -> {
                        val payload = pendingIncomingFile
                        pendingIncomingFile = null
                        result.success(payload)
                    }

                    "extractVideoTimelineThumbnails" -> {
                        val videoPath = call.argument<String>("videoPath")
                        val count = call.argument<Int>("count") ?: 10
                        val outputDir = call.argument<String>("outputDir")
                        if (videoPath == null || outputDir == null) {
                            result.error("INVALID_ARGS", "videoPath dan outputDir wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        workerExecutor.execute {
                            try {
                                val thumbs = VideoMediaHelper.extractVideoTimelineThumbnails(
                                    videoPath = videoPath,
                                    count = count,
                                    outputDirPath = outputDir
                                )
                                mainHandler.post { result.success(thumbs) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("EXTRACT_THUMBS_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    "extractVideoFrames" -> {
                        val videoPath = call.argument<String>("videoPath")
                        val startMs = (call.argument<Number>("startMs") ?: 0).toLong()
                        val endMs = (call.argument<Number>("endMs") ?: 4000).toLong()
                        val fps = call.argument<Int>("fps") ?: 0
                        val outputDir = call.argument<String>("outputDir")
                        val fitMode = call.argument<String>("fitMode") ?: "crop"
                        if (videoPath == null || outputDir == null) {
                            result.error("INVALID_ARGS", "videoPath dan outputDir wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        workerExecutor.execute {
                            try {
                                val extracted = VideoMediaHelper.extractVideoFrames(
                                    videoPath = videoPath,
                                    startMs = startMs,
                                    endMs = endMs,
                                    fps = fps,
                                    outputDirPath = outputDir,
                                    fitMode = fitMode
                                )
                                mainHandler.post { result.success(extracted) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("EXTRACT_FRAMES_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    "waBridgeGetStatus" -> {
                        waExecutor.execute {
                            try {
                                ensureWaBridgeInit()
                                val json = Wabridge.getStatusJSON()
                                mainHandler.post { result.success(json) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("WA_STATUS_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    "waBridgeRequestPairingCode" -> {
                        val phone = call.argument<String>("phone")
                        if (phone.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "Nomor WhatsApp wajib diisi", null)
                            return@setMethodCallHandler
                        }
                        WaPairingService.startPairing(applicationContext)
                        waExecutor.execute {
                            try {
                                ensureWaBridgeInit()
                                val code = Wabridge.requestPairingCode(phone)
                                WaPairingService.updateCode(applicationContext, code)
                                mainHandler.post { result.success(code) }
                            } catch (e: Exception) {
                                WaPairingService.stopPairing(applicationContext)
                                mainHandler.post {
                                    result.error("PAIR_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    "waBridgeLogout" -> {
                        WaPairingService.stopPairing(applicationContext)
                        waExecutor.execute {
                            try {
                                ensureWaBridgeInit()
                                Wabridge.logout()
                                mainHandler.post { result.success(true) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("LOGOUT_ERROR", e.message, null)
                                }
                            }
                        }
                    }

                    "waBridgeSendSoundSticker" -> {
                        val webpPath = call.argument<String>("webpPath")
                        val audioPath = call.argument<String>("audioPath")
                        val packId = call.argument<String>("packId") ?: "stikerku_sound_pack"
                        val packName = call.argument<String>("packName") ?: "StikerKu Sound Pack"
                        val publisher = call.argument<String>("publisher") ?: "StikerKu"
                        val emojis = call.argument<List<*>>("emojis")?.map { it.toString() }
                            ?: listOf("😂", "🔊")
                        val durationMs = (call.argument<Number>("durationMs") ?: 3000).toLong()
                        val targetPhone = call.argument<String>("targetPhone") ?: ""

                        if (webpPath.isNullOrEmpty() || audioPath.isNullOrEmpty()) {
                            result.error("INVALID_ARGS", "webpPath dan audioPath wajib diisi", null)
                            return@setMethodCallHandler
                        }

                        waExecutor.execute {
                            try {
                                ensureWaBridgeInit()
                                Wabridge.log("Konversi audio -> Opus mulai")

                                val future = transcodeExecutor.submit<Map<String, Any>> {
                                    VideoMediaHelper.transcodeToOpusCached(
                                        inputPath = audioPath,
                                        durationMs = durationMs.coerceIn(500L, 15_000L),
                                        cacheDir = cacheDir
                                    )
                                }

                                val opusInfo = try {
                                    future.get(25, TimeUnit.SECONDS)
                                } catch (e: TimeoutException) {
                                    future.cancel(true)
                                    Wabridge.log("Konversi Opus timeout (>25 dtk)")
                                    mainHandler.post {
                                        result.error(
                                            "AUDIO_OPUS_FAILED",
                                            "Konversi audio ke Opus melebihi batas waktu (>25 detik). Gunakan Jalur Galeri (Offline).",
                                            null
                                        )
                                    }
                                    return@execute
                                } catch (e: Exception) {
                                    val cause = if (e is ExecutionException) (e.cause ?: e) else e
                                    val msg = cause.message ?: cause.javaClass.simpleName
                                    Wabridge.log("Konversi Opus gagal: $msg")
                                    mainHandler.post {
                                        result.error(
                                            "AUDIO_OPUS_FAILED",
                                            "Konversi audio ke Opus gagal: $msg. Gunakan Jalur Galeri (Offline).",
                                            null
                                        )
                                    }
                                    return@execute
                                }

                                val finalAudioPath = opusInfo["path"]?.toString() ?: audioPath
                                val cached = opusInfo["cached"] == true
                                val elapsedMs = (opusInfo["elapsedMs"] as? Number)?.toLong() ?: 0L
                                val sizeBytes = (opusInfo["sizeBytes"] as? Number)?.toLong() ?: 0L
                                val packets = (opusInfo["packets"] as? Number)?.toInt() ?: 0
                                val preSkip = (opusInfo["preSkip"] as? Number)?.toInt() ?: 0
                                val decodeOk = opusInfo["decodeOk"] == true
                                val actualDurMs = (opusInfo["durationMs"] as? Number)?.toLong() ?: durationMs
                                Wabridge.log(
                                    "Konversi Opus selesai (${sizeBytes / 1024} KB, ${elapsedMs} ms, pkt=$packets, preSkip=$preSkip, decode=${if (decodeOk) "ok" else "fail"}, cache=${if (cached) "ya" else "tidak"})"
                                )

                                val json = Wabridge.sendSoundSticker(
                                    webpPath,
                                    finalAudioPath,
                                    packId,
                                    packName,
                                    publisher,
                                    emojis.joinToString(","),
                                    if (actualDurMs > 0) actualDurMs else durationMs,
                                    targetPhone
                                )
                                mainHandler.post { result.success(json) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("SEND_SOUND_STICKER_ERROR", e.message, null)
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

                    "isInternetAvailable" -> {
                        result.success(isInternetAvailable())
                    }

                    "openExternalUrl" -> {
                        val url = call.argument<String>("url")
                        result.success(openExternalUrl(url))
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun isInternetAvailable(): Boolean {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return false
        val network = cm.activeNetwork ?: return false
        val caps = cm.getNetworkCapabilities(network) ?: return false
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
    }

    private fun openExternalUrl(url: String?): Boolean {
        if (url.isNullOrBlank()) return false
        if (!(url.startsWith("https://") || url.startsWith("http://"))) return false
        return try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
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

    private fun handleIncomingIntent(incoming: Intent?) {
        if (incoming == null) return
        val action = incoming.action ?: return
        val uri: Uri? = when (action) {
            Intent.ACTION_VIEW -> incoming.data
            Intent.ACTION_SEND -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    incoming.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    incoming.getParcelableExtra(Intent.EXTRA_STREAM)
                }
            }
            else -> null
        }
        if (uri == null) return

        val mimeType = incoming.type ?: contentResolver.getType(uri) ?: "application/octet-stream"
        workerExecutor.execute {
            try {
                val rawName = resolveDisplayName(uri) ?: "import_${System.currentTimeMillis()}"
                val safeName = rawName.replace(Regex("[^a-zA-Z0-9._-]"), "_")
                val importDir = File(cacheDir, "incoming_imports").apply { mkdirs() }
                val destFile = File(importDir, "${System.currentTimeMillis()}_$safeName")
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(destFile).use { output ->
                        input.copyTo(output)
                    }
                }
                if (destFile.exists() && destFile.length() > 0) {
                    val payload = mapOf(
                        "path" to destFile.absolutePath,
                        "fileName" to rawName,
                        "mimeType" to mimeType
                    )
                    mainHandler.post {
                        pendingIncomingFile = payload
                        methodChannel?.invokeMethod("onIncomingFile", payload)
                    }
                }
            } catch (_: Exception) {
            }
        }
    }

    private fun resolveDisplayName(uri: Uri): String? {
        if (uri.scheme == "content") {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (idx >= 0) {
                            val name = cursor.getString(idx)
                            if (!name.isNullOrBlank()) return name
                        }
                    }
                }
        }
        return uri.lastPathSegment
    }

    private fun saveFileToDownloads(
        sourcePath: String,
        fileName: String,
        mimeType: String,
        subFolder: String
    ): String {
        val srcFile = File(sourcePath)
        require(srcFile.exists()) { "File sumber tidak ditemukan" }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(
                    MediaStore.Downloads.RELATIVE_PATH,
                    "${Environment.DIRECTORY_DOWNLOADS}/$subFolder"
                )
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Gagal membuat entri MediaStore Downloads")
            try {
                resolver.openOutputStream(uri)?.use { out ->
                    srcFile.inputStream().use { input -> input.copyTo(out) }
                } ?: throw IllegalStateException("Gagal membuka stream tulis Downloads")
                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
            return "Downloads/$subFolder/$fileName"
        }

        val dir = File(
            getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: filesDir,
            subFolder
        ).apply { mkdirs() }
        val dst = File(dir, fileName)
        srcFile.copyTo(dst, overwrite = true)
        return dst.absolutePath
    }

    private fun saveVideoToGallery(videoFile: File, fileName: String): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Video.Media.DISPLAY_NAME, fileName)
                put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
                put(
                    MediaStore.Video.Media.RELATIVE_PATH,
                    "${Environment.DIRECTORY_MOVIES}/StikerKu"
                )
                put(MediaStore.Video.Media.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Gagal membuat entri Galeri MediaStore")
            try {
                resolver.openOutputStream(uri)?.use { out ->
                    videoFile.inputStream().use { input -> input.copyTo(out) }
                } ?: throw IllegalStateException("Gagal menulis video ke Galeri")
                values.clear()
                values.put(MediaStore.Video.Media.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
            return "Movies/StikerKu/$fileName"
        }

        @Suppress("DEPRECATION")
        val moviesDir = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MOVIES),
            "StikerKu"
        ).apply { mkdirs() }
        val dst = File(moviesDir, fileName)
        videoFile.copyTo(dst, overwrite = true)
        MediaScannerConnection.scanFile(this, arrayOf(dst.absolutePath), arrayOf("video/mp4"), null)
        return "Movies/StikerKu/$fileName"
    }

    private fun launchWhatsAppHome(): Boolean {
        val targetPkg = when {
            isPackageInstalled(WHATSAPP_CONSUMER_PACKAGE) -> WHATSAPP_CONSUMER_PACKAGE
            isPackageInstalled(WHATSAPP_BUSINESS_PACKAGE) -> WHATSAPP_BUSINESS_PACKAGE
            else -> null
        } ?: return false

        val launchIntent = packageManager.getLaunchIntentForPackage(targetPkg) ?: return false
        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(launchIntent)
        return true
    }

    override fun onDestroy() {
        workerExecutor.shutdown()
        transcodeExecutor.shutdownNow()
        waExecutor.shutdown()
        super.onDestroy()
    }
}
