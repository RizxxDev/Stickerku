package wabridge

import (
	"bytes"
	"crypto/sha256"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
)

const (
	stickerDim   = 512
	defaultDurMS = 1000
)

type riffChunk struct {
	fourCC string
	data   []byte
}

func computeSHA256Base64(data []byte) string {
	sum := sha256.Sum256(data)
	return base64.StdEncoding.EncodeToString(sum[:])
}

// buildWhatsAppExifBytes builds Big-Endian TIFF ("MM") EXIF containing tag 0x5741 ("WA")
// with JSON metadata including sound-sha256.
func buildWhatsAppExifBytes(packID, packName, publisher string, emojis []string, soundSHA256 string) ([]byte, error) {
	if packID == "" {
		packID = "stikerku_sound_pack"
	}
	if packName == "" {
		packName = "StikerKu"
	}
	if publisher == "" {
		publisher = "StikerKu"
	}
	if len(emojis) == 0 {
		emojis = []string{"😀", "✨"}
	}

	payload := map[string]any{
		"sticker-pack-id":        packID,
		"sticker-pack-name":      packName,
		"sticker-pack-publisher": publisher,
		"emojis":                 emojis,
	}
	if soundSHA256 != "" {
		payload["sound-sha256"] = soundSHA256
	}

	jsonBytes, err := json.Marshal(payload)
	if err != nil {
		return nil, err
	}

	// Big-Endian TIFF header ("MM", 42, IFD0 offset=8) + 1 IFD entry (tag 0x5741, type 7, count, offset=26) + nextIFD=0
	buf := make([]byte, 26+len(jsonBytes))
	buf[0] = 'M'
	buf[1] = 'M'
	binary.BigEndian.PutUint16(buf[2:4], 42)
	binary.BigEndian.PutUint32(buf[4:8], 8)
	binary.BigEndian.PutUint16(buf[8:10], 1)
	binary.BigEndian.PutUint16(buf[10:12], 0x5741)
	binary.BigEndian.PutUint16(buf[12:14], 7)
	binary.BigEndian.PutUint32(buf[14:18], uint32(len(jsonBytes)))
	binary.BigEndian.PutUint32(buf[18:22], 26)
	binary.BigEndian.PutUint32(buf[22:26], 0)
	copy(buf[26:], jsonBytes)
	return buf, nil
}

// prepareSoundStickerWebP ensures the WebP is a compliant Animated WebP container
// (wrapping static images into a 1-frame ANIM+ANMF container) with the Big-Endian WA EXIF chunk.
func prepareSoundStickerWebP(webpBytes []byte, exifBytes []byte) ([]byte, error) {
	if len(webpBytes) < 16 || string(webpBytes[0:4]) != "RIFF" || string(webpBytes[8:12]) != "WEBP" {
		return nil, errors.New("file WebP tidak valid")
	}

	var chunks []riffChunk
	hasAnim := false
	hasAlpha := false

	offset := 12
	for offset+8 <= len(webpBytes) {
		fourCC := string(webpBytes[offset : offset+4])
		size := int(binary.LittleEndian.Uint32(webpBytes[offset+4 : offset+8]))
		if size < 0 || offset+8+size > len(webpBytes) {
			break
		}
		data := make([]byte, size)
		copy(data, webpBytes[offset+8:offset+8+size])

		switch fourCC {
		case "ANIM", "ANMF":
			hasAnim = true
		case "ALPH":
			hasAlpha = true
		case "VP8L":
			if len(data) >= 5 && data[0] == 0x2F && (data[4]&0x10) != 0 {
				hasAlpha = true
			}
		}
		if fourCC != "EXIF" {
			chunks = append(chunks, riffChunk{fourCC: fourCC, data: data})
		}
		offset += 8 + size + (size & 1)
	}

	var body bytes.Buffer

	if hasAnim {
		hasVp8x := false
		for _, ch := range chunks {
			if ch.fourCC == "VP8X" {
				hasVp8x = true
				break
			}
		}
		if !hasVp8x {
			flags := byte(0x02 | 0x08 | 0x10)
			writeChunk(&body, "VP8X", buildVP8XPayload(flags, stickerDim, stickerDim))
		}
		for _, ch := range chunks {
			data := ch.data
			if ch.fourCC == "VP8X" && len(data) > 0 {
				cloned := make([]byte, len(data))
				copy(cloned, data)
				cloned[0] |= 0x02 | 0x08
				data = cloned
			}
			writeChunk(&body, ch.fourCC, data)
		}
	} else {
		// Wrap static single-frame WebP into a 1-frame Animated WebP so WhatsApp renders audio stickers reliably
		var framePayload bytes.Buffer
		for _, ch := range chunks {
			if ch.fourCC == "ALPH" || ch.fourCC == "VP8 " || ch.fourCC == "VP8L" {
				writeChunk(&framePayload, ch.fourCC, ch.data)
			}
		}
		if framePayload.Len() == 0 {
			return nil, errors.New("payload bitstream WebP kosong")
		}
		flags := byte(0x02 | 0x08) // Animation | EXIF
		if hasAlpha || true {      // Always keep Alpha capability bit enabled for 512x512 stickers
			flags |= 0x10
		}
		writeChunk(&body, "VP8X", buildVP8XPayload(flags, stickerDim, stickerDim))
		writeChunk(&body, "ANIM", []byte{0, 0, 0, 0, 0, 0})

		anmfHeader := make([]byte, 16)
		putUint24LE(anmfHeader[0:3], 0)
		putUint24LE(anmfHeader[3:6], 0)
		putUint24LE(anmfHeader[6:9], stickerDim-1)
		putUint24LE(anmfHeader[9:12], stickerDim-1)
		putUint24LE(anmfHeader[12:15], defaultDurMS)
		anmfHeader[15] = 0x03

		anmfData := make([]byte, 16+framePayload.Len())
		copy(anmfData[0:16], anmfHeader)
		copy(anmfData[16:], framePayload.Bytes())
		writeChunk(&body, "ANMF", anmfData)
	}

	if len(exifBytes) > 0 {
		writeChunk(&body, "EXIF", exifBytes)
	}

	var out bytes.Buffer
	out.WriteString("RIFF")
	var riffSize [4]byte
	binary.LittleEndian.PutUint32(riffSize[:], uint32(4+body.Len()))
	out.Write(riffSize[:])
	out.WriteString("WEBP")
	out.Write(body.Bytes())
	return out.Bytes(), nil
}

func buildVP8XPayload(flags byte, width, height int) []byte {
	payload := make([]byte, 10)
	payload[0] = flags
	putUint24LE(payload[4:7], width-1)
	putUint24LE(payload[7:10], height-1)
	return payload
}

func putUint24LE(dst []byte, v int) {
	dst[0] = byte(v & 0xFF)
	dst[1] = byte((v >> 8) & 0xFF)
	dst[2] = byte((v >> 16) & 0xFF)
}

func writeChunk(buf *bytes.Buffer, fourCC string, data []byte) {
	buf.WriteString(fourCC)
	var sizeLE [4]byte
	binary.LittleEndian.PutUint32(sizeLE[:], uint32(len(data)))
	buf.Write(sizeLE[:])
	buf.Write(data)
	if len(data)%2 == 1 {
		buf.WriteByte(0x00)
	}
}
