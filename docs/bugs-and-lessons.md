# Log Bug, Kesalahan & Aturan Pencegahan — StikerKu

Dokumen ini mencatat bug, kesalahan implementasi, dan kendala lingkungan **non-trivial** yang ditemukan selama pengembangan StikerKu agar kesalahan serupa tidak terulang.

## Kapan Harus Mencatat di Sini
- **Catat**: Bug logika, mismatch kontrak `MethodChannel` / `packs.json` / `StickerContentProvider`, error encoder WebP/MP4/media, kegagalan aturan WhatsApp Sticker, masalah build/SDK/environment, atau kesalahan berulang.
- **Jangan catat**: Typo sintaks sepele atau error sementara yang langsung terdeteksi linter sebelum selesai ditulis.
- **Pruning**: Jika sebuah isu *Open* sudah diperbaiki tuntas, ubah statusnya menjadi `Fixed` beserta solusinya; hapus entri hanya jika seluruh fitur/subsistem terkait sudah dihapus total dari kode.

## Template Entri Baru

```markdown
### BUG-XXX — [Judul Singkat Masalah]
- **Tanggal**: YYYY-MM-DD
- **Status**: Open | Workaround | Fixed
- **Area / File**: `path/ke/file` (`NamaSimbol`)
- **Gejala**: Apa yang terlihat atau error yang muncul.
- **Akar Masalah**: Penyebab teknis sebenarnya.
- **Solusi / Status Saat Ini**: Bagaimana diperbaiki atau kondisi kode saat ini.
- **Aturan Pencegahan**: Aturan konkret agar tidak terulang di sesi berikutnya.
```

---

## Catatan Bug & Kesalahan Terdaftar

### BUG-001 — `android/local.properties` Masih Memakai Path Linux Devbox
- **Tanggal**: 2026-12-08 (Diperbarui: 2026-12-09)
- **Status**: Fixed (Environment Windows Terpasang)
- **Area / File**: [android/local.properties](../android/local.properties)
- **Gejala**: Build Android di Windows gagal menemukan Flutter SDK / Android SDK, dan `flutter` CLI belum tersedia di `PATH`.
- **Akar Masalah**: Source zip berasal dari lingkungan devbox Linux sehingga berisi `flutter.sdk=/opt/flutter` dan `sdk.dir=/opt/android-sdk`.
- **Solusi / Status Saat Ini**: Flutter `3.50.2` (Dart `3.14.2`) telah dipasang di `D:\App\flutter` (dengan `PUB_CACHE=D:\App\pub-cache` dan `ANDROID_HOME=C:\Users\RIZIQ\AppData\Local\Android\Sdk` di User environment variables agar drive `C:` tetap lega), serta `android/local.properties` sudah diarahkan ke SDK Windows lokal.
- **Aturan Pencegahan**: Saat memindahkan workspace lintas OS, selalu cek `android/local.properties` dan arahkan `PUB_CACHE` ke drive berkapasitas besar sebelum mengeksekusi Gradle/Flutter build.

### BUG-002 — Risiko Salah Impor `package:flutter/material.dart`
- **Tanggal**: 2026-12-08
- **Status**: Workaround (Konvensi Aktif)
- **Area / File**: Seluruh file UI di `lib/` & `test/widget_test.dart`
- **Gejala**: Ketidakkonsistenan tipe widget/theme atau lint bila mencampur `flutter/material.dart` dan `material_ui/material_ui.dart`.
- **Akar Masalah**: Proyek ini memakai `material_ui: ^1.1.0` di `pubspec.yaml` dan seluruh file UI mengimpor `package:material_ui/material_ui.dart`.
- **Solusi / Status Saat Ini**: Pertahankan impor `package:material_ui/material_ui.dart` secara konsisten di semua file UI baru maupun perubahan.
- **Aturan Pencegahan**: Jangan menambahkan `import 'package:flutter/material.dart'` di file UI StikerKu kecuali benar-benar bermigrasi penuh dan memperbarui seluruh file.

### BUG-003 — Build Release Android Masih Menggunakan Debug Signing Config
- **Tanggal**: 2026-12-08
- **Status**: Open (Pre-Release Blocker)
- **Area / File**: [android/app/build.gradle.kts](../android/app/build.gradle.kts) (`buildTypes.release`)
- **Gejala**: APK/AAB release tertanda-tangani dengan debug key sehingga akan ditolak oleh Play Store dan berisiko konflik signature WhatsApp bila di-update.
- **Akar Masalah**: `buildTypes.release` masih diset `signingConfig = signingConfigs.getByName("debug")`.
- **Solusi / Status Saat Ini**: Belum dikonfigurasi keystore release; wajib disiapkan saat menuju distribusi produksi.
- **Aturan Pencegahan**: Jangan merilis build produksi sebelum mengganti `signingConfig` release dengan keystore resmi.

### BUG-004 — Manual Restore Stroke (`isRestore = true`) Tidak Aktif Saat Ekspor Multi-Frame
- **Tanggal**: 2026-12-08
- **Status**: Open (Known Limitation)
- **Area / File**: [lib/services/sticker_renderer.dart](../lib/services/sticker_renderer.dart) (`renderAllExportFrames`)
- **Gejala**: Coretan mode *Pulihkan* (`EraserStroke(isRestore: true)`) terlihat saat preview di kanvas (karena `EditorScreen` mengirim `originalUncutImage`), namun tidak memulihkan piksel pada hasil ekspor sumber multi-frame (Video/GIF).
- **Akar Masalah**: Pada cabang `doc.isMultiFrameSource` di `renderAllExportFrames`, pemanggilan `renderDocumentFrame(...)` tidak meneruskan parameter `originalUncutImage` (berbeda dengan cabang single-image).
- **Solusi / Status Saat Ini**: Belum diperbaiki; untuk multi-frame, `uiImg` adalah frame sumber yang belum dipotong ML Kit/Magic Wand sehingga hanya stroke hapus (`dstOut`) yang relevan kecuali diperlukan restore bertahap.
- **Aturan Pencegahan**: Setiap menyentuh `StickerRenderer` atau `StickerCanvasView`, pastikan perilaku preview dan ekspor tetap simetris untuk mode single-frame maupun multi-frame.

### BUG-005 — Slider Ketebalan Outline Tidak Masuk Undo Stack & Beda Jumlah Ring Preview vs Export
- **Tanggal**: 2026-12-08 (Diperbarui: 2026-12-09)
- **Status**: Fixed (Undo Slider) / Workaround (Ring Preview 12 vs Export 16 arah)
- **Area / File**: [lib/screens/editor_screen.dart](../lib/screens/editor_screen.dart) (`_handleOutlineWidthChanged`, `_handleOutlineWidthChangeEnd`), [lib/widgets/editor_tool_panels.dart](../lib/widgets/editor_tool_panels.dart), [lib/widgets/sticker_canvas_view.dart](../lib/widgets/sticker_canvas_view.dart), [lib/services/sticker_renderer.dart](../lib/services/sticker_renderer.dart) (`drawSilhouetteOutline`)
- **Gejala**: Sebelumnya mengubah ketebalan outline tidak bisa di-Undo (sedangkan warna outline masuk Undo), dan tepi outline tebal (`> 10px`) tampak sedikit lebih halus pada hasil ekspor dibanding preview live.
- **Akar Masalah**: `onOutlineWidthChanged` hanya memanggil `setState` langsung tanpa `onChangeEnd`; preview menggambar 12 arah (1 ring) untuk performa 60fps, sedangkan ekspor memakai 16 arah dan 2 ring bila `outlineWidth > 10`.
- **Solusi / Status Saat Ini**: **Undo slider sudah diperbaiki (`Fixed`)**: `_outlineDragStartDoc` menyimpan state awal saat mulai geser (`onChanged`), lalu `_handleOutlineWidthChangeEnd` (`Slider.onChangeEnd`) mendorong snapshot awal tersebut ke `_undoStack`. Perbedaan 12 arah preview vs 16 arah ekspor tetap dipertahankan demi performa real-time.
- **Aturan Pencegahan**: Untuk kontrol slider yang memperbarui `EditorDocument`, pisahkan preview saat geser (`setState`) dan commit snapshot awal ke `_undoStack` saat gesture selesai (`onChangeEnd`).

### BUG-006 — File Frame & Audio Sisa (Orphan) Saat Hapus Satu Stiker
- **Tanggal**: 2026-12-08
- **Status**: Open
- **Area / File**: [lib/services/storage_service.dart](../lib/services/storage_service.dart) (`deleteStickerFromPack`)
- **Gejala**: Menghapus satu stiker dari pack hanya menghapus file `.webp`, sementara file frame persisten `stk_<id>_f*.png` dan salinan audio `stk_<id>_audio.*` masih tertinggal di folder pack.
- **Akar Masalah**: `deleteStickerFromPack` baru menghapus `File('${packDir.path}/${target.imageFile}')` (pembersihan total direktori hanya terjadi di `deletePack`).
- **Solusi / Status Saat Ini**: Masih meninggalkan file orphan sampai satu pack penuh dihapus.
- **Aturan Pencegahan**: Saat mengubah struktur aset per-stiker di `StickerItem`, pastikan fungsi hapus tunggal ikut membersihkan seluruh file turunannya (`renderedFramePaths`, `previewPngPath`, `audioPath`).

### BUG-007 — File Sementara `transcoded_*.m4a` Tertinggal Setelah Muxing MP4
- **Tanggal**: 2026-12-08
- **Status**: Open
- **Area / File**: [android/app/src/main/kotlin/com/stikerku/stikerku/VideoMediaHelper.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/VideoMediaHelper.kt) (`ensureAacM4a`)
- **Gejala**: Setiap berbagi klip MP4 dengan audio non-AAC, file `transcoded_<ts>.m4a` menumpuk di folder `exports/`.
- **Akar Masalah**: `ensureAacM4a` menulis file `.m4a` hasil transcode ke `File(outputPath).parentFile` (`exports/`), namun `createLoopingMp4WithAudio` tidak menghapus file sementara tersebut di blok `finally`.
- **Solusi / Status Saat Ini**: File sementara tetap ada setelah muxing selesai.
- **Aturan Pencegahan**: Setiap membuat file perantara di pipeline media native (`VideoMediaHelper`/`WebpEncoder`), catat path sementara dan hapus di blok `finally` bila berbeda dari `audioPath` asli.

### BUG-008 — `flutter pub get` & `flutter test` Gagal di Lingkungan Proxy Lokal (TLS `dartdev_aot` & WebSocket `NO_PROXY`)
- **Tanggal**: 2026-12-09
- **Status**: Fixed (Workaround Environment)
- **Area / File**: Toolchain Dart/Flutter (`D:\App\flutter`), environment proxy sandbox
- **Gejala**: `flutter pub get` gagal `Got TLS error trying to find package ... at https://pub.dev`, dan `flutter test` gagal `WebSocketException: Connection to 'http://127.0.0.1:...#' was not upgraded to websocket, HTTP status code: 403`.
- **Akar Masalah**: (1) `flutter.bat` dan `dart.exe` tidak meneruskan `--root-certs-file` ke `dartdev_aot.dart.snapshot` saat memakai sertifikat proxy (`$env:SSL_CERT_FILE`); (2) `HTTP_PROXY`/`HTTPS_PROXY` lokal mencegat trafik loopback `127.0.0.1` milik `flutter_tester.exe` bila `NO_PROXY` kosong.
- **Solusi / Status Saat Ini**: Gunakan `dartaotruntime.exe --root-certs-file="$env:SSL_CERT_FILE" ...dartdev_aot.dart.snapshot pub get` untuk mengisi `D:\App\pub-cache`, lalu set `NO_PROXY=127.0.0.1,localhost` saat menjalankan `flutter --no-version-check analyze --no-pub` dan `flutter --no-version-check test --no-pub`.
- **Aturan Pencegahan**: Jika bekerja di terminal ber-proxy lokal, selalu set `NO_PROXY=127.0.0.1,localhost` sebelum `flutter test` agar WebSocket test runner tidak diarahkan ke proxy.

### BUG-009 — Floating Quick-Action Bar Kanvas Tertunda/Kalah Arena Gesture `onDoubleTap`
- **Tanggal**: 2026-12-09
- **Status**: Fixed
- **Area / File**: [lib/widgets/sticker_canvas_view.dart](../lib/widgets/sticker_canvas_view.dart) (`StickerCanvasView.build`)
- **Gejala**: Tombol cepat **Edit / Duplikat / Hapus** pada `StickerCanvasView` tidak langsung terpicu saat ditekan (tertangkap oleh widget test `EditorScreen` ketika tombol `canvas_quick_delete` ditekan dan layer masih ada).
- **Akar Masalah**: Widget overlay `showQuickBar` diletakkan *di dalam* anak `GestureDetector` kanvas yang memiliki `onDoubleTap` dan `onScaleStart`, sehingga tap tombol bersaing dengan arena gesture kanvas (dan menunggu timeout double-tap `300ms`).
- **Solusi / Status Saat Ini**: Memindahkan `GestureDetector` ke dalam `Stack` agar hanya membungkus dua layer `CustomPaint` kanvas, sementara `showQuickBar` dan banner Magic Wand berada sebagai sibling di atasnya.
- **Aturan Pencegahan**: Jangan pernah membungkus tombol overlay (`InkWell`/`IconButton`) di dalam `GestureDetector` parent yang mendaftarkan `onDoubleTap` atau `onScaleStart`; pisahkan di layer `Stack` yang sejajar.

### BUG-010 — Build APK Gagal/Macet Akibat Path `.flutter-plugins-dependencies` Linux, Disk `C:` Penuh oleh NDK 28, & `-Xmx8G`
- **Tanggal**: 2026-12-09
- **Status**: Fixed
- **Area / File**: [android/local.properties](../android/local.properties), [android/gradle.properties](../android/gradle.properties), `.flutter-plugins-dependencies`
- **Gejala**: (1) Gradle gagal menemukan plugin `D:\home\antigravity\.pub-cache\...`; (2) AGP gagal memasang `ndk;28.2.13676358` dengan `IOException: There is not enough space on the disk` di drive `C:`; (3) Daemon Gradle bersetelan `-Xmx8G -XX:MaxMetaspaceSize=4G` mengalami tekanan memori dan macet saat `assembleRelease` pada mesin 11.8 GB RAM.
- **Akar Masalah**: `.flutter-plugins-dependencies` terbawa dari arsip Linux dan tidak ter-update oleh `dartaotruntime ... pub get` saja; AGP mengunduh NDK 28 (>1.5 GB) ke `C:\Users\RIZIQ\AppData\Local\Android\Sdk` saat `C:` hanya tersisa ~1.3 GB; heap JVM `-Xmx8G` terlalu agresif untuk kapasitas RAM host.
- **Solusi / Status Saat Ini**: Menjalankan `flutter pub get --offline` untuk meregenerasi `.flutter-plugins-dependencies` ke `D:\App\pub-cache`; memindahkan `GRADLE_USER_HOME` ke `D:\App\gradle-home` dan komponen inti Android SDK ke `D:\App\AndroidSdk` (`ANDROID_HOME` & `sdk.dir` diperbarui); menurunkan `org.gradle.jvmargs` menjadi `-Xmx4G -XX:MaxMetaspaceSize=1G`. Hasilnya `flutter build apk --release --no-pub` selesai sukses menghasilkan `app-release.apk` (`83.02 MB`).
- **Aturan Pencegahan**: Saat memindahkan projek Flutter dari arsip OS lain, selalu jalankan `flutter pub get --offline` sebelum build Gradle; arahkan `GRADLE_USER_HOME` dan `ANDROID_HOME` ke drive berkapasitas besar, dan sesuaikan `-Xmx` Gradle agar ≤ 35–40% RAM total.

### BUG-011 — `rate-overlimit` Saat Pairing Kode 8-Digit WhatsApp Linked Device
- **Tanggal**: 2026-12-09 (Diperbarui: All-in-One Go `wa_bridge_go`)
- **Status**: Fixed
- **Area / File**: [wa_bridge_go/bridge.go](../wa_bridge_go/bridge.go) (`RequestPairingCode`, `Init`, `ensureConnected`)
- **Gejala**: Permintaan kode pairing 8-digit (`requestPairingCode` / `PairPhone`) ditolak WhatsApp dengan error `rate-overlimit`.
- **Akar Masalah**: (1) Koneksi WebSocket dibuka langsung saat startup meski belum ada sesi terdaftar, memicu rotasi QR + loop reconnect berulang; (2) Identitas client non-standar atau jeda permintaan terlalu cepat; (3) Tidak adanya cooldown guard sehingga ketukan berulang langsung menembak API WhatsApp.
- **Solusi / Status Saat Ini**: Companion server Node.js lama (`companion-server/`) telah **dihapus dan diganti 100% menjadi 1 APK** lewat [wa_bridge_go/bridge.go](../wa_bridge_go/bridge.go) (`android/app/libs/wa_bridge.aar`): koneksi **On-Demand** (sama sekali tidak connect saat `Init()`, dan auto-disconnect setelah **2 menit idle**), mode **Pairing Kode saja (tanpa QR)** memakai `PairClientChrome` + `"Chrome (Linux)"`, menunggu channel handshake sebelum memanggil `PairPhone`, serta menerapkan **cooldown 60 detik** + **backoff 5 menit** jika `rate-overlimit` terjadi.
- **Aturan Pencegahan**: Jangan auto-connect client Multi-Device saat belum ada sesi `paired`, selalu pakai identitas browser standar untuk `PairPhone`, dan terapkan cooldown client-side ≥ 60 detik.

### BUG-012 — Video Trim `7–14 dtk` Menampilkan Frame `0–7 dtk` & Terpotong di 3 Detik
- **Tanggal**: 2026-12-09
- **Status**: Fixed
- **Area / File**: [VideoMediaHelper.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/VideoMediaHelper.kt) (`extractVideoFrames`), [video_trim_screen.dart](../lib/screens/video_trim_screen.dart)
- **Gejala**: Saat pengguna memotong video misalnya di rentang `00:07–00:14`, suara yang terekam benar dari `07–14s`, namun frame visual stiker justru berasal dari awal video (`00–07s`), terpotong di ~3 detik, dan kecepatan putarnya tidak sinkron.
- **Akar Masalah**: (1) `MediaMetadataRetriever.getFrameAtTime(..., OPTION_CLOSEST)` sering jatuh ke keyframe `t = 0` pada video H.264 MP4 dengan edit list/keyframe jarang; (2) `VideoMediaHelper.extractVideoFrames` membatasi `maxFrames = 24` dengan `stepMs = 125ms` (`24 × 125ms = 3.0 detik` max); (3) `VideoTrimScreen` men-hardcode `sourceFrameDurationMs: 125` alih-alih memakai durasi aktual per frame, dan `VideoPlayerController.setLooping(true)` tidak membatasi loop di rentang `[_range.start .. _range.end]`.
- **Solusi / Status Saat Ini**: Mengganti jalur utama `extractVideoFrames` ke decoder **`MediaExtractor` (`SEEK_TO_PREVIOUS_SYNC`) + `MediaCodec` (`getOutputImage`)** berbasis PTS aktual (`presentationTimeUs >= targetTimesUs`), menaikkan batas durasi ke **10 detik** dengan *Adaptive Frame Budget* (`8–60` frame), mengembalikan `frameDurationMs` aktual ke Flutter (`ExtractedVideoResult`), mengganti seek audio ke `SEEK_TO_PREVIOUS_SYNC`, serta menambahkan auto-loop ketat `[start .. end]` di `VideoTrimScreen` beserta timeline gaya CapCut (`CapCutVideoTimeline`).
- **Aturan Pencegahan**: Selalu ekstrak frame segmen video secara sekuensial berdasarkan PTS `MediaCodec` (bukan `getFrameAtTime` semata), hitung `frameDurationMs = clipDurationMs / frameCount` secara dinamis, dan sinkronkan loop preview `VideoPlayerController` ke batas trim terpilih.

### BUG-013 — Pairing Code 8-Digit Menggantung Lama / Gagal Selesai Akibat `GetQRChannel(ctx)` Memutus Koneksi
- **Tanggal**: 2026-12-09
- **Status**: Fixed
- **Area / File**: [wa_bridge_go/bridge.go](../wa_bridge_go/bridge.go) (`RequestPairingCode`), [sound_sticker_wa_sheet.dart](../lib/widgets/sound_sticker_wa_sheet.dart)
- **Gejala**: Kode pairing 8-digit berhasil muncul, namun setelah dimasukkan di WhatsApp HP utama, proses menautkan menggantung lama atau tidak pernah selesai.
- **Akar Masalah**: `RequestPairingCode` memanggil `cli.GetQRChannel(ctx)` menggunakan `context.WithTimeout(..., 20*time.Second)` dengan `defer cancel()`. Di dalam `whatsmeow` (`qrchan.go`), ketika `ctx.Done()` terpicu oleh `defer cancel()` tepat saat fungsi mengembalikan kode ke Flutter, goroutine `emitQRs` langsung memanggil `cli.Disconnect()`, memutus WebSocket sebelum HP sempat mengirim `companion_finish`.
- **Solusi / Status Saat Ini**: Mengganti `GetQRChannel(ctx)` dengan event listener `*events.QR` ringan yang langsung di-remove setelah sinyal koneksi siap, membatasi timeout hanya pada panggilan `cli.PairPhone(pairCtx, ...)`, menjaga koneksi pairing hidup selama **180 detik** (`pairingIdleDuration`), mengekspose `lastError` di `GetStatusJSON`, serta menambahkan polling otomatis tiap 2 detik + cek saat `AppLifecycleState.resumed` dan tombol 1-ketuk *"Salin Kode & Buka WA"* di `SoundStickerWaSheet`.
- **Aturan Pencegahan**: Jangan pernah meneruskan context ber-`defer cancel()` singkat ke `whatsmeow.Client.GetQRChannel(ctx)` jika akan melanjutkan pairing berbasis kode di luar fungsi tersebut.

### BUG-014 — Proses & Socket Pairing Dibekukan OS Android Saat Pindah ke WhatsApp di 1 HP
- **Tanggal**: 2026-12-09
- **Status**: Fixed
- **Area / File**: [WaPairingService.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/WaPairingService.kt), [MainActivity.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/MainActivity.kt), [wa_bridge_go/bridge.go](../wa_bridge_go/bridge.go), [AndroidManifest.xml](../android/app/src/main/AndroidManifest.xml)
- **Gejala**: Setelah `BUG-013` diperbaiki, pairing di 1 HP yang sama masih terhenti/lambat selesai setelah pengguna berpindah ke aplikasi WhatsApp untuk menempel kode 8-digit.
- **Akar Masalah**: (1) Android 12+ dan OEM agresif membekukan eksekusi jaringan/socket aplikasi yang berada di background dalam hitungan detik jika tidak memiliki *Foreground Service* aktif; (2) `store.DeviceProps` masih default (`Os="whatsmeow"`, `PlatformType=UNKNOWN`) alih-alih selaras dengan `Chrome (Linux)`; (3) `sqlstore` membuka pool SQLite tanpa `SetMaxOpenConns(1)` & `WAL`; (4) `waLog.Noop` menyembunyikan seluruh log handshake/error `whatsmeow`.
- **Solusi / Status Saat Ini**: Menambahkan [WaPairingService.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/WaPairingService.kt) (`foregroundServiceType="dataSync"`, `WakeLock` parsial 185s, notifikasi kode pairing aktif yang **otomatis berhenti** begitu tertaut/gagal/180s), menyelaraskan `store.DeviceProps` (`Linux` / `DeviceProps_CHROME`), mengonfigurasi SQLite WAL `SetMaxOpenConns(1)`, serta menambahkan `ringLogger` 30 baris terakhir ke `GetStatusJSON()["logs"]` agar tampil di [SoundStickerWaSheet](../lib/widgets/sound_sticker_wa_sheet.dart).
- **Aturan Pencegahan**: Untuk alur otentikasi multi-device satu-perangkat di Android, selalu aktifkan Foreground Service sementara (`dataSync`) selama jendela pairing berlangsung, lalu matikan otomatis begitu sesi tersimpan.

### BUG-015 — `WaPairingService` Berhenti Sebelum Reconnect `515` & SQLite Error `6410` (`SQLITE_IOERR_GETTEMPPATH`)
- **Tanggal**: 2026-12-12
- **Status**: Fixed
- **Area / File**: [WaPairingService.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/WaPairingService.kt), [wa_bridge_go/bridge.go](../wa_bridge_go/bridge.go)
- **Gejala**: Dari log live di perangkat: (1) `Successfully paired` terjadi di `07:52:56`, tetapi langsung diikuti `software caused connection abort` dan gagal DNS saat reconnect `515` (`07:53:02`); (2) Setelah tersambung (`Event: Connected`), sinkronisasi kontak app-state gagal `disk I/O error (6410)`.
- **Akar Masalah**: (1) `WaPairingService` mematikan dirinya detik itu juga saat `paired == true`, tepat sebelum `whatsmeow` melakukan reconnect `515` wajib WhatsApp sehingga Android segera membekukan jaringan background; (2) Error SQLite `6410` adalah `SQLITE_IOERR_GETTEMPPATH` karena `modernc.org/sqlite` di Android mencari `/tmp`/`TMPDIR` yang belum diset saat membuat temp table sinkronisasi 1000+ kontak.
- **Solusi / Status Saat Ini**: Menyetel `TMPDIR` dan `SQLITE_TMPDIR` ke `filepath.Dir(dbPath)` plus menambahkan `&_pragma=temp_store(MEMORY)` di DSN SQLite `bridge.go`, mengekspose flag `authenticated` di `GetStatusJSON()`, dan menahan `WaPairingService` tetap hidup hingga status `connected || authenticated` bertahan minimal **6 detik** sebelum auto-stop.
- **Aturan Pencegahan**: Pada Android dengan `modernc.org/sqlite`, wajib set `_pragma=temp_store(MEMORY)` serta arahkan `TMPDIR` ke `filesDir`; untuk alur multi-device WhatsApp, pertahankan Foreground Service sampai pasca-reconnect `515` dan upload prekey selesai.

### BUG-016 — Kirim Sound Sticker Macet Selamanya Akibat Deadlock Backpressure Encoder Opus & Tanpa Deadline
- **Tanggal**: 2026-12-12
- **Status**: Fixed
- **Area / File**: [VideoMediaHelper.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/VideoMediaHelper.kt) (`transcodeAudioToOpusOgg`, `transcodeAudioToM4a`, `transcodeToOpusCached`), [MainActivity.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/MainActivity.kt) (`waBridgeSendSoundSticker`), [native_bridge_service.dart](../lib/services/native_bridge_service.dart), [sound_sticker_wa_sheet.dart](../lib/widgets/sound_sticker_wa_sheet.dart)
- **Gejala**: Setelah pairing berhasil dan status `Event: Connected`, menekan **Kirim Sound Sticker Asli ke WA 🔊** membuat spinner berputar >1 menit tanpa pernah selesai maupun menampilkan error; di log Go tidak pernah muncul baris `Mengirim AudioSticker`.
- **Akar Masalah**: (1) `transcodeAudioToOpusOgg` (dan `transcodeAudioToM4a`) memasukkan seluruh PCM satu frame AAC (`~1114` sampel @48 kHz) lewat loop dalam tanpa menguras buffer output encoder (`960` sampel/frame Opus = 20 ms), sedangkan loop luar hanya menguras maksimal 1 output encoder per iterasi sehingga antrean output penuh dan encoder berhenti menerima input (*deadlock*); (2) Flag `decoderDone = true` diset meski `encoder.dequeueInputBuffer` gagal, sehingga EOS tidak pernah dikirim ke encoder; (3) Tidak ada batas waktu di Kotlin `MediaCodec`, `MainActivity`, maupun `MethodChannel` Dart.
- **Solusi / Status Saat Ini**: Menulis ulang `transcodeAudioToOpusOgg` memakai satu loop pompa non-pemblokiran (`drain` semua output encoder dengan `timeoutUs = 0` di tiap iterasi, re-chunk PCM lewat `PcmByteFifo` tepat 960 sampel = 1920 byte per frame Opus, retry EOS via `encoderEosQueued`, dan deadline `20_000 ms` + cek `Thread.isInterrupted`), menerapkan pola yang sama pada `transcodeAudioToM4a`, menambahkan cache `.ogg` di `cacheDir/wa_audio_cache/` via `transcodeToOpusCached` + batas tunggu `transcodeExecutor` `25 dtk` di `MainActivity.kt` dengan error kode `AUDIO_OPUS_FAILED` (tanpa fallback AAC) + tombol CTA **Pakai Jalur Galeri (Offline)**, batas `120 dtk` (`SEND_TIMEOUT`) di `NativeBridgeService`, log tahap `Wabridge.log`, serta polling log tahap 1,5 detik di `SoundStickerWaSheet`.
- **Aturan Pencegahan**: Pada loop `MediaCodec` (terutama decoder → encoder), selalu kuras *seluruh* output encoder (`while (dequeueOutputBuffer(..., 0) >= 0)`) sebelum mengisi input berikutnya, pertahankan retry flag untuk EOS, beri *hard deadline* + `Future.get` timeout di native, dan beri `.timeout()` pada `MethodChannel` yang memanggil codec/jaringan.

### BUG-017 — Race `Init()` vs `Logout()` pada Bridge Go Mencetak `Bridge siap` Dua Kali
- **Tanggal**: 2026-12-12
- **Status**: Fixed
- **Area / File**: [wa_bridge_go/bridge.go](../wa_bridge_go/bridge.go) (`Init`, `Logout`, `RequestPairingCode`, `lifecycleMu`)
- **Gejala**: Log diagnostik menampilkan `Bridge siap` dua kali berurutan dan berisiko membuka dua store SQLite terhadap `wa_session.db` yang sama saat `Logout` masih berjalan.
- **Akar Masalah**: `Logout()` melepaskan `mu` dan menyetel `container = nil` sebelum selesai memutus koneksi dan menutup store/menghapus file DB (>1 detik), sementara panggilan `Init()` atau `waBridgeGetStatus` paralel langsung melihat `container == nil` dan membuka ulang database yang sedang ditutup.
- **Solusi / Status Saat Ini**: Menambahkan `lifecycleMu sync.Mutex` yang diserialisasi di sepanjang `Logout()`, pembukaan store di `Init()`, dan reset store di `RequestPairingCode()`, plus menambah unit test `TestInitLogoutInitLifecycle` dan `TestLogAppearsInStatusJSON`.
- **Aturan Pencegahan**: Serialisasi operasi lifecycle database/client (`Init`, `Logout`, reset sesi) dengan mutex terpisah yang tetap dipegang hingga penutupan koneksi dan file DB benar-benar selesai.

### BUG-018 — WhatsApp Menampilkan "Tidak Dapat Memutar Suara Sticker" (`MediaKeyTimestamp` Kosong & `MediaMuxer(MUXER_OUTPUT_OGG)`)
- **Tanggal**: 2026-12-13
- **Status**: Fixed
- **Area / File**: [OggOpusMuxer.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/OggOpusMuxer.kt), [VideoMediaHelper.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/VideoMediaHelper.kt) (`transcodeAudioToOpusOgg`, `verifyOggOpusDecodable`, `transcodeToOpusCached`), [wa_bridge_go/ogg_opus.go](../wa_bridge_go/ogg_opus.go), [wa_bridge_go/bridge.go](../wa_bridge_go/bridge.go) (`sendSoundStickerInner`, `buildAudioStickerMessage`)
- **Gejala**: Sound Sticker terkirim sukses ke WhatsApp dan ikon speaker muncul pada stiker, tetapi saat tombol speaker diketuk WhatsApp menampilkan pesan *"tidak dapat memutar suara sticker"* (walaupun `.m4a` asal dari video berputar normal di preview StikerKu).
- **Akar Masalah**: (1) `buildAudioStickerMessage()` di `bridge.go` belum mengisi field protobuf #10 `MediaKeyTimestamp` pada `AudioMessage` maupun `StickerMessage` (wajib bagi `SoundStickerAudioDownloader` / `isCompleteStickerAudio` WhatsApp); (2) `transcodeAudioToOpusOgg` memakai `MediaMuxer(MUXER_OUTPUT_OGG)` sambil membuang `BUFFER_FLAG_CODEC_CONFIG` (`OpusHead`), sehingga `OggWriter` OEM Android rawan menulis header `OpusHead`/`AOPUS`, `granule_position`, CRC-32, atau flag EOS (`0x04`) yang tidak valid bagi player `libopus` WhatsApp, lalu hasilnya juga di-cache tanpa verifikasi decode.
- **Solusi / Status Saat Ini**: (1) Mengisi `MediaKeyTimestamp = time.Now().Unix()` pada `AudioMessage` dan `StickerMessage` di `bridge.go`; (2) Mengganti `MediaMuxer(MUXER_OUTPUT_OGG)` dengan muxer Ogg/Opus RFC 3533 / RFC 7845 murni [OggOpusMuxer.kt](../android/app/src/main/kotlin/com/stikerku/stikerku/OggOpusMuxer.kt) (perhitungan sampel TOC RFC 6716 eksak, ekstraksi `preSkip` dari `csd-0`/`OpusHead`, page BOS/Tags/EOS ber-CRC-32) + uji decode lokal `verifyOggOpusDecodable` (`MediaExtractor` + `MediaCodec` Opus decoder) + menaikkan kunci cache ke `v2|...`; (3) Menambahkan validator pre-upload [ogg_opus.go](../wa_bridge_go/ogg_opus.go) (`validateOggOpusBytes`) dan log parameter audio/upload (`pkt`, `preSkip`, `dur`, `path`, `keyTs`) di `Log Koneksi (Diagnostik)`.
- **Aturan Pencegahan**: Untuk Ogg/Opus WhatsApp di Android, selalu bungkus paket mentah `MediaCodec` (`audio/opus`) memakai muxer RFC 7845 deterministik (jangan andalkan `MediaMuxer.MUXER_OUTPUT_OGG` antar-OEM), verifikasi decodability lokal sebelum caching, dan selalu isi `MediaKeyTimestamp` pada payload `StickerMessage` maupun nested `AudioMessage`.

### BUG-019 — Auto Cutout AI Gagal pada Foto Potret Miring (EXIF), Macet di UI Thread, & Gagal pada Objek Non-Manusia
- **Tanggal**: 2026-12-13
- **Status**: Fixed
- **Area / File**: [segmentation_service.dart](../lib/services/segmentation_service.dart) (`autoCutoutSmart`, `smartBorderCutout`, `magicWandCutoutAsync`), [editor_screen.dart](../lib/screens/editor_screen.dart) (`_runAutoCutout`, `_handleMagicWandTap`)
- **Gejala**: (1) Foto potret dari kamera/galeri sering gagal dideteksi ML Kit atau terpotong kasar bergerigi; (2) Memanggil Auto Cutout AI / Magic Wand membuat animasi loading membeku di layar selama pemrosesan piksel; (3) Menekan Auto Cutout pada stiker hewan/meme/produk selalu gagal tanpa hasil; (4) Menjalankan Auto Cutout ulang memakai `_doc.cutoutPngBytes` yang sudah transparan merusak deteksi.
- **Akar Masalah**: (1) `img.decodeImage` tidak menjalankan `img.bakeOrientation`, sehingga foto bertag rotasi EXIF ditulis ke PNG sementara dalam posisi miring sebelum dikirim ke ML Kit; (2) `enableRawSizeMask: false` di-upscale *nearest-neighbor*; (3) seluruh decode/resize/loop piksel berjalan di UI isolate; (4) `SelfieSegmenter` hanya mengenali manusia tanpa fallback objek; (5) `_runAutoCutout` memakai `_doc.cutoutPngBytes` jika ada.
- **Solusi / Status Saat Ini**: Menjalankan `img.bakeOrientation`, memindahkan seluruh decode/mask/flood-fill/PNG-encode ke `Isolate.run(...)`, mengaktifkan `enableRawSizeMask: true` + interpolasi bilinear + *smoothstep feathering*, menambahkan fallback `smartBorderCutout` (sampling perimeter + BFS adaptif) saat ML Kit tidak mendeteksi manusia, dan memastikan `_runAutoCutout` selalu membaca gambar sumber asli `sourceFramePaths.first`.
- **Aturan Pencegahan**: Untuk pemrosesan gambar `package:image` di Dart, selalu panggil `img.bakeOrientation`, batasi resolusi proses (`<= 1024px`), dan jalankan di `Isolate.run(...)`; bila memakai `SelfieSegmenter`, selalu sediakan fallback non-manusia dan baca dari file sumber asli.

### BUG-020 — Ukuran APK Rilis Bengkak (`141 MB`) Karena Tanpa R8 & Membundel ABI Emulator `x86_64`
- **Tanggal**: 2026-12-13
- **Status**: Fixed
- **Area / File**: [android/app/build.gradle.kts](../android/app/build.gradle.kts), [android/app/proguard-rules.pro](../android/app/proguard-rules.pro)
- **Gejala**: APK release membengkak hingga `141.33 MB` (dan tetap `142.64 MB` saat hanya menyetel `ndk.abiFilters`).
- **Akar Masalah**: `buildTypes.release` belum mengaktifkan `isMinifyEnabled`/`isShrinkResources`, dan Flutter Gradle Plugin tetap memasukkan target `android-x64` (`lib/x86_64/*.so` ~`52.7 MB` terkompresi, termasuk `wa_bridge.aar` `libgojni.so` `x86_64`) meski `ndk.abiFilters` diset.
- **Solusi / Status Saat Ini**: Memfilter `ndk.abiFilters` ke `"arm64-v8a"` dan `"armeabi-v7a"` sekaligus mengecualikan `**/x86_64/*.so` via `packaging { jniLibs { excludes += "**/x86_64/*.so" } }`, serta mengaktifkan R8 (`isMinifyEnabled = true`, `isShrinkResources = true`) dengan [proguard-rules.pro](../android/app/proguard-rules.pro) (`go.**`, `wabridge.**`, `com.stikerku.stikerku.**`, ML Kit) — ukuran `app-release.apk` turun dari `141.33 MB` menjadi **`92.26 MB`**.
- **Aturan Pencegahan**: Pada proyek Flutter Android yang membundel AAR native multi-ABI besar, `ndk.abiFilters` saja bisa tertimpa target default Flutter; tambahkan `packaging.jniLibs.excludes` (atau `--target-platform android-arm,android-arm64`) bersama `isMinifyEnabled`/`isShrinkResources`.
