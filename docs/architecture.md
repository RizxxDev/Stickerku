# Arsitektur Aplikasi StikerKu

Dokumen ini menjelaskan alur navigasi antar-layar, pembagian layer kode, manajemen state, model data, dan skema penyimpanan lokal StikerKu.

---

## 1. Alur Layar (User Flow)

```mermaid
flowchart TD
    Splash["OpeningSplashScreen (2200ms)"] -->|fade 420ms| Home["HomeScreen (Daftar Pack & Filter)"]
    Home -->|Tap Card Pack| Detail["PackDetailScreen (Grid Stiker & Export)"]
    Home -->|FAB + Buat Stiker| Sheet["MediaSourceSheet (4 Sumber)"]
    Detail -->|Tombol Tambah| Sheet

    Sheet -->|Foto Galeri / Kamera| Editor["EditorScreen (Kanvas 512x512 & 8 Tool)"]
    Sheet -->|File GIF| GifDecode["StickerRenderer.decodeGifToFrames (max 24 frame)"]
    GifDecode --> Editor
    Sheet -->|Video| Trim["VideoTrimScreen (Timeline CapCut <= 10dtk & Audio)"]
    Trim -->|MediaCodec PTS + frameDurationMs aktual| Editor

    Editor -->|Tombol Lanjut| Finalize["FinalizeStickerScreen (Nama, Author, Pack, Emoji)"]
    Finalize -->|Simpan & Encode WebP + EXIF WA| Saved["Simpan ke packs.json + WebP + Tray PNG"]
    Saved -->|Add to WA| WA["WhatsApp ENABLE_STICKER_PACK"]
    Saved -->|Jembatan Sound Sticker| Gallery["Movies/StikerKu → Buat Sound Sticker Asli WA"]
    Home <-->|Export / Import .wastickers & Intent| Archive["StickerArchiveService (ZIP Extended + Audio)"]
```

### Ringkasan Peran Layar

| Layar | File | Tanggung Jawab Utama |
| :--- | :--- | :--- |
| `OpeningSplashScreen` | [opening_splash_screen.dart](../lib/screens/opening_splash_screen.dart) | Animasi intro logo peel (`1150ms` entry + `1600ms` pulse) selama `2200ms` dengan dukungan *reduced motion*, lalu transisi ke `HomeScreen`. |
| `HomeScreen` | [home_screen.dart](../lib/screens/home_screen.dart) | AppBar ringkas (chip status WA `home_wa_link_btn`, toggle tema `home_theme_toggle_btn`, menu titik tiga `home_more_menu_btn` untuk Import & `ChangelogScreen`), *Studio Action Bar* (`Foto`/`Kamera`/`Video`/`GIF`), pencarian, filter chip, `StudioSkeletonList` saat loading, kartu Pack dengan `WaReadinessBar`, dan FAB `+ Buat Stiker`. |
| `ChangelogScreen` | [changelog_screen.dart](../lib/screens/changelog_screen.dart) | Menampilkan catatan rilis per versi ([changelog_entry.dart](../lib/models/changelog_entry.dart), `v1.2.0`) lengkap dengan badge, filter kategori (**Baru**, **Perbaikan**, **Peningkatan**), dan tombol **Cek Update** manual ke GitHub Releases. |
| `PackDetailScreen` | [pack_detail_screen.dart](../lib/screens/pack_detail_screen.dart) | Summary pack + progress bar `x/3` WA, grid 2 kolom isi pack, modal preview sinkron (animasi + audio), jembatan **Buat Sound Sticker Asli di WA**, Export/Import pack & stiker tunggal, hapus stiker/pack, dan *Add Pack ke WhatsApp*. |
| `VideoTrimScreen` | [video_trim_screen.dart](../lib/screens/video_trim_screen.dart) | Preview 1:1 (toggle **Penuh 1:1** / **Fit Utuh**), Play/Pause & auto-loop ketat `[start..end]`, [CapCutVideoTimeline](../lib/widgets/capcut_video_timeline.dart) (`0.4–10.0` detik) dengan filmstrip thumbnail, pemilih FPS (**Auto / 10 / 12 / 15 / 20 FPS** hingga 200 frame), toggle audio & **Mode HD Sound Sticker (≤ 950 KB)**, serta ekstraksi PTS-accurate + `.m4a`. |
| `EditorScreen` | [editor_screen.dart](../lib/screens/editor_screen.dart) | Editor interaktif 8 tool (scroll-fade hint), Audio Studio (*Rekam*, *File Audio*, *Dari Video*, `AudioTrimSheet`, preview sinkron), undo/redo stack (`EditorDocument` + slider outline `onChangeEnd`), `PopScope` konfirmasi keluar, *Dark Studio Well*, quick-action bar layer, dan *center snap guides*. |
| `FinalizeStickerScreen` | [finalize_sticker_screen.dart](../lib/screens/finalize_sticker_screen.dart) | Judul `Simpan & Publikasikan`, step indicator 3 tahap (`Edit → Detail & Pack → Kirim WA`), form detail (`StudioSectionHeader`) & 1–3 tag emoji, toggle **Mode HD Sound Sticker (`≤ 950 KB`)**, encoding WebP + EXIF WhatsApp (`0x5741` + `sound-sha256`), **Kirim Sound Sticker Asli WA (Di HP)**, serta Export Pack `.wastickers`. |

---

## 2. Layer Arsitektur, Design System & Konvensi UI

- **UI Toolkit**: Seluruh file UI Flutter mengimpor `package:material_ui/material_ui.dart` (`material_ui: ^1.1.0`), **bukan** `package:flutter/material.dart`.
- **Design System & Tipografi**: Spesifikasi sistem desain disimpan di [design-system/stikerku/MASTER.md](../design-system/stikerku/MASTER.md) dan `tokens.json`. Font **Cabinet Grotesk** (Display/Heading) dan **Plus Jakarta Sans** (Body/UI) di-bundle offline di `assets/fonts/` (`pubspec.yaml`), dengan ukuran teks minimum `12px` dan target sentuh `>= 48dp`.
- **Theme (3-Layer Design System), Primitif UI, & Transisi**: Arsitektur 3-layer di [app_theme.dart](../lib/theme/app_theme.dart) terdiri dari `AppPrimitives` (Layer 1 skala hex mentah), `StikerKuTokens` (Layer 2 semantic dark/light lengkap dengan `surfaceInteractive`, `borderActive`, `textMuted`, `scrimOverlay`), dan Component State Specs berbasis `WidgetStateProperty` (Layer 3). Komponen kartu/interaksi terpusat di [stiker_ui.dart](../lib/widgets/stiker_ui.dart) (`StudioPressable`, `StudioSurfaceCard`, `StudioSectionHeader`, `StudioSkeletonList`, `StudioProcessingOverlay`, `StudioDockTile`, `TintedIconWell`, `StatusPill`, `SheetScaffoldHeader`, `WaReadinessBar`), sementara `ThemeController` ([theme_service.dart](../lib/services/theme_service.dart)) mengelola tema persisten dan kanvas editor mempertahankan *Dark Studio Well* (`#0D141B`).
- **State Management**: Menggunakan `StatefulWidget` lokal dengan pola **immutable snapshot** pada `EditorDocument`. Setiap commit di `EditorScreen` disimpan ke `_undoStack` (maksimum 30 entri) dan membersihkan `_redoStack`. Interaksi drag/pinch/rotate dan geser slider outline mengupdate state preview terlebih dulu, lalu melakukan commit ke undo stack saat gesture selesai (`onDocumentCommitted` / `onOutlineWidthChangeEnd`). Alur balik multi-layar memakai `EditorFlowResult` untuk menandai status simpan dan opsi langsung membuat stiker lanjutan ke pack yang sama.

---

## 3. Model Data

### Enum & Konfigurasi ([sticker_type.dart](../lib/models/sticker_type.dart))
- `StickerType`: `noAudio`, `withAudio`, `animated`, `animatedWithAudio` — diturunkan otomatis via `StickerType.fromFlags(isAnimated:, hasAudio:)`.
- `MotionPreset`: `none` (Diam), `bounce` (Memantul), `shake` (Goyang), `pulse` (Detak), `wiggle` (Miring), `blinkText` (Teks Kedip).
- `CropShape`: `square` (Kotak 1:1), `rounded` (Sudut Bulat), `circle` (Lingkaran), `heart` (Hati), `star` (Bintang).
- `EditorTool`: `crop`, `cutout`, `outline`, `brush`, `text`, `emoji`, `motion`, `audio`.
- `HomeFilter`: `all`, `noAudio`, `withAudio`, `animated`.

### Dokumen Editor ([editor_layer.dart](../lib/models/editor_layer.dart))
- `EditorDocument`: Snapshot immutable berisi:
  - `sourceFramePaths` (1 path untuk foto, >1 path untuk Video/GIF) & `sourceFrameDurationMs` (default `110`).
  - Transform dasar: `imageOffset`, `imageScale`, `imageRotation`, `cropShape`.
  - Cutout & kuas: `cutoutPngBytes` (opsional PNG alpha untuk foto statis), `eraserStrokes`, `outlineWidth`, `outlineColor`, `brushStrokes`.
  - Overlay: `textLayers` (`TextLayer`), `emojiLayers` (`EmojiLayer`).
  - Efek & suara: `motionPreset`, `audioPath`, `audioDurationMs`, `audioTitle`, `highQualitySoundSticker`.
- `isAnimated`: bernilai `true` jika `sourceFramePaths.length > 1` **atau** `motionPreset != MotionPreset.none`.

### Pack & Item Persisten ([sticker_pack.dart](../lib/models/sticker_pack.dart), [sticker_item.dart](../lib/models/sticker_item.dart))
- `StickerPack`:
  - Konstanta WhatsApp: `minWhatsAppStickers = 3`, `maxWhatsAppStickers = 30`.
  - `createSafeIdentifier(seedName)`: menormalisasi nama menjadi `[a-z0-9_]` (maks 18 karakter) + timestamp epoch agar valid bagi WhatsApp.
  - `toJson()` menghasilkan schema persis seperti yang dibaca oleh Kotlin `StickerContentProvider` (`identifier`, `name`, `publisher`, `tray_image_file`, `image_data_version`, `avoid_cache`, `animated_sticker_pack`, `stickers`, plus field tautan publisher kosong).
- `StickerItem`: menyimpan `id`, `name`, `imageFile` (`stk_<ts>.webp`), `emojis`, `type`, `audioPath`, `audioDurationMs`, `previewPngPath`, `renderedFramePaths`, `frameDurationMs`, `isPlaceholder`, `createdAtMs`.

---

## 4. Penyimpanan Lokal ([storage_service.dart](../lib/services/storage_service.dart))

`StorageService` mendukung injeksi `overrideRootDir` untuk pengujian terisolasi. Di Android produksi, direktori root diambil dari `MethodChannel` (`getStickerPacksDir` → `context.filesDir/sticker_packs`), dengan fallback ke `getApplicationDocumentsDirectory()/sticker_packs`.

```text
<app filesDir>/
├── sticker_packs/
│   ├── packs.json                         # Indeks seluruh pack {"sticker_packs": [...]}
│   └── <packIdentifier>/
│       ├── tray.png                       # Ikon tray pack 96x96 PNG
│       ├── stk_<ts>.webp                  # File WebP final yang disajikan ke WhatsApp
│       ├── stk_<ts>_f0..N.png             # Frame PNG 512x512 persisten
│       ├── stk_<ts>_audio.<ext>           # File audio persisten .ogg (Opus 48kHz) / .m4a
│       └── ph_<ts>.webp                   # Stiker placeholder sementara (jika pakai isi cepat <3)
├── exports/                               # Arsip pack .wastickers extended
└── audio/                                 # Rekaman suara (rec_*.m4a), audio trim (.ogg/.m4a), & ekstrak video
```

- **Export/Import Engine ([sticker_archive_service.dart](../lib/services/sticker_archive_service.dart))**: Mengemas & membongkar paket `.wastickers` extended (`title.txt`, `author.txt`, `tray.png`, `*.webp`, `stikerku_manifest.json`, `audio/*`), memvalidasi chunk RIFF WebP & EXIF `0x5741`, serta melakukan auto-normalize (512×512 WebP) dan auto-split (campuran statis/bergerak atau >30 stiker) melalui `ImportPreviewSheet`.
- **Preferensi**: `SharedPreferences` menyimpan key `stikerku_last_author` agar input *Author By* terisi otomatis pada pembuatan stiker berikutnya.
- **Cache Invalidation WhatsApp**: `upsertPack()` dan `deleteStickerFromPack()` otomatis menaikkan `imageDataVersion` (`+1`) setiap pack disimpan atau dimodifikasi.
- **Update Checker, Offline Guard, & Cache Hygiene**: [AppUpdateService](../lib/services/app_update_service.dart) mengecek GitHub Releases (`RizxxDev/Stickerku`) tanpa dependency tambahan via `dart:io HttpClient` dan menampilkannya bersama dialog offline terpusat di [app_alerts.dart](../lib/widgets/app_alerts.dart); `StorageService.cleanupStaleTempCache()` memangkas cache sementara (`vid_thumbs_*`, `vid_frames_*`, `gif_frames_*`, `seg_in_*`, `wa_audio_cache`, dll.) yang berusia >24 jam saat startup, sementara thumbnail daftar memakai `cacheWidth` terbatas (`164`/`320` px) agar RAM rendah.
- **Placeholder Otomatis**: `fillPlaceholdersForWhatsApp()` membuat stiker badge sementara (statis 1 frame atau bergerak 6 frame pada `130ms`) hingga jumlah stiker pack mencapai minimal 3.
