package wabridge

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"strings"
	"sync"
	"time"
	"unicode"

	_ "modernc.org/sqlite"

	"go.mau.fi/whatsmeow"
	"go.mau.fi/whatsmeow/proto/waE2E"
	"go.mau.fi/whatsmeow/store/sqlstore"
	"go.mau.fi/whatsmeow/types"
	"go.mau.fi/whatsmeow/types/events"
	waLog "go.mau.fi/whatsmeow/util/log"
	"google.golang.org/protobuf/proto"
)

const (
	idleDisconnectDuration = 120 * time.Second
	pairingCooldownDur     = 60 * time.Second
	rateLimitBackoffDur    = 5 * time.Minute
)

var (
	mu               sync.Mutex
	storeDBPath      string
	container        *sqlstore.Container
	client           *whatsmeow.Client
	bridgeState      = "unpaired"
	lastPairReqTime  time.Time
	rateLimitUntil   time.Time
	idleTimer        *time.Timer
	connectedCondCh  chan struct{}
	initializedOnce  bool
)

// Init opens the local SQLite session store to check whether WhatsApp is already paired,
// without opening any background WebSocket connection (on-demand only).
func Init(dbPath string) error {
	mu.Lock()
	defer mu.Unlock()

	if dbPath == "" {
		return errors.New("dbPath wajib diisi")
	}
	if initializedOnce && storeDBPath == dbPath && container != nil {
		return nil
	}

	if idleTimer != nil {
		idleTimer.Stop()
		idleTimer = nil
	}
	if client != nil {
		client.Disconnect()
		client = nil
	}
	if container != nil {
		_ = container.Close()
		container = nil
	}

	storeDBPath = dbPath
	if err := openStoreLocked(context.Background()); err != nil {
		return err
	}
	initializedOnce = true
	return nil
}

func openStoreLocked(ctx context.Context) error {
	dsn := fmt.Sprintf("file:%s?_pragma=foreign_keys(1)&_pragma=busy_timeout(5000)", storeDBPath)
	c, err := sqlstore.New(ctx, "sqlite", dsn, waLog.Noop)
	if err != nil {
		return fmt.Errorf("gagal membuka database sesi WA: %w", err)
	}
	dev, err := c.GetFirstDevice(ctx)
	if err != nil {
		_ = c.Close()
		return fmt.Errorf("gagal membaca perangkat WA: %w", err)
	}

	container = c
	cli := whatsmeow.NewClient(dev, waLog.Noop)
	attachEventHandler(cli)
	client = cli

	if dev.ID != nil {
		bridgeState = "paired_idle"
	} else {
		bridgeState = "unpaired"
	}
	return nil
}

func attachEventHandler(cli *whatsmeow.Client) {
	cli.AddEventHandler(func(rawEvt any) {
		switch rawEvt.(type) {
		case *events.Connected:
			mu.Lock()
			if client == cli {
				bridgeState = "connected"
				if connectedCondCh != nil {
					close(connectedCondCh)
					connectedCondCh = nil
				}
				resetIdleTimerLocked()
			}
			mu.Unlock()
		case *events.PairSuccess:
			mu.Lock()
			if client == cli {
				bridgeState = "connected"
				resetIdleTimerLocked()
			}
			mu.Unlock()
		case *events.LoggedOut:
			mu.Lock()
			if client == cli {
				bridgeState = "unpaired"
				stopIdleTimerLocked()
				if connectedCondCh != nil {
					close(connectedCondCh)
					connectedCondCh = nil
				}
			}
			mu.Unlock()
		case *events.Disconnected:
			mu.Lock()
			if client == cli {
				if cli.Store != nil && cli.Store.ID != nil {
					bridgeState = "paired_idle"
				} else {
					bridgeState = "unpaired"
				}
				stopIdleTimerLocked()
			}
			mu.Unlock()
		}
	})
}

func stopIdleTimerLocked() {
	if idleTimer != nil {
		idleTimer.Stop()
		idleTimer = nil
	}
}

func resetIdleTimerLocked() {
	stopIdleTimerLocked()
	activeClient := client
	idleTimer = time.AfterFunc(idleDisconnectDuration, func() {
		mu.Lock()
		if client == activeClient && activeClient != nil {
			activeClient.Disconnect()
			if activeClient.Store != nil && activeClient.Store.ID != nil {
				bridgeState = "paired_idle"
			} else {
				bridgeState = "unpaired"
			}
		}
		idleTimer = nil
		mu.Unlock()
	})
}

// GetStatusJSON returns the current pairing/connection snapshot as JSON.
func GetStatusJSON() string {
	mu.Lock()
	defer mu.Unlock()

	paired := false
	connected := false
	userJid := ""
	userName := ""

	if client != nil && client.Store != nil && client.Store.ID != nil {
		paired = true
		userJid = client.Store.ID.ToNonAD().String()
		userName = client.Store.PushName
		connected = client.IsConnected() && client.IsLoggedIn()
		if connected {
			bridgeState = "connected"
		} else if bridgeState == "unpaired" {
			bridgeState = "paired_idle"
		}
	}

	now := time.Now()
	cooldownSec := 0
	if !lastPairReqTime.IsZero() && now.Before(lastPairReqTime.Add(pairingCooldownDur)) {
		cooldownSec = int(lastPairReqTime.Add(pairingCooldownDur).Sub(now).Seconds()) + 1
	}
	rateLimitSec := 0
	if !rateLimitUntil.IsZero() && now.Before(rateLimitUntil) {
		rateLimitSec = int(rateLimitUntil.Sub(now).Seconds()) + 1
	}

	payload := map[string]any{
		"status":       bridgeState,
		"paired":       paired,
		"connected":    connected,
		"userJid":      userJid,
		"userName":     userName,
		"cooldownSec":  cooldownSec,
		"rateLimitSec": rateLimitSec,
	}
	b, _ := json.Marshal(payload)
	return string(b)
}

func normalizePhone(raw string) string {
	var digits strings.Builder
	for _, r := range raw {
		if unicode.IsDigit(r) {
			digits.WriteRune(r)
		}
	}
	s := digits.String()
	if strings.HasPrefix(s, "08") {
		return "62" + s[1:]
	}
	return s
}

// RequestPairingCode connects in Pairing-Code-Only mode (no QR) and requests an 8-digit code.
func RequestPairingCode(phone string) (string, error) {
	normalized := normalizePhone(phone)
	if len(normalized) < 8 || len(normalized) > 15 {
		return "", errors.New("nomor WhatsApp tidak valid (gunakan awalan kode negara, misal 62812xxx)")
	}

	mu.Lock()
	now := time.Now()
	if !rateLimitUntil.IsZero() && now.Before(rateLimitUntil) {
		waitSec := int(rateLimitUntil.Sub(now).Seconds()) + 1
		mu.Unlock()
		return "", fmt.Errorf("WhatsApp sedang membatasi permintaan kode (rate-overlimit). Tunggu %d detik lalu coba lagi", waitSec)
	}
	if !lastPairReqTime.IsZero() && now.Before(lastPairReqTime.Add(pairingCooldownDur)) {
		waitSec := int(lastPairReqTime.Add(pairingCooldownDur).Sub(now).Seconds()) + 1
		mu.Unlock()
		return "", fmt.Errorf("tunggu %d detik sebelum meminta kode pairing baru", waitSec)
	}

	if storeDBPath == "" {
		mu.Unlock()
		return "", errors.New("bridge WhatsApp belum diinisialisasi")
	}

	if client != nil && client.Store != nil && client.Store.ID != nil {
		mu.Unlock()
		return "", errors.New("WhatsApp sudah tertaut. Putuskan tautan dulu jika ingin ganti nomor")
	}

	// Reset unpaired store cleanly before connecting for fresh pairing
	stopIdleTimerLocked()
	if client != nil {
		client.Disconnect()
		client = nil
	}
	if container != nil {
		_ = container.Close()
		container = nil
	}
	removeDBFiles(storeDBPath)
	if err := openStoreLocked(context.Background()); err != nil {
		mu.Unlock()
		return "", err
	}

	cli := client
	bridgeState = "pairing"
	lastPairReqTime = now
	mu.Unlock()

	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()

	qrChan, _ := cli.GetQRChannel(ctx)
	if err := cli.Connect(); err != nil {
		mu.Lock()
		bridgeState = "unpaired"
		mu.Unlock()
		return "", fmt.Errorf("gagal menyambung ke server WhatsApp: %w", err)
	}

	// Wait until the login channel yields its first handshake item or timeout
	if qrChan != nil {
		select {
		case <-qrChan:
		case <-time.After(6 * time.Second):
		case <-ctx.Done():
			cli.Disconnect()
			return "", errors.New("waktu koneksi pairing habis")
		}
	} else {
		time.Sleep(1500 * time.Millisecond)
	}

	code, err := cli.PairPhone(ctx, normalized, true, whatsmeow.PairClientChrome, "Chrome (Linux)")
	if err != nil {
		errLower := strings.ToLower(err.Error())
		mu.Lock()
		if strings.Contains(errLower, "rate-overlimit") || strings.Contains(errLower, "429") {
			rateLimitUntil = time.Now().Add(rateLimitBackoffDur)
		}
		bridgeState = "unpaired"
		mu.Unlock()
		cli.Disconnect()
		return "", fmt.Errorf("gagal meminta kode pairing: %w", err)
	}

	mu.Lock()
	resetIdleTimerLocked()
	mu.Unlock()

	cleanCode := strings.ReplaceAll(strings.TrimSpace(code), "-", "")
	if len(cleanCode) == 8 {
		return cleanCode[:4] + "-" + cleanCode[4:], nil
	}
	return code, nil
}

// Logout disconnects any active WhatsApp session and clears the local SQLite session database.
func Logout() error {
	mu.Lock()
	stopIdleTimerLocked()
	cli := client
	c := container
	dbPath := storeDBPath
	client = nil
	container = nil
	bridgeState = "unpaired"
	lastPairReqTime = time.Time{}
	rateLimitUntil = time.Time{}
	mu.Unlock()

	if cli != nil {
		if cli.Store != nil && cli.Store.ID != nil {
			if !cli.IsConnected() {
				_ = cli.Connect()
				time.Sleep(800 * time.Millisecond)
			}
			ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
			_ = cli.Logout(ctx)
			cancel()
		}
		cli.Disconnect()
	}
	if c != nil {
		_ = c.Close()
	}
	if dbPath != "" {
		removeDBFiles(dbPath)
		mu.Lock()
		_ = openStoreLocked(context.Background())
		mu.Unlock()
	}
	return nil
}

func removeDBFiles(dbPath string) {
	_ = os.Remove(dbPath)
	_ = os.Remove(dbPath + "-wal")
	_ = os.Remove(dbPath + "-shm")
}

func ensureConnected(ctx context.Context) (*whatsmeow.Client, error) {
	mu.Lock()
	if client == nil || client.Store == nil || client.Store.ID == nil {
		mu.Unlock()
		return nil, errors.New("WhatsApp belum ditautkan. Minta Kode Pairing dulu.")
	}
	cli := client
	if cli.IsConnected() && cli.IsLoggedIn() {
		resetIdleTimerLocked()
		mu.Unlock()
		return cli, nil
	}
	bridgeState = "connecting"
	waitCh := make(chan struct{})
	connectedCondCh = waitCh
	mu.Unlock()

	if !cli.IsConnected() {
		if err := cli.Connect(); err != nil {
			mu.Lock()
			bridgeState = "paired_idle"
			if connectedCondCh == waitCh {
				connectedCondCh = nil
			}
			mu.Unlock()
			return nil, fmt.Errorf("gagal menghubungkan ke WhatsApp: %w", err)
		}
	}

	select {
	case <-waitCh:
	case <-ctx.Done():
		return nil, errors.New("koneksi ke WhatsApp timeout, periksa internet HP Anda")
	case <-time.After(15 * time.Second):
		if !(cli.IsConnected() && cli.IsLoggedIn()) {
			return nil, errors.New("WhatsApp tidak merespons dalam 15 detik")
		}
	}

	mu.Lock()
	resetIdleTimerLocked()
	mu.Unlock()
	return cli, nil
}

// SendSoundSticker sends an animated WebP + Ogg/Opus 48kHz audio pair inside WhatsApp's
// native audioStickerMessage (Field 134 -> FutureProofMessage -> StickerMessage Field 26 AudioMessage).
func SendSoundSticker(
	webpPath string,
	audioPath string,
	packId string,
	packName string,
	publisher string,
	emojisCSV string,
	durationMs int,
	targetPhone string,
) (string, error) {
	webpBytes, err := os.ReadFile(webpPath)
	if err != nil {
		return "", fmt.Errorf("gagal membaca file WebP stiker: %w", err)
	}
	audioBytes, err := os.ReadFile(audioPath)
	if err != nil {
		return "", fmt.Errorf("gagal membaca file audio stiker: %w", err)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()

	cli, err := ensureConnected(ctx)
	if err != nil {
		return "", err
	}

	emojis := splitEmojis(emojisCSV)
	soundSHA := computeSHA256Base64(audioBytes)
	exifBytes, err := buildWhatsAppExifBytes(packId, packName, publisher, emojis, soundSHA)
	if err != nil {
		return "", err
	}

	finalWebp, err := prepareSoundStickerWebP(webpBytes, exifBytes)
	if err != nil {
		return "", err
	}

	stickerUpload, err := cli.Upload(ctx, finalWebp, whatsmeow.MediaImage)
	if err != nil {
		return "", fmt.Errorf("gagal mengunggah visual stiker ke WhatsApp: %w", err)
	}
	audioUpload, err := cli.Upload(ctx, audioBytes, whatsmeow.MediaAudio)
	if err != nil {
		return "", fmt.Errorf("gagal mengunggah audio stiker ke WhatsApp: %w", err)
	}

	msg := buildAudioStickerMessage(stickerUpload, audioUpload, emojis, durationMs)

	var targetJID types.JID
	normTarget := normalizePhone(targetPhone)
	if normTarget != "" {
		targetJID = types.NewJID(normTarget, types.DefaultUserServer)
	} else {
		targetJID = cli.Store.ID.ToNonAD()
	}

	sendResp, err := cli.SendMessage(ctx, targetJID, msg)
	if err != nil {
		return "", fmt.Errorf("gagal mengirim Sound Sticker ke WhatsApp: %w", err)
	}

	mu.Lock()
	resetIdleTimerLocked()
	mu.Unlock()

	resPayload := map[string]any{
		"ok":          true,
		"messageId":   sendResp.ID,
		"targetJid":   targetJID.String(),
		"soundSha256": soundSHA,
	}
	outBytes, _ := json.Marshal(resPayload)
	return string(outBytes), nil
}

func splitEmojis(csv string) []string {
	var out []string
	for _, part := range strings.Split(csv, ",") {
		trimmed := strings.TrimSpace(part)
		if trimmed != "" {
			out = append(out, trimmed)
		}
	}
	if len(out) == 0 {
		return []string{"😂", "🔊"}
	}
	return out
}

func buildAudioStickerMessage(
	stickerUpload whatsmeow.UploadResponse,
	audioUpload whatsmeow.UploadResponse,
	emojis []string,
	durationMs int,
) *waE2E.Message {
	secs := uint32((durationMs + 500) / 1000)
	if secs < 1 {
		secs = 1
	}

	audioMsg := &waE2E.AudioMessage{
		URL:           proto.String(audioUpload.URL),
		DirectPath:    proto.String(audioUpload.DirectPath),
		MediaKey:      audioUpload.MediaKey,
		FileEncSHA256: audioUpload.FileEncSHA256,
		FileSHA256:    audioUpload.FileSHA256,
		FileLength:    proto.Uint64(audioUpload.FileLength),
		Mimetype:      proto.String("audio/ogg; codecs=opus"),
		Seconds:       proto.Uint32(secs),
		PTT:           proto.Bool(false),
	}

	stickerMsg := &waE2E.StickerMessage{
		URL:           proto.String(stickerUpload.URL),
		DirectPath:    proto.String(stickerUpload.DirectPath),
		MediaKey:      stickerUpload.MediaKey,
		FileEncSHA256: stickerUpload.FileEncSHA256,
		FileSHA256:    stickerUpload.FileSHA256,
		FileLength:    proto.Uint64(stickerUpload.FileLength),
		Mimetype:      proto.String("image/webp"),
		Width:         proto.Uint32(stickerDim),
		Height:        proto.Uint32(stickerDim),
		IsAnimated:    proto.Bool(true),
		StickerSentTS: proto.Int64(time.Now().UnixMilli()),
		Emojis:        proto.String(strings.Join(emojis, "")),
		Audio: &waE2E.StickerMessage_AudioMessage{
			AudioMessage: audioMsg,
		},
	}

	return &waE2E.Message{
		AudioStickerMessage: &waE2E.FutureProofMessage{
			Message: &waE2E.Message{
				StickerMessage: stickerMsg,
			},
		},
	}
}
