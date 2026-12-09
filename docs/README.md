# Dokumentasi StikerKu

**StikerKu** (`com.stikerku.stikerku`, versi `1.0.0+1`) adalah aplikasi pembuat stiker WhatsApp berbasis **Flutter** dan **Native Android (Kotlin)** yang mendukung stiker **No Audio**, **With Audio** (hybrid MP4), **Bergerak** (Animated WebP), dan **Bergerak + Audio**.

Folder `docs/` adalah **single source of truth** seluruh pengetahuan projek StikerKu.

---

## Ringkasan Fitur Utama

- **4 Sumber Media**: Foto Galeri, Kamera, Video (CapCut-style timeline hingga **10 detik**, PTS-accurate `MediaCodec` decode + ekstraksi audio opsional + toggle Penuh 1:1 / Fit Utuh & Mode HD), dan file GIF animasi.
- **Editor Kanvas 512×512**: 8 tool lengkap (`Crop`, `Hapus BG`, `Outline`, `Kuas`, `Teks`, `Emoji`, `Gerak`, `Audio`) dengan Undo/Redo hingga 30 langkah.
- **Hapus Background Offline**: *Auto Cutout AI* menggunakan Google ML Kit Selfie Segmentation dan *Magic Wand* berbasis BFS color flood-fill, plus *Hapus Manual* & *Pulihkan*.
- **Integrasi All-in-One WhatsApp (1 APK)**: `StickerContentProvider` (`com.whatsapp.sticker.READ`) + encoder `WebpEncoder` binary-search quality (`≤ 99 KB` statis, `≤ 495 KB` pack WA, atau **Mode HD `≤ 950 KB`**) + library Go `wa_bridge.aar` (`whatsmeow` + `modernc.org/sqlite`, pairing kode 8-digit langsung di HP) untuk mengirim Sound Sticker (`audioStickerMessage` Field `134`) tanpa perlu PC.

---

## Peta Struktur Direktori

```text
App Maker Sticker/
├── AGENTS.md                              # Aturan agent workspace, invariants, & protokol living docs
├── README.md                              # Ringkasan singkat projek & tautan cepat ke docs/
├── design-system/stikerku/                # Design system ui-ux-pro-max (MASTER.md, tokens.json, preview.html)
├── assets/fonts/                          # Font Fontshare offline (CabinetGrotesk & PlusJakartaSans)
├── lib/
│   ├── main.dart                          # Entry point & ThemeController (Dark Studio + Light Mode)
│   ├── models/                            # StickerType, MotionPreset, CropShape, EditorDocument, EditorFlowResult, StickerPack, StickerItem
│   ├── screens/                           # 6 layar utama (Splash, Home, PackDetail, VideoTrim, Editor, Finalize)
│   ├── services/                          # AudioService, NativeBridgeService, SegmentationService, StickerRenderer, StorageService, ThemeController
│   ├── theme/                             # AppTheme, StikerKuTokens, AppSpacing, AppRadius, AppMotion
│   └── widgets/                           # StickerCanvasView, EditorToolPanel, MediaSourceSheet, WhatsAppExportHelper, CheckerboardPainter
├── wa_bridge_go/                          # Modul Go (whatsmeow + modernc.org/sqlite) penghasil wa_bridge.aar
├── android/app/libs/wa_bridge.aar         # Library Android All-in-One WA Multi-Device (pairing kode + AudioSticker)
├── android/app/src/main/
│   ├── AndroidManifest.xml                # Permissions, StickerContentProvider, FileProvider, WhatsApp <queries>
│   ├── res/xml/file_paths.xml             # Path FileProvider (sticker_packs, exports, audio, cache)
│   └── kotlin/com/stikerku/stikerku/      # MainActivity, StickerContentProvider, VideoMediaHelper, WebpEncoder
├── test/
│   └── widget_test.dart                   # Unit test model/storage/segmentation/motion & widget flow tests
├── docs/                                  # Pusat pengetahuan projek (folder ini)
└── graphify-out/                          # Knowledge graph otomatis (graph.html, GRAPH_REPORT.md, graph.json)
```

---

## Indeks Dokumentasi

| Dokumen | Cakupan Utama |
| :--- | :--- |
| [architecture.md](./architecture.md) | Alur layar end-to-end, pembagian layer, manajemen state (`EditorDocument`), model data, dan skema penyimpanan `packs.json`. |
| [editor-and-media-pipeline.md](./editor-and-media-pipeline.md) | Sistem koordinat `512×512`, 8 tool editor, ML Kit & Magic Wand, rendering frame & motion preset, serta pipeline audio/video/GIF. |
| [native-android-and-whatsapp.md](./native-android-and-whatsapp.md) | Kontrak `MethodChannel`, `StickerContentProvider`, spesifikasi RIFF Animated WebP & MP4 muxer, serta aturan integrasi WhatsApp. |
| [development-and-testing.md](./development-and-testing.md) | Prasyarat toolchain, setup `local.properties` di Windows, daftar izin Android, dan panduan `flutter test`. |
| [bugs-and-lessons.md](./bugs-and-lessons.md) | Catatan bug/kesalahan non-trivial, akar masalah, solusi, dan aturan pencegahan agar kesalahan tidak terulang. |

---

## Siklus Hidup Dokumentasi (Update • Bug Log • Pruning)

1. **Perbarui Hal Baru**: Setiap perubahan fitur, alur layar, kontrak `MethodChannel`, skema JSON, atau konfigurasi build wajib langsung dicatat di dokumen `docs/` terkait.
2. **Catat Bug & Kesalahan**: Setiap bug atau kesalahan non-trivial wajib dicatat di [bugs-and-lessons.md](./bugs-and-lessons.md) dengan format `Gejala → Akar Masalah → Solusi → Aturan Pencegahan`.
3. **Pangkas Bagian Usang (Pruning)**: Hapus bagian atau file dokumentasi yang sudah tidak dipakai atau digantikan oleh implementasi baru agar tidak ada informasi basi.
4. **Navigasi `docs/` vs `graphify-out/`**:
   - Gunakan `docs/` untuk memahami aturan bisnis, kontrak Dart ↔ Kotlin, alur UX, dan log bug.
   - Gunakan [GRAPH_REPORT.md](../graphify-out/GRAPH_REPORT.md) / [graph.html](../graphify-out/graph.html) / `/graphify query` untuk menelusuri relasi file, call graph, dan komunitas modul secara struktural.
