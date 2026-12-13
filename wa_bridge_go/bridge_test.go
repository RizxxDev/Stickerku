package wabridge

import (
	"bytes"
	"encoding/binary"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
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
	if stk.GetMediaKeyTimestamp() <= 0 || aud.GetMediaKeyTimestamp() <= 0 {
		t.Fatalf("expected positive MediaKeyTimestamp on both StickerMessage (%d) and AudioMessage (%d)",
			stk.GetMediaKeyTimestamp(), aud.GetMediaKeyTimestamp())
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
	tempRoot := t.TempDir()
	dbPath := filepath.Join(tempRoot, "test_wa_session.db")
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

	if got := os.Getenv("TMPDIR"); got != tempRoot {
		t.Fatalf("expected TMPDIR=%s, got %s", tempRoot, got)
	}

	raw := GetStatusJSON()
	var parsed map[string]any
	if err := json.Unmarshal([]byte(raw), &parsed); err != nil {
		t.Fatalf("GetStatusJSON failed: %v", err)
	}
	if parsed["paired"] != false || parsed["status"] != "unpaired" {
		t.Fatalf("expected unpaired initial status, got: %s", raw)
	}
	if parsed["authenticated"] != false {
		t.Fatalf("expected authenticated=false initially, got: %v", parsed["authenticated"])
	}
	logs, ok := parsed["logs"].([]any)
	if !ok || len(logs) == 0 {
		t.Fatalf("expected non-empty logs after Init, got: %v", parsed["logs"])
	}
}

func resetBridgeStateForTest() {
	mu.Lock()
	if container != nil {
		_ = container.Close()
		container = nil
	}
	client = nil
	storeDBPath = ""
	initializedOnce = false
	mu.Unlock()
}

func TestLogAppearsInStatusJSON(t *testing.T) {
	Log("test stage line 12345")

	raw := GetStatusJSON()
	var parsed map[string]any
	if err := json.Unmarshal([]byte(raw), &parsed); err != nil {
		t.Fatalf("GetStatusJSON failed: %v", err)
	}
	logs, ok := parsed["logs"].([]any)
	if !ok {
		t.Fatalf("expected logs array, got: %v", parsed["logs"])
	}
	found := false
	for _, l := range logs {
		if s, _ := l.(string); strings.Contains(s, "test stage line 12345") {
			found = true
			break
		}
	}
	if !found {
		t.Fatalf("expected Log() line in status logs, got: %v", logs)
	}
}

func TestInitLogoutInitLifecycle(t *testing.T) {
	dbPath := filepath.Join(t.TempDir(), "lifecycle_wa_session.db")
	t.Cleanup(resetBridgeStateForTest)

	if err := Init(dbPath); err != nil {
		t.Fatalf("first Init failed: %v", err)
	}
	if err := Logout(); err != nil {
		t.Fatalf("Logout failed: %v", err)
	}
	if err := Init(dbPath); err != nil {
		t.Fatalf("second Init failed: %v", err)
	}

	var parsed map[string]any
	if err := json.Unmarshal([]byte(GetStatusJSON()), &parsed); err != nil {
		t.Fatalf("GetStatusJSON failed: %v", err)
	}
	if parsed["paired"] != false || parsed["status"] != "unpaired" {
		t.Fatalf("expected clean unpaired state after Init/Logout/Init, got: %v", parsed)
	}

	mu.Lock()
	hasContainer := container != nil
	hasClient := client != nil
	mu.Unlock()
	if !hasContainer || !hasClient {
		t.Fatalf("expected exactly one live store+client, container=%v client=%v", hasContainer, hasClient)
	}
}

func buildTestOggPage(headerType byte, granule uint64, serial, seq uint32, packets ...[]byte) []byte {
	var lacing []byte
	payloadLen := 0
	for _, p := range packets {
		rem := len(p)
		for rem >= 255 {
			lacing = append(lacing, 255)
			rem -= 255
		}
		lacing = append(lacing, byte(rem))
		payloadLen += len(p)
	}
	page := make([]byte, 27+len(lacing)+payloadLen)
	copy(page[0:4], "OggS")
	page[4] = 0
	page[5] = headerType
	binary.LittleEndian.PutUint64(page[6:14], granule)
	binary.LittleEndian.PutUint32(page[14:18], serial)
	binary.LittleEndian.PutUint32(page[18:22], seq)
	page[26] = byte(len(lacing))
	copy(page[27:], lacing)
	pos := 27 + len(lacing)
	for _, p := range packets {
		copy(page[pos:], p)
		pos += len(p)
	}
	sum := oggCRC32(page, false)
	binary.LittleEndian.PutUint32(page[22:26], sum)
	return page
}

func TestValidateOggOpusBytesValidAndCorrupt(t *testing.T) {
	opusHead := make([]byte, 19)
	copy(opusHead[0:8], "OpusHead")
	opusHead[8] = 1
	opusHead[9] = 1
	binary.LittleEndian.PutUint16(opusHead[10:12], 312)
	binary.LittleEndian.PutUint32(opusHead[12:16], 48000)

	vendor := []byte("StikerKu")
	opusTags := make([]byte, 8+4+len(vendor)+4)
	copy(opusTags[0:8], "OpusTags")
	binary.LittleEndian.PutUint32(opusTags[8:12], uint32(len(vendor)))
	copy(opusTags[12:], vendor)

	pkt1 := []byte{0xFC, 0x01, 0x02, 0x03}
	pkt2 := []byte{0xFC, 0x04, 0x05, 0x06}
	serial := uint32(0x12345678)

	var ogg bytes.Buffer
	ogg.Write(buildTestOggPage(0x02, 0, serial, 0, opusHead))
	ogg.Write(buildTestOggPage(0x00, 0, serial, 1, opusTags))
	ogg.Write(buildTestOggPage(0x04, 312+1920, serial, 2, pkt1, pkt2))

	validBytes := ogg.Bytes()
	info, err := validateOggOpusBytes(validBytes)
	if err != nil {
		t.Fatalf("expected valid RFC 7845 Ogg/Opus bytes, got err: %v", err)
	}
	if info.PageCount != 3 || info.PacketCount != 2 || info.PreSkip != 312 || info.TotalSamples != 1920 {
		t.Fatalf("unexpected oggOpusInfo: %+v", info)
	}

	// Corrupt CRC
	badCRC := append([]byte(nil), validBytes...)
	badCRC[30] ^= 0xFF
	if _, err := validateOggOpusBytes(badCRC); err == nil {
		t.Fatalf("expected CRC error on mutated byte")
	}

	// Corrupt OpusHead magic
	badHead := append([]byte(nil), validBytes...)
	idx := bytes.Index(badHead, []byte("OpusHead"))
	if idx < 0 {
		t.Fatalf("missing OpusHead in fixture")
	}
	badHead[idx] = 'X'
	if _, err := validateOggOpusBytes(badHead); err == nil {
		t.Fatalf("expected OpusHead error")
	}

	// Remove EOS flag
	noEOS := buildTestOggPage(0x02, 0, serial, 0, opusHead)
	noEOS = append(noEOS, buildTestOggPage(0x00, 0, serial, 1, opusTags)...)
	noEOS = append(noEOS, buildTestOggPage(0x00, 312+1920, serial, 2, pkt1, pkt2)...)
	if _, err := validateOggOpusBytes(noEOS); err == nil {
		t.Fatalf("expected EOS error when last page lacks 0x04")
	}
}
