import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:stikerku/models/changelog_entry.dart';
import 'package:stikerku/models/editor_layer.dart';
import 'package:stikerku/models/sticker_item.dart';
import 'package:stikerku/models/sticker_pack.dart';
import 'package:stikerku/models/sticker_type.dart';
import 'package:stikerku/screens/changelog_screen.dart';
import 'package:stikerku/screens/editor_screen.dart';
import 'package:stikerku/screens/finalize_sticker_screen.dart';
import 'package:stikerku/screens/home_screen.dart';
import 'package:stikerku/screens/opening_splash_screen.dart';
import 'package:stikerku/screens/video_trim_screen.dart';
import 'package:stikerku/services/app_update_service.dart';
import 'package:stikerku/services/native_bridge_service.dart';
import 'package:stikerku/services/segmentation_service.dart';
import 'package:stikerku/services/sticker_archive_service.dart';
import 'package:stikerku/services/sticker_renderer.dart';
import 'package:stikerku/services/storage_service.dart';
import 'package:stikerku/services/theme_service.dart';
import 'package:stikerku/theme/app_theme.dart';
import 'package:stikerku/widgets/audio_trim_sheet.dart';
import 'package:stikerku/widgets/capcut_video_timeline.dart';
import 'package:stikerku/widgets/import_preview_sheet.dart';
import 'package:stikerku/widgets/sound_sticker_wa_sheet.dart';
import 'package:stikerku/widgets/stiker_ui.dart';

Uint8List _createTestWebpBytes({
  bool animated = false,
  String? soundSha256,
}) {
  final body = BytesBuilder();
  // VP8X chunk (10 bytes): flags (Alpha 0x10 | Anim 0x02 | EXIF 0x08), 512x512
  var flags = 0x10;
  if (animated) flags |= 0x02;
  if (soundSha256 != null) flags |= 0x08;
  body.add(ascii.encode('VP8X'));
  body.add(_u32le(10));
  body.add([flags, 0, 0, 0]);
  body.add(_u24le(511));
  body.add(_u24le(511));

  if (animated) {
    body.add(ascii.encode('ANIM'));
    body.add(_u32le(6));
    body.add([0, 0, 0, 0, 0, 0]);
  }

  // Minimal dummy VP8L chunk (5 bytes payload, alpha flag set)
  body.add(ascii.encode('VP8L'));
  body.add(_u32le(5));
  body.add([0x2F, 0xFF, 0x01, 0xFC, 0x17]);
  body.add([0x00]); // even-byte pad for size 5

  if (soundSha256 != null) {
    final jsonBytes = utf8.encode(
      jsonEncode({
        'sticker-pack-id': 'test_pack',
        'sticker-pack-name': 'Test Pack',
        'sticker-pack-publisher': 'StikerKu',
        'emojis': ['😂', '🔥'],
        'sound-sha256': soundSha256,
      }),
    );
    final exifHeader = ByteData(26)
      ..setUint8(0, 0x49)
      ..setUint8(1, 0x49)
      ..setUint16(2, 42, Endian.little)
      ..setUint32(4, 8, Endian.little)
      ..setUint16(8, 1, Endian.little)
      ..setUint16(10, 0x5741, Endian.little)
      ..setUint16(12, 7, Endian.little)
      ..setUint32(14, jsonBytes.length, Endian.little)
      ..setUint32(18, 26, Endian.little)
      ..setUint32(22, 0, Endian.little);
    final exifBytes = BytesBuilder()
      ..add(exifHeader.buffer.asUint8List())
      ..add(jsonBytes);
    final exifPayload = exifBytes.toBytes();
    body.add(ascii.encode('EXIF'));
    body.add(_u32le(exifPayload.length));
    body.add(exifPayload);
    if (exifPayload.length.isOdd) body.add([0x00]);
  }

  final bodyBytes = body.toBytes();
  final riff = BytesBuilder()
    ..add(ascii.encode('RIFF'))
    ..add(_u32le(4 + bodyBytes.length))
    ..add(ascii.encode('WEBP'))
    ..add(bodyBytes);
  return riff.toBytes();
}

List<int> _u32le(int v) =>
    [v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF];

List<int> _u24le(int v) => [v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF];

Uint8List _createTestPngBytes() {
  final image = img.Image(width: 64, height: 64, numChannels: 4);
  for (var y = 0; y < 64; y++) {
    for (var x = 0; x < 64; x++) {
      final isCenter = x >= 20 && x <= 44 && y >= 20 && y <= 44;
      if (isCenter) {
        image.setPixelRgba(x, y, 37, 211, 102, 255);
      } else {
        image.setPixelRgba(x, y, 20, 40, 180, 255);
      }
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Model, Theme & WhatsApp Pack Rules', () {
    test('StickerType flags resolve No Audio, With Audio, Animated, and Hybrid', () {
      expect(
        StickerType.fromFlags(isAnimated: false, hasAudio: false),
        StickerType.noAudio,
      );
      expect(
        StickerType.fromFlags(isAnimated: false, hasAudio: true),
        StickerType.withAudio,
      );
      expect(
        StickerType.fromFlags(isAnimated: true, hasAudio: false),
        StickerType.animated,
      );
      expect(
        StickerType.fromFlags(isAnimated: true, hasAudio: true),
        StickerType.animatedWithAudio,
      );
    });

    test('StickerPack enforces min 3 / max 30 stickers and ContentProvider JSON schema', () {
      final item1 = StickerItem(
        id: 's1',
        name: 'Ngakak',
        imageFile: 's1.webp',
        type: StickerType.noAudio,
        createdAtMs: 1000,
      );
      final pack = StickerPack(
        identifier: 'pack_test_1',
        name: 'Pack Lucu',
        author: 'Budi',
        isAnimated: false,
        stickers: [item1],
        createdAtMs: 1000,
      );

      expect(pack.isReadyForWhatsApp, isFalse);
      expect(pack.missingForWhatsApp, 2);

      final readyPack = pack.copyWith(stickers: [item1, item1, item1]);
      expect(readyPack.isReadyForWhatsApp, isTrue);
      expect(readyPack.missingForWhatsApp, 0);

      final json = readyPack.toJson();
      expect(json['identifier'], 'pack_test_1');
      expect(json['publisher'], 'Budi');
      expect(json['animated_sticker_pack'], isFalse);
      expect(json['tray_image_file'], 'tray.png');

      final restored = StickerPack.fromJson(json);
      expect(restored.name, 'Pack Lucu');
      expect(restored.author, 'Budi');
      expect(restored.stickers.length, 3);
    });

    test('StorageService persists and reloads packs.json cleanly', () async {
      final tempDir = await Directory.systemTemp.createTemp('stikerku_store_');
      try {
        final storage = StorageService(overrideRootDir: tempDir);
        final pack = StickerPack(
          identifier: 'pack_alpha',
          name: 'Stiker Harian',
          author: 'Andi',
          isAnimated: true,
          stickers: const [
            StickerItem(
              id: 'a1',
              name: 'Goyang',
              imageFile: 'a1.webp',
              type: StickerType.animatedWithAudio,
              audioPath: '/tmp/a1.m4a',
              audioDurationMs: 2500,
              createdAtMs: 2000,
            ),
          ],
          createdAtMs: 2000,
        );

        await storage.upsertPack(pack);
        final loaded = await storage.loadPacks();
        expect(loaded.length, 1);
        expect(loaded.first.name, 'Stiker Harian');
        expect(loaded.first.author, 'Andi');
        expect(loaded.first.isAnimated, isTrue);
        expect(loaded.first.hasAudioStickers, isTrue);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('ThemeController defaults to dark and persists light/system mode changes', () async {
      final ctrl = ThemeController();
      await ctrl.loadSavedMode();
      expect(ctrl.value, ThemeMode.dark);

      await ctrl.cycleMode();
      expect(ctrl.value, ThemeMode.light);

      final reloaded = ThemeController();
      await reloaded.loadSavedMode();
      expect(reloaded.value, ThemeMode.light);

      await ctrl.cycleMode();
      expect(ctrl.value, ThemeMode.system);
    });
  });

  group('Image Processing & Motion Math', () {
    test('Magic Wand removes contiguous solid background while preserving subject', () {
      final png = _createTestPngBytes();
      final result = SegmentationService.magicWandCutout(
        sourceImageBytes: png,
        normalizedTap: const Offset(0.05, 0.05),
        tolerance: 35,
      );
      expect(result, isNotNull);

      final decoded = img.decodeImage(result!)!;
      expect(decoded.getPixel(2, 2).a, 0);
      expect(decoded.getPixel(32, 32).a, 255);
    });

    test('MotionPreset transforms vary across animation phase', () {
      final bouncePeak =
          StickerRenderer.computeMotionTransform(MotionPreset.bounce, 0.25);
      expect(bouncePeak.translation.dy, lessThan(0));

      final wigglePeak =
          StickerRenderer.computeMotionTransform(MotionPreset.wiggle, 0.25);
      expect(wigglePeak.rotation, greaterThan(0.1));
    });
  });

  group('Widget Flow Tests', () {
    testWidgets('OpeningSplashScreen animates then enters HomeScreen with + FAB', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('stikerku_ui_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final themeCtrl = ThemeController();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          darkTheme: AppTheme.darkTheme(),
          themeMode: ThemeMode.dark,
          home: OpeningSplashScreen(
            duration: const Duration(milliseconds: 250),
            themeController: themeCtrl,
            nextScreenBuilder: (_) => HomeScreen(
              storage: StorageService(overrideRootDir: tempDir),
              themeController: themeCtrl,
              enableStartupUpdateCheck: false,
            ),
          ),
        ),
      );

      expect(find.text('StikerKu'), findsOneWidget);
      expect(find.text('Foto • Stiker Bergerak • With Audio WA'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('home_theme_toggle_btn')), findsOneWidget);
      expect(find.byKey(const Key('home_wa_link_btn')), findsOneWidget);
      expect(find.byKey(const Key('home_more_menu_btn')), findsOneWidget);
      expect(find.byKey(const Key('home_quick_create_photo')), findsOneWidget);
      expect(find.byKey(const Key('home_filter_all')), findsOneWidget);
      expect(find.byKey(const Key('home_filter_noAudio')), findsOneWidget);
      expect(find.byKey(const Key('home_filter_withAudio')), findsOneWidget);
      expect(find.byKey(const Key('home_filter_animated')), findsOneWidget);

      await tester.tap(find.byKey(const Key('home_more_menu_btn')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('home_import_btn')), findsOneWidget);
      expect(find.byKey(const Key('home_changelog_btn')), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pump(const Duration(milliseconds: 300));

      final fab = find.byKey(const Key('home_add_sticker_fab'));
      expect(fab, findsOneWidget);

      await tester.tap(fab);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Pilih Media untuk Stiker'), findsOneWidget);
      expect(find.byKey(const Key('source_gallery_photo')), findsOneWidget);
      expect(find.byKey(const Key('source_camera_photo')), findsOneWidget);
      expect(find.byKey(const Key('source_gallery_video')), findsOneWidget);
      expect(find.byKey(const Key('source_gallery_gif')), findsOneWidget);
    });

    testWidgets('HomeScreen search filters saved packs by name and toggles theme', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('stikerku_search_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final storage = StorageService(overrideRootDir: tempDir);
      await tester.runAsync(() async {
        await storage.upsertPack(
          const StickerPack(
            identifier: 'pack_kucing',
            name: 'Kucing Gemoy',
            author: 'Rina',
            isAnimated: false,
            createdAtMs: 1000,
          ),
        );
        await storage.upsertPack(
          const StickerPack(
            identifier: 'pack_kantor',
            name: 'Meme Kantor',
            author: 'Budi',
            isAnimated: false,
            createdAtMs: 2000,
          ),
        );
      });
      final themeCtrl = ThemeController();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          darkTheme: AppTheme.darkTheme(),
          home: HomeScreen(
            storage: storage,
            themeController: themeCtrl,
            enableStartupUpdateCheck: false,
          ),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
        if (find.byKey(const ValueKey('home_loading')).evaluate().isEmpty) break;
      }

      expect(find.text('Meme Kantor'), findsOneWidget);
      expect(find.byKey(const Key('pack_export_pack_kantor')), findsOneWidget);

      await tester.enterText(find.byKey(const Key('home_search_input')), 'Kucing');
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Kucing Gemoy'), findsOneWidget);
      expect(find.text('Meme Kantor'), findsNothing);

      await tester.tap(find.byKey(const Key('home_theme_toggle_btn')));
      expect(themeCtrl.value, ThemeMode.light);
    });

    testWidgets('EditorScreen switches tools, activates MotionPreset, supports quick-action bar and outline Undo', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('stikerku_ed_');
      addTearDown(() {
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final imgFile = File('${tempDir.path}/sample.png');
      imgFile.writeAsBytesSync(_createTestPngBytes());

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          darkTheme: AppTheme.darkTheme(),
          home: EditorScreen(
            initialDocument: EditorDocument(sourceFramePaths: [imgFile.path]),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
      }

      expect(find.text('No Audio'), findsOneWidget);

      // Outline slider records Undo snapshot on drag end (BUG-005 fix)
      await tester.ensureVisible(find.byKey(const Key('editor_tool_outline')));
      await tester.tap(find.byKey(const Key('editor_tool_outline')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.drag(find.byKey(const Key('editor_outline_slider')), const Offset(80, 0));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Off'), findsNothing);

      await tester.tap(find.byKey(const Key('editor_undo_btn')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Off'), findsOneWidget);

      // Adding an emoji activates canvas quick-action bar (Duplicate & Delete)
      await tester.ensureVisible(find.byKey(const Key('editor_tool_emoji')));
      await tester.tap(find.byKey(const Key('editor_tool_emoji')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('😂'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('canvas_quick_duplicate')), findsOneWidget);
      expect(find.byKey(const Key('canvas_quick_delete')), findsOneWidget);

      await tester.tap(find.byKey(const Key('canvas_quick_delete')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('canvas_quick_delete')), findsNothing);

      // Switch to Motion tool and pick "Memantul" -> becomes Bergerak
      await tester.ensureVisible(find.byKey(const Key('editor_tool_motion')));
      await tester.tap(find.byKey(const Key('editor_tool_motion')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Memantul'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Bergerak'), findsOneWidget);
    });

    testWidgets('FinalizeStickerScreen displays step indicator, Nama Stiker, Author By, and Nama Pack fields', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('stikerku_fin_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final imgFile = File('${tempDir.path}/sample.png');
      imgFile.writeAsBytesSync(_createTestPngBytes());

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          darkTheme: AppTheme.darkTheme(),
          home: FinalizeStickerScreen(
            document: EditorDocument(sourceFramePaths: [imgFile.path]),
            storage: StorageService(overrideRootDir: tempDir),
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Simpan & Publikasikan'), findsOneWidget);
      expect(find.byKey(const Key('finalize_step_indicator')), findsOneWidget);
      expect(find.byKey(const Key('input_sticker_name')), findsOneWidget);
      expect(find.byKey(const Key('input_author_by')), findsOneWidget);
      expect(find.byKey(const Key('input_pack_name')), findsOneWidget);
      expect(find.byKey(const Key('finalize_save_btn')), findsOneWidget);
    });
  });

  group('Audio Studio & Export/Import (.wastickers Extended)', () {
    test('StickerArchiveService inspects static, animated WebP and EXIF 0x5741 sound-sha256', () {
      final animExifBytes = _createTestWebpBytes(
        animated: true,
        soundSha256: 'abc123SoundHash==',
      );
      final parsed = StickerArchiveService.inspectWebpBytes(animExifBytes);
      expect(parsed.isValidWebp, isTrue);
      expect(parsed.isAnimated, isTrue);
      expect(parsed.width, 512);
      expect(parsed.height, 512);
      expect(parsed.needsNormalization, isFalse);
      expect(parsed.soundSha256, 'abc123SoundHash==');

      final staticBytes = _createTestWebpBytes(animated: false);
      final staticParsed = StickerArchiveService.inspectWebpBytes(staticBytes);
      expect(staticParsed.isValidWebp, isTrue);
      expect(staticParsed.isAnimated, isFalse);
      expect(staticParsed.soundSha256, isNull);
    });

    test('.wastickers extended round-trip preserves metadata and sticker audio', () async {
      final rootA = await Directory.systemTemp.createTemp('stikerku_exp_');
      final rootB = await Directory.systemTemp.createTemp('stikerku_imp_');
      try {
        final storageA = StorageService(overrideRootDir: rootA);
        final storageB = StorageService(overrideRootDir: rootB);
        final packDirA = await storageA.getPackDir('pack_audio_1');

        final webpFile = File('${packDirA.path}/s1.webp');
        await webpFile.writeAsBytes(
          _createTestWebpBytes(animated: false, soundSha256: 'hash_xyz'),
        );
        final pngFile = File('${packDirA.path}/s1_preview.png');
        await pngFile.writeAsBytes(_createTestPngBytes());
        final trayFile = File('${packDirA.path}/tray.png');
        await trayFile.writeAsBytes(_createTestPngBytes());
        final audioFile = File('${packDirA.path}/s1_audio.ogg');
        await audioFile.writeAsBytes([0x4F, 0x67, 0x67, 0x53, 0x00, 0x02]);

        final pack = StickerPack(
          identifier: 'pack_audio_1',
          name: 'Sound Pack Ku',
          author: 'Rizxx',
          isAnimated: false,
          stickers: [
            StickerItem(
              id: 's1',
              name: 'Ketawa Ngakak',
              imageFile: 's1.webp',
              emojis: const ['😂', '🔊'],
              type: StickerType.withAudio,
              audioPath: audioFile.path,
              audioDurationMs: 3200,
              previewPngPath: pngFile.path,
              createdAtMs: 1000,
            ),
          ],
          createdAtMs: 1000,
        );
        await storageA.upsertPack(pack);

        final exporter = StickerArchiveService(storage: storageA);
        final archiveFile = await exporter.exportPackAsWastickers(pack);
        expect(await archiveFile.exists(), isTrue);

        final zipEntries = ZipDecoder()
            .decodeBytes(await archiveFile.readAsBytes())
            .files
            .map((e) => e.name)
            .toSet();
        expect(zipEntries, contains('title.txt'));
        expect(zipEntries, contains('author.txt'));
        expect(zipEntries, contains('tray.png'));
        expect(zipEntries, contains(StickerArchiveService.manifestFileName));
        expect(zipEntries, contains('audio/s1_audio.ogg'));

        final importer = StickerArchiveService(storage: storageB);
        final inspection = await importer.inspectImportFile(archiveFile.path);
        expect(inspection.hasStikerKuManifest, isTrue);
        expect(inspection.suggestedPackName, 'Sound Pack Ku');
        expect(inspection.suggestedAuthor, 'Rizxx');
        expect(inspection.audioCount, 1);

        final imported = await importer.executeImport(
          inspection: inspection,
          packName: inspection.suggestedPackName,
          author: inspection.suggestedAuthor,
        );
        expect(imported.length, 1);
        expect(imported.first.stickers.length, 1);
        final importedItem = imported.first.stickers.first;
        expect(importedItem.type, StickerType.withAudio);
        expect(importedItem.hasAudio, isTrue);
        expect(File(importedItem.audioPath!).existsSync(), isTrue);
        expect(imported.first.imageDataVersion, '2');
      } finally {
        if (rootA.existsSync()) await rootA.delete(recursive: true);
        if (rootB.existsSync()) await rootB.delete(recursive: true);
      }
    });

    test('Standard .wastickers auto-splits mixed static/animated and >30 batches', () async {
      final rootDir = await Directory.systemTemp.createTemp('stikerku_split_');
      try {
        final storage = StorageService(overrideRootDir: rootDir);
        final svc = StickerArchiveService(storage: storage);

        // 1. Mixed static + animated archive
        final staticSample = _createTestWebpBytes(animated: false);
        final animSample = _createTestWebpBytes(animated: true);
        final mixedZip = Archive()
          ..addFile(ArchiveFile.string('title.txt', 'Campur Pack'))
          ..addFile(ArchiveFile.string('author.txt', 'Maker'))
          ..addFile(ArchiveFile('01.webp', staticSample.length, staticSample))
          ..addFile(ArchiveFile('02.webp', staticSample.length, staticSample))
          ..addFile(ArchiveFile('03.webp', animSample.length, animSample));
        final mixedPath = '${rootDir.path}/mixed.wastickers';
        await File(mixedPath).writeAsBytes(ZipEncoder().encode(mixedZip));

        final mixedInspection = await svc.inspectImportFile(mixedPath);
        expect(mixedInspection.willSplitMixedTypes, isTrue);
        expect(mixedInspection.plannedPackCount, 2);

        final mixedPacks = await svc.executeImport(
          inspection: mixedInspection,
          packName: 'Campur Pack',
          author: 'Maker',
        );
        expect(mixedPacks.length, 2);
        expect(mixedPacks.where((p) => !p.isAnimated).first.stickerCount, 2);
        expect(mixedPacks.where((p) => p.isAnimated).first.stickerCount, 1);

        // 2. Over 30 static stickers (35 -> 30 + 5)
        final bigZip = Archive()
          ..addFile(ArchiveFile.string('title.txt', 'Jumbo Pack'))
          ..addFile(ArchiveFile.string('author.txt', 'Maker'));
        final staticBytes = _createTestWebpBytes(animated: false);
        for (var i = 0; i < 35; i++) {
          bigZip.addFile(
            ArchiveFile('stk_${i.toString().padLeft(2, '0')}.webp',
                staticBytes.length, staticBytes),
          );
        }
        final bigPath = '${rootDir.path}/jumbo.wastickers';
        await File(bigPath).writeAsBytes(ZipEncoder().encode(bigZip));

        final bigInspection = await svc.inspectImportFile(bigPath);
        expect(bigInspection.plannedPackCount, 2);
        final bigPacks = await svc.executeImport(
          inspection: bigInspection,
          packName: 'Jumbo Pack',
          author: 'Maker',
        );
        expect(bigPacks.length, 2);
        expect(bigPacks[0].stickerCount, 30);
        expect(bigPacks[1].stickerCount, 5);
      } finally {
        if (rootDir.existsSync()) await rootDir.delete(recursive: true);
      }
    });

    testWidgets('AudioTrimSheet renders waveform, slider, quick chips, and updates duration', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('stikerku_trim_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final audioFile = File('${tempDir.path}/clip.m4a')..writeAsBytesSync([1, 2, 3]);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: AudioTrimSheet(
              sourcePath: audioFile.path,
              title: 'Lagu Lucu.mp3',
              totalDurationMs: 24000,
              initialWaveform: List<double>.filled(48, 0.5),
              storage: StorageService(overrideRootDir: tempDir),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Potong Audio Stiker'), findsOneWidget);
      expect(find.byKey(const Key('audio_trim_range_slider')), findsOneWidget);
      expect(find.byKey(const Key('audio_trim_chip_3s')), findsOneWidget);
      expect(find.byKey(const Key('audio_trim_apply_btn')), findsOneWidget);
      expect(find.text('Durasi: 6.0 dtk'), findsOneWidget);

      await tester.tap(find.byKey(const Key('audio_trim_chip_3s')));
      await tester.pump();
      expect(find.text('Durasi: 3.0 dtk'), findsOneWidget);
    });

    testWidgets('ImportPreviewSheet and SoundStickerWaSheet render expected guides and controls', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('stikerku_sheets_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final pngFile = File('${tempDir.path}/s1.png')
        ..writeAsBytesSync(_createTestPngBytes());

      final inspection = ImportInspectionResult(
        sourceFilePath: '${tempDir.path}/demo.wastickers',
        stagingDirPath: tempDir.path,
        suggestedPackName: 'Meme Indo',
        suggestedAuthor: 'Warga +62',
        candidates: [
          ImportCandidateSticker(
            name: 'Ngakak',
            stagedImagePath: pngFile.path,
            stagedAudioPath: '${tempDir.path}/a.ogg',
            isAnimated: false,
            needsNormalization: true,
          ),
          ImportCandidateSticker(
            name: 'Joget',
            stagedImagePath: pngFile.path,
            isAnimated: true,
            needsNormalization: false,
          ),
        ],
        hasStikerKuManifest: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: ImportPreviewSheet(
              inspection: inspection,
              existingPacks: const [],
              archiveService: StickerArchiveService(
                storage: StorageService(overrideRootDir: tempDir),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Preview Import Stiker'), findsOneWidget);
      expect(find.byKey(const Key('import_auto_normalize_banner')), findsOneWidget);
      expect(find.byKey(const Key('import_pack_name_input')), findsOneWidget);
      expect(find.byKey(const Key('import_confirm_btn')), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const Scaffold(
            body: SoundStickerWaSheet(
              skipAutoPrepare: true,
              item: StickerItem(
                id: 's_wa',
                name: 'Teriak',
                imageFile: 's_wa.webp',
                type: StickerType.withAudio,
                audioPath: '/tmp/a.ogg',
                createdAtMs: 1000,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Kirim Sound Sticker Asli WA'), findsOneWidget);
      expect(find.byKey(const Key('companion_url_input')), findsNothing);
      expect(find.byKey(const Key('wa_pair_phone_input')), findsOneWidget);
      expect(find.byKey(const Key('wa_request_pair_btn')), findsOneWidget);
      expect(
        find.byKey(const Key('companion_send_sound_sticker_btn')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('sound_tab_gallery')));
      await tester.pump();
      expect(find.byKey(const Key('sound_sticker_open_wa_btn')), findsOneWidget);

      // Pairing-only mode from HomeScreen AppBar
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const Scaffold(
            body: SoundStickerWaSheet(skipAutoPrepare: true),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Tautkan WhatsApp (Di HP)'), findsOneWidget);
      expect(find.byKey(const Key('wa_pair_phone_input')), findsOneWidget);
      expect(
        find.byKey(const Key('companion_send_sound_sticker_btn')),
        findsNothing,
      );
    });

    test('WaNativeStatus, WaNativeSendResult, and EditorDocument HD mode parse cleanly', () {
      final st = WaNativeStatus.fromJson({
        'status': 'paired_idle',
        'paired': true,
        'connected': false,
        'userJid': '628123456789@s.whatsapp.net',
        'userName': 'Rizxx',
        'lastError': '',
      });
      expect(st.isPaired, isTrue);
      expect(st.isConnected, isFalse);
      expect(st.userName, 'Rizxx');
      expect(st.lastError, isNull);

      final stErr = WaNativeStatus.fromJson({
        'status': 'unpaired',
        'paired': false,
        'connected': false,
        'lastError': 'timeout',
        'logs': ['10:00:00 [WA] Bridge siap', '10:00:02 [WA] PairError: timeout'],
      });
      expect(stErr.lastError, 'timeout');
      expect(stErr.logs.length, 2);
      expect(stErr.logs.first, contains('Bridge siap'));

      final sendRes = WaNativeSendResult.fromJson({
        'ok': true,
        'messageId': 'MSG123',
        'targetJid': '628123456789@s.whatsapp.net',
        'soundSha256': 'hashBase64==',
      });
      expect(sendRes.ok, isTrue);
      expect(sendRes.messageId, 'MSG123');

      final doc = EditorDocument(
        sourceFramePaths: const ['a.png', 'b.png'],
        highQualitySoundSticker: true,
      );
      expect(doc.highQualitySoundSticker, isTrue);
      expect(doc.copyWith(highQualitySoundSticker: false).highQualitySoundSticker,
          isFalse);
    });

    testWidgets('CapCutVideoTimeline renders handles, clamps max 10s, and slides window preserving duration', (tester) async {
      RangeValues latestRange = const RangeValues(2.0, 7.0);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 340,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    return CapCutVideoTimeline(
                      totalSeconds: 20.0,
                      startSeconds: latestRange.start,
                      endSeconds: latestRange.end,
                      currentPositionSeconds: latestRange.start,
                      minClipSeconds: 0.4,
                      maxClipSeconds: 10.0,
                      thumbnailPaths: const [],
                      onRangeChanged: (r) => setState(() => latestRange = r),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('capcut_left_handle')), findsOneWidget);
      expect(find.byKey(const Key('capcut_right_handle')), findsOneWidget);
      expect(find.byKey(const Key('capcut_middle_window')), findsOneWidget);

      // Drag right handle far to the right -> clamps clip length to max 10.0s (2.0..12.0)
      await tester.drag(
        find.byKey(const Key('capcut_right_handle')),
        const Offset(220, 0),
      );
      await tester.pump();
      expect((latestRange.end - latestRange.start), closeTo(10.0, 0.05));

      // Drag middle selection block right -> shifts start and end equally while keeping 10.0s
      final prevStart = latestRange.start;
      await tester.drag(
        find.byKey(const Key('capcut_middle_window')),
        const Offset(60, 0),
      );
      await tester.pump();
      expect(latestRange.start, greaterThan(prevStart + 1.0));
      expect((latestRange.end - latestRange.start), closeTo(10.0, 0.05));
    });

    test('NativeBridgeService.waBridgeSendSoundSticker throws SEND_TIMEOUT when platform hangs', () async {
      const channel = MethodChannel('com.stikerku.stikerku/native');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'waBridgeSendSoundSticker') {
          return Completer<dynamic>().future;
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      await expectLater(
        () => NativeBridgeService.waBridgeSendSoundSticker(
          webpPath: '/tmp/sticker.webp',
          audioPath: '/tmp/audio.m4a',
          packId: 'pack_1',
          packName: 'Pack 1',
          publisher: 'StikerKu',
          emojis: const ['🔊'],
          durationMs: 3000,
          timeout: const Duration(milliseconds: 50),
        ),
        throwsA(
          isA<PlatformException>()
              .having((e) => e.code, 'code', 'SEND_TIMEOUT')
              .having((e) => e.message, 'message', contains('batas waktu')),
        ),
      );
    });

    testWidgets('ChangelogScreen renders releases and filters by category', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const ChangelogScreen(),
        ),
      );
      await tester.pump();

      expect(find.text('Riwayat Pembaruan'), findsOneWidget);
      expect(find.byKey(const Key('changelog_version_badge')), findsOneWidget);
      expect(find.text('v$appCurrentVersion'), findsNWidgets(2));
      expect(find.text('Terbaru'), findsOneWidget);
      expect(find.text('Halaman Riwayat Pembaruan (Changelog)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('changelog_filter_fix')));
      await tester.pump();
      expect(
        find.text('Perbaikan Audio Stiker "Tidak Dapat Memutar Suara"'),
        findsOneWidget,
      );
      expect(find.text('Halaman Riwayat Pembaruan (Changelog)'), findsNothing);

      await tester.tap(find.byKey(const Key('changelog_filter_feature')));
      await tester.pump();
      expect(find.text('Pemilih FPS Video Tinggi (Auto / 10 / 12 / 15 / 20 FPS)'), findsOneWidget);
      expect(
        find.text('Perbaikan Audio Stiker "Tidak Dapat Memutar Suara"'),
        findsNothing,
      );
    });

    test('VideoTrimScreen.estimateFrameCount supports >6 FPS up to 20 FPS (200 frames) and fast-path export', () async {
      // Legacy 6 FPS @10s (60 frames) is now replaced by 10 FPS Auto (100) and up to 20 FPS (200)
      expect(VideoTrimScreen.estimateFrameCount(10.0, 0), 100);
      expect(VideoTrimScreen.estimateFrameCount(5.0, 0), 60);
      expect(VideoTrimScreen.estimateFrameCount(2.0, 0), 30);
      expect(VideoTrimScreen.estimateFrameCount(10.0, 12), 120);
      expect(VideoTrimScreen.estimateFrameCount(10.0, 15), 150);
      expect(VideoTrimScreen.estimateFrameCount(10.0, 20), 200);

      final tempDir = Directory.systemTemp.createTempSync('stikerku_fastpath_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final frames = <String>[];
      final samplePng = _createTestPngBytes();
      for (var i = 0; i < 4; i++) {
        final p = '${tempDir.path}/src_$i.jpg';
        File(p).writeAsBytesSync(samplePng);
        frames.add(p);
      }

      final doc = EditorDocument(
        sourceFramePaths: frames,
        sourceFrameDurationMs: 50,
      );
      final outDir = '${tempDir.path}/out';
      final rendered = await StickerRenderer.renderAllExportFrames(
        doc: doc,
        outputDir: outDir,
      );
      expect(rendered.pngPaths.length, 4);
      expect(rendered.frameDurationMs, 50);
      expect(rendered.pngPaths.first.endsWith('.jpg'), isTrue);
    });

    testWidgets('StikerUI primitives render cleanly in Dark and Light themes', (tester) async {
      for (final mode in [ThemeMode.dark, ThemeMode.light]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme(),
            darkTheme: AppTheme.darkTheme(),
            themeMode: mode,
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    const SheetScaffoldHeader(
                      title: 'Judul Sheet',
                      subtitle: 'Subjudul informatif',
                      icon: Icons.auto_awesome_rounded,
                    ),
                    const SizedBox(height: 12),
                    StudioSurfaceCard(
                      accentColor: AppPrimitives.emerald500,
                      child: Column(
                        children: const [
                          StudioSectionHeader(title: 'Kesiapan Pack'),
                          SizedBox(height: 8),
                          StatusPill(
                            label: 'Siap ke WA',
                            icon: Icons.verified_rounded,
                            color: AppPrimitives.emerald500,
                          ),
                          SizedBox(height: 10),
                          WaReadinessBar(
                            current: 2,
                            requiredCount: 3,
                            helperText: 'Tambah 1 stiker lagi',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        StudioDockTile(
                          icon: Icons.auto_fix_high_rounded,
                          label: 'Hapus BG',
                          selected: true,
                          indicatorColor: AppPrimitives.emerald400,
                          onTap: () {},
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const SizedBox(
                      height: 160,
                      child: Stack(
                        children: [
                          StudioProcessingOverlay(
                            label: 'Menghapus background...',
                            subtitle: 'Isolate',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(
                      height: 220,
                      child: StudioSkeletonList(itemCount: 1),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Judul Sheet'), findsOneWidget);
        expect(find.text('KESIAPAN PACK'), findsOneWidget);
        expect(find.text('Siap ke WA'), findsOneWidget);
        expect(find.text('2/3'), findsOneWidget);
        expect(find.text('Hapus BG'), findsOneWidget);
        expect(find.text('Menghapus background...'), findsOneWidget);

        expect(StikerKuTokens.dark.surfaceInteractive, AppPrimitives.slate750);
        expect(StikerKuTokens.light.borderActive, AppPrimitives.emerald700);
      }
    });

    test('AppUpdateService compares semantic versions, prefers APK asset, and respects dismissed versions', () async {
      SharedPreferences.setMockInitialValues({});
      expect(AppUpdateService.isNewerVersion('1.2.0', 'v1.3.0'), isTrue);
      expect(AppUpdateService.isNewerVersion('1.2.0', '1.2.1'), isTrue);
      expect(AppUpdateService.isNewerVersion('1.2.0', 'v1.10.0'), isTrue);
      expect(AppUpdateService.isNewerVersion('1.2.0', 'v1.2.0+5'), isFalse);
      expect(AppUpdateService.isNewerVersion('1.2.0', 'v1.1.9'), isFalse);

      final mockRelease = {
        'tag_name': 'v1.3.0',
        'name': 'StikerKu v1.3.0',
        'body': 'Perbaikan Auto Cutout AI & optimasi APK.',
        'html_url': 'https://github.com/RizxxDev/Stickerku/releases/tag/v1.3.0',
        'assets': [
          {
            'name': 'stikerku-v1.3.0.apk',
            'browser_download_url':
                'https://github.com/RizxxDev/Stickerku/releases/download/v1.3.0/stikerku-v1.3.0.apk',
          },
        ],
      };

      final info = await AppUpdateService.checkForUpdate(
        currentVersion: '1.2.0',
        fetchLatestReleaseOverride: () async => mockRelease,
      );
      expect(info, isNotNull);
      expect(info!.latestVersion, '1.3.0');
      expect(info.isDirectApk, isTrue);
      expect(info.downloadUrl, endsWith('.apk'));

      await AppUpdateService.dismissVersion('1.3.0');
      expect(
        await AppUpdateService.checkForUpdate(
          currentVersion: '1.2.0',
          respectDismissed: true,
          fetchLatestReleaseOverride: () async => mockRelease,
        ),
        isNull,
      );
      expect(
        await AppUpdateService.checkForUpdate(
          currentVersion: '1.2.0',
          respectDismissed: false,
          fetchLatestReleaseOverride: () async => mockRelease,
        ),
        isNotNull,
      );
    });

    testWidgets('Offline guard alerts appear on Changelog update check and SoundStickerWaSheet when offline', (tester) async {
      NativeBridgeService.connectivityCheckerOverride = () async => false;
      addTearDown(() {
        NativeBridgeService.connectivityCheckerOverride = null;
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const ChangelogScreen(),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('changelog_check_update_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('no_internet_alert_dialog')), findsOneWidget);
      expect(find.text('Tidak Ada Koneksi Internet'), findsOneWidget);
      await tester.tap(find.byKey(const Key('no_internet_alert_ok_btn')));
      await tester.pumpAndSettle();

      // Switch to online with a newer version available -> shows Update dialog
      NativeBridgeService.connectivityCheckerOverride = () async => true;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: ChangelogScreen(
            onCheckUpdateOverride: () async => const AppUpdateInfo(
              currentVersion: '1.2.0',
              latestVersion: '1.3.0',
              releaseTitle: 'Rilis Baru v1.3.0',
              releaseNotes: 'Catatan rilis baru.',
              downloadUrl: 'https://github.com/RizxxDev/Stickerku/releases/latest',
              isDirectApk: false,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('changelog_check_update_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('app_update_alert_dialog')), findsOneWidget);
      expect(find.text('v1.2.0 → v1.3.0'), findsOneWidget);
      await tester.tap(find.byKey(const Key('app_update_later_btn')));
      await tester.pumpAndSettle();

      // Verify offline guard on SoundStickerWaSheet pairing & send
      await tester.pumpWidget(const SizedBox.shrink());
      NativeBridgeService.connectivityCheckerOverride = () async => false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const Scaffold(
            body: SoundStickerWaSheet(
              skipAutoPrepare: true,
              item: StickerItem(
                id: 's_off',
                name: 'Tes Offline',
                imageFile: 's_off.webp',
                type: StickerType.withAudio,
                audioPath: '/tmp/a.ogg',
                createdAtMs: 1000,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.enterText(
        find.byKey(const Key('wa_pair_phone_input')),
        '628123456789',
      );
      await tester.ensureVisible(find.byKey(const Key('wa_request_pair_btn')));
      await tester.tap(find.byKey(const Key('wa_request_pair_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('no_internet_alert_dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('no_internet_alert_ok_btn')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('companion_send_sound_sticker_btn')),
      );
      await tester.tap(find.byKey(const Key('companion_send_sound_sticker_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('no_internet_alert_dialog')), findsOneWidget);
      expect(
        find.textContaining('Anda tetap dapat memakai tab "Jalur Galeri (Offline)"'),
        findsOneWidget,
      );
    });

    test('SegmentationService.smartBorderCutout removes border background while keeping center object, and cleanupStaleTempCache prunes old cache only', () async {
      // Build 64x64 test image with uniform white background & red centered square subject
      final image = img.Image(width: 64, height: 64, numChannels: 4);
      img.fill(image, color: img.ColorRgba8(245, 245, 245, 255));
      for (var y = 18; y < 46; y++) {
        for (var x = 18; x < 46; x++) {
          image.setPixelRgba(x, y, 220, 40, 40, 255);
        }
      }
      final outBytes = await SegmentationService.smartBorderCutout(
        Uint8List.fromList(img.encodePng(image)),
      );
      expect(outBytes, isNotNull);
      final cutout = img.decodeImage(outBytes!)!;
      expect(cutout.getPixel(2, 2).a, 0);
      expect(cutout.getPixel(32, 32).a, greaterThan(220));

      final tempDir = Directory.systemTemp.createTempSync('stikerku_cleanup_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final staleFile = File('${tempDir.path}/seg_in_old.png')
        ..writeAsBytesSync(const [1, 2, 3])
        ..setLastModifiedSync(
          DateTime.now().subtract(const Duration(hours: 30)),
        );
      final freshDir = Directory('${tempDir.path}/vid_frames_new')..createSync();
      final deleted = await StorageService.cleanupStaleTempCache(
        maxAge: const Duration(hours: 24),
        overrideTempDir: tempDir,
      );
      expect(deleted, 1);
      expect(staleFile.existsSync(), isFalse);
      expect(freshDir.existsSync(), isTrue);
    });
  });
}
