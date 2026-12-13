package com.stikerku.stikerku

import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.random.Random

/**
 * Pure-Kotlin RFC 3533 / RFC 7845 Ogg/Opus container muxer and validator.
 *
 * Replaces Android's OEM-inconsistent MediaMuxer(MUXER_OUTPUT_OGG) so every
 * produced .ogg has exact OpusHead, OpusTags, granule positions, lacing tables,
 * Ogg CRC-32 checksums, and EOS framing required by WhatsApp.
 */
object OggOpusMuxer {
    data class OggOpusInfo(
        val pageCount: Int,
        val packetCount: Int,
        val preSkip: Int,
        val totalSamples: Long,
        val durationMs: Long
    )

    private val crcTable = IntArray(256).also { table ->
        val poly = 0x04C11DB7
        for (i in 0 until 256) {
            var r = i shl 24
            for (j in 0 until 8) {
                r = if ((r and Int.MIN_VALUE) != 0) (r shl 1) xor poly else (r shl 1)
            }
            table[i] = r
        }
    }

    /** Computes RFC 3533 Ogg CRC-32 (polynomial 0x04C11DB7, MSB-first, init 0, no final XOR). */
    fun crc32(page: ByteArray, zeroChecksumField: Boolean = false): Int {
        var crc = 0
        for (i in page.indices) {
            val b = if (zeroChecksumField && i in 22..25) 0 else (page[i].toInt() and 0xFF)
            val idx = ((crc ushr 24) xor b) and 0xFF
            crc = (crc shl 8) xor crcTable[idx]
        }
        return crc
    }

    /**
     * Decodes RFC 6716 §3.1 TOC byte and frame count code to return the exact
     * number of 48 kHz samples encoded inside a single Opus packet.
     */
    fun countOpusPacketSamples(packet: ByteArray): Int {
        if (packet.isEmpty()) return 0
        val toc = packet[0].toInt() and 0xFF
        val config = toc ushr 3
        val samplesPerFrame = when {
            config < 12 -> when (config and 3) {
                0 -> 480
                1 -> 960
                2 -> 1920
                else -> 2880
            }
            config < 16 -> if ((config and 1) == 0) 480 else 960
            else -> when (config and 3) {
                0 -> 120
                1 -> 240
                2 -> 480
                else -> 960
            }
        }
        val frameCount = when (toc and 3) {
            0 -> 1
            1, 2 -> 2
            else -> if (packet.size >= 2) (packet[1].toInt() and 0x3F).coerceAtLeast(1) else 1
        }
        return frameCount * samplesPerFrame
    }

    /**
     * Extracts pre-skip (samples at 48 kHz) from a MediaCodec csd-0 / CODEC_CONFIG buffer.
     * Supports raw 19-byte OpusHead as well as Android's AOPUS CSD wrapper.
     */
    fun extractPreSkipFromCsd(csd: ByteArray?): Int {
        if (csd == null || csd.size < 19) return 312
        val magic = byteArrayOf('O'.code.toByte(), 'p'.code.toByte(), 'u'.code.toByte(), 's'.code.toByte(),
            'H'.code.toByte(), 'e'.code.toByte(), 'a'.code.toByte(), 'd'.code.toByte())
        for (i in 0..(csd.size - 12)) {
            var match = true
            for (k in magic.indices) {
                if (csd[i + k] != magic[k]) {
                    match = false
                    break
                }
            }
            if (match) {
                val lo = csd[i + 10].toInt() and 0xFF
                val hi = csd[i + 11].toInt() and 0xFF
                return ((hi shl 8) or lo).coerceIn(0, 65535)
            }
        }
        return 312
    }

    /** Wraps raw RFC 6716 Opus packets into a complete 48 kHz mono RFC 7845 Ogg/Opus byte array. */
    fun buildOggOpus(
        packets: List<ByteArray>,
        preSkip: Int = 312,
        vendor: String = "StikerKu"
    ): Pair<ByteArray, OggOpusInfo> {
        require(packets.isNotEmpty()) { "Daftar paket Opus kosong" }
        val safePreSkip = preSkip.coerceIn(0, 65535)
        val serial = Random.nextInt()

        // 1) OpusHead (19 bytes, RFC 7845 §5.1)
        val opusHead = ByteArray(19)
        "OpusHead".toByteArray(Charsets.US_ASCII).copyInto(opusHead, 0)
        opusHead[8] = 1 // Version 1
        opusHead[9] = 1 // Mono
        ByteBuffer.wrap(opusHead, 10, 2).order(ByteOrder.LITTLE_ENDIAN).putShort(safePreSkip.toShort())
        ByteBuffer.wrap(opusHead, 12, 4).order(ByteOrder.LITTLE_ENDIAN).putInt(48000)
        ByteBuffer.wrap(opusHead, 16, 2).order(ByteOrder.LITTLE_ENDIAN).putShort(0) // Output gain
        opusHead[18] = 0 // Channel mapping family 0

        // 2) OpusTags (RFC 7845 §5.2)
        val vendorBytes = vendor.toByteArray(Charsets.UTF_8)
        val opusTags = ByteArray(8 + 4 + vendorBytes.size + 4)
        "OpusTags".toByteArray(Charsets.US_ASCII).copyInto(opusTags, 0)
        ByteBuffer.wrap(opusTags, 8, 4).order(ByteOrder.LITTLE_ENDIAN).putInt(vendorBytes.size)
        vendorBytes.copyInto(opusTags, 12)
        // User comment list length = 0 (bytes at end are already 0)

        val out = ByteArrayOutputStream(packets.size * 96 + 256)
        out.write(buildPage(headerType = 0x02, granule = 0L, serial = serial, seq = 0, packets = listOf(opusHead)))
        out.write(buildPage(headerType = 0x00, granule = 0L, serial = serial, seq = 1, packets = listOf(opusTags)))

        var pageCount = 2
        var seq = 2
        var encodedSamples = 0L
        var idx = 0

        while (idx < packets.size) {
            val pagePackets = ArrayList<ByteArray>(50)
            var segments = 0
            while (idx < packets.size && pagePackets.size < 50) {
                val pkt = packets[idx]
                require(pkt.size < 255 * 255) { "Paket Opus terlalu besar untuk 1 halaman Ogg (${pkt.size} B)" }
                val needed = (pkt.size / 255) + 1
                if (pagePackets.isNotEmpty() && segments + needed > 250) break
                pagePackets.add(pkt)
                segments += needed
                val samples = countOpusPacketSamples(pkt)
                encodedSamples += if (samples > 0) samples.toLong() else 960L
                idx++
            }
            val isLast = idx >= packets.size
            val headerType = if (isLast) 0x04 else 0x00
            val granule = safePreSkip.toLong() + encodedSamples
            out.write(buildPage(headerType = headerType, granule = granule, serial = serial, seq = seq++, packets = pagePackets))
            pageCount++
        }

        val fullBytes = out.toByteArray()
        val durationMs = ((encodedSamples * 1000L) / 48_000L).coerceAtLeast(1L)
        return Pair(
            fullBytes,
            OggOpusInfo(
                pageCount = pageCount,
                packetCount = packets.size,
                preSkip = safePreSkip,
                totalSamples = encodedSamples,
                durationMs = durationMs
            )
        )
    }

    private fun buildPage(
        headerType: Int,
        granule: Long,
        serial: Int,
        seq: Int,
        packets: List<ByteArray>
    ): ByteArray {
        val lacing = ByteArrayOutputStream()
        var payloadSize = 0
        for (p in packets) {
            var rem = p.size
            while (rem >= 255) {
                lacing.write(255)
                rem -= 255
            }
            lacing.write(rem)
            payloadSize += p.size
        }
        val lacingBytes = lacing.toByteArray()
        require(lacingBytes.size <= 255) { "Jumlah segment Ogg melebihi 255" }

        val page = ByteArray(27 + lacingBytes.size + payloadSize)
        page[0] = 'O'.code.toByte()
        page[1] = 'g'.code.toByte()
        page[2] = 'g'.code.toByte()
        page[3] = 'S'.code.toByte()
        page[4] = 0 // stream_structure_version
        page[5] = headerType.toByte()

        val hdrBuf = ByteBuffer.wrap(page, 6, 16).order(ByteOrder.LITTLE_ENDIAN)
        hdrBuf.putLong(granule)
        hdrBuf.putInt(serial)
        hdrBuf.putInt(seq)
        // Checksum bytes 22..25 stay 0 while computing CRC
        page[26] = lacingBytes.size.toByte()
        lacingBytes.copyInto(page, 27)

        var pos = 27 + lacingBytes.size
        for (p in packets) {
            p.copyInto(page, pos)
            pos += p.size
        }

        val sum = crc32(page, zeroChecksumField = false)
        ByteBuffer.wrap(page, 22, 4).order(ByteOrder.LITTLE_ENDIAN).putInt(sum)
        return page
    }

    /**
     * Validates an Ogg/Opus byte array (magic, version, CRC-32 per page, serial/sequence,
     * OpusHead 48 kHz mono, OpusTags, >= 1 audio packet, and EOS flag). Returns null if invalid.
     */
    fun inspectOggOpus(bytes: ByteArray): OggOpusInfo? {
        if (bytes.size < 64) return null
        var offset = 0
        var expectedSerial = 0
        var expectedSeq = 0
        var preSkip = 0
        var packetCount = 0
        var lastGranule = 0L
        var sawEos = false

        while (offset < bytes.size) {
            if (offset + 27 > bytes.size) return null
            if (bytes[offset] != 'O'.code.toByte() ||
                bytes[offset + 1] != 'g'.code.toByte() ||
                bytes[offset + 2] != 'g'.code.toByte() ||
                bytes[offset + 3] != 'S'.code.toByte()
            ) return null
            if (bytes[offset + 4].toInt() != 0) return null

            val headerType = bytes[offset + 5].toInt() and 0xFF
            val granule = ByteBuffer.wrap(bytes, offset + 6, 8).order(ByteOrder.LITTLE_ENDIAN).long
            val serial = ByteBuffer.wrap(bytes, offset + 14, 4).order(ByteOrder.LITTLE_ENDIAN).int
            val seq = ByteBuffer.wrap(bytes, offset + 18, 4).order(ByteOrder.LITTLE_ENDIAN).int
            val storedCrc = ByteBuffer.wrap(bytes, offset + 22, 4).order(ByteOrder.LITTLE_ENDIAN).int
            val segCount = bytes[offset + 26].toInt() and 0xFF

            if (offset + 27 + segCount > bytes.size) return null
            var payloadLen = 0
            var pageTerminatedPackets = 0
            for (i in 0 until segCount) {
                val seg = bytes[offset + 27 + i].toInt() and 0xFF
                payloadLen += seg
                if (seg < 255) pageTerminatedPackets++
            }
            val pageEnd = offset + 27 + segCount + payloadLen
            if (pageEnd > bytes.size) return null

            val pageCopy = bytes.copyOfRange(offset, pageEnd)
            val computedCrc = crc32(pageCopy, zeroChecksumField = true)
            if (computedCrc != storedCrc) return null

            if (expectedSeq == 0) {
                expectedSerial = serial
                if ((headerType and 0x02) == 0) return null // Missing BOS
                if (payloadLen < 19) return null
                val pStart = offset + 27 + segCount
                val headMagic = String(bytes, pStart, 8, Charsets.US_ASCII)
                if (headMagic != "OpusHead") return null
                val ver = bytes[pStart + 8].toInt() and 0xFF
                val ch = bytes[pStart + 9].toInt() and 0xFF
                val pSkip = ByteBuffer.wrap(bytes, pStart + 10, 2).order(ByteOrder.LITTLE_ENDIAN).short.toInt() and 0xFFFF
                val rate = ByteBuffer.wrap(bytes, pStart + 12, 4).order(ByteOrder.LITTLE_ENDIAN).int
                val mapping = bytes[pStart + 18].toInt() and 0xFF
                if (ver != 1 || ch != 1 || rate != 48000 || mapping != 0) return null
                preSkip = pSkip
            } else {
                if (serial != expectedSerial || seq != expectedSeq) return null
                if (expectedSeq == 1) {
                    if (payloadLen < 16) return null
                    val pStart = offset + 27 + segCount
                    val tagMagic = String(bytes, pStart, 8, Charsets.US_ASCII)
                    if (tagMagic != "OpusTags") return null
                } else {
                    packetCount += pageTerminatedPackets
                    lastGranule = granule
                    if ((headerType and 0x04) != 0) sawEos = true
                }
            }

            expectedSeq++
            offset = pageEnd
        }

        if (expectedSeq < 3 || packetCount <= 0 || !sawEos || lastGranule <= preSkip.toLong()) {
            return null
        }
        val audioSamples = lastGranule - preSkip.toLong()
        val durationMs = ((audioSamples * 1000L) / 48_000L).coerceAtLeast(1L)
        return OggOpusInfo(
            pageCount = expectedSeq,
            packetCount = packetCount,
            preSkip = preSkip,
            totalSamples = audioSamples,
            durationMs = durationMs
        )
    }
}
