# StikerKu

Aplikasi pembuat stiker WhatsApp berbasis **Flutter** (`Dart ^3.14.0`, `material_ui`) dan **Native Android (Kotlin)** yang mendukung stiker **No Audio**, **With Audio** (hybrid MP4), **Bergerak** (Animated WebP), dan **Bergerak + Audio**.

## Dokumentasi & Peta Pengetahuan

Seluruh pengetahuan projek, aturan teknis, dan catatan bug tersimpan di folder `docs/`:

- **Indeks Dokumentasi**: [docs/README.md](./docs/README.md)
- **Arsitektur & Model Data**: [docs/architecture.md](./docs/architecture.md)
- **Pipeline Editor & Media**: [docs/editor-and-media-pipeline.md](./docs/editor-and-media-pipeline.md)
- **Integrasi Native Android & WhatsApp**: [docs/native-android-and-whatsapp.md](./docs/native-android-and-whatsapp.md)
- **Panduan Build & Testing**: [docs/development-and-testing.md](./docs/development-and-testing.md)
- **Log Bug & Aturan Pencegahan**: [docs/bugs-and-lessons.md](./docs/bugs-and-lessons.md)
- **Knowledge Graph Kode & Docs**: [graphify-out/GRAPH_REPORT.md](./graphify-out/GRAPH_REPORT.md) ([graph.html](./graphify-out/graph.html))

## Verifikasi Cepat

```powershell
flutter pub get
flutter analyze
flutter test
```
