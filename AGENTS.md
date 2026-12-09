---
description: Panduan arsitektur, kontrak Flutter-Kotlin/WhatsApp, dan protokol living documentation untuk projek StikerKu.
---

# StikerKu — Workspace Agent Guide

**StikerKu** (`com.stikerku.stikerku`) adalah aplikasi pembuat stiker WhatsApp berbasis **Flutter** (`Dart ^3.14.0`) + **Native Android (Kotlin)** yang mendukung stiker `No Audio`, `With Audio` (hybrid MP4), `Bergerak` (Animated WebP), dan `Bergerak + Audio`.

## Peta Pengetahuan Projek

Seluruh pengetahuan projek tersimpan terpusat di `docs/` dan terindeks secara struktural di `graphify-out/`:
- **Relasi kode, call graph, & struktur modul**: Periksa `graphify-out/GRAPH_REPORT.md` atau jalankan `/graphify query "<pertanyaan>"` lebih dulu.
- **Sumber kebenaran pengetahuan projek (`docs/`)**:
  - `docs/README.md` — Indeks, peta direktori, & aturan dokumentasi
  - `docs/architecture.md` — Alur layar, state (`EditorDocument`), model data, & penyimpanan `packs.json`
  - `docs/editor-and-media-pipeline.md` — Koordinat `512×512`, 8 tool editor, ML Kit / Magic Wand, renderer, & audio/video/GIF
  - `docs/native-android-and-whatsapp.md` — Kontrak `MethodChannel`, `StickerContentProvider`, `WebpEncoder`, `VideoMediaHelper`, & aturan WA
  - `docs/development-and-testing.md` — Toolchain, setup Windows, izin Android, & panduan testing
  - `docs/bugs-and-lessons.md` — Log bug/kesalahan non-trivial beserta solusi dan aturan pencegahannya

## Invariants & Aturan Wajib

1. **UI Package**: Seluruh file Flutter UI wajib mengimpor `package:material_ui/material_ui.dart` (bukan `package:flutter/material.dart`).
2. **Koordinat Kanvas**: Semua stroke & layer (`BrushStroke`, `EraserStroke`, `TextLayer`, `EmojiLayer`) menggunakan ruang koordinat ternormalisasi `0.0..512.0` (`StickerRenderer.canvasSize = 512.0`).
3. **Kontrak Storage ↔ ContentProvider**:
   - Root pack Android berada di `filesDir/sticker_packs/` dengan indeks `packs.json` (`{"sticker_packs": [...]}`).
   - Schema JSON `StickerPack.toJson()` (`identifier`, `name`, `publisher`, `tray_image_file`, `image_data_version`, `avoid_cache`, `animated_sticker_pack`, `stickers`) harus sinkron dengan `StickerContentProvider.kt`.
   - Setiap perubahan isi pack wajib menaikkan `image_data_version` (`upsertPack` / `deleteStickerFromPack`).
4. **Kontrak `MethodChannel` (`com.stikerku.stikerku/native`)**:
   - Jaga kesamaan nama method, argumen, dan error code antara `lib/services/native_bridge_service.dart` dan `MainActivity.kt`.
5. **Aturan WhatsApp Sticker & Media**:
   - Pack wajib berisi **3–30 stiker** (`StickerPack.minWhatsAppStickers = 3`, `maxWhatsAppStickers = 30`), dan **tidak boleh mencampur** stiker statis dengan stiker bergerak dalam satu pack.
   - `WebpEncoder.kt`: Static WebP 512×512 `<= 98 KB`, Animated WebP 512×512 `<= 485 KB`, Tray icon PNG `96×96`.
   - *Auto Cutout AI* & *Magic Wand* hanya aktif untuk sumber foto tunggal (non-multi-frame).
6. **Build & Environment**:
   - Cek `android/local.properties` (jangan biarkan path Linux `/opt/...` saat build di Windows).
   - `buildTypes.release` di `android/app/build.gradle.kts` masih memakai debug signing config — wajib diganti sebelum rilis produksi.

## Protokol Living Documentation, Bug Log, & Pruning (Wajib)

Ikuti siklus berikut pada setiap task perubahan kode:
1. **Baca sebelum ubah**: Periksa `docs/bugs-and-lessons.md` dan dokumen `docs/` terkait sebelum menyentuh area sensitif (integrasi Flutter↔Kotlin, WhatsApp Provider, WebP/MP4 encoder, atau renderer).
2. **Update hal baru**: Di akhir setiap task perubahan kode, perbarui file `docs/` terkait jika ada fitur, screen, service, kontrak `MethodChannel`, skema JSON, atau konfigurasi baru.
3. **Catat bug & kesalahan non-trivial**: Setiap menemukan atau memperbaiki bug/kesalahan non-trivial (logika, integrasi Flutter↔Kotlin/WA, media/rendering, build/env, atau kesalahan yang berpotensi berulang — bukan typo sintaks sepele), tambahkan entri baru di `docs/bugs-and-lessons.md` dengan format `Gejala → Akar Masalah → Solusi → Aturan Pencegahan`.
4. **Prune dokumentasi usang**: Langsung hapus atau pangkas bagian/file di `docs/` yang sudah tidak relevan ketika fitur, file, atau workaround dihapus/berubah.
5. **Sinkronisasi Graphify**: Jalankan `flutter test` untuk memverifikasi kode, lalu jalankan `/graphify . --update` bila ada file ditambah/dihapus, simbol utama berubah, atau `docs/` diperbarui.
