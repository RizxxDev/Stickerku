# Panduan Development, Build & Testing

Dokumen ini berisi prasyarat lingkungan build, konfigurasi Android, daftar izin, dan cakupan test untuk projek **StikerKu**. Untuk daftar bug, kendala lingkungan, dan aturan pencegahannya, lihat [bugs-and-lessons.md](./bugs-and-lessons.md).

---

## 1. Prasyarat & Konfigurasi Build

| Komponen | Versi / Nilai di Projek | Sumber |
| :--- | :--- | :--- |
| **Dart SDK** | `^3.14.0` | [pubspec.yaml](../pubspec.yaml) |
| **Flutter Package UI** | `material_ui: ^1.1.0` | [pubspec.yaml](../pubspec.yaml) |
| **Android Gradle Plugin (AGP)** | `9.3.1` | [settings.gradle.kts](../android/settings.gradle.kts) |
| **Kotlin Gradle Plugin** | `2.4.20` | [settings.gradle.kts](../android/settings.gradle.kts) |
| **Java / Kotlin JVM Target** | `JavaVersion.VERSION_17` / `JVM_17` | [build.gradle.kts](../android/app/build.gradle.kts) |
| **Android SDK** | `compileSdk = 37`, `minSdk = 24`, `targetSdk = 35` | [build.gradle.kts](../android/app/build.gradle.kts) |
| **Gradle JVM & Flags** | `-Xmx4G -XX:MaxMetaspaceSize=1G`, `android.newDsl=false`, `android.builtInKotlin=false` | [gradle.properties](../android/gradle.properties) |

### Dependencies Utama (`pubspec.yaml`)
- **UI & Tipografi**: `material_ui`, `cupertino_icons`, plus font Fontshare offline di `assets/fonts/` (`CabinetGrotesk` & `PlusJakartaSans`)
- **Media & Picker**: `image_picker`, `file_picker`, `video_player`, `image`, `archive`
- **Audio**: `record`, `audioplayers`, `permission_handler`
- **AI Cutout**: `google_mlkit_selfie_segmentation`
- **Storage, HTTP & Share**: `path_provider`, `shared_preferences`, `share_plus`
- **All-in-One WhatsApp Bridge (`wa_bridge_go/`)**: Modul Go `1.26` (`go.mau.fi/whatsmeow`, `modernc.org/sqlite`, `google.golang.org/protobuf`) yang dikompilasi menjadi `android/app/libs/wa_bridge.aar` melalui `gomobile bind` (`arm64,arm,amd64`, `androidapi 24`).
  - Kompilasi ulang `.aar` bila mengubah `wa_bridge_go/`:
    `gomobile bind -v -target=android/arm64,android/arm,android/amd64 -androidapi 24 -o "android/app/libs/wa_bridge.aar" ./wa_bridge_go`

### Setup Awal di Windows
Periksa [android/local.properties](../android/local.properties) sebelum menjalankan build Android (lihat `BUG-001` dan `BUG-010` di [bugs-and-lessons.md](./bugs-and-lessons.md)):
```powershell
flutter pub get --offline
flutter build apk --release --no-pub
```
Pastikan:
- `flutter.sdk` dan `sdk.dir` mengarah ke SDK Windows lokal (`D:\App\flutter` dan `D:\App\AndroidSdk`), bukan path Linux (`/opt/...`) atau drive `C:` yang sempit.
- Environment variable Windows `PUB_CACHE=D:\App\pub-cache`, `GRADLE_USER_HOME=D:\App\gradle-home`, dan `ANDROID_HOME=D:\App\AndroidSdk` sudah diarahkan ke drive berkapasitas cukup (karena NDK `28.2.13676358`, platform SDK `android-37.0`, dan cache Gradle memakan beberapa GB).

---

## 2. Izin Android & Queries ([AndroidManifest.xml](../android/app/src/main/AndroidManifest.xml))

- **Permissions**:
  - `INTERNET` (komunikasi terenkripsi TLS/WebSocket `wa_bridge.aar` langsung dari HP ke server WhatsApp; tanpa `usesCleartextTraffic`)
  - `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_DATA_SYNC`, `WAKE_LOCK`, `POST_NOTIFICATIONS` (dipakai sementara oleh `WaPairingService` hanya saat jendela pairing 8-digit agar socket tidak dibekukan OS ketika pengguna beralih ke WhatsApp)
  - `CAMERA` (ambil foto stiker)
  - `RECORD_AUDIO` (rekam suara stiker)
  - `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO`, `READ_MEDIA_AUDIO` (Android 13+)
  - `READ_EXTERNAL_STORAGE` dengan `android:maxSdkVersion="32"`
- **Queries (Android 11+ Package Visibility)**:
  - Paket `com.whatsapp` dan `com.whatsapp.w4b`
  - Intent `com.whatsapp.intent.action.ENABLE_STICKER_PACK`

---

## 3. Pengujian ([test/widget_test.dart](../test/widget_test.dart))

Perintah verifikasi standar:
```powershell
flutter analyze
flutter test
cd wa_bridge_go; go test -v ./...
```

Cakupan test yang tersedia di `test/widget_test.dart`:
1. **Model, Theme & WhatsApp Pack Rules**:
   - Resolusi `StickerType.fromFlags` untuk ke-4 tipe stiker (`noAudio`, `withAudio`, `animated`, `animatedWithAudio`).
   - Aturan `StickerPack` (`min 3` / `max 30` stiker) dan kesesuaian schema `toJson()`/`fromJson()` dengan `StickerContentProvider`.
   - Persistensi `StorageService.upsertPack` & `loadPacks` memakai `overrideRootDir` di temp directory.
   - `ThemeController` default `ThemeMode.dark`, siklus ke `light`/`system`, dan persistensi `SharedPreferences`.
2. **Image Processing & Motion Math**:
   - `SegmentationService.magicWandCutout` menghapus background biru solid sambil mempertahankan objek tengah.
   - `StickerRenderer.computeMotionTransform` memverifikasi pergeseran `bounce` dan rotasi `wiggle`.
3. **Widget Flow Tests**:
   - `OpeningSplashScreen` bertransisi ke `HomeScreen`, menampilkan theme toggle, tombol Import, quick-create strip, 4 filter chip, dan FAB `+ Buat Stiker`, lalu membuka `MediaSourceSheet`.
   - `HomeScreen` menyaring pack via search bar, menampilkan aksi Export Pack (`.wastickers`), & mengganti mode tema.
   - `EditorScreen` memverifikasi Undo ketebalan outline (`BUG-005` fix), quick-action bar layer (Duplikat/Hapus), serta preset `Memantul` (`Bergerak`).
   - `FinalizeStickerScreen` merender step indicator 3 tahap, form `Nama Stiker`, `Author By`, dan `Nama Sticker Pack Baru`.
4. **Audio Studio & Export/Import Tests**:
   - `StickerArchiveService.inspectWebpBytes` memvalidasi parsing header RIFF WebP statis, animasi (`VP8X 0x02`/`ANIM`), dan EXIF `0x5741` (`sound-sha256`).
   - Round-trip `.wastickers` extended (Export → Inspect → Import) memverifikasi pelestarian audio, metadata manifest, `title.txt`, `author.txt`, `tray.png`, dan kenaikan `image_data_version`.
   - Smart Auto-Split untuk arsip `.wastickers` campuran statis+bergerak dan batch `> 30` stiker (`35 → 30 + 5`).
   - Widget tests `AudioTrimSheet` (waveform, slider, quick chips), `ImportPreviewSheet` (preview & peringatan auto-split), `SoundStickerWaSheet` (mode All-in-One HP & Galeri Offline), dan `CapCutVideoTimeline` (handle drag, maks 10 dtk, geser blok pilihan).

---

## 4. Siklus Pemeliharaan Dokumentasi & Graf

1. **Setelah menambah/mengubah fitur**: perbarui dokumen terkait di `docs/`.
2. **Setelah memperbaiki bug non-trivial**: catat di [bugs-and-lessons.md](./bugs-and-lessons.md) beserta aturan pencegahannya.
3. **Setelah menghapus/mengganti bagian usang**: pangkas bagian atau file di `docs/` yang sudah tidak relevan.
4. **Sinkronisasi graf**: jalankan `/graphify . --update` agar [graphify-out/](../graphify-out/GRAPH_REPORT.md) tetap mutakhir.
