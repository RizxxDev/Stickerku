# Pipeline Editor & Pemrosesan Media

Dokumen ini membahas sistem koordinat kanvas editor, alat manipulasi gambar, segmentasi background, rendering animasi/ekspor, serta pemrosesan audio dan video/GIF.

---

## 1. Sistem Koordinat & Kanvas Interaktif

- **Ruang Koordinat Ternormalisasi**: Seluruh koordinat pada `BrushStroke`, `EraserStroke`, `TextLayer`, dan `EmojiLayer` disimpan dalam ruang kanvas **512.0 × 512.0** (`StickerRenderer.canvasSize = 512.0`).
- **Konversi Layar ↔ Kanvas & Dark Studio Well**: [StickerCanvasView](../lib/widgets/sticker_canvas_view.dart) selalu berada dalam *Dark Studio Well* (`#0D141B` + checkerboard gelap) di Dark maupun Light Mode agar outline putih tetap terlihat tajam. Posisi sentuhan dikonversi memakai rasio `512.0 / side`.
- **Center Snap Guides & Quick-Action Layer**: Saat menggeser `TextLayer` atau `EmojiLayer` mendekati sumbu tengah `256.0` dalam jarak `±8px`, posisi otomatis menempel (*snap*), garis panduan emerald ditampilkan, dan `HapticFeedback.selectionClick()` dipicu. Layer terpilih menampilkan bounding box ber-handle sudut serta bar aksi cepat mengambang (**Edit**, **Duplikat**, **Hapus**).
- **Keamanan Keluar & Aksesibilitas**: `EditorScreen` melindungi perubahan yang belum disimpan dengan `PopScope` jika `_undoStack.isNotEmpty`, toolbar 8-tool memiliki *scroll-fade hint* (`ShaderMask` + chevron), dan animasi preview otomatis berhenti jika *reduced motion* (`MediaQuery.disableAnimationsOf`) aktif di sistem.

### 8 Tool Editor & Interaksi Gesture
Didefinisikan di `EditorScreen` dan `EditorToolPanel` ([editor_tool_panels.dart](../lib/widgets/editor_tool_panels.dart)):

1. **`crop`**: Memilih 5 bentuk kliping (`square`, `rounded`, `circle`, `heart`, `star`) serta menggeser/zoom (`0.35..4.0`)/memutar gambar dasar melalui gesture pinch/pan. Tombol *Reset* mengembalikan offset, scale, rotation, dan crop ke default.
2. **`cutout` (Hapus BG)**: Memiliki tombol *Auto Cutout AI*, tombol *Reset BG*, dan 3 sub-mode (`CutoutSubMode`):
   - `magicWand`: Ketuk titik di kanvas untuk menghapus warna latar yang berdekatan (hanya untuk foto statis).
   - `manualErase`: Kuas penghapus (`8..72px`) menggunakan `BlendMode.dstOut` di dalam `saveLayer`.
   - `manualRestore`: Kuas pemulih (`8..72px`) yang menggambar ulang piksel dari `originalUncutImage` menggunakan masker `BlendMode.srcIn`.
3. **`outline`**: Slider ketebalan garis tepi (`0..24px`) dan pilihan 9 warna dari `EditorPalettes.colors`.
4. **`brush`**: Kuas gambar bebas (`4..44px`) dengan 9 pilihan warna dan tombol *Hapus Coretan*.
5. **`text`**: Modal bottom sheet `showTextLayerDialog` dengan 4 gaya font (`impact`/Tebal WA, `italic`, `serif`, `mono`), warna teks, warna outline teks, dan latar label pill opsional (tanpa latar / gelap / hijau emerald). Ketuk dua kali teks terpilih di kanvas untuk mengedit ulang.
6. **`emoji`**: 24 emoji cepat (`EditorPalettes.emojis`) yang dapat ditambah ke kanvas, digeser, di-zoom (`0.35..3.5`), diputar, atau dihapus saat terpilih.
7. **`motion`**: 6 preset animasi (`MotionPreset`) untuk mengubah foto statis menjadi stiker bergerak (`Animated WebP`), atau menambah efek tambahan pada sumber Video/GIF.
8. **`audio` (Audio Studio)**: Rekam suara langsung, pilih file audio eksternal, atau **ekstrak audio langsung dari Video**, memotong segmen `1–10 detik` via [AudioTrimSheet](../lib/widgets/audio_trim_sheet.dart) dengan waveform visual, putar **Preview Sinkron** (animasi kanvas di-reset ke fase `0.0`), atau hapus audio untuk kembali ke `No Audio`.

Hit-test overlay pada kanvas memeriksa `textLayers` dari atas ke bawah (`reversed`), lalu `emojiLayers`, dan jika tidak ada yang terkena maka gesture menggeser/memutar gambar dasar (`base`).

---

## 2. Pipeline Hapus Background ([segmentation_service.dart](../lib/services/segmentation_service.dart))

Kedua metode otomatis (`Auto Cutout AI` & `Magic Wand`) **dinonaktifkan pada sumber multi-frame** (Video/GIF) di UI editor.

1. **`SegmentationService.autoCutoutSmart(Uint8List)`** *(dan alias kompatibilitas `autoCutoutPortrait`)*:
   - Memanggil `img.bakeOrientation` agar rotasi EXIF kamera benar, mengecilkan dimensi terpanjang maksimal `1024px`, lalu membongkar pekerjaan decode/resize/PNG-encode di background **`Isolate.run(...)`**.
   - Menjalankan `SelfieSegmenter(mode: SegmenterMode.single, enableRawSizeMask: true)` secara offline; jika subjek manusia terdeteksi (`1.5%..98.5%` foreground), menerapkan **interpolasi bilinear** dan *smoothstep alpha feathering* (`0.30..0.72`) di background Isolate.
   - Jika ML Kit tidak mendeteksi manusia (objek/hewan/meme/produk), otomatis menjalankan **`smartBorderCutout`** di Isolate: sampling warna perimeter untuk mendeteksi warna latar dominan, flood-fill BFS adaptif dari tepi dengan *edge feathering* & 1-pass `3×3` smoothing (mengembalikan `null` bila background terlalu menyatu).
2. **`SegmentationService.magicWandCutoutAsync({sourceImageBytes, normalizedTap, tolerance = 48})`**:
   - Menjalankan `img.bakeOrientation` + cap `1024px` + BFS 4-tetangga di background **`Isolate.run(...)`** (dengan varian sinkron `magicWandCutout` tetap tersedia untuk uji langsung).
   - Piksel dengan `ratio = sqrt(distSq / tolSq) > 0.82` diberi *soft feathering*, sisanya dibuat transparan (`alpha = 0`).

---

## 3. Pipeline Rendering & Animasi ([sticker_renderer.dart](../lib/services/sticker_renderer.dart))

### Urutan Komposisi Layer (`renderDocumentFrame`)
1. **Base Subject Layer (`_renderBaseSubjectLayer`)**:
   - Menerapkan `clipPath` sesuai `CropShape` (kecuali `square`).
   - Membuka `saveLayer` dan menggambar base image yang di-fit ke kotak aman **464 × 464** di tengah kanvas 512×512 (menyisakan margin 24px agar silhouette outline tidak terpotong tepi).
   - Menerapkan seluruh `eraserStrokes` berurutan (`dstOut` untuk hapus, `srcIn` dengan `originalUncutImage` untuk pulihkan).
2. **Komposisi Final 512×512**:
   - Menerapkan transformasi animasi deterministik dari `computeMotionTransform(doc.motionPreset, motionPhase)` di titik pusat `(256, 256)`.
   - Menggambar `drawSilhouetteOutline` (jika `outlineWidth > 0.5`).
   - Menggambar subjek hasil cutout, coretan `brushStrokes`, `emojiLayers`, dan `textLayers` (mengikuti `motion.textOpacity`, khusus preset `blinkText`).

### Strategi Ekspor Frame (`renderAllExportFrames`)
- **Sumber Multi-Frame (Video / GIF)**: Jika pengguna tidak mengubah kanvas sama sekali (tanpa crop bentuk, outline, coretan, teks, emoji, maupun `MotionPreset`), *fast-path* langsung menyalin frame sumber (`.jpg`/`.png`) tanpa re-render ulang; bila ada edit, merender setiap frame dari `sourceFramePaths` dengan `motionPhase = i / total`, mempertahankan `doc.sourceFrameDurationMs`. Pada preview interaktif `EditorScreen`, klip `> 60` frame disubsample maks 60 frame (`previewStride`) agar memori GPU hemat sementara seluruh frame asli (`8–200`) tetap dipertahankan saat ekspor.
- **Foto Statis (`MotionPreset.none`)**: Merender 1 PNG (`exp_000.png`, durasi nominal `120ms`).
- **Foto Statis + `MotionPreset`**: Merender **12 frame PNG** (`motionPhase = i / 12`) dengan `frameDurationMs = 90` (~1,08 detik per loop).

### Perbedaan Minor Preview vs Export
- **Outline**: Preview di `StickerCanvasView` menggambar siluet pada **12 arah** (1 ring) agar ringan secara real-time, sedangkan ekspor di `StickerRenderer.drawSilhouetteOutline` menggunakan **16 arah** (dan **2 ring** di `0.5 * width` dan `width` ketika `outlineWidth > 10`) agar hasil akhir lebih mulus.
- **Restore Stroke pada Multi-Frame**: Pada `renderAllExportFrames` cabang `isMultiFrameSource`, parameter `originalUncutImage` tidak diteruskan ke `renderDocumentFrame`, sehingga stroke bertipe `isRestore = true` hanya berpengaruh pada mode foto tunggal saat ekspor.

---

## 4. Pipeline Audio, Video, dan GIF

- **Audio ([audio_service.dart](../lib/services/audio_service.dart) & [audio_trim_sheet.dart](../lib/widgets/audio_trim_sheet.dart))**:
  - **Rekam**: Meminta izin `Permission.microphone`, merekam format **AAC-LC** (`96 kbps`, `44100 Hz`) ke `<filesDir>/audio/rec_<ts>.m4a` (otomatis stop di **15 detik**).
  - **Pilih File Audio / Ekstrak Audio dari Video (`pickAudioFileRaw`, `pickVideoAndExtractAudio`)**: Mengambil durasi penuh asli via `getAudioDurationMs`, mengekstrak audio video (maks 60 detik awal), lalu membuka `AudioTrimSheet` (`1–10 detik`) dengan waveform dari `extractAudioWaveform` dan memotongnya ke format **Ogg/Opus 48 kHz mono** (API 29+) atau fallback `.m4a` AAC-LC via `trimAudioForSticker`.
  - **Play Range & Sync**: `playRange(path, startMs, endMs)` + `onPositionChanged` menggerakkan playhead waveform secara real-time.
- **Archive `.wastickers` Extended ([sticker_archive_service.dart](../lib/services/sticker_archive_service.dart))**:
  - Memeriksa header RIFF WebP (`VP8X`, `ANIM`/`ANMF`, `VP8 `, `VP8L`, dan `EXIF` tag `0x5741`), mengekspor pack berisi audio & manifest StikerKu ke `.wastickers`, dan menormalisasi/memisah arsip impor campuran atau `> 30` stiker.
- **GIF Import (`StickerRenderer.decodeGifToFrames`)**:
  - Menggunakan `Isolate.run(...)` dan `img.GifDecoder` untuk memecah frame GIF di background tanpa memblokir UI, melakukan sampling maksimal **24 frame** (`stride = ceil(frames / 24)`), crop tengah menjadi `512×512` PNG ke temp dir, dan menghitung `frameDurationMs` rata-rata (`60..400 ms`).
- **Video Import ([video_trim_screen.dart](../lib/screens/video_trim_screen.dart) & [capcut_video_timeline.dart](../lib/widgets/capcut_video_timeline.dart))**:
  - Memutar video sumber via `video_player` dengan auto-loop ketat di dalam `[start .. end]` (`0.4–10.0` detik), dilengkapi **CapCut-style Timeline** (filmstrip thumbnail dari `extractVideoTimelineThumbnails`, handle kiri/kanan, geser blok pilihan tengah, dan playhead putih sinkron), pemilih FPS (**Auto / 10 / 12 / 15 / 20 FPS** hingga 200 frame), toggle rasio **Penuh 1:1** (`crop`) vs **Fit Utuh** (`contain`), serta toggle **Mode HD Sound Sticker (≤ 950 KB)** sebelum ekstraksi frame PTS-akurat (`MediaCodec`) + `extractAudioFromVideo`.
