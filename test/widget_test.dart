import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:stikerku/models/editor_layer.dart';
import 'package:stikerku/models/sticker_item.dart';
import 'package:stikerku/models/sticker_pack.dart';
import 'package:stikerku/models/sticker_type.dart';
import 'package:stikerku/screens/editor_screen.dart';
import 'package:stikerku/screens/finalize_sticker_screen.dart';
import 'package:stikerku/screens/home_screen.dart';
import 'package:stikerku/screens/opening_splash_screen.dart';
import 'package:stikerku/services/segmentation_service.dart';
import 'package:stikerku/services/sticker_renderer.dart';
import 'package:stikerku/services/storage_service.dart';
import 'package:stikerku/services/theme_service.dart';
import 'package:stikerku/theme/app_theme.dart';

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
      expect(find.byKey(const Key('home_quick_create_photo')), findsOneWidget);
      expect(find.byKey(const Key('home_filter_all')), findsOneWidget);
      expect(find.byKey(const Key('home_filter_noAudio')), findsOneWidget);
      expect(find.byKey(const Key('home_filter_withAudio')), findsOneWidget);
      expect(find.byKey(const Key('home_filter_animated')), findsOneWidget);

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
          home: HomeScreen(storage: storage, themeController: themeCtrl),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
        if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
      }

      expect(find.text('Meme Kantor'), findsOneWidget);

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

      expect(find.text('Nama Stiker & Author By'), findsOneWidget);
      expect(find.byKey(const Key('finalize_step_indicator')), findsOneWidget);
      expect(find.byKey(const Key('input_sticker_name')), findsOneWidget);
      expect(find.byKey(const Key('input_author_by')), findsOneWidget);
      expect(find.byKey(const Key('input_pack_name')), findsOneWidget);
      expect(find.byKey(const Key('finalize_save_btn')), findsOneWidget);
    });
  });
}
