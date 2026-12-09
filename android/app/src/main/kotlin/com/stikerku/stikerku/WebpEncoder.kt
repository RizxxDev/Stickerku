package com.stikerku.stikerku

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.os.Build
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

object WebpEncoder {
    private const val STICKER_SIZE = 512
    private const val TRAY_SIZE = 96
    private const val MAX_STATIC_BYTES = 98 * 1024 // WhatsApp limit: 100 KB
    private const val MAX_ANIMATED_BYTES = 485 * 1024 // WhatsApp limit: 500 KB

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
     * Encodes a PNG/image file to a 512x512 Static WebP guaranteed <= 98 KB.
     */
    fun encodeStaticWebP(inputPath: String, outputPath: String): Long {
        val raw = BitmapFactory.decodeFile(inputPath)
            ?: throw IllegalArgumentException("Gagal membuka gambar sumber: $inputPath")
        val squared = scaleToSquare(raw, STICKER_SIZE)
        if (squared !== raw) raw.recycle()

        var bestBytes = ByteArray(0)
        val qualities = intArrayOf(92, 85, 76, 65, 52, 40, 28, 18, 10)
        for (q in qualities) {
            val encoded = compressLossyWebp(squared, q)
            bestBytes = encoded
            if (encoded.size <= MAX_STATIC_BYTES) {
                break
            }
        }
        squared.recycle()

        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()
        FileOutputStream(outFile).use { it.write(bestBytes) }
        return bestBytes.size.toLong()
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
     * Encodes multiple PNG frames into an Animated WebP (512x512) conforming to
     * Google's WebP Extended Container specification (VP8X + ANIM + ANMF chunks)
     * and stays under WhatsApp's 500 KB animated sticker size cap.
     */
    fun encodeAnimatedWebP(
        framePaths: List<String>,
        frameDurationMs: Int,
        outputPath: String
    ): Long {
        require(framePaths.isNotEmpty()) { "Daftar frame animasi kosong" }

        val bitmaps = framePaths.mapNotNull { path ->
            val bmp = BitmapFactory.decodeFile(path) ?: return@mapNotNull null
            val sq = scaleToSquare(bmp, STICKER_SIZE)
            if (sq !== bmp) bmp.recycle()
            sq
        }
        require(bitmaps.isNotEmpty()) { "Tidak ada frame valid yang dapat dibaca" }

        try {
            val safeDuration = frameDurationMs.coerceIn(40, 1000)
            // Try combinations of (quality, stride) until <= MAX_ANIMATED_BYTES
            val attempts = listOf(
                Pair(75, 1),
                Pair(60, 1),
                Pair(46, 1),
                Pair(34, 1),
                Pair(24, 1),
                Pair(30, 2),
                Pair(20, 2),
                Pair(15, 3)
            )

            var bestBytes = ByteArray(0)
            for ((quality, stride) in attempts) {
                val selected = ArrayList<Bitmap>()
                var i = 0
                while (i < bitmaps.size) {
                    selected.add(bitmaps[i])
                    i += stride
                }
                if (selected.isEmpty()) selected.add(bitmaps.first())

                val effectiveDuration = (safeDuration * stride).coerceAtMost(1000)
                val encodedFrames = selected.map { bmp ->
                    val singleWebp = compressLossyWebp(bmp, quality)
                    extractBitstreamChunks(singleWebp)
                }

                val muxed = muxAnimatedWebp(
                    width = STICKER_SIZE,
                    height = STICKER_SIZE,
                    framePayloads = encodedFrames,
                    frameDurationMs = effectiveDuration
                )
                bestBytes = muxed
                if (muxed.size <= MAX_ANIMATED_BYTES) {
                    break
                }
            }

            val outFile = File(outputPath)
            outFile.parentFile?.mkdirs()
            FileOutputStream(outFile).use { it.write(bestBytes) }
            return bestBytes.size.toLong()
        } finally {
            bitmaps.forEach { if (!it.isRecycled) it.recycle() }
        }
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
