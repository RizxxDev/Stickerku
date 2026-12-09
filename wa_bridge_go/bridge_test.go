package wabridge

import (
	"bytes"
	"encoding/binary"
	"encoding/json"
	"path/filepath"
	"testing"

	"go.mau.fi/whatsmeow"
	"go.mau.fi/whatsmeow/proto/waE2E"
	"google.golang.org/protobuf/proto"
)

func createMinimalStaticWebp(t *testing.T) []byte {
	t.Helper()
	var body bytes.Buffer
	// Minimal VP8L chunk (alpha flag bit 0x10 set on byte 4)
	writeChunk(&body, "VP8L", []byte{0x2F, 0xFF, 0x01, 0xFC, 0x17})

	var riff bytes.Buffer
	riff.WriteString("RIFF")
	var sz [4]byte
	binary.LittleEndian.PutUint32(sz[:], uint32(4+body.Len()))
	riff.Write(sz[:])
	riff.WriteString("WEBP")
	riff.Write(body.Bytes())
	return riff.Bytes()
}

func TestNormalizePhone(t *testing.T) {
	if got := normalizePhone("0812-3456-7890"); got != "6281234567890" {
		t.Fatalf("expected 6281234567890, got %s", got)
	}
	if got := normalizePhone("+62 813 999 000"); got != "62813999000" {
		t.Fatalf("expected 62813999000, got %s", got)
	}
}

func TestBuildWhatsAppExifBigEndian(t *testing.T) {
	exif, err := buildWhatsAppExifBytes("p1", "Sound Pack", "Rizxx", []string{"😂", "🔊"}, "shaHashBase64==")
	if err != nil {
		t.Fatalf("buildWhatsAppExifBytes failed: %v", err)
	}
	if string(exif[0:2]) != "MM" || binary.BigEndian.Uint16(exif[2:4]) != 42 {
		t.Fatalf("expected Big-Endian MM TIFF header")
	}
	if binary.BigEndian.Uint16(exif[10:12]) != 0x5741 {
		t.Fatalf("expected 0x5741 WA tag")
	}
	var parsed map[string]any
	if err := json.Unmarshal(exif[26:], &parsed); err != nil {
		t.Fatalf("EXIF JSON invalid: %v", err)
	}
	if parsed["sound-sha256"] != "shaHashBase64==" {
		t.Fatalf("expected sound-sha256 in EXIF JSON, got %v", parsed["sound-sha256"])
	}
}

func TestPrepareSoundStickerWebPWrapsStaticIntoAnimatedWithExif(t *testing.T) {
	staticWebp := createMinimalStaticWebp(t)
	exif, err := buildWhatsAppExifBytes("p1", "Sound Pack", "Rizxx", []string{"🔊"}, "testSha")
	if err != nil {
		t.Fatal(err)
	}

	wrapped, err := prepareSoundStickerWebP(staticWebp, exif)
	if err != nil {
		t.Fatalf("prepareSoundStickerWebP failed: %v", err)
	}
	if string(wrapped[0:4]) != "RIFF" || string(wrapped[8:12]) != "WEBP" {
		t.Fatalf("invalid RIFF WEBP header")
	}

	foundVP8X := false
	foundANIM := false
	foundANMF := false
	foundEXIF := false
	offset := 12
	for offset+8 <= len(wrapped) {
		cc := string(wrapped[offset : offset+4])
		sz := int(binary.LittleEndian.Uint32(wrapped[offset+4 : offset+8]))
		data := wrapped[offset+8 : offset+8+sz]
		switch cc {
		case "VP8X":
			foundVP8X = true
			// Must have Animation (0x02) and EXIF (0x08) flags set
			if (data[0] & 0x0A) != 0x0A {
				t.Fatalf("VP8X flags missing ANIM|EXIF bits: 0x%02x", data[0])
			}
		case "ANIM":
			foundANIM = true
		case "ANMF":
			foundANMF = true
		case "EXIF":
			foundEXIF = true
		}
		offset += 8 + sz + (sz & 1)
	}

	if !foundVP8X || !foundANIM || !foundANMF || !foundEXIF {
		t.Fatalf("missing required animated+EXIF chunks: VP8X=%v ANIM=%v ANMF=%v EXIF=%v",
			foundVP8X, foundANIM, foundANMF, foundEXIF)
	}

	// Re-running on an already-animated WebP replaces EXIF cleanly without breaking ANIM/ANMF
	exif2, _ := buildWhatsAppExifBytes("p2", "Pack 2", "Rizxx", []string{"🔥"}, "newSha")
	updated, err := prepareSoundStickerWebP(wrapped, exif2)
	if err != nil {
		t.Fatalf("prepareSoundStickerWebP second pass failed: %v", err)
	}
	if !bytes.Contains(updated, []byte("newSha")) || bytes.Contains(updated, []byte("testSha")) {
		t.Fatalf("expected updated EXIF payload in second pass")
	}
}

func TestBuildAudioStickerProtoRoundTrip(t *testing.T) {
	msg := buildAudioStickerMessage(
		whatsmeow.UploadResponse{
			URL:           "https://mmg.whatsapp.net/sticker.enc",
			DirectPath:    "/v/sticker.enc",
			MediaKey:      make([]byte, 32),
			FileSHA256:    make([]byte, 32),
			FileEncSHA256: make([]byte, 32),
			FileLength:    20480,
		},
		whatsmeow.UploadResponse{
			URL:           "https://mmg.whatsapp.net/audio.enc",
			DirectPath:    "/v/audio.enc",
			MediaKey:      make([]byte, 32),
			FileSHA256:    make([]byte, 32),
			FileEncSHA256: make([]byte, 32),
			FileLength:    12345,
		},
		[]string{"😂", "🔊"},
		3200,
	)

	raw, err := proto.Marshal(msg)
	if err != nil {
		t.Fatalf("proto.Marshal failed: %v", err)
	}

	var decoded waE2E.Message
	if err := proto.Unmarshal(raw, &decoded); err != nil {
		t.Fatalf("proto.Unmarshal failed: %v", err)
	}

	if decoded.GetAudioStickerMessage() == nil ||
		decoded.GetAudioStickerMessage().GetMessage() == nil ||
		decoded.GetAudioStickerMessage().GetMessage().GetStickerMessage() == nil {
		t.Fatalf("missing Field 134 AudioStickerMessage -> StickerMessage hierarchy")
	}

	stk := decoded.GetAudioStickerMessage().GetMessage().GetStickerMessage()
	if !stk.GetIsAnimated() {
		t.Fatalf("expected IsAnimated=true")
	}
	aud := stk.GetAudioMessage()
	if aud == nil {
		t.Fatalf("missing Field 26 AudioMessage inside StickerMessage")
	}
	if aud.GetMimetype() != "audio/ogg; codecs=opus" || aud.GetPTT() || aud.GetSeconds() != 3 {
		t.Fatalf("unexpected AudioMessage fields: mime=%s ptt=%v sec=%d",
			aud.GetMimetype(), aud.GetPTT(), aud.GetSeconds())
	}
}

func TestGetStatusJSONIncludesLastError(t *testing.T) {
	raw := GetStatusJSON()
	var parsed map[string]any
	if err := json.Unmarshal([]byte(raw), &parsed); err != nil {
		t.Fatalf("GetStatusJSON returned invalid JSON: %v", err)
	}
	if _, ok := parsed["lastError"]; !ok {
		t.Fatalf("expected lastError field in GetStatusJSON, got: %s", raw)
	}
	if _, ok := parsed["logs"]; !ok {
		t.Fatalf("expected logs field in GetStatusJSON, got: %s", raw)
	}
}

func TestInitSQLiteStoreAndLogs(t *testing.T) {
	dbPath := filepath.Join(t.TempDir(), "test_wa_session.db")
	if err := Init(dbPath); err != nil {
		t.Fatalf("Init failed: %v", err)
	}
	t.Cleanup(func() {
		mu.Lock()
		if container != nil {
			_ = container.Close()
			container = nil
		}
		client = nil
		storeDBPath = ""
		initializedOnce = false
		mu.Unlock()
	})

	raw := GetStatusJSON()
	var parsed map[string]any
	if err := json.Unmarshal([]byte(raw), &parsed); err != nil {
		t.Fatalf("GetStatusJSON failed: %v", err)
	}
	if parsed["paired"] != false || parsed["status"] != "unpaired" {
		t.Fatalf("expected unpaired initial status, got: %s", raw)
	}
	logs, ok := parsed["logs"].([]any)
	if !ok || len(logs) == 0 {
		t.Fatalf("expected non-empty logs after Init, got: %v", parsed["logs"])
	}
}
