import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/sticker_item.dart';
import '../models/sticker_pack.dart';
import '../models/sticker_type.dart';
import 'native_bridge_service.dart';
import 'sticker_renderer.dart';

class StorageService {
  static const String _prefLastAuthor = 'stikerku_last_author';
  static const String _packsIndexFileName = 'packs.json';

  final Directory? overrideRootDir;

  const StorageService({this.overrideRootDir});

  Future<Directory> getRootDir() async {
    if (overrideRootDir != null) {
      if (!await overrideRootDir!.exists()) {
        await overrideRootDir!.create(recursive: true);
      }
      return overrideRootDir!;
    }
    return NativeBridgeService.getStickerPacksRootDir();
  }

  Future<Directory> getPackDir(String packIdentifier) async {
    final root = await getRootDir();
    final dir = Directory('${root.path}/$packIdentifier');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> getExportsDir() async {
    final root = await getRootDir();
    final parent = root.parent;
    final dir = Directory('${parent.path}/exports');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> getAudioDir() async {
    final root = await getRootDir();
    final parent = root.parent;
    final dir = Directory('${parent.path}/audio');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<String> getLastAuthor() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefLastAuthor) ?? '';
  }

  Future<void> saveLastAuthor(String author) async {
    final trimmed = author.trim();
    if (trimmed.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefLastAuthor, trimmed);
  }

  Future<List<StickerPack>> loadPacks() async {
    final root = await getRootDir();
    final file = File('${root.path}/$_packsIndexFileName');
    if (!await file.exists()) return [];
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final list = (decoded['sticker_packs'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(StickerPack.fromJson)
          .toList();
      list.sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
      return list;
    } catch (_) {
      return [];
    }
  }

  Future<void> savePacks(List<StickerPack> packs) async {
    final root = await getRootDir();
    final file = File('${root.path}/$_packsIndexFileName');
    final payload = {
      'sticker_packs': packs.map((p) => p.toJson()).toList(),
    };
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(payload));
  }

  Future<StickerPack> upsertPack(StickerPack pack) async {
    final packs = await loadPacks();
    final idx = packs.indexWhere((p) => p.identifier == pack.identifier);
    final nextVersion = (int.tryParse(pack.imageDataVersion) ?? 1) + 1;
    final updated = pack.copyWith(imageDataVersion: nextVersion.toString());
    if (idx >= 0) {
      packs[idx] = updated;
    } else {
      packs.insert(0, updated);
    }
    await savePacks(packs);
    return updated;
  }

  Future<void> deletePack(String packIdentifier) async {
    final packs = await loadPacks();
    packs.removeWhere((p) => p.identifier == packIdentifier);
    await savePacks(packs);
    final dir = await getPackDir(packIdentifier);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  Future<StickerPack?> deleteStickerFromPack({
    required String packIdentifier,
    required String stickerId,
  }) async {
    final packs = await loadPacks();
    final idx = packs.indexWhere((p) => p.identifier == packIdentifier);
    if (idx < 0) return null;
    final pack = packs[idx];
    final target = pack.stickers.where((s) => s.id == stickerId).firstOrNull;
    final remaining = pack.stickers.where((s) => s.id != stickerId).toList();

    if (target != null) {
      final packDir = await getPackDir(packIdentifier);
      final webpFile = File('${packDir.path}/${target.imageFile}');
      if (await webpFile.exists()) {
        await webpFile.delete();
      }
    }

    if (remaining.isEmpty) {
      await deletePack(packIdentifier);
      return null;
    }

    final updated = pack.copyWith(
      stickers: remaining,
      imageDataVersion: ((int.tryParse(pack.imageDataVersion) ?? 1) + 1).toString(),
    );
    packs[idx] = updated;
    await savePacks(packs);
    return updated;
  }

  /// Generates temporary placeholder stickers (static or animated) to fill a pack
  /// up to WhatsApp's mandatory minimum of 3 stickers so users can test immediately.
  Future<StickerPack> fillPlaceholdersForWhatsApp(StickerPack pack) async {
    if (pack.missingForWhatsApp <= 0) return pack;

    final packDir = await getPackDir(pack.identifier);
    final updatedStickers = List<StickerItem>.from(pack.stickers);
    final missingCount = pack.missingForWhatsApp;
    final labels = ['StikerKu ✨', 'Pack Ready 💚', 'WA Fun 🔥'];
    final accents = [
      const Color(0xFF25D366),
      const Color(0xFF8C6EFF),
      const Color(0xFFFFB300),
    ];

    for (var i = 0; i < missingCount; i++) {
      final stamp = DateTime.now().millisecondsSinceEpoch + i;
      final stickerId = 'ph_$stamp';
      final webpName = '$stickerId.webp';
      final webpPath = '${packDir.path}/$webpName';
      final label = labels[i % labels.length];
      final color = accents[i % accents.length];

      if (pack.isAnimated) {
        final framePaths = <String>[];
        for (var f = 0; f < 6; f++) {
          final pngBytes = await StickerRenderer.renderPlaceholderPng(
            label: label,
            accentColor: color,
            phase: f / 6.0,
          );
          final frameFile = File('${packDir.path}/${stickerId}_f$f.png');
          await frameFile.writeAsBytes(pngBytes);
          framePaths.add(frameFile.path);
        }
        await NativeBridgeService.encodeAnimatedWebP(
          framePaths: framePaths,
          frameDurationMs: 130,
          outputPath: webpPath,
        );
        final previewPng = framePaths.first;
        // Clean extra temp frames except preview
        for (var f = 1; f < framePaths.length; f++) {
          final fFile = File(framePaths[f]);
          if (await fFile.exists()) await fFile.delete();
        }
        updatedStickers.add(
          StickerItem(
            id: stickerId,
            name: 'Placeholder ${i + 1}',
            imageFile: webpName,
            emojis: const ['✨', '💚'],
            type: StickerType.animated,
            previewPngPath: previewPng,
            isPlaceholder: true,
            createdAtMs: stamp,
          ),
        );
      } else {
        final pngBytes = await StickerRenderer.renderPlaceholderPng(
          label: label,
          accentColor: color,
          phase: 0.0,
        );
        final pngFile = File('${packDir.path}/$stickerId.png');
        await pngFile.writeAsBytes(pngBytes);
        await NativeBridgeService.encodeStaticWebP(
          inputPath: pngFile.path,
          outputPath: webpPath,
        );
        updatedStickers.add(
          StickerItem(
            id: stickerId,
            name: 'Placeholder ${i + 1}',
            imageFile: webpName,
            emojis: const ['✨', '💚'],
            type: StickerType.noAudio,
            previewPngPath: pngFile.path,
            isPlaceholder: true,
            createdAtMs: stamp,
          ),
        );
      }
    }

    final updatedPack = pack.copyWith(stickers: updatedStickers);
    return upsertPack(updatedPack);
  }

  /// Resolves the full path to a sticker's WebP file inside its pack folder.
  Future<String> resolveStickerFilePath(
    String packIdentifier,
    String imageFile,
  ) async {
    final packDir = await getPackDir(packIdentifier);
    return '${packDir.path}/$imageFile';
  }

  static const List<String> _staleTempPrefixes = [
    'vid_thumbs_',
    'vid_frames_',
    'gif_frames_',
    'seg_in_',
    'wa_sound_',
    'wa_audio_cache',
    'preview_',
    'incoming_imports',
    'export_',
    'stikerku_',
  ];

  /// Removes StikerKu temporary cache files/directories older than [maxAge].
  static Future<int> cleanupStaleTempCache({
    Duration maxAge = const Duration(hours: 24),
    Directory? overrideTempDir,
  }) async {
    var deleted = 0;
    try {
      final dir = overrideTempDir ?? await getTemporaryDirectory();
      if (!await dir.exists()) return 0;
      final cutoff = DateTime.now().subtract(maxAge);
      await for (final entity in dir.list(followLinks: false)) {
        final name = entity.uri.pathSegments
            .where((s) => s.isNotEmpty)
            .lastOrNull ??
            entity.path.split(Platform.pathSeparator).last;
        final matchesPrefix =
            _staleTempPrefixes.any((prefix) => name.startsWith(prefix));
        if (!matchesPrefix) continue;
        try {
          final stat = await entity.stat();
          if (stat.modified.isBefore(cutoff)) {
            await entity.delete(recursive: true);
            deleted++;
          }
        } catch (_) {
          // Ignore locked or already-removed temp entries
        }
      }
    } catch (_) {
      return deleted;
    }
    return deleted;
  }
}
