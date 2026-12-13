package wabridge

import (
	"encoding/binary"
	"errors"
	"fmt"
)

type oggOpusInfo struct {
	PageCount    int
	PacketCount  int
	PreSkip      int
	TotalSamples uint64
	DurationMs   int
}

var oggCRCTable = func() [256]uint32 {
	var table [256]uint32
	const poly = uint32(0x04C11DB7)
	for i := 0; i < 256; i++ {
		r := uint32(i) << 24
		for j := 0; j < 8; j++ {
			if (r & 0x80000000) != 0 {
				r = (r << 1) ^ poly
			} else {
				r <<= 1
			}
		}
		table[i] = r
	}
	return table
}()

// oggCRC32 computes RFC 3533 Ogg CRC-32 (polynomial 0x04C11DB7, MSB-first, init 0, no final XOR),
// treating the 4-byte checksum field at bytes 22..25 as zeros when zeroChecksum is true.
func oggCRC32(page []byte, zeroChecksum bool) uint32 {
	var crc uint32
	for i, b := range page {
		if zeroChecksum && i >= 22 && i <= 25 {
			b = 0
		}
		crc = (crc << 8) ^ oggCRCTable[byte(crc>>24)^b]
	}
	return crc
}

// validateOggOpusBytes verifies RFC 3533 / RFC 7845 Ogg/Opus framing, CRC-32 checksums,
// OpusHead (v1, mono, 48 kHz, mapping 0), OpusTags, EOS flag, and duration before upload.
func validateOggOpusBytes(data []byte) (oggOpusInfo, error) {
	if len(data) < 64 {
		return oggOpusInfo{}, fmt.Errorf("ukuran file Ogg/Opus terlalu kecil (%d B)", len(data))
	}

	offset := 0
	var expectedSerial uint32
	expectedSeq := uint32(0)
	preSkip := 0
	packetCount := 0
	var lastGranule uint64
	sawEos := false

	for offset < len(data) {
		if offset+27 > len(data) {
			return oggOpusInfo{}, errors.New("header halaman Ogg terpotong")
		}
		if string(data[offset:offset+4]) != "OggS" {
			return oggOpusInfo{}, fmt.Errorf("magic OggS tidak ditemukan di offset %d", offset)
		}
		if data[offset+4] != 0 {
			return oggOpusInfo{}, fmt.Errorf("stream_structure_version Ogg tidak didukung: %d", data[offset+4])
		}

		headerType := data[offset+5]
		granule := binary.LittleEndian.Uint64(data[offset+6 : offset+14])
		serial := binary.LittleEndian.Uint32(data[offset+14 : offset+18])
		seq := binary.LittleEndian.Uint32(data[offset+18 : offset+22])
		storedCRC := binary.LittleEndian.Uint32(data[offset+22 : offset+26])
		segCount := int(data[offset+26])

		if offset+27+segCount > len(data) {
			return oggOpusInfo{}, errors.New("tabel segment Ogg terpotong")
		}

		payloadLen := 0
		pagePackets := 0
		for i := 0; i < segCount; i++ {
			seg := int(data[offset+27+i])
			payloadLen += seg
			if seg < 255 {
				pagePackets++
			}
		}

		pageEnd := offset + 27 + segCount + payloadLen
		if pageEnd > len(data) {
			return oggOpusInfo{}, errors.New("payload halaman Ogg terpotong")
		}

		if gotCRC := oggCRC32(data[offset:pageEnd], true); gotCRC != storedCRC {
			return oggOpusInfo{}, fmt.Errorf("CRC-32 halaman Ogg #%d tidak cocok (got 0x%08x, want 0x%08x)", expectedSeq, gotCRC, storedCRC)
		}

		payloadStart := offset + 27 + segCount
		payload := data[payloadStart:pageEnd]

		if expectedSeq == 0 {
			expectedSerial = serial
			if (headerType & 0x02) == 0 {
				return oggOpusInfo{}, errors.New("halaman Ogg #0 tidak memiliki flag BOS")
			}
			if len(payload) < 19 || string(payload[0:8]) != "OpusHead" {
				return oggOpusInfo{}, errors.New("header OpusHead tidak ditemukan pada halaman 0")
			}
			ver := payload[8]
			ch := payload[9]
			pSkip := int(binary.LittleEndian.Uint16(payload[10:12]))
			rate := binary.LittleEndian.Uint32(payload[12:16])
			mapping := payload[18]
			if ver != 1 || ch != 1 || rate != 48000 || mapping != 0 {
				return oggOpusInfo{}, fmt.Errorf("format OpusHead tidak sesuai (ver=%d ch=%d rate=%d map=%d)", ver, ch, rate, mapping)
			}
			preSkip = pSkip
		} else {
			if serial != expectedSerial {
				return oggOpusInfo{}, errors.New("serial stream Ogg berubah di tengah file")
			}
			if seq != expectedSeq {
				return oggOpusInfo{}, fmt.Errorf("urutan halaman Ogg melompat (got %d, want %d)", seq, expectedSeq)
			}
			if expectedSeq == 1 {
				if len(payload) < 16 || string(payload[0:8]) != "OpusTags" {
					return oggOpusInfo{}, errors.New("header OpusTags tidak ditemukan pada halaman 1")
				}
			} else {
				packetCount += pagePackets
				lastGranule = granule
				if (headerType & 0x04) != 0 {
					sawEos = true
				}
			}
		}

		expectedSeq++
		offset = pageEnd
	}

	if expectedSeq < 3 || packetCount == 0 {
		return oggOpusInfo{}, errors.New("file Ogg/Opus tidak memiliki paket audio")
	}
	if !sawEos {
		return oggOpusInfo{}, errors.New("file Ogg/Opus tidak memiliki flag EOS pada halaman terakhir")
	}
	if lastGranule <= uint64(preSkip) {
		return oggOpusInfo{}, fmt.Errorf("granule position akhir (%d) <= preSkip (%d)", lastGranule, preSkip)
	}

	totalSamples := lastGranule - uint64(preSkip)
	durationMs := int((totalSamples * 1000) / 48000)
	if durationMs < 1 {
		durationMs = 1
	}

	return oggOpusInfo{
		PageCount:    int(expectedSeq),
		PacketCount:  packetCount,
		PreSkip:      preSkip,
		TotalSamples: totalSamples,
		DurationMs:   durationMs,
	}, nil
}
