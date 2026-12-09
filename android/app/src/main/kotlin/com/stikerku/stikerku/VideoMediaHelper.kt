package com.stikerku.stikerku

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer

object VideoMediaHelper {
    private const val FRAME_SIZE = 512

    /**
     * Extracts trimmed video frames as 512x512 PNG files for the sticker editor.
     */
    fun extractVideoFrames(
        videoPath: String,
        startMs: Long,
        endMs: Long,
        fps: Int,
        outputDirPath: String
    ): List<String> {
        val outputDir = File(outputDirPath)
        outputDir.mkdirs()

        val retriever = MediaMetadataRetriever()
        val resultPaths = ArrayList<String>()
        try {
            retriever.setDataSource(videoPath)
            val durationStr = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
            val totalDurationMs = durationStr?.toLongOrNull() ?: 3000L

            val clampedStart = startMs.coerceIn(0L, (totalDurationMs - 200L).coerceAtLeast(0L))
            val clampedEnd = endMs.coerceIn(clampedStart + 300L, totalDurationMs.coerceAtLeast(clampedStart + 300L))
            val clipDuration = (clampedEnd - clampedStart).coerceAtMost(8000L)

            val targetFps = fps.coerceIn(4, 12)
            val stepMs = (1000L / targetFps).coerceAtLeast(80L)
            val maxFrames = 24

            var frameIndex = 0
            var currentMs = clampedStart
            while (currentMs <= clampedStart + clipDuration && frameIndex < maxFrames) {
                val raw = retriever.getFrameAtTime(
                    currentMs * 1000L,
                    MediaMetadataRetriever.OPTION_CLOSEST
                )
                if (raw != null) {
                    val squared = cropCenterSquare(raw, FRAME_SIZE)
                    if (squared !== raw) raw.recycle()
                    val outFile = File(outputDir, "frame_${frameIndex.toString().padStart(3, '0')}.png")
                    FileOutputStream(outFile).use { stream ->
                        squared.compress(Bitmap.CompressFormat.PNG, 100, stream)
                    }
                    squared.recycle()
                    resultPaths.add(outFile.absolutePath)
                    frameIndex++
                }
                currentMs += stepMs
            }
        } finally {
            retriever.release()
        }
        return resultPaths
    }

    /**
     * Extracts the audio track from a video file into an .m4a file (trimmed to startMs..endMs).
     * Returns the output path if an audio track exists, or null if the video has no audio.
     */
    fun extractAudioFromVideo(
        videoPath: String,
        startMs: Long,
        endMs: Long,
        outputPath: String
    ): String? {
        val extractor = MediaExtractor()
        var muxer: MediaMuxer? = null
        try {
            extractor.setDataSource(videoPath)
            var audioTrackIndex = -1
            var audioFormat: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val fmt = extractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    audioTrackIndex = i
                    audioFormat = fmt
                    break
                }
            }
            if (audioTrackIndex < 0 || audioFormat == null) return null

            val mime = audioFormat.getString(MediaFormat.KEY_MIME) ?: return null
            if (mime != MediaFormat.MIMETYPE_AUDIO_AAC) {
                // Transcode non-AAC audio to AAC for universal MP4/M4A compatibility
                return transcodeAudioToM4a(videoPath, startMs, endMs, outputPath)
            }

            extractor.selectTrack(audioTrackIndex)
            val startUs = startMs * 1000L
            val endUs = endMs * 1000L
            if (startUs > 0) {
                extractor.seekTo(startUs, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
            }

            val outFile = File(outputPath)
            outFile.parentFile?.mkdirs()
            muxer = MediaMuxer(outFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            val muxTrack = muxer.addTrack(audioFormat)
            muxer.start()

            val buffer = ByteBuffer.allocate(256 * 1024)
            val info = MediaCodec.BufferInfo()
            var basePtsUs = -1L

            while (true) {
                val sampleSize = extractor.readSampleData(buffer, 0)
                if (sampleSize < 0) break
                val sampleTime = extractor.sampleTime
                if (sampleTime > endUs && endUs > startUs) break
                if (sampleTime >= startUs) {
                    if (basePtsUs < 0) basePtsUs = sampleTime
                    info.offset = 0
                    info.size = sampleSize
                    info.presentationTimeUs = (sampleTime - basePtsUs).coerceAtLeast(0L)
                    info.flags = mapExtractorFlags(extractor.sampleFlags)
                    muxer.writeSampleData(muxTrack, buffer, info)
                }
                extractor.advance()
            }
            return outFile.absolutePath
        } catch (_: Exception) {
            return null
        } finally {
            try {
                muxer?.stop()
                muxer?.release()
            } catch (_: Exception) {
            }
            extractor.release()
        }
    }

    /**
     * Combines sticker PNG frame(s) and an audio file into a shareable looping 512x512 MP4
     * with H.264 video + AAC audio for WhatsApp "Sticker With Audio" hybrid sharing.
     */
    fun createLoopingMp4WithAudio(
        framePaths: List<String>,
        frameDurationMs: Int,
        audioPath: String,
        outputPath: String
    ): String {
        require(framePaths.isNotEmpty()) { "Frame stiker kosong" }
        val audioFile = File(audioPath)
        require(audioFile.exists()) { "File audio tidak ditemukan: $audioPath" }

        // Ensure audio is AAC in M4A container so MediaMuxer can mux cleanly
        val aacAudioPath = ensureAacM4a(audioPath, File(outputPath).parentFile ?: File("/tmp"))

        val audioExtractor = MediaExtractor()
        audioExtractor.setDataSource(aacAudioPath)
        var audioTrackIdx = -1
        var audioFormat: MediaFormat? = null
        for (i in 0 until audioExtractor.trackCount) {
            val fmt = audioExtractor.getTrackFormat(i)
            val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
            if (mime.startsWith("audio/")) {
                audioTrackIdx = i
                audioFormat = fmt
                break
            }
        }
        require(audioTrackIdx >= 0 && audioFormat != null) { "Track audio tidak valid" }

        val rawDurationUs = if (audioFormat.containsKey(MediaFormat.KEY_DURATION)) {
            audioFormat.getLong(MediaFormat.KEY_DURATION)
        } else {
            4_000_000L
        }
        val totalDurationUs = rawDurationUs.coerceIn(1_500_000L, 15_000_000L)

        // Select H.264 encoder & supported YUV420 color format
        val codecInfo = selectAvcEncoder()
            ?: throw IllegalStateException("Encoder video H.264 tidak tersedia di perangkat ini")
        val colorFormat = selectYuvColorFormat(codecInfo)
        val isSemiPlanar = (colorFormat == MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420SemiPlanar)

        val fps = if (framePaths.size == 1) 5 else (1000 / frameDurationMs.coerceIn(66, 250)).coerceIn(5, 15)
        val frameStepUs = 1_000_000L / fps

        // Pre-convert unique sticker frames to YUV buffers on a clean dark canvas
        val yuvFrames = framePaths.mapNotNull { path ->
            val raw = BitmapFactory.decodeFile(path) ?: return@mapNotNull null
            val composited = renderOnDarkBackground(raw, FRAME_SIZE)
            if (composited !== raw) raw.recycle()
            val yuv = bitmapToYuv420(composited, isSemiPlanar)
            composited.recycle()
            yuv
        }
        require(yuvFrames.isNotEmpty()) { "Gagal memuat frame stiker untuk video MP4" }

        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()

        val videoFormat = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, FRAME_SIZE, FRAME_SIZE).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, colorFormat)
            setInteger(MediaFormat.KEY_BIT_RATE, 900_000)
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        }

        val encoder = MediaCodec.createByCodecName(codecInfo.name)
        val muxer = MediaMuxer(outFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        var muxerStarted = false
        var videoTrackIndex = -1
        var muxAudioTrackIndex = -1

        try {
            encoder.configure(videoFormat, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            encoder.start()

            val bufferInfo = MediaCodec.BufferInfo()
            val totalVideoFrames = ((totalDurationUs / frameStepUs).toInt()).coerceAtLeast(fps)
            var inputFrameIdx = 0
            var inputDone = false
            var outputDone = false

            while (!outputDone) {
                if (!inputDone) {
                    val inIdx = encoder.dequeueInputBuffer(10_000)
                    if (inIdx >= 0) {
                        val inBuf = encoder.getInputBuffer(inIdx)!!
                        if (inputFrameIdx >= totalVideoFrames) {
                            encoder.queueInputBuffer(
                                inIdx,
                                0,
                                0,
                                inputFrameIdx * frameStepUs,
                                MediaCodec.BUFFER_FLAG_END_OF_STREAM
                            )
                            inputDone = true
                        } else {
                            val yuv = yuvFrames[inputFrameIdx % yuvFrames.size]
                            inBuf.clear()
                            inBuf.put(yuv)
                            encoder.queueInputBuffer(
                                inIdx,
                                0,
                                yuv.size,
                                inputFrameIdx * frameStepUs,
                                0
                            )
                            inputFrameIdx++
                        }
                    }
                }

                val outIdx = encoder.dequeueOutputBuffer(bufferInfo, 10_000)
                when {
                    outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        videoTrackIndex = muxer.addTrack(encoder.outputFormat)
                        muxAudioTrackIndex = muxer.addTrack(audioFormat)
                        muxer.start()
                        muxerStarted = true
                    }
                    outIdx >= 0 -> {
                        val encoded = encoder.getOutputBuffer(outIdx)!!
                        if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) {
                            bufferInfo.size = 0
                        }
                        if (bufferInfo.size > 0 && muxerStarted) {
                            encoded.position(bufferInfo.offset)
                            encoded.limit(bufferInfo.offset + bufferInfo.size)
                            muxer.writeSampleData(videoTrackIndex, encoded, bufferInfo)
                        }
                        encoder.releaseOutputBuffer(outIdx, false)
                        if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            outputDone = true
                        }
                    }
                }
            }

            // Copy audio samples into muxer
            if (muxerStarted && muxAudioTrackIndex >= 0) {
                audioExtractor.selectTrack(audioTrackIdx)
                val audioBuf = ByteBuffer.allocate(256 * 1024)
                val audioInfo = MediaCodec.BufferInfo()
                while (true) {
                    val sampleSize = audioExtractor.readSampleData(audioBuf, 0)
                    if (sampleSize < 0) break
                    val pts = audioExtractor.sampleTime
                    if (pts > totalDurationUs) break
                    audioInfo.offset = 0
                    audioInfo.size = sampleSize
                    audioInfo.presentationTimeUs = pts.coerceAtLeast(0L)
                    audioInfo.flags = mapExtractorFlags(audioExtractor.sampleFlags)
                    muxer.writeSampleData(muxAudioTrackIndex, audioBuf, audioInfo)
                    audioExtractor.advance()
                }
            }

            return outFile.absolutePath
        } finally {
            try {
                encoder.stop()
                encoder.release()
            } catch (_: Exception) {
            }
            try {
                if (muxerStarted) muxer.stop()
                muxer.release()
            } catch (_: Exception) {
            }
            audioExtractor.release()
        }
    }

    private fun ensureAacM4a(audioPath: String, workDir: File): String {
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(audioPath)
            for (i in 0 until extractor.trackCount) {
                val fmt = extractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime == MediaFormat.MIMETYPE_AUDIO_AAC) {
                    return audioPath
                }
            }
        } finally {
            extractor.release()
        }
        val transcoded = File(workDir, "transcoded_${System.currentTimeMillis()}.m4a")
        return transcodeAudioToM4a(audioPath, 0L, 15_000L, transcoded.absolutePath)
            ?: audioPath
    }

    private fun transcodeAudioToM4a(
        inputPath: String,
        startMs: Long,
        endMs: Long,
        outputPath: String
    ): String? {
        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        var encoder: MediaCodec? = null
        var muxer: MediaMuxer? = null
        var muxerStarted = false

        try {
            extractor.setDataSource(inputPath)
            var trackIdx = -1
            var srcFormat: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val fmt = extractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    trackIdx = i
                    srcFormat = fmt
                    break
                }
            }
            if (trackIdx < 0 || srcFormat == null) return null

            val srcMime = srcFormat.getString(MediaFormat.KEY_MIME) ?: return null
            val sampleRate = if (srcFormat.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                srcFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            } else {
                44100
            }
            val channelCount = if (srcFormat.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                srcFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            } else {
                1
            }

            extractor.selectTrack(trackIdx)
            val startUs = startMs * 1000L
            val endUs = endMs * 1000L
            if (startUs > 0) extractor.seekTo(startUs, MediaExtractor.SEEK_TO_CLOSEST_SYNC)

            decoder = MediaCodec.createDecoderByType(srcMime)
            decoder.configure(srcFormat, null, null, 0)
            decoder.start()

            val aacFormat = MediaFormat.createAudioFormat(
                MediaFormat.MIMETYPE_AUDIO_AAC,
                sampleRate,
                channelCount
            ).apply {
                setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
                setInteger(MediaFormat.KEY_BIT_RATE, 96_000)
                setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
            }

            encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
            encoder.configure(aacFormat, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            encoder.start()

            val outFile = File(outputPath)
            outFile.parentFile?.mkdirs()
            muxer = MediaMuxer(outFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)

            var muxTrack = -1
            var extractorDone = false
            var decoderDone = false
            var encoderDone = false
            val decInfo = MediaCodec.BufferInfo()
            val encInfo = MediaCodec.BufferInfo()
            var basePtsUs = -1L

            while (!encoderDone) {
                if (!extractorDone) {
                    val inIdx = decoder.dequeueInputBuffer(5_000)
                    if (inIdx >= 0) {
                        val buf = decoder.getInputBuffer(inIdx)!!
                        val size = extractor.readSampleData(buf, 0)
                        val sampleTime = extractor.sampleTime
                        if (size < 0 || (endUs > startUs && sampleTime > endUs)) {
                            decoder.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            extractorDone = true
                        } else {
                            decoder.queueInputBuffer(inIdx, 0, size, sampleTime, 0)
                            extractor.advance()
                        }
                    }
                }

                if (!decoderDone) {
                    val outIdx = decoder.dequeueOutputBuffer(decInfo, 5_000)
                    if (outIdx >= 0) {
                        val pcmBuf = decoder.getOutputBuffer(outIdx)!!
                        val isEos = (decInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                        if (decInfo.size > 0 && decInfo.presentationTimeUs >= startUs) {
                            if (basePtsUs < 0) basePtsUs = decInfo.presentationTimeUs
                            val pcmBytes = ByteArray(decInfo.size)
                            pcmBuf.position(decInfo.offset)
                            pcmBuf.get(pcmBytes)

                            var offset = 0
                            while (offset < pcmBytes.size) {
                                val encInIdx = encoder.dequeueInputBuffer(10_000)
                                if (encInIdx >= 0) {
                                    val encBuf = encoder.getInputBuffer(encInIdx)!!
                                    encBuf.clear()
                                    val chunkLen = minOf(encBuf.remaining(), pcmBytes.size - offset)
                                    encBuf.put(pcmBytes, offset, chunkLen)
                                    val pts = (decInfo.presentationTimeUs - basePtsUs).coerceAtLeast(0L)
                                    encoder.queueInputBuffer(encInIdx, 0, chunkLen, pts, 0)
                                    offset += chunkLen
                                }
                            }
                        }
                        decoder.releaseOutputBuffer(outIdx, false)
                        if (isEos) {
                            val encInIdx = encoder.dequeueInputBuffer(10_000)
                            if (encInIdx >= 0) {
                                encoder.queueInputBuffer(encInIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            }
                            decoderDone = true
                        }
                    }
                }

                val encOutIdx = encoder.dequeueOutputBuffer(encInfo, 5_000)
                when {
                    encOutIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        muxTrack = muxer.addTrack(encoder.outputFormat)
                        muxer.start()
                        muxerStarted = true
                    }
                    encOutIdx >= 0 -> {
                        val outBuf = encoder.getOutputBuffer(encOutIdx)!!
                        if ((encInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) {
                            encInfo.size = 0
                        }
                        if (encInfo.size > 0 && muxerStarted) {
                            outBuf.position(encInfo.offset)
                            outBuf.limit(encInfo.offset + encInfo.size)
                            muxer.writeSampleData(muxTrack, outBuf, encInfo)
                        }
                        encoder.releaseOutputBuffer(encOutIdx, false)
                        if ((encInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            encoderDone = true
                        }
                    }
                }
            }
            return if (outFile.exists() && outFile.length() > 0) outFile.absolutePath else null
        } catch (_: Exception) {
            return null
        } finally {
            try {
                decoder?.stop()
                decoder?.release()
            } catch (_: Exception) {
            }
            try {
                encoder?.stop()
                encoder?.release()
            } catch (_: Exception) {
            }
            try {
                if (muxerStarted) muxer?.stop()
                muxer?.release()
            } catch (_: Exception) {
            }
            extractor.release()
        }
    }

    private fun mapExtractorFlags(extractorFlags: Int): Int {
        var flags = 0
        if ((extractorFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) {
            flags = flags or MediaCodec.BUFFER_FLAG_KEY_FRAME
        }
        return flags
    }

    private fun cropCenterSquare(src: Bitmap, targetSize: Int): Bitmap {
        val side = minOf(src.width, src.height)
        val x = (src.width - side) / 2
        val y = (src.height - side) / 2
        val out = Bitmap.createBitmap(targetSize, targetSize, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        canvas.drawBitmap(src, Rect(x, y, x + side, y + side), Rect(0, 0, targetSize, targetSize), paint)
        return out
    }

    private fun renderOnDarkBackground(src: Bitmap, targetSize: Int): Bitmap {
        val out = Bitmap.createBitmap(targetSize, targetSize, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        // Rich dark WhatsApp chat bubble background so transparent stickers pop in MP4
        canvas.drawColor(Color.parseColor("#0B141A"))
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        val pad = 16
        val dst = Rect(pad, pad, targetSize - pad, targetSize - pad)
        canvas.drawBitmap(src, null, dst, paint)
        return out
    }

    private fun selectAvcEncoder(): MediaCodecInfo? {
        val list = MediaCodecList(MediaCodecList.REGULAR_CODECS)
        for (info in list.codecInfos) {
            if (!info.isEncoder) continue
            if (info.supportedTypes.any { it.equals(MediaFormat.MIMETYPE_VIDEO_AVC, ignoreCase = true) }) {
                val caps = info.getCapabilitiesForType(MediaFormat.MIMETYPE_VIDEO_AVC)
                val hasYuv = caps.colorFormats.any {
                    it == MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420SemiPlanar ||
                        it == MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Planar
                }
                if (hasYuv) return info
            }
        }
        return null
    }

    private fun selectYuvColorFormat(codecInfo: MediaCodecInfo): Int {
        val caps = codecInfo.getCapabilitiesForType(MediaFormat.MIMETYPE_VIDEO_AVC)
        if (caps.colorFormats.contains(MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420SemiPlanar)) {
            return MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420SemiPlanar
        }
        return MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Planar
    }

    private fun bitmapToYuv420(bitmap: Bitmap, semiPlanar: Boolean): ByteArray {
        val w = bitmap.width
        val h = bitmap.height
        val argb = IntArray(w * h)
        bitmap.getPixels(argb, 0, w, 0, 0, w, h)

        val frameSize = w * h
        val yuv = ByteArray(frameSize * 3 / 2)
        var yIndex = 0
        var uvIndex = frameSize
        var uIndex = frameSize
        var vIndex = frameSize + frameSize / 4

        for (j in 0 until h) {
            for (i in 0 until w) {
                val pixel = argb[j * w + i]
                val r = (pixel shr 16) and 0xFF
                val g = (pixel shr 8) and 0xFF
                val b = pixel and 0xFF

                val y = ((66 * r + 129 * g + 25 * b + 128) shr 8) + 16
                yuv[yIndex++] = y.coerceIn(0, 255).toByte()

                if ((j and 1) == 0 && (i and 1) == 0) {
                    val u = ((-38 * r - 74 * g + 112 * b + 128) shr 8) + 128
                    val v = ((112 * r - 94 * g - 18 * b + 128) shr 8) + 128
                    if (semiPlanar) {
                        yuv[uvIndex++] = u.coerceIn(0, 255).toByte()
                        yuv[uvIndex++] = v.coerceIn(0, 255).toByte()
                    } else {
                        yuv[uIndex++] = u.coerceIn(0, 255).toByte()
                        yuv[vIndex++] = v.coerceIn(0, 255).toByte()
                    }
                }
            }
        }
        return yuv
    }
}
