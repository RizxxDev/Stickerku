# Integrasi Native Android & WhatsApp Sticker

Dokumen ini merinci jembatan komunikasi Flutter ↔ Kotlin, `StickerContentProvider`, spesifikasi encoder WebP & MP4 native, serta aturan resmi WhatsApp Sticker API.

---

## 1. Kontrak `MethodChannel` (`com.stikerku.stikerku/native`)

Dikelola di sisi Flutter oleh [NativeBridgeService](../lib/services/native_bridge_service.dart) dan di sisi Android oleh [MainActivity.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/MainActivity.kt). Operasi media berjalan di `workerExecutor` (`Executors.newSingleThreadExecutor()`), konversi audio pra-kirim di `transcodeExecutor` (dengan timeout `25 dtk`), sedangkan operasi jaringan WhatsApp `wa_bridge.aar` berjalan di `waExecutor` (`Executors.newCachedThreadPool()`) lalu mengembalikan hasil ke main thread via `Handler(Looper.getMainLooper())`.

| Method | Parameter | Return | Error Code & Catatan |
| :--- | :--- | :--- | :--- |
| `getStickerPacksDir` | — | `String` | Mengembalikan `filesDir/sticker_packs` (membuat direktori jika belum ada). |
| `encodeStaticWebP` | `inputPath`, `outputPath`, `exifMetadata?` | `int` (bytes) | `INVALID_ARGS`, `ENCODE_STATIC_ERROR`. Opsional menyisipkan chunk EXIF `"WA"` + `sound-sha256`. |
| `createTrayIcon` | `inputPath`, `outputPath` | `int` (bytes) | `INVALID_ARGS`, `TRAY_ICON_ERROR`. |
| `encodeAnimatedWebP` | `framePaths` (`List<String>`), `frameDurationMs` (`int`, default `100`), `outputPath`, `exifMetadata?`, `maxBytes?` | `int` (bytes) | `INVALID_ARGS`, `ENCODE_ANIMATED_ERROR`. Binary search kualitas (`10..94`) agar pas di bawah `maxBytes` (default `495 KB`, atau `950 KB` Mode HD). |
| `renderFirstFrameToPng` | `inputPath`, `outputPath` | `String` | `RENDER_FRAME_ERROR`. Merender frame pertama WebP (API 28+ `ImageDecoder`) ke PNG `512×512`. |
| `getAudioDurationMs` | `audioPath` | `int` (ms) | Durasi asli penuh dari `MediaMetadataRetriever`. |
| `trimAudioForSticker` | `inputPath`, `startMs`, `endMs`, `outputBasePath` | `Map` | `TRIM_AUDIO_ERROR`. Output `.ogg` Opus 48 kHz mono (API 29+) atau fallback `.m4a`, return `{path, durationMs, sha256Base64, format}`. |
| `extractAudioWaveform` | `audioPath`, `sampleCount` | `List<double>` | Sampling amplitudo cepat (`0.08..1.0`) via `MediaExtractor`. |
| `saveFileToDownloads` | `sourcePath`, `fileName`, `mimeType`, `subFolder` | `String` | `SAVE_DOWNLOADS_ERROR`. Simpan ke `Downloads/StikerKu` (`MediaStore.Downloads` API 29+). |
| `saveSoundStickerClipToGallery` | `framePaths`, `frameDurationMs`, `audioPath`, `fileName` | `String` | `SAVE_GALLERY_ERROR`. Simpan klip sumber sinkron ke `Movies/StikerKu` (`MediaStore.Video` API 29+) untuk pembuat Sound Sticker bawaan WA. |
| `openWhatsApp` | — | `bool` | Membuka aplikasi `com.whatsapp` atau `com.whatsapp.w4b`. |
| `isInternetAvailable` | — | `bool` | Memeriksa `ConnectivityManager` (`NET_CAPABILITY_INTERNET` & `NET_CAPABILITY_VALIDATED`, butuh `ACCESS_NETWORK_STATE`). |
| `openExternalUrl` | `url` (`http`/`https`) | `bool` | Membuka halaman rilis atau tautan unduhan `.apk` di browser bawaan via `Intent.ACTION_VIEW`. |
| `consumePendingIncomingFile` | — | `Map?` | Mengambil file hasil `ACTION_VIEW` / `ACTION_SEND` (`.wastickers`, `.zip`, `.webp`, gambar) & juga event push `onIncomingFile`. |
| `extractVideoTimelineThumbnails` | `videoPath`, `count` (`10`), `outputDir` | `List<String>` | Membuat strip thumbnail `96×96` JPEG untuk timeline ala CapCut. |
| `extractVideoFrames` | `videoPath`, `startMs`, `endMs`, `fps` (default `0` Auto), `outputDir`, `fitMode` (`crop`/`contain`) | `Map<String, Any>` | `INVALID_ARGS`, `EXTRACT_FRAMES_ERROR`. Mengembalikan `{framePaths, frameDurationMs, clipDurationMs}` hingga 10 detik (`fps=0` Auto `15/12/10 FPS` maks `100` frame, `fps=6..20` maks `200` frame; `crop` menyimpan JPEG 95 cepat). |
| `waBridgeGetStatus` | — | `String` (JSON) | Membaca status pairing/koneksi `wa_bridge.aar` (`unpaired`/`paired_idle`/`connected`, `userJid`, `userName`). |
| `waBridgeRequestPairingCode` | `phone` | `String` (`XXXX-XXXX`) | `PAIR_ERROR`. Pairing kode 8-digit langsung di HP (`PairClientChrome`, cooldown 60s), mengaktifkan [WaPairingService.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/WaPairingService.kt) sementara agar socket tidak dibekukan OS saat pindah ke WhatsApp. |
| `waBridgeLogout` | — | `bool` | `LOGOUT_ERROR`. Memutus tautan & menghapus `wa_session.db`. |
| `waBridgeSendSoundSticker` | `webpPath`, `audioPath`, `packId`, `packName`, `publisher`, `emojis`, `durationMs`, `targetPhone` | `String` (JSON) | `AUDIO_OPUS_FAILED`, `SEND_TIMEOUT` (Dart `120s`), `SEND_SOUND_STICKER_ERROR`. Auto-konversi ke Ogg/Opus 48 kHz mono RFC 7845 via [OggOpusMuxer.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/OggOpusMuxer.kt) + `transcodeToOpusCached` (cache `v2`, deadline `20s` / `Future.get` `25s`, uji decode lokal `verifyOggOpusDecodable`, tanpa fallback AAC), validator Go `validateOggOpusBytes`, log tahap via `Wabridge.log`, lalu mengirim `audioStickerMessage` Field `134` dengan `MediaKeyTimestamp` pada `StickerMessage` & `AudioMessage` (Go total `60s`, ack `30s`). |
| `extractAudioFromVideo` | `videoPath`, `startMs`, `endMs`, `outputPath` | `String?` | `INVALID_ARGS`, `EXTRACT_AUDIO_ERROR`. Mengembalikan `null` jika video tidak punya track audio. |
| `createLoopingMp4WithAudio` | `framePaths`, `frameDurationMs`, `audioPath`, `outputPath` | `String` | `INVALID_ARGS`, `MP4_MUX_ERROR`. |
| `isWhatsAppInstalled` | — | `Map<String, bool>` | Keys: `whatsapp` (`com.whatsapp`), `whatsappBusiness` (`com.whatsapp.w4b`), `any`. |
| `addStickerPackToWhatsApp` | `identifier`, `name` | `Map<String, bool>` | Keys: `added`, `cancelled`. Error: `WHATSAPP_NOT_INSTALLED`, `ADD_PACK_FAILED`, `WHATSAPP_VALIDATION_ERROR` (dari `data.getStringExtra("validation_error")`). |
| `shareFileToWhatsApp` | `filePath`, `mimeType` (default `video/mp4`), `caption` | `bool` (`true`) | Error: `FILE_NOT_FOUND`, `SHARE_FAILED`. Fallback di Dart ke `SharePlus.instance.share`. |

---

## 2. Arsitektur `StickerContentProvider`

Dideklarasikan di [AndroidManifest.xml](../android/app/src/main/AndroidManifest.xml) dan diimplementasikan di [StickerContentProvider.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/StickerContentProvider.kt):

- **Authority**: `${applicationId}.stickercontentprovider` (`com.stikerku.stikerku.stickercontentprovider`).
- **Keamanan**: `android:exported="true"` dengan `android:readPermission="com.whatsapp.sticker.READ"`. Fungsi `openAssetFile()` memvalidasi jumlah segmen URI (`3`) dan menolak segmen yang mengandung `..` atau `/` dengan `SecurityException`.
- **Sumber Data**: Membaca langsung `filesDir/sticker_packs/packs.json` (`JSONObject.optJSONArray("sticker_packs")`).

### Endpoint URI & Cursor Columns
1. `content://<authority>/metadata` & `metadata/<packId>`:
   - Kolom `MatrixCursor`: `sticker_pack_identifier`, `sticker_pack_name`, `sticker_pack_publisher`, `sticker_pack_icon`, `android_play_store_link`, `ios_app_download_link`, `sticker_pack_publisher_email`, `sticker_pack_publisher_website`, `sticker_pack_privacy_policy_website`, `sticker_pack_license_agreement_website`, `image_data_version`, `whatsapp_will_not_cache_stickers`, `animated_sticker_pack`.
2. `content://<authority>/stickers/<packId>`:
   - Kolom `MatrixCursor`: `sticker_file_name`, `sticker_emoji` (dipisah koma, default `"😀,✨"`), `sticker_accessibility_text`.
3. `content://<authority>/stickers_asset/<packId>/<fileName>`:
   - Mengembalikan `AssetFileDescriptor` read-only dari `filesDir/sticker_packs/<packId>/<fileName>` (MIME: `image/webp` atau `image/png`).

---

## 3. Spesifikasi Native Encoder & Media Helper

### [WebpEncoder.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/WebpEncoder.kt)
- **Static WebP (`encodeStaticWebP`) & EXIF WhatsApp (`0x5741`)**:
  - Resize proporsional ke kanvas transparan **512 × 512** (`ARGB_8888`) dan mencari kualitas tertinggi (`10..96`) lewat **binary search** hingga tepat **≤ 99 KB**.
  - Bila diberi `exifMetadata`, menyuntikkan chunk **`EXIF`** (TIFF Big-Endian `"MM"` tag `0x5741` `"WA"`) berisi JSON (`sticker-pack-id`, `sticker-pack-name`, `sticker-pack-publisher`, `emojis`, dan `sound-sha256` Base64 dari track audio) dengan flag `VP8X EXIF (0x08)` aktif.
- **Tray Icon (`createTrayIcon`)**:
  - Resize proporsional ke **96 × 96** PNG (`tray.png`).
- **Render Frame Impor (`renderFirstFrameToPng`)**:
  - Memanfaatkan `ImageDecoder` (API 28+, dengan fallback `BitmapFactory` API 24–27) untuk mengambil frame pertama `.webp` statis/bergerak hasil import ke PNG 512×512.
- **Animated WebP (`encodeAnimatedWebP`)**:
  - Membangun container **RIFF WEBP Extended** (`VP8X`, `ANIM`, `ANMF`, dan `EXIF` opsional) secara manual dengan pemrosesan **streaming 1 Bitmap per waktu** (anti-OOM untuk 100–200 frame) dan `frameDurationMs` minimum `33 ms`.
  - Melakukan **binary search kualitas** yang **memprioritaskan kelancaran FPS** (`stride = 1` pada `512×512` `q=8..94`, lalu `stride = 1` soft-scale `360→512` `q=8..72` agar FPS tidak turun, baru cadangan `stride = 2` / `3`) tetap di bawah batas `maxBytes` (`495 KB` Pack WA resmi, atau **`950 KB`** *Mode HD Sound Sticker*).

### [VideoMediaHelper.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/VideoMediaHelper.kt)
- **`extractVideoTimelineThumbnails`**: Mengekstrak 10 thumbnail `96×96` JPEG di sepanjang video secara cepat untuk strip timeline CapCut.
- **`extractVideoFrames`**: Menggunakan **`MediaExtractor` (`SEEK_TO_PREVIOUS_SYNC`) + `MediaCodec` (`getOutputImage`)** berbasis PTS aktual (`presentationTimeUs`) agar rentang trim (misal `07–14s`) 100% sinkron dengan audionya, dengan fallback `MediaMetadataRetriever` jika diperlukan. Mendukung klip hingga **`10_000 ms` (10 detik)** memakai mode **Auto** (`≤ 3s`: `15 FPS` maks `45` frame, `3–6s`: `12 FPS` maks `72` frame, `6–10s`: `10 FPS` maks `100` frame) atau FPS eksplisit **`6–20 FPS` (maks `200` frame)** serta pilihan `fitMode` (`crop` Penuh 1:1 → JPEG 95 cepat, `contain` Fit Utuh → PNG transparan), lalu mengembalikan `frameDurationMs` aktual (`33..350 ms`).
- **`extractAudioFromVideo`**: Jika track audio sudah AAC (`audio/mp4a-latm`), langsung di-remux ke `.m4a` via `MediaExtractor` (`SEEK_TO_PREVIOUS_SYNC`) + `MediaMuxer`. Jika non-AAC, di-transcode melalui `MediaCodec` decoder → PCM → `MediaCodec` AAC-LC encoder (`96 kbps`).
- **`createLoopingMp4WithAudio`**: Digunakan secara internal oleh `saveSoundStickerClipToGallery` untuk membuat klip sumber 1:1 bersih di `Movies/StikerKu` (`SoundStickerWaSheet` → *Buat Sound Sticker Asli di WA*), sehingga pengguna bisa langsung mengubahnya menjadi **Sound Sticker** asli WhatsApp ber-ikon speaker (bukan mengirim video MP4 ke chat).
- **`trimAudioForSticker`, `transcodeToOpusCached`, & `extractAudioWaveform`**: Memotong audio/video ke segmen 0.5–15 dtk berformat **Ogg/Opus 48 kHz mono** (API 29+) dengan loop pompa `MediaCodec` non-pemblokiran (menguras output encoder di tiap iterasi, frame tepat `960` sampel lewat `PcmByteFifo`, retry EOS, *hard deadline* `20 dtk`), membungkus paket mentah Opus via pure-Kotlin [OggOpusMuxer.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/OggOpusMuxer.kt) (RFC 3533 / RFC 7845 lengkap dengan `OpusHead`, `OpusTags`, `granule_position` TOC RFC 6716 eksak, CRC-32, dan EOS), memverifikasi hasil melalui `verifyOggOpusDecodable()` (`MediaExtractor` + `MediaCodec` decoder), men-cache hasil pengiriman WA di `cacheDir/wa_audio_cache/opus_<hash>.ogg` (kunci `v2`, tanpa fallback AAC pada jalur `transcodeToOpusCached`, melempar `AudioOpusException` saat gagal/timeout), dan menghitung SHA-256 Base64 untuk EXIF `sound-sha256`.

---

## 4. Aturan Integrasi WhatsApp & Flow Ekspor

1. **Minimal 3, Maksimal 30 Stiker per Pack**: Ditegakkan di `StickerPack` (`isReadyForWhatsApp`, `isFull`) dan ditangani oleh [WhatsAppExportHelper](../lib/widgets/whatsapp_export_helper.dart). Jika stiker `< 3`, bottom sheet menawarkan dua opsi: **isi slot placeholder otomatis** (`fillPlaceholdersForWhatsApp`) agar langsung bisa diuji di WA, atau **tambah stiker lagi**.
2. **Pemisahan Pack Statis vs Bergerak**: WhatsApp menolak pack yang mencampur stiker statis dan bergerak. `FinalizeStickerScreen` menyaring daftar pack agar hanya menampilkan pack dengan `p.isAnimated == widget.document.isAnimated`.
3. **Intent Resmi**: `MainActivity.launchAddStickerPackIntent` memicu `com.whatsapp.intent.action.ENABLE_STICKER_PACK` dengan extra `sticker_pack_id`, `sticker_pack_authority`, dan `sticker_pack_name`, memprioritaskan `com.whatsapp` lalu `com.whatsapp.w4b`.
4. **Batasan WhatsApp Sound Stickers & Solusi All-in-One 1 APK (`wa_bridge.aar`)**: API `ContentProvider` resmi WhatsApp (`ENABLE_STICKER_PACK`) belum mendukung kolom audio untuk aplikasi pihak ketiga. Karena itu, StikerKu menyematkan `sound-sha256` + audio di `.wastickers` extended **dan** menyediakan dua opsi pengiriman di [SoundStickerWaSheet](../lib/widgets/sound_sticker_wa_sheet.dart):
   - **Jalur Langsung 🔊 Di HP ([wa_bridge_go/](../wa_bridge_go/bridge.go) & [ogg_opus.go](../wa_bridge_go/ogg_opus.go) → `android/app/libs/wa_bridge.aar`)**: Modul Go (`go.mau.fi/whatsmeow` + `modernc.org/sqlite`, DB di `filesDir/wa_session.db`) terpaket langsung di dalam 1 APK tanpa PC/server luar. Menghubungkan akun via **Kode Pairing 8-digit** (tanpa QR, koneksi **On-Demand** auto-disconnect setelah 2 menit idle), memvalidasi Ogg/Opus via `validateOggOpusBytes` sebelum upload, lalu mengirim `audioStickerMessage` (Protobuf Field `134` → `StickerMessage` Field `26` `audioMessage` lengkap dengan `MediaKeyTimestamp` di kedua node, Animated WebP 1-frame/multi-frame + Big-Endian EXIF `"MM"` `0x5741` `sound-sha256` + `Ogg/Opus` 48 kHz mono) sehingga **ikon speaker asli** muncul dan dapat diputar di chat WhatsApp.
   - **Jalur Galeri (Offline)**: Menyimpan klip sumber sinkron ke `Movies/StikerKu` untuk diolah pembuat *Sound Sticker* bawaan WhatsApp (khusus akun yang sudah mendapat rollout server Meta).
5. **Incoming Intents & Export Sharing**: `MainActivity` menangani `ACTION_VIEW` (`.wastickers`, `.stikerku`, `.zip`) dan `ACTION_SEND` (`image/webp`, `image/png`, `image/jpeg`, `.zip`) serta `androidx.core.content.FileProvider` (`${applicationId}.stikerkufileprovider`) dengan konfigurasi [file_paths.xml](../android/app/src/main/res/xml/file_paths.xml).
6. **Optimasi Build Release (`build.gradle.kts` & `proguard-rules.pro`)**: Release APK memfilter ABI target HP (`arm64-v8a`, `armeabi-v7a`, membuang `x86_64`) serta mengaktifkan R8 (`isMinifyEnabled = true`, `isShrinkResources = true`) dengan aturan keep untuk `go.**`, `wabridge.**`, `com.stikerku.stikerku.**`, dan Google ML Kit.
