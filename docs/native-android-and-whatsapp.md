# Integrasi Native Android & WhatsApp Sticker

Dokumen ini merinci jembatan komunikasi Flutter ↔ Kotlin, `StickerContentProvider`, spesifikasi encoder WebP & MP4 native, serta aturan resmi WhatsApp Sticker API.

---

## 1. Kontrak `MethodChannel` (`com.stikerku.stikerku/native`)

Dikelola di sisi Flutter oleh [NativeBridgeService](../lib/services/native_bridge_service.dart) dan di sisi Android oleh [MainActivity.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/MainActivity.kt). Seluruh operasi berat (encoding WebP, ekstraksi frame/audio, muxing MP4) dijalankan di `Executors.newSingleThreadExecutor()` lalu mengembalikan hasil ke main thread via `Handler(Looper.getMainLooper())`.

| Method | Parameter | Return | Error Code & Catatan |
| :--- | :--- | :--- | :--- |
| `getStickerPacksDir` | — | `String` | Mengembalikan `filesDir/sticker_packs` (membuat direktori jika belum ada). |
| `encodeStaticWebP` | `inputPath`, `outputPath` | `int` (bytes) | `INVALID_ARGS`, `ENCODE_STATIC_ERROR`. |
| `createTrayIcon` | `inputPath`, `outputPath` | `int` (bytes) | `INVALID_ARGS`, `TRAY_ICON_ERROR`. |
| `encodeAnimatedWebP` | `framePaths` (`List<String>`), `frameDurationMs` (`int`, default `100`), `outputPath` | `int` (bytes) | `INVALID_ARGS`, `ENCODE_ANIMATED_ERROR`. |
| `extractVideoFrames` | `videoPath`, `startMs`, `endMs`, `fps` (default `8`), `outputDir` | `List<String>` | `INVALID_ARGS`, `EXTRACT_FRAMES_ERROR`. |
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
- **Static WebP (`encodeStaticWebP`)**:
  - Resize proporsional ke kanvas transparan **512 × 512** (`ARGB_8888`).
  - Kompresi lossy (`Bitmap.CompressFormat.WEBP_LOSSY` pada Android R/API 30+, fallback `WEBP` pada API < 30).
  - Iterasi tangga kualitas `[92, 85, 76, 65, 52, 40, 28, 18, 10]` hingga ukuran file **≤ 98 KB** (`MAX_STATIC_BYTES = 98 * 1024`, di bawah batas keras WhatsApp 100 KB).
- **Tray Icon (`createTrayIcon`)**:
  - Resize proporsional ke **96 × 96** PNG (`tray.png`).
- **Animated WebP (`encodeAnimatedWebP`)**:
  - Karena Android `Bitmap.compress` hanya menghasilkan WebP 1-frame, `WebpEncoder` membangun container **RIFF WEBP Extended** secara manual:
    - Chunk `VP8X`: flags `0x12` (`Alpha 0x10 | Animation 0x02`), lebar & tinggi `512 - 1` (24-bit LE).
    - Chunk `ANIM`: background BGRA transparan (`0x00000000`) dan loop count `0` (tak terbatas).
    - Chunk `ANMF`: mengekstrak chunk `ALPH`, `VP8 `, dan `VP8L` dari tiap frame single-WebP, menulis header `ANMF` dengan flags `0x03` (*do not blend + dispose to background*) dan *even-byte RIFF padding*.
  - Mencoba kombinasi `(quality, stride)` bertahap: `(75,1), (60,1), (46,1), (34,1), (24,1), (30,2), (20,2), (15,3)` dengan durasi efektif `safeDuration * stride` (maks `1000 ms`) hingga ukuran **≤ 485 KB** (`MAX_ANIMATED_BYTES = 485 * 1024`, di bawah batas WhatsApp 500 KB).

### [VideoMediaHelper.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/VideoMediaHelper.kt)
- **`extractVideoFrames`**: Menggunakan `MediaMetadataRetriever.getFrameAtTime(..., OPTION_CLOSEST)`, melakukan *center-crop square* `512×512` PNG. Membatasi `fps` di `4..12`, `clipDuration <= 8000 ms`, dan maksimal `24` frame.
- **`extractAudioFromVideo`**: Jika track audio sudah AAC (`audio/mp4a-latm`), langsung di-remux ke `.m4a` via `MediaExtractor` + `MediaMuxer`. Jika non-AAC, di-transcode melalui `MediaCodec` decoder → PCM → `MediaCodec` AAC-LC encoder (`96 kbps`).
- **`createLoopingMp4WithAudio`**: Solusi **Hybrid "With Audio"** (karena format stiker WebP WhatsApp tidak mendukung suara):
  - Memastikan audio dalam format AAC `.m4a` (`ensureAacM4a`), membatasi durasi `1.5–15.0` detik.
  - Merender frame PNG stiker di atas latar gelap WhatsApp (`#0B141A`) dengan padding `16px`, lalu mengonversi ARGB ke `YUV420` (Semi-Planar / Planar sesuai kemampuan encoder H.264 perangkat).
  - Melooping frame video pada `5 fps` (jika 1 frame statis) atau `5–15 fps` (jika animasi) di-encode H.264 (`900 kbps`, `I-frame interval 1s`) dan di-mux bersama track AAC menjadi MP4.

---

## 4. Aturan Integrasi WhatsApp & Flow Ekspor

1. **Minimal 3, Maksimal 30 Stiker per Pack**: Ditegakkan di `StickerPack` (`isReadyForWhatsApp`, `isFull`) dan ditangani oleh [WhatsAppExportHelper](../lib/widgets/whatsapp_export_helper.dart). Jika stiker `< 3`, bottom sheet menawarkan dua opsi: **isi slot placeholder otomatis** (`fillPlaceholdersForWhatsApp`) agar langsung bisa diuji di WA, atau **tambah stiker lagi**.
2. **Pemisahan Pack Statis vs Bergerak**: WhatsApp menolak pack yang mencampur stiker statis dan bergerak. `FinalizeStickerScreen` menyaring daftar pack agar hanya menampilkan pack dengan `p.isAnimated == widget.document.isAnimated`.
3. **Intent Resmi**: `MainActivity.launchAddStickerPackIntent` memicu `com.whatsapp.intent.action.ENABLE_STICKER_PACK` dengan extra `sticker_pack_id`, `sticker_pack_authority`, dan `sticker_pack_name`, memprioritaskan `com.whatsapp` lalu `com.whatsapp.w4b`.
4. **Sharing Klip MP4 / Audio**: Menggunakan `androidx.core.content.FileProvider` dengan authority `${applicationId}.stikerkufileprovider` dan konfigurasi [file_paths.xml](../android/app/src/main/res/xml/file_paths.xml) (`sticker_packs/`, `exports/`, `audio/`, dan cache root).
