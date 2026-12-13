package com.stikerku.stikerku

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.Paint
import android.graphics.Rect
import android.os.Build
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest

object WebpEncoder {
    private const val STICKER_SIZE = 512
    private const val TRAY_SIZE = 96
    private const val MAX_STATIC_BYTES = 99 * 1024 // WhatsApp limit: 100 KB
    private const val MAX_ANIMATED_BYTES = 495 * 1024 // WhatsApp limit: 500 KB
    const val MAX_HD_SOUND_STICKER_BYTES = 950 * 1024 // Optional HD Sound Sticker mode

    @Suppress("DEPRECATION")
    private fun compressLossyWebp(bitmap: Bitmap, quality: Int): ByteArray {
        val out = ByteArrayOutputStream()
        val format = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Bitmap.CompressFormat.WEBP_LOSSY
        } else {
            Bitmap.CompressFormat.WEBP
        }
        bitmap.compress(format, quality.coerceIn(5, 100), out)
        return out.toByteArray()
    }

    private fun scaleToSquare(source: Bitmap, targetSize: Int): Bitmap {
        if (source.width == targetSize && source.height == targetSize && source.config == Bitmap.Config.ARGB_8888) {
            return source
        }
        val result = Bitmap.createBitmap(targetSize, targetSize, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(result)
        canvas.drawColor(Color.TRANSPARENT)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)

        val scale = minOf(
            targetSize.toFloat() / source.width.toFloat(),
            targetSize.toFloat() / source.height.toFloat()
        )
        val dstW = (source.width * scale).toInt().coerceAtLeast(1)
        val dstH = (source.height * scale).toInt().coerceAtLeast(1)
        val left = (targetSize - dstW) / 2
        val top = (targetSize - dstH) / 2
        val dst = Rect(left, top, left + dstW, top + dstH)
        canvas.drawBitmap(source, null, dst, paint)
        return result
    }

    /**
     * Encodes a PNG/image file to a 512x512 Static WebP using binary-search quality
     * (10..96) so it lands as sharp as possible while staying <= 99 KB,
     * optionally embedding WhatsApp EXIF ("WA") metadata + sound-sha256.
     */
    fun encodeStaticWebP(
        inputPath: String,
        outputPath: String,
        exifMetadata: Map<String, Any?>? = null
    ): Long {
        val raw = BitmapFactory.decodeFile(inputPath)
            ?: throw IllegalArgumentException("Gagal membuka gambar sumber: $inputPath")
        val squared = scaleToSquare(raw, STICKER_SIZE)
        if (squared !== raw) raw.recycle()

        val exifBytes = buildWhatsAppExifBytes(exifMetadata)
        var lo = 10
        var hi = 96
        var bestUnderCap: ByteArray? = null
        var smallestFallback: ByteArray? = null

        while (lo <= hi) {
            val mid = (lo + hi) ushr 1
            val encoded = compressLossyWebp(squared, mid)
            val candidate = if (exifBytes != null) injectExifChunk(encoded, exifBytes) else encoded
            if (smallestFallback == null || candidate.size < smallestFallback.size) {
                smallestFallback = candidate
            }
            if (candidate.size <= MAX_STATIC_BYTES) {
                bestUnderCap = candidate
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        val finalBytes = bestUnderCap ?: smallestFallback ?: ByteArray(0)
        squared.recycle()

        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()
        FileOutputStream(outFile).use { it.write(finalBytes) }
        return finalBytes.size.toLong()
    }

    /**
     * Generates a 96x96 PNG tray icon (<= 50 KB) for a WhatsApp Sticker Pack.
     */
    fun createTrayIcon(inputPath: String, outputPath: String): Long {
        val raw = BitmapFactory.decodeFile(inputPath)
            ?: throw IllegalArgumentException("Gagal membuka ikon tray: $inputPath")
        val tray = scaleToSquare(raw, TRAY_SIZE)
        if (tray !== raw) raw.recycle()

        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()
        FileOutputStream(outFile).use { stream ->
            tray.compress(Bitmap.CompressFormat.PNG, 100, stream)
        }
        tray.recycle()
        return outFile.length()
    }

    /**
     * Renders the first frame of a static or animated WebP (or raster image) to a 512x512 PNG.
     */
    fun renderFirstFrameToPng(inputPath: String, outputPath: String): String {
        val inFile = File(inputPath)
        if (!inFile.exists()) {
            throw IllegalArgumentException("File gambar tidak ditemukan: $inputPath")
        }
        val decoded: Bitmap = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            try {
                val source = ImageDecoder.createSource(inFile)
                ImageDecoder.decodeBitmap(source) { decoder, _, _ ->
                    decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                    decoder.isMutableRequired = true
                }
            } catch (_: Exception) {
                BitmapFactory.decodeFile(inputPath)
                    ?: throw IllegalArgumentException("Gagal mendekode gambar: $inputPath")
            }
        } else {
            BitmapFactory.decodeFile(inputPath)
                ?: throw IllegalArgumentException("Gagal mendekode gambar: $inputPath")
        }

        val squared = scaleToSquare(decoded, STICKER_SIZE)
        if (squared !== decoded) decoded.recycle()

        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()
        FileOutputStream(outFile).use { stream ->
            squared.compress(Bitmap.CompressFormat.PNG, 100, stream)
        }
        squared.recycle()
        return outFile.absolutePath
    }

    private data class EncodePass(
        val stride: Int,
        val softInnerSize: Int?,
        val minQual: Int,
        val maxQual: Int
    )

    private fun decodeAndEncodeFrame(
        path: String,
        quality: Int,
        softInnerSize: Int?
    ): ByteArray? {
        val raw = BitmapFactory.decodeFile(path) ?: return null
        var squared: Bitmap? = null
        var inner: Bitmap? = null
        var finalBmp: Bitmap? = null
        try {
            squared = scaleToSquare(raw, STICKER_SIZE)
            if (squared !== raw) {
                raw.recycle()
            }
            finalBmp = if (softInnerSize != null && softInnerSize in 128 until STICKER_SIZE) {
                inner = Bitmap.createScaledBitmap(squared, softInnerSize, softInnerSize, true)
                squared.recycle()
                squared = null
                val upscaled = Bitmap.createScaledBitmap(inner, STICKER_SIZE, STICKER_SIZE, true)
                inner.recycle()
                inner = null
                upscaled
            } else {
                val chosen = squared
                squared = null
                chosen
            }
            val singleWebp = compressLossyWebp(finalBmp, quality)
            return extractBitstreamChunks(singleWebp)
        } finally {
            try {
                if (!raw.isRecycled) raw.recycle()
            } catch (_: Exception) {
            }
            try {
                if (squared != null && !squared.isRecycled) squared.recycle()
            } catch (_: Exception) {
            }
            try {
                if (inner != null && !inner.isRecycled) inner.recycle()
            } catch (_: Exception) {
            }
            try {
                if (finalBmp != null && !finalBmp.isRecycled) finalBmp.recycle()
            } catch (_: Exception) {
            }
        }
    }

    /**
     * Encodes multiple PNG/JPEG frames into an Animated WebP (512x512) conforming to
     * Google's WebP Extended Container specification (VP8X + ANIM + ANMF chunks),
     * streaming 1 Bitmap at a time (anti-OOM for up to 200 frames) and prioritizing
     * full FPS (`stride = 1`) via binary-search quality and optional soft-scaling before dropping frames.
     */
    fun encodeAnimatedWebP(
        framePaths: List<String>,
        frameDurationMs: Int,
        outputPath: String,
        exifMetadata: Map<String, Any?>? = null,
        maxBytes: Int = MAX_ANIMATED_BYTES
    ): Long {
        require(framePaths.isNotEmpty()) { "Daftar frame animasi kosong" }
        val validPaths = framePaths.filter { File(it).exists() }
        require(validPaths.isNotEmpty()) { "Tidak ada frame valid yang dapat dibaca" }

        val exifBytes = buildWhatsAppExifBytes(exifMetadata)
        val targetCap = maxBytes.coerceIn(100 * 1024, 1024 * 1024)
        val safeDuration = frameDurationMs.coerceIn(33, 1000)

        fun encodeAt(
            selectedPaths: List<String>,
            effectiveDuration: Int,
            quality: Int,
            softInnerSize: Int?
        ): ByteArray {
            val encodedFrames = selectedPaths.mapNotNull { path ->
                decodeAndEncodeFrame(path, quality, softInnerSize)
            }
            require(encodedFrames.isNotEmpty()) { "Tidak ada frame valid yang dapat dikodekan" }
            val muxed = muxAnimatedWebp(
                width = STICKER_SIZE,
                height = STICKER_SIZE,
                framePayloads = encodedFrames,
                frameDurationMs = effectiveDuration
            )
            return if (exifBytes != null) injectExifChunk(muxed, exifBytes) else muxed
        }

        val passes = listOf(
            EncodePass(stride = 1, softInnerSize = null, minQual = 8, maxQual = 94),
            EncodePass(stride = 1, softInnerSize = 360, minQual = 8, maxQual = 72),
            EncodePass(stride = 2, softInnerSize = null, minQual = 14, maxQual = 90),
            EncodePass(stride = 3, softInnerSize = null, minQual = 10, maxQual = 86)
        )

        var bestUnderCap: ByteArray? = null
        var smallestFallback: ByteArray? = null

        for (pass in passes) {
            val selected = ArrayList<String>((validPaths.size + pass.stride - 1) / pass.stride)
            var i = 0
            while (i < validPaths.size) {
                selected.add(validPaths[i])
                i += pass.stride
            }
            if (selected.isEmpty()) selected.add(validPaths.first())

            val effectiveDuration = (safeDuration * pass.stride).coerceAtMost(1000)
            val minCandidate = encodeAt(selected, effectiveDuration, pass.minQual, pass.softInnerSize)
            if (smallestFallback == null || minCandidate.size < smallestFallback.size) {
                smallestFallback = minCandidate
            }
            if (minCandidate.size > targetCap) {
                continue
            }

            var bestForPass = minCandidate
            var lo = pass.minQual + 1
            var hi = pass.maxQual
            while (lo <= hi) {
                val mid = (lo + hi) ushr 1
                val candidate = encodeAt(selected, effectiveDuration, mid, pass.softInnerSize)
                if (candidate.size <= targetCap) {
                    bestForPass = candidate
                    lo = mid + 1
                } else {
                    hi = mid - 1
                }
            }
            bestUnderCap = bestForPass
            break
        }

        val finalBytes = bestUnderCap ?: smallestFallback ?: ByteArray(0)
        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()
        FileOutputStream(outFile).use { it.write(finalBytes) }
        return finalBytes.size.toLong()
    }

    /**
     * Parses a single-frame WebP RIFF container and extracts only the frame-level
     * chunks allowed inside ANMF: optional ALPH chunk + VP8 / VP8L bitstream chunk.
     */
    private fun extractBitstreamChunks(webpBytes: ByteArray): ByteArray {
        if (webpBytes.size < 12) {
            throw IllegalStateException("Data WebP tidak valid")
        }
        val out = ByteArrayOutputStream()
        var offset = 12 // Skip "RIFF", size(4), "WEBP"
        while (offset + 8 <= webpBytes.size) {
            val fourCc = String(webpBytes, offset, 4, Charsets.US_ASCII)
            val chunkSize = ByteBuffer.wrap(webpBytes, offset + 4, 4)
                .order(ByteOrder.LITTLE_ENDIAN)
                .int
            val paddedSize = chunkSize + (chunkSize and 1)
            val totalChunkBytes = 8 + paddedSize
            if (offset + totalChunkBytes > webpBytes.size) {
                break
            }
            if (fourCc == "ALPH" || fourCc == "VP8 " || fourCc == "VP8L") {
                out.write(webpBytes, offset, totalChunkBytes)
            }
            offset += totalChunkBytes
        }
        return out.toByteArray()
    }

    /**
     * Builds a compliant RIFF WEBP animated container with VP8X, ANIM, and ANMF chunks.
     */
    private fun muxAnimatedWebp(
        width: Int,
        height: Int,
        framePayloads: List<ByteArray>,
        frameDurationMs: Int
    ): ByteArray {
        val body = ByteArrayOutputStream()

        // 1. VP8X Chunk (10 bytes payload)
        body.write("VP8X".toByteArray(Charsets.US_ASCII))
        body.write(int32LE(10))
        // Flags: Alpha (0x10) | Animation (0x02) = 0x12
        body.write(0x12)
        body.write(byteArrayOf(0x00, 0x00, 0x00)) // Reserved
        body.write(uint24LE(width - 1))
        body.write(uint24LE(height - 1))

        // 2. ANIM Chunk (6 bytes payload)
        body.write("ANIM".toByteArray(Charsets.US_ASCII))
        body.write(int32LE(6))
        body.write(byteArrayOf(0x00, 0x00, 0x00, 0x00)) // BGRA transparent background
        body.write(byteArrayOf(0x00, 0x00)) // Loop count: 0 (infinite)

        // 3. ANMF Chunks
        for (payload in framePayloads) {
            val anmfSize = 16 + payload.size
            body.write("ANMF".toByteArray(Charsets.US_ASCII))
            body.write(int32LE(anmfSize))
            body.write(uint24LE(0)) // Frame X / 2
            body.write(uint24LE(0)) // Frame Y / 2
            body.write(uint24LE(width - 1))
            body.write(uint24LE(height - 1))
            body.write(uint24LE(frameDurationMs))
            // Flags: blending=1 (do not blend, bit 1) | disposal=1 (dispose to bg, bit 0) => 0x03
            body.write(0x03)
            body.write(payload)
            if ((anmfSize and 1) == 1) {
                body.write(0x00) // RIFF even-byte padding
            }
        }

        val bodyBytes = body.toByteArray()
        val riffSize = 4 + bodyBytes.size // "WEBP" + chunks
        val result = ByteArrayOutputStream(8 + riffSize)
        result.write("RIFF".toByteArray(Charsets.US_ASCII))
        result.write(int32LE(riffSize))
        result.write("WEBP".toByteArray(Charsets.US_ASCII))
        result.write(bodyBytes)
        return result.toByteArray()
    }

    /**
     * Builds Big-Endian TIFF EXIF bytes ("MM") containing WhatsApp tag 0x5741 ("WA")
     * with JSON metadata (sticker-pack-id, publisher, emojis, and sound-sha256).
     */
    private fun buildWhatsAppExifBytes(metadata: Map<String, Any?>?): ByteArray? {
        if (metadata == null || metadata.isEmpty()) return null
        val json = JSONObject().apply {
            put("sticker-pack-id", metadata["packId"]?.toString() ?: "stikerku_pack")
            put("sticker-pack-name", metadata["packName"]?.toString() ?: "StikerKu")
            put("sticker-pack-publisher", metadata["publisher"]?.toString() ?: "StikerKu")
            val emojiArr = JSONArray()
            val rawEmojis = metadata["emojis"] as? List<*>
            if (rawEmojis != null && rawEmojis.isNotEmpty()) {
                rawEmojis.forEach { emojiArr.put(it.toString()) }
            } else {
                emojiArr.put("😀")
                emojiArr.put("✨")
            }
            put("emojis", emojiArr)

            val explicitSha = metadata["soundSha256"]?.toString()
            val audioPath = metadata["audioPath"]?.toString()
            val resolvedSha = when {
                !explicitSha.isNullOrEmpty() -> explicitSha
                !audioPath.isNullOrEmpty() && File(audioPath).exists() -> computeSha256Base64(File(audioPath))
                else -> null
            }
            if (!resolvedSha.isNullOrEmpty()) {
                put("sound-sha256", resolvedSha)
            }
        }
        val jsonBytes = json.toString().toByteArray(Charsets.UTF_8)
        val header = ByteBuffer.allocate(26).order(ByteOrder.BIG_ENDIAN).apply {
            // TIFF Big-Endian header: "MM", 42, IFD0 offset = 8
            put('M'.code.toByte())
            put('M'.code.toByte())
            putShort(42.toShort())
            putInt(8)
            // IFD0: 1 entry
            putShort(1.toShort())
            // Tag 0x5741 ("WA"), Type 7 (UNDEFINED), Count, ValueOffset = 26
            putShort(0x5741.toShort())
            putShort(7.toShort())
            putInt(jsonBytes.size)
            putInt(26)
            // Next IFD offset = 0
            putInt(0)
        }.array()

        return ByteArrayOutputStream(header.size + jsonBytes.size).apply {
            write(header)
            write(jsonBytes)
        }.toByteArray()
    }

    private fun computeSha256Base64(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buf = ByteArray(8192)
            while (true) {
                val read = input.read(buf)
                if (read <= 0) break
                digest.update(buf, 0, read)
            }
        }
        return Base64.encodeToString(digest.digest(), Base64.NO_WRAP)
    }

    /**
     * Injects an EXIF chunk into a valid RIFF WEBP container, setting the VP8X EXIF flag (0x08).
     */
    private fun injectExifChunk(webpBytes: ByteArray, exifBytes: ByteArray): ByteArray {
        if (webpBytes.size < 16 ||
            String(webpBytes, 0, 4, Charsets.US_ASCII) != "RIFF" ||
            String(webpBytes, 8, 4, Charsets.US_ASCII) != "WEBP"
        ) {
            return webpBytes
        }

        val chunks = ArrayList<Pair<String, ByteArray>>()
        var hasVp8x = false
        var hasAlpha = false
        var offset = 12
        while (offset + 8 <= webpBytes.size) {
            val fourCc = String(webpBytes, offset, 4, Charsets.US_ASCII)
            val chunkSize = ByteBuffer.wrap(webpBytes, offset + 4, 4)
                .order(ByteOrder.LITTLE_ENDIAN)
                .int
            if (chunkSize < 0 || offset + 8 + chunkSize > webpBytes.size) break
            val data = webpBytes.copyOfRange(offset + 8, offset + 8 + chunkSize)
            if (fourCc == "VP8X") {
                hasVp8x = true
            } else if (fourCc == "ALPH") {
                hasAlpha = true
            } else if (fourCc == "VP8L" && data.size >= 5 && data[0] == 0x2F.toByte()) {
                if ((data[4].toInt() and 0x10) != 0) hasAlpha = true
            }
            if (fourCc != "EXIF") {
                chunks.add(fourCc to data)
            }
            offset += 8 + chunkSize + (chunkSize and 1)
        }

        val body = ByteArrayOutputStream()
        if (!hasVp8x) {
            val flags = (0x08 or (if (hasAlpha) 0x10 else 0)).toByte()
            body.write("VP8X".toByteArray(Charsets.US_ASCII))
            body.write(int32LE(10))
            body.write(flags.toInt())
            body.write(byteArrayOf(0x00, 0x00, 0x00))
            body.write(uint24LE(STICKER_SIZE - 1))
            body.write(uint24LE(STICKER_SIZE - 1))
        }

        for ((fourCc, data) in chunks) {
            val writtenData = if (fourCc == "VP8X" && data.isNotEmpty()) {
                data.clone().also { it[0] = (it[0].toInt() or 0x08).toByte() }
            } else {
                data
            }
            body.write(fourCc.toByteArray(Charsets.US_ASCII))
            body.write(int32LE(writtenData.size))
            body.write(writtenData)
            if ((writtenData.size and 1) == 1) body.write(0x00)
        }

        body.write("EXIF".toByteArray(Charsets.US_ASCII))
        body.write(int32LE(exifBytes.size))
        body.write(exifBytes)
        if ((exifBytes.size and 1) == 1) body.write(0x00)

        val bodyBytes = body.toByteArray()
        val riffSize = 4 + bodyBytes.size
        return ByteArrayOutputStream(8 + riffSize).apply {
            write("RIFF".toByteArray(Charsets.US_ASCII))
            write(int32LE(riffSize))
            write("WEBP".toByteArray(Charsets.US_ASCII))
            write(bodyBytes)
        }.toByteArray()
    }

    private fun int32LE(value: Int): ByteArray = byteArrayOf(
        (value and 0xFF).toByte(),
        ((value ushr 8) and 0xFF).toByte(),
        ((value ushr 16) and 0xFF).toByte(),
        ((value ushr 24) and 0xFF).toByte()
    )

    private fun uint24LE(value: Int): ByteArray = byteArrayOf(
        (value and 0xFF).toByte(),
        ((value ushr 8) and 0xFF).toByte(),
        ((value ushr 16) and 0xFF).toByte()
    )
}
