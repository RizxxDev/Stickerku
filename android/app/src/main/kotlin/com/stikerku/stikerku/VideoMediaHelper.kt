package com.stikerku.stikerku

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.YuvImage
import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.os.Build
import android.util.Base64
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import java.util.concurrent.TimeoutException

/** Raised when the Ogg/Opus conversion required for a WhatsApp Sound Sticker fails. */
class AudioOpusException(message: String) : Exception(message)

object VideoMediaHelper {
    private const val FRAME_SIZE = 512

    /**
     * Returns the full duration in milliseconds of an audio or video file.
     */
    fun getAudioDurationMs(filePath: String): Long {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(filePath)
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull()
                ?.coerceAtLeast(500L)
                ?: 3000L
        } catch (_: Exception) {
            3000L
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }
    }

    /**
     * Trims an audio or video file's audio track to startMs..endMs (500..15000 ms).
     * Prefers WhatsApp-native 48kHz mono Ogg/Opus (.ogg) on Android 10+ and falls
     * back cleanly to AAC-LC (.m4a) on older APIs or unsupported encoders.
     */
    fun trimAudioForSticker(
        inputPath: String,
        startMs: Long,
        endMs: Long,
        outputBasePath: String
    ): Map<String, Any> {
        val safeStart = startMs.coerceAtLeast(0L)
        val safeEnd = endMs.coerceIn(safeStart + 500L, safeStart + 15_000L)

        var finalPath: String? = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val oggTarget = "$outputBasePath.ogg"
            finalPath = try {
                transcodeAudioToOpusOgg(inputPath, safeStart, safeEnd, oggTarget)
            } catch (_: Exception) {
                File(oggTarget).delete()
                null
            }
        }

        if (finalPath == null) {
            val m4aTarget = "$outputBasePath.m4a"
            finalPath = extractAudioFromVideo(inputPath, safeStart, safeEnd, m4aTarget)
                ?: transcodeAudioToM4a(inputPath, safeStart, safeEnd, m4aTarget)
                ?: throw IllegalStateException("Gagal memotong atau mengonversi track audio")
        }

        val outFile = File(finalPath)
        val actualDuration = getAudioDurationMs(finalPath)
            .coerceIn(500L, 15_000L)
        val sha256 = computeFileSha256Base64(outFile)
        val format = if (finalPath.lowercase().endsWith(".ogg")) "ogg" else "m4a"
        return mapOf(
            "path" to finalPath,
            "durationMs" to actualDuration.toInt(),
            "sha256Base64" to sha256,
            "format" to format
        )
    }

    /**
     * Extracts normalized waveform amplitudes (0.08..1.0) across the audio track
     * using fast MediaExtractor packet size sampling.
     */
    fun extractAudioWaveform(audioPath: String, sampleCount: Int = 48): List<Double> {
        val safeCount = sampleCount.coerceIn(12, 96)
        val defaultWave = List(safeCount) { i ->
            val phase = (i % 8) / 7.0
            0.25 + 0.55 * kotlin.math.sin(phase * Math.PI)
        }
        val extractor = MediaExtractor()
        return try {
            extractor.setDataSource(audioPath)
            var trackIdx = -1
            var trackFmt: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val fmt = extractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    trackIdx = i
                    trackFmt = fmt
                    break
                }
            }
            if (trackIdx < 0 || trackFmt == null) return defaultWave
            extractor.selectTrack(trackIdx)

            val durationUs = if (trackFmt.containsKey(MediaFormat.KEY_DURATION)) {
                trackFmt.getLong(MediaFormat.KEY_DURATION)
            } else {
                getAudioDurationMs(audioPath) * 1000L
            }.coerceAtLeast(100_000L)

            val totals = DoubleArray(safeCount)
            val counts = IntArray(safeCount)
            var packetCount = 0
            while (packetCount < 12000) {
                val pts = extractor.sampleTime
                if (pts < 0) break
                val size = extractor.sampleSize
                if (size > 0) {
                    val bucket = (((pts.toDouble() / durationUs.toDouble()) * safeCount).toInt())
                        .coerceIn(0, safeCount - 1)
                    totals[bucket] += size.toDouble()
                    counts[bucket]++
                }
                if (!extractor.advance()) break
                packetCount++
            }

            val averages = DoubleArray(safeCount) { idx ->
                if (counts[idx] > 0) totals[idx] / counts[idx] else 0.0
            }
            val maxVal = averages.maxOrNull()?.coerceAtLeast(1.0) ?: 1.0
            if (maxVal <= 1.0 && averages.all { it == 0.0 }) return defaultWave

            averages.mapIndexed { idx, value ->
                val norm = if (value > 0.0) {
                    (value / maxVal).coerceIn(0.08, 1.0)
                } else {
                    val left = if (idx > 0) averages[idx - 1] / maxVal else 0.15
                    left.coerceIn(0.10, 0.7)
                }
                norm
            }
        } catch (_: Exception) {
            defaultWave
        } finally {
            try {
                extractor.release()
            } catch (_: Exception) {
            }
        }
    }

    /**
     * Growable byte FIFO used to align decoded PCM into exact encoder frames.
     */
    private class PcmByteFifo {
        private var buf = ByteArray(64 * 1024)
        private var head = 0
        private var tail = 0

        val size: Int get() = tail - head

        fun isEmpty(): Boolean = size == 0

        fun append(src: ByteArray) {
            if (src.isEmpty()) return
            val n = size
            if (tail + src.size > buf.size) {
                val target = if (n + src.size > buf.size) {
                    ByteArray(maxOf(buf.size * 2, n + src.size))
                } else {
                    buf
                }
                System.arraycopy(buf, head, target, 0, n)
                buf = target
                head = 0
                tail = n
            }
            System.arraycopy(src, 0, buf, tail, src.size)
            tail += src.size
        }

        /** Reads exactly [frameBytes] bytes; pads with zeros if fewer bytes remain. */
        fun consumePadded(frameBytes: Int): ByteArray {
            val out = ByteArray(frameBytes)
            val take = minOf(size, frameBytes)
            System.arraycopy(buf, head, out, 0, take)
            head += take
            if (head == tail) {
                head = 0
                tail = 0
            }
            return out
        }
    }

    private fun checkTranscodeDeadline(deadlineNs: Long, label: String, deadlineMs: Long) {
        if (Thread.currentThread().isInterrupted) {
            throw InterruptedException("$label dibatalkan")
        }
        if (System.nanoTime() > deadlineNs) {
            throw TimeoutException("$label melebihi batas waktu ${deadlineMs / 1000} detik")
        }
    }

    /**
     * Transcodes startMs..endMs audio segment to 48 kHz mono Opus inside an RFC 7845 Ogg container (API 29+).
     *
     * Uses a single non-blocking pump loop: encoder output is always fully drained before more
     * input is queued (prevents backpressure deadlock), PCM is re-chunked into exact 20 ms Opus
     * frames, raw Opus packets are wrapped via pure-Kotlin [OggOpusMuxer] (avoiding OEM
     * MediaMuxer OggWriter header bugs), and the written file is self-checked with MediaCodec decode.
     */
    private fun transcodeAudioToOpusOgg(
        inputPath: String,
        startMs: Long,
        endMs: Long,
        outputPath: String,
        deadlineMs: Long = 20_000L
    ): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val opusEncoderInfo = selectAudioEncoder(MediaFormat.MIMETYPE_AUDIO_OPUS) ?: return null
        val deadlineNs = System.nanoTime() + deadlineMs * 1_000_000L

        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        var encoder: MediaCodec? = null
        val outFile = File(outputPath)
        var success = false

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
            var srcSampleRate = if (srcFormat.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                srcFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            } else {
                44100
            }
            var srcChannels = if (srcFormat.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                srcFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            } else {
                1
            }

            extractor.selectTrack(trackIdx)
            val startUs = startMs * 1000L
            val endUs = endMs * 1000L
            if (startUs > 0) extractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)

            decoder = MediaCodec.createDecoderByType(srcMime)
            decoder.configure(srcFormat, null, null, 0)
            decoder.start()

            val targetRate = 48000
            val opusFormat = MediaFormat.createAudioFormat(
                MediaFormat.MIMETYPE_AUDIO_OPUS,
                targetRate,
                1
            ).apply {
                setInteger(MediaFormat.KEY_BIT_RATE, 32_000)
                setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 32768)
            }

            encoder = MediaCodec.createByCodecName(opusEncoderInfo.name)
            encoder.configure(opusFormat, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            encoder.start()

            val frameSamples = 960
            val frameBytes = frameSamples * 2
            val fifo = PcmByteFifo()
            val decInfo = MediaCodec.BufferInfo()
            val encInfo = MediaCodec.BufferInfo()
            val packets = ArrayList<ByteArray>(256)
            var preSkip = 312
            var extractorDone = false
            var decoderDone = false
            var encoderEosQueued = false
            var encoderDone = false
            var totalInSamples = 0L

            while (!encoderDone) {
                checkTranscodeDeadline(deadlineNs, "Konversi audio ke Opus", deadlineMs)
                var progressed = false

                // 1) Drain ALL pending encoder output first.
                while (true) {
                    val encOutIdx = encoder.dequeueOutputBuffer(encInfo, 0)
                    if (encOutIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val csd0 = encoder.outputFormat.getByteBuffer("csd-0")
                        if (csd0 != null && csd0.remaining() >= 19) {
                            val dup = csd0.duplicate()
                            val csdBytes = ByteArray(dup.remaining())
                            dup.get(csdBytes)
                            preSkip = OggOpusMuxer.extractPreSkipFromCsd(csdBytes)
                        }
                        progressed = true
                        continue
                    }
                    if (encOutIdx < 0) break
                    val outBuf = encoder.getOutputBuffer(encOutIdx)!!
                    if ((encInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) {
                        if (encInfo.size > 0) {
                            val cfgBytes = ByteArray(encInfo.size)
                            outBuf.position(encInfo.offset)
                            outBuf.limit(encInfo.offset + encInfo.size)
                            outBuf.get(cfgBytes)
                            preSkip = OggOpusMuxer.extractPreSkipFromCsd(cfgBytes)
                        }
                    } else if (encInfo.size > 0) {
                        val pkt = ByteArray(encInfo.size)
                        outBuf.position(encInfo.offset)
                        outBuf.limit(encInfo.offset + encInfo.size)
                        outBuf.get(pkt)
                        packets.add(pkt)
                    }
                    val isEos = (encInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                    encoder.releaseOutputBuffer(encOutIdx, false)
                    progressed = true
                    if (isEos) {
                        encoderDone = true
                        break
                    }
                }
                if (encoderDone) break

                // 2) Feed encoder with exact 20 ms frames (never blocks).
                while (fifo.size >= frameBytes || (decoderDone && !fifo.isEmpty())) {
                    val encInIdx = encoder.dequeueInputBuffer(0)
                    if (encInIdx < 0) break
                    val encBuf = encoder.getInputBuffer(encInIdx)!!
                    encBuf.clear()
                    val frame = fifo.consumePadded(frameBytes)
                    encBuf.put(frame)
                    val ptsUs = (totalInSamples * 1_000_000L) / targetRate
                    encoder.queueInputBuffer(encInIdx, 0, frameBytes, ptsUs, 0)
                    totalInSamples += frameSamples
                    progressed = true
                }

                // 3) Queue encoder EOS only once it was really accepted.
                if (decoderDone && fifo.isEmpty() && !encoderEosQueued) {
                    val encInIdx = encoder.dequeueInputBuffer(0)
                    if (encInIdx >= 0) {
                        val ptsUs = (totalInSamples * 1_000_000L) / targetRate
                        encoder.queueInputBuffer(
                            encInIdx,
                            0,
                            0,
                            ptsUs,
                            MediaCodec.BUFFER_FLAG_END_OF_STREAM
                        )
                        encoderEosQueued = true
                        progressed = true
                    }
                }

                // 4) Feed decoder.
                if (!extractorDone && fifo.size < 64 * 1024) {
                    val inIdx = decoder.dequeueInputBuffer(0)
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
                        progressed = true
                    }
                }

                // 5) Drain decoder output into the PCM FIFO.
                if (!decoderDone && fifo.size < 64 * 1024) {
                    val outIdx = decoder.dequeueOutputBuffer(decInfo, 2_000)
                    if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val fmt = decoder.outputFormat
                        if (fmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                            srcSampleRate = fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        }
                        if (fmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            srcChannels = fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        }
                        progressed = true
                    } else if (outIdx >= 0) {
                        val pcmBuf = decoder.getOutputBuffer(outIdx)!!
                        val isEos = (decInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                        if (decInfo.size > 0 && decInfo.presentationTimeUs >= startUs) {
                            val rawPcm = ByteArray(decInfo.size)
                            pcmBuf.position(decInfo.offset)
                            pcmBuf.get(rawPcm)
                            fifo.append(resamplePcm16ToMono48k(rawPcm, srcSampleRate, srcChannels))
                        }
                        decoder.releaseOutputBuffer(outIdx, false)
                        if (isEos) decoderDone = true
                        progressed = true
                    }
                }

                if (!progressed) Thread.sleep(2)
            }

            if (packets.isEmpty()) return null

            val (oggBytes, _) = OggOpusMuxer.buildOggOpus(
                packets = packets,
                preSkip = preSkip,
                vendor = "StikerKu"
            )
            if (OggOpusMuxer.inspectOggOpus(oggBytes) == null) {
                throw AudioOpusException("Struktur Ogg/Opus tidak valid setelah muxing")
            }

            outFile.parentFile?.mkdirs()
            outFile.writeBytes(oggBytes)

            if (!verifyOggOpusDecodable(outFile.absolutePath)) {
                throw AudioOpusException("Hasil konversi Ogg/Opus gagal lolos uji decode lokal")
            }

            success = outFile.exists() && outFile.length() > 128
            return if (success) outFile.absolutePath else null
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
            extractor.release()
            if (!success) {
                try {
                    outFile.delete()
                } catch (_: Exception) {
                }
            }
        }
    }

    /**
     * Verifies that [oggPath] is readable by Android's MediaExtractor and decodable into PCM
     * by the device's Opus MediaCodec decoder before uploading to WhatsApp.
     */
    private fun verifyOggOpusDecodable(oggPath: String): Boolean {
        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        return try {
            extractor.setDataSource(oggPath)
            var trackIdx = -1
            var fmt: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val trackFmt = extractor.getTrackFormat(i)
                val mime = trackFmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.equals(MediaFormat.MIMETYPE_AUDIO_OPUS, ignoreCase = true)) {
                    trackIdx = i
                    fmt = trackFmt
                    break
                }
            }
            if (trackIdx < 0 || fmt == null) return false
            extractor.selectTrack(trackIdx)

            decoder = MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_AUDIO_OPUS)
            decoder.configure(fmt, null, null, 0)
            decoder.start()

            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var fedPackets = 0
            var decodedBytes = 0
            val deadlineNs = System.nanoTime() + 1_500_000_000L

            while (System.nanoTime() < deadlineNs) {
                if (!inputDone) {
                    val inIdx = decoder.dequeueInputBuffer(2_000)
                    if (inIdx >= 0) {
                        val buf = decoder.getInputBuffer(inIdx)!!
                        val sz = if (fedPackets < 10) extractor.readSampleData(buf, 0) else -1
                        if (sz < 0) {
                            decoder.queueInputBuffer(
                                inIdx,
                                0,
                                0,
                                0,
                                MediaCodec.BUFFER_FLAG_END_OF_STREAM
                            )
                            inputDone = true
                        } else {
                            val pts = extractor.sampleTime.coerceAtLeast(0L)
                            decoder.queueInputBuffer(inIdx, 0, sz, pts, 0)
                            extractor.advance()
                            fedPackets++
                        }
                    }
                }

                val outIdx = decoder.dequeueOutputBuffer(info, 5_000)
                if (outIdx >= 0) {
                    if (info.size > 0) {
                        decodedBytes += info.size
                    }
                    val eos = (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                    decoder.releaseOutputBuffer(outIdx, false)
                    if (decodedBytes > 0 || eos) break
                } else if (outIdx == MediaCodec.INFO_TRY_AGAIN_LATER && inputDone) {
                    Thread.sleep(2)
                }
            }
            decodedBytes > 0
        } catch (_: Exception) {
            false
        } finally {
            try {
                decoder?.stop()
                decoder?.release()
            } catch (_: Exception) {
            }
            try {
                extractor.release()
            } catch (_: Exception) {
            }
        }
    }

    /**
     * Returns a ready-to-send Ogg/Opus 48 kHz mono file for [inputPath], converting (once) and
     * caching the result under [cacheDir]/wa_audio_cache. Throws [AudioOpusException] on failure.
     */
    fun transcodeToOpusCached(
        inputPath: String,
        durationMs: Long,
        cacheDir: File
    ): Map<String, Any> {
        val srcFile = File(inputPath)
        if (!srcFile.exists()) {
            throw AudioOpusException("File audio tidak ditemukan: $inputPath")
        }
        if (inputPath.lowercase().endsWith(".ogg") && srcFile.length() > 128) {
            val srcInfo = try {
                OggOpusMuxer.inspectOggOpus(srcFile.readBytes())
            } catch (_: Exception) {
                null
            }
            if (srcInfo != null && verifyOggOpusDecodable(srcFile.absolutePath)) {
                return mapOf(
                    "path" to srcFile.absolutePath,
                    "cached" to true,
                    "elapsedMs" to 0L,
                    "sizeBytes" to srcFile.length(),
                    "packets" to srcInfo.packetCount,
                    "preSkip" to srcInfo.preSkip,
                    "durationMs" to srcInfo.durationMs,
                    "decodeOk" to true
                )
            }
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            throw AudioOpusException("Konversi Ogg/Opus butuh Android 10 (API 29) atau lebih baru")
        }

        val safeDur = durationMs.coerceIn(500L, 15_000L)
        val keyRaw = "v2|${srcFile.absolutePath}|${srcFile.length()}|${srcFile.lastModified()}|$safeDur"
        val keyHex = MessageDigest.getInstance("SHA-256")
            .digest(keyRaw.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }
            .take(20)
        val cacheFile = File(File(cacheDir, "wa_audio_cache").apply { mkdirs() }, "opus_$keyHex.ogg")
        if (cacheFile.exists() && cacheFile.length() > 128) {
            val cachedInfo = try {
                OggOpusMuxer.inspectOggOpus(cacheFile.readBytes())
            } catch (_: Exception) {
                null
            }
            if (cachedInfo != null) {
                return mapOf(
                    "path" to cacheFile.absolutePath,
                    "cached" to true,
                    "elapsedMs" to 0L,
                    "sizeBytes" to cacheFile.length(),
                    "packets" to cachedInfo.packetCount,
                    "preSkip" to cachedInfo.preSkip,
                    "durationMs" to cachedInfo.durationMs,
                    "decodeOk" to true
                )
            }
            cacheFile.delete()
        }

        val tempOut = File(cacheFile.parentFile, "opus_$keyHex.part.ogg")
        val startedAt = System.currentTimeMillis()
        val produced = try {
            transcodeAudioToOpusOgg(inputPath, 0L, safeDur, tempOut.absolutePath, deadlineMs = 20_000L)
        } catch (e: Exception) {
            tempOut.delete()
            throw AudioOpusException(e.message ?: e.javaClass.simpleName)
        }
        if (produced == null) {
            tempOut.delete()
            throw AudioOpusException("Perangkat tidak mendukung encoder Ogg/Opus atau track audio tidak valid")
        }
        cacheFile.delete()
        if (!tempOut.renameTo(cacheFile)) {
            tempOut.delete()
            throw AudioOpusException("Gagal menyimpan hasil konversi Opus ke cache")
        }
        val outInfo = OggOpusMuxer.inspectOggOpus(cacheFile.readBytes())
            ?: throw AudioOpusException("File cache Ogg/Opus tidak valid")
        return mapOf(
            "path" to cacheFile.absolutePath,
            "cached" to false,
            "elapsedMs" to (System.currentTimeMillis() - startedAt),
            "sizeBytes" to cacheFile.length(),
            "packets" to outInfo.packetCount,
            "preSkip" to outInfo.preSkip,
            "durationMs" to outInfo.durationMs,
            "decodeOk" to true
        )
    }

    private fun selectAudioEncoder(mime: String): MediaCodecInfo? {
        val list = MediaCodecList(MediaCodecList.REGULAR_CODECS)
        for (info in list.codecInfos) {
            if (!info.isEncoder) continue
            if (info.supportedTypes.any { it.equals(mime, ignoreCase = true) }) {
                return info
            }
        }
        return null
    }

    private fun resamplePcm16ToMono48k(
        pcmBytes: ByteArray,
        srcSampleRate: Int,
        srcChannels: Int
    ): ByteArray {
        val safeChannels = srcChannels.coerceIn(1, 2)
        val totalShorts = pcmBytes.size / 2
        val srcFrameCount = totalShorts / safeChannels
        if (srcFrameCount <= 0) return ByteArray(0)

        val shortBuf = ByteBuffer.wrap(pcmBytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
        val monoSrc = ShortArray(srcFrameCount)
        for (i in 0 until srcFrameCount) {
            monoSrc[i] = if (safeChannels == 1) {
                shortBuf.get(i)
            } else {
                val l = shortBuf.get(i * 2).toInt()
                val r = shortBuf.get(i * 2 + 1).toInt()
                ((l + r) / 2).toShort()
            }
        }

        if (srcSampleRate == 48000) {
            val out = ByteBuffer.allocate(monoSrc.size * 2).order(ByteOrder.LITTLE_ENDIAN)
            monoSrc.forEach { out.putShort(it) }
            return out.array()
        }

        val targetFrames = ((srcFrameCount.toDouble() * 48000.0) / srcSampleRate.coerceAtLeast(8000)).toInt()
            .coerceAtLeast(1)
        val out = ByteBuffer.allocate(targetFrames * 2).order(ByteOrder.LITTLE_ENDIAN)
        val ratio = srcFrameCount.toDouble() / targetFrames.toDouble()
        for (i in 0 until targetFrames) {
            val pos = i * ratio
            val idx0 = pos.toInt().coerceIn(0, srcFrameCount - 1)
            val idx1 = (idx0 + 1).coerceIn(0, srcFrameCount - 1)
            val frac = pos - idx0
            val sample = (monoSrc[idx0] * (1.0 - frac) + monoSrc[idx1] * frac).toInt()
                .coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt())
            out.putShort(sample.toShort())
        }
        return out.array()
    }

    private fun computeFileSha256Base64(file: File): String {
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
     * Extracts quick 96x96 JPEG thumbnails across the entire video for the CapCut-style timeline strip.
     */
    fun extractVideoTimelineThumbnails(
        videoPath: String,
        count: Int = 10,
        outputDirPath: String
    ): List<String> {
        val safeCount = count.coerceIn(4, 20)
        val outputDir = File(outputDirPath).apply { mkdirs() }
        val retriever = MediaMetadataRetriever()
        val resultPaths = ArrayList<String>(safeCount)
        try {
            retriever.setDataSource(videoPath)
            val totalDurationMs = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull()
                ?.coerceAtLeast(500L)
                ?: 3000L

            for (i in 0 until safeCount) {
                val frac = if (safeCount == 1) 0.0 else i.toDouble() / (safeCount - 1)
                val timeUs = (frac * (totalDurationMs - 50L).coerceAtLeast(0L)).toLong() * 1000L
                val raw = retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                    ?: retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST)
                    ?: continue
                val thumb = cropCenterSquare(raw, 96)
                if (thumb !== raw) raw.recycle()
                val outFile = File(outputDir, "thumb_${i.toString().padStart(2, '0')}.jpg")
                FileOutputStream(outFile).use { stream ->
                    thumb.compress(Bitmap.CompressFormat.JPEG, 70, stream)
                }
                thumb.recycle()
                resultPaths.add(outFile.absolutePath)
            }
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }
        return resultPaths
    }

    /**
     * Extracts PTS-accurate trimmed video frames as 512x512 PNG files using
     * MediaExtractor + MediaCodec sequential decode (fallback to MediaMetadataRetriever).
     * Supports clips up to 10_000 ms with an adaptive frame budget and crop/contain fitMode.
     */
    fun extractVideoFrames(
        videoPath: String,
        startMs: Long,
        endMs: Long,
        fps: Int,
        outputDirPath: String,
        fitMode: String = "crop"
    ): Map<String, Any> {
        val outputDir = File(outputDirPath).apply { mkdirs() }

        val metaRetriever = MediaMetadataRetriever()
        val totalDurationMs: Long
        val metaRotation: Int
        try {
            metaRetriever.setDataSource(videoPath)
            totalDurationMs = metaRetriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull()
                ?.coerceAtLeast(400L)
                ?: 4000L
            metaRotation = metaRetriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                ?.toIntOrNull()
                ?: 0
        } finally {
            try {
                metaRetriever.release()
            } catch (_: Exception) {
            }
        }

        val clampedStart = startMs.coerceIn(0L, (totalDurationMs - 300L).coerceAtLeast(0L))
        val clampedEnd = endMs.coerceIn(
            clampedStart + 300L,
            minOf(totalDurationMs, clampedStart + 10_000L).coerceAtLeast(clampedStart + 300L)
        )
        val clipDurationMs = (clampedEnd - clampedStart).coerceIn(300L, 10_000L)

        // Adaptive or user-selected FPS budget (supports >6 FPS up to 20 FPS / 200 frames)
        val targetCount = if (fps <= 0) {
            when {
                clipDurationMs <= 3000L -> ((clipDurationMs * 15L) / 1000L).toInt().coerceIn(8, 45)
                clipDurationMs <= 6000L -> ((clipDurationMs * 12L) / 1000L).toInt().coerceIn(24, 72)
                else -> ((clipDurationMs * 10L) / 1000L).toInt().coerceIn(48, 100)
            }
        } else {
            val clampedFps = fps.coerceIn(6, 20)
            ((clipDurationMs * clampedFps.toLong()) / 1000L).toInt().coerceIn(8, 200)
        }

        val startUs = clampedStart * 1000L
        val endUs = (clampedStart + clipDurationMs) * 1000L
        val targetTimesUs = LongArray(targetCount) { i ->
            if (targetCount <= 1) startUs
            else startUs + (clipDurationMs * 1000L * i) / (targetCount - 1)
        }

        var resultPaths = extractFramesWithMediaCodec(
            videoPath = videoPath,
            targetTimesUs = targetTimesUs,
            startUs = startUs,
            endUs = endUs,
            fallbackRotation = metaRotation,
            fitMode = fitMode,
            outputDir = outputDir
        )

        if (resultPaths.size < 2) {
            outputDir.listFiles()?.forEach { it.delete() }
            resultPaths = extractFramesWithRetriever(
                videoPath = videoPath,
                targetTimesUs = targetTimesUs,
                fitMode = fitMode,
                outputDir = outputDir
            )
        }

        val actualFrameDurationMs = if (resultPaths.isNotEmpty()) {
            (clipDurationMs / resultPaths.size).toInt().coerceIn(33, 350)
        } else {
            110
        }

        return mapOf(
            "framePaths" to resultPaths,
            "frameDurationMs" to actualFrameDurationMs,
            "clipDurationMs" to clipDurationMs.toInt()
        )
    }

    private fun extractFramesWithMediaCodec(
        videoPath: String,
        targetTimesUs: LongArray,
        startUs: Long,
        endUs: Long,
        fallbackRotation: Int,
        fitMode: String,
        outputDir: File
    ): List<String> {
        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        val resultPaths = ArrayList<String>(targetTimesUs.size)
        try {
            extractor.setDataSource(videoPath)
            var trackIndex = -1
            var trackFormat: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val fmt = extractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("video/")) {
                    trackIndex = i
                    trackFormat = fmt
                    break
                }
            }
            if (trackIndex < 0 || trackFormat == null) return emptyList()

            val mime = trackFormat.getString(MediaFormat.KEY_MIME) ?: return emptyList()
            val rotation = if (trackFormat.containsKey(MediaFormat.KEY_ROTATION)) {
                trackFormat.getInteger(MediaFormat.KEY_ROTATION)
            } else {
                fallbackRotation
            }
            trackFormat.setInteger(
                MediaFormat.KEY_COLOR_FORMAT,
                MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible
            )

            extractor.selectTrack(trackIndex)
            if (startUs > 0L) {
                extractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            }

            decoder = MediaCodec.createDecoderByType(mime)
            decoder.configure(trackFormat, null, null, 0)
            decoder.start()

            val bufferInfo = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            var nextTargetIdx = 0
            val deadlineNs = System.nanoTime() + 60_000_000_000L

            while (!outputDone && nextTargetIdx < targetTimesUs.size && System.nanoTime() < deadlineNs) {
                if (!inputDone) {
                    val inIdx = decoder.dequeueInputBuffer(10_000)
                    if (inIdx >= 0) {
                        val inBuf = decoder.getInputBuffer(inIdx)!!
                        val sampleSize = extractor.readSampleData(inBuf, 0)
                        val sampleTime = extractor.sampleTime
                        if (sampleSize < 0 || sampleTime > endUs + 500_000L) {
                            decoder.queueInputBuffer(
                                inIdx,
                                0,
                                0,
                                0L,
                                MediaCodec.BUFFER_FLAG_END_OF_STREAM
                            )
                            inputDone = true
                        } else {
                            decoder.queueInputBuffer(inIdx, 0, sampleSize, sampleTime, extractor.sampleFlags)
                            extractor.advance()
                        }
                    }
                }

                val outIdx = decoder.dequeueOutputBuffer(bufferInfo, 10_000)
                if (outIdx >= 0) {
                    var image: Image? = null
                    try {
                        val pts = bufferInfo.presentationTimeUs
                        if (bufferInfo.size > 0 && nextTargetIdx < targetTimesUs.size && pts >= targetTimesUs[nextTargetIdx]) {
                            image = decoder.getOutputImage(outIdx)
                            if (image != null) {
                                val rawBmp = yuv420ImageToBitmap(image)
                                val rotatedBmp = rotateBitmapIfNeeded(rawBmp, rotation)
                                if (rotatedBmp !== rawBmp) rawBmp.recycle()

                                val formatted = if (fitMode == "contain") {
                                    fitContainSquare(rotatedBmp, FRAME_SIZE)
                                } else {
                                    cropCenterSquare(rotatedBmp, FRAME_SIZE)
                                }
                                if (formatted !== rotatedBmp) rotatedBmp.recycle()

                                val usePng = fitMode == "contain"
                                val outFile = File(
                                    outputDir,
                                    "frame_${resultPaths.size.toString().padStart(3, '0')}.${if (usePng) "png" else "jpg"}"
                                )
                                FileOutputStream(outFile).use { stream ->
                                    if (usePng) {
                                        formatted.compress(Bitmap.CompressFormat.PNG, 100, stream)
                                    } else {
                                        formatted.compress(Bitmap.CompressFormat.JPEG, 95, stream)
                                    }
                                }
                                formatted.recycle()
                                resultPaths.add(outFile.absolutePath)

                                while (nextTargetIdx < targetTimesUs.size && targetTimesUs[nextTargetIdx] <= pts) {
                                    nextTargetIdx++
                                }
                            }
                        }
                        if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0 || pts > endUs + 500_000L) {
                            outputDone = true
                        }
                    } finally {
                        try {
                            image?.close()
                        } catch (_: Exception) {
                        }
                        decoder.releaseOutputBuffer(outIdx, false)
                    }
                }
            }
            return resultPaths
        } catch (_: Exception) {
            return emptyList()
        } finally {
            try {
                decoder?.stop()
                decoder?.release()
            } catch (_: Exception) {
            }
            extractor.release()
        }
    }

    private fun extractFramesWithRetriever(
        videoPath: String,
        targetTimesUs: LongArray,
        fitMode: String,
        outputDir: File
    ): List<String> {
        val retriever = MediaMetadataRetriever()
        val resultPaths = ArrayList<String>(targetTimesUs.size)
        try {
            retriever.setDataSource(videoPath)
            for (timeUs in targetTimesUs) {
                val raw = retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST)
                    ?: retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                    ?: continue
                val formatted = if (fitMode == "contain") {
                    fitContainSquare(raw, FRAME_SIZE)
                } else {
                    cropCenterSquare(raw, FRAME_SIZE)
                }
                if (formatted !== raw) raw.recycle()
                val usePng = fitMode == "contain"
                val outFile = File(
                    outputDir,
                    "frame_${resultPaths.size.toString().padStart(3, '0')}.${if (usePng) "png" else "jpg"}"
                )
                FileOutputStream(outFile).use { stream ->
                    if (usePng) {
                        formatted.compress(Bitmap.CompressFormat.PNG, 100, stream)
                    } else {
                        formatted.compress(Bitmap.CompressFormat.JPEG, 95, stream)
                    }
                }
                formatted.recycle()
                resultPaths.add(outFile.absolutePath)
            }
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }
        return resultPaths
    }

    private fun yuv420ImageToBitmap(image: Image): Bitmap {
        val crop = image.cropRect
        val width = crop.width()
        val height = crop.height()
        val planes = image.planes
        val nv21 = ByteArray(width * height * 3 / 2)

        val yPlane = planes[0]
        val yBuf = yPlane.buffer
        val yRowStride = yPlane.rowStride
        val yPixelStride = yPlane.pixelStride
        val rowData = ByteArray(yRowStride)

        var outPos = 0
        for (row in 0 until height) {
            val srcRow = crop.top + row
            yBuf.position(srcRow * yRowStride + crop.left * yPixelStride)
            if (yPixelStride == 1) {
                yBuf.get(nv21, outPos, width)
                outPos += width
            } else {
                val readLen = minOf(yBuf.remaining(), width * yPixelStride)
                yBuf.get(rowData, 0, readLen)
                for (col in 0 until width) {
                    nv21[outPos++] = rowData[col * yPixelStride]
                }
            }
        }

        val uPlane = planes[1]
        val vPlane = planes[2]
        val uBuf = uPlane.buffer
        val vBuf = vPlane.buffer
        val uvRowStride = uPlane.rowStride
        val uvPixelStride = uPlane.pixelStride
        val chromaWidth = width / 2
        val chromaHeight = height / 2
        val uRowData = ByteArray(uvRowStride)
        val vRowData = ByteArray(vPlane.rowStride)

        for (row in 0 until chromaHeight) {
            val srcRow = crop.top / 2 + row
            val uStart = srcRow * uvRowStride + (crop.left / 2) * uvPixelStride
            val vStart = srcRow * vPlane.rowStride + (crop.left / 2) * vPlane.pixelStride
            uBuf.position(uStart)
            vBuf.position(vStart)
            val uLen = minOf(uBuf.remaining(), chromaWidth * uvPixelStride)
            val vLen = minOf(vBuf.remaining(), chromaWidth * vPlane.pixelStride)
            uBuf.get(uRowData, 0, uLen)
            vBuf.get(vRowData, 0, vLen)
            for (col in 0 until chromaWidth) {
                // NV21 order is V then U
                nv21[outPos++] = vRowData[col * vPlane.pixelStride]
                nv21[outPos++] = uRowData[col * uvPixelStride]
            }
        }

        val yuvImage = YuvImage(nv21, ImageFormat.NV21, width, height, null)
        val jpegStream = ByteArrayOutputStream()
        yuvImage.compressToJpeg(Rect(0, 0, width, height), 96, jpegStream)
        val jpegBytes = jpegStream.toByteArray()
        return BitmapFactory.decodeByteArray(jpegBytes, 0, jpegBytes.size)
            ?: Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    }

    private fun rotateBitmapIfNeeded(src: Bitmap, degrees: Int): Bitmap {
        val norm = ((degrees % 360) + 360) % 360
        if (norm == 0) return src
        val matrix = Matrix().apply { postRotate(norm.toFloat()) }
        return Bitmap.createBitmap(src, 0, 0, src.width, src.height, matrix, true)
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
                extractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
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
        outputPath: String,
        deadlineMs: Long = 20_000L
    ): String? {
        val deadlineNs = System.nanoTime() + deadlineMs * 1_000_000L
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
            var sampleRate = if (srcFormat.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                srcFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            } else {
                44100
            }
            var channelCount = if (srcFormat.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                srcFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            } else {
                1
            }

            extractor.selectTrack(trackIdx)
            val startUs = startMs * 1000L
            val endUs = endMs * 1000L
            if (startUs > 0) extractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)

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
            var totalOutFrames = 0L
            var encoderEosQueued = false
            val enc: MediaCodec = encoder!!
            val mux: MediaMuxer = muxer!!

            // Drains every pending encoder output so the encoder never stalls on backpressure.
            fun drainEncoder(firstTimeoutUs: Long = 0L) {
                var timeoutUs = firstTimeoutUs
                while (true) {
                    val encOutIdx = enc.dequeueOutputBuffer(encInfo, timeoutUs)
                    timeoutUs = 0L
                    if (encOutIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        muxTrack = mux.addTrack(enc.outputFormat)
                        mux.start()
                        muxerStarted = true
                        continue
                    }
                    if (encOutIdx < 0) return
                    val outBuf = enc.getOutputBuffer(encOutIdx)!!
                    if ((encInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) {
                        encInfo.size = 0
                    }
                    if (encInfo.size > 0 && muxerStarted) {
                        outBuf.position(encInfo.offset)
                        outBuf.limit(encInfo.offset + encInfo.size)
                        mux.writeSampleData(muxTrack, outBuf, encInfo)
                    }
                    val isEncEos = (encInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                    enc.releaseOutputBuffer(encOutIdx, false)
                    if (isEncEos) {
                        encoderDone = true
                        return
                    }
                }
            }

            while (!encoderDone) {
                checkTranscodeDeadline(deadlineNs, "Konversi audio ke AAC", deadlineMs)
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
                    if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val fmt = decoder.outputFormat
                        if (fmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                            sampleRate = fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        }
                        if (fmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            channelCount = fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        }
                    } else if (outIdx >= 0) {
                        val pcmBuf = decoder.getOutputBuffer(outIdx)!!
                        val isEos = (decInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                        if (decInfo.size > 0 && decInfo.presentationTimeUs >= startUs) {
                            val pcmBytes = ByteArray(decInfo.size)
                            pcmBuf.position(decInfo.offset)
                            pcmBuf.get(pcmBytes)

                            var offset = 0
                            val bytesPerFrame = (2 * channelCount.coerceAtLeast(1))
                            while (offset < pcmBytes.size) {
                                checkTranscodeDeadline(deadlineNs, "Konversi audio ke AAC", deadlineMs)
                                drainEncoder()
                                val encInIdx = encoder.dequeueInputBuffer(2_000)
                                if (encInIdx >= 0) {
                                    val encBuf = encoder.getInputBuffer(encInIdx)!!
                                    encBuf.clear()
                                    val chunkLen = minOf(encBuf.remaining(), pcmBytes.size - offset)
                                    encBuf.put(pcmBytes, offset, chunkLen)
                                    val pts = (totalOutFrames * 1_000_000L) / sampleRate.coerceAtLeast(8000)
                                    encoder.queueInputBuffer(encInIdx, 0, chunkLen, pts, 0)
                                    totalOutFrames += (chunkLen / bytesPerFrame)
                                    offset += chunkLen
                                }
                            }
                        }
                        decoder.releaseOutputBuffer(outIdx, false)
                        if (isEos) {
                            decoderDone = true
                        }
                    }
                }

                // Queue encoder EOS only once the encoder really accepted it (retried every pass).
                if (decoderDone && !encoderEosQueued) {
                    val encInIdx = encoder.dequeueInputBuffer(2_000)
                    if (encInIdx >= 0) {
                        val pts = (totalOutFrames * 1_000_000L) / sampleRate.coerceAtLeast(8000)
                        encoder.queueInputBuffer(encInIdx, 0, 0, pts, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        encoderEosQueued = true
                    }
                }

                drainEncoder(firstTimeoutUs = 5_000L)
            }

            if (muxerStarted) {
                mux.stop()
                muxerStarted = false
            }
            mux.release()
            muxer = null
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

    private fun fitContainSquare(src: Bitmap, targetSize: Int): Bitmap {
        val out = Bitmap.createBitmap(targetSize, targetSize, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        canvas.drawColor(Color.TRANSPARENT)
        val scale = minOf(
            targetSize.toFloat() / src.width.coerceAtLeast(1),
            targetSize.toFloat() / src.height.coerceAtLeast(1)
        )
        val dstW = (src.width * scale).toInt().coerceAtLeast(1)
        val dstH = (src.height * scale).toInt().coerceAtLeast(1)
        val left = (targetSize - dstW) / 2
        val top = (targetSize - dstH) / 2
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        canvas.drawBitmap(src, null, Rect(left, top, left + dstW, top + dstH), paint)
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
