import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class NativeBridgeService {
  static const MethodChannel _channel =
      MethodChannel('com.stikerku.stikerku/native');

  /// Returns Android's filesDir/sticker_packs directory (shared with StickerContentProvider).
  static Future<Directory> getStickerPacksRootDir() async {
    if (Platform.isAndroid) {
      try {
        final path = await _channel.invokeMethod<String>('getStickerPacksDir');
        if (path != null && path.isNotEmpty) {
          final dir = Directory(path);
          if (!await dir.exists()) {
            await dir.create(recursive: true);
          }
          return dir;
        }
      } on MissingPluginException {
        // Fallback during widget tests or non-Android environments.
      }
    }
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/sticker_packs');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static Future<int> encodeStaticWebP({
    required String inputPath,
    required String outputPath,
  }) async {
    final result = await _channel.invokeMethod<int>('encodeStaticWebP', {
      'inputPath': inputPath,
      'outputPath': outputPath,
    });
    return result ?? 0;
  }

  static Future<int> createTrayIcon({
    required String inputPath,
    required String outputPath,
  }) async {
    final result = await _channel.invokeMethod<int>('createTrayIcon', {
      'inputPath': inputPath,
      'outputPath': outputPath,
    });
    return result ?? 0;
  }

  static Future<int> encodeAnimatedWebP({
    required List<String> framePaths,
    required int frameDurationMs,
    required String outputPath,
  }) async {
    final result = await _channel.invokeMethod<int>('encodeAnimatedWebP', {
      'framePaths': framePaths,
      'frameDurationMs': frameDurationMs,
      'outputPath': outputPath,
    });
    return result ?? 0;
  }

  static Future<List<String>> extractVideoFrames({
    required String videoPath,
    required int startMs,
    required int endMs,
    required int fps,
    required String outputDir,
  }) async {
    final result = await _channel.invokeMethod<List<dynamic>>(
      'extractVideoFrames',
      {
        'videoPath': videoPath,
        'startMs': startMs,
        'endMs': endMs,
        'fps': fps,
        'outputDir': outputDir,
      },
    );
    return result?.map((e) => e.toString()).toList() ?? [];
  }

  static Future<String?> extractAudioFromVideo({
    required String videoPath,
    required int startMs,
    required int endMs,
    required String outputPath,
  }) async {
    return _channel.invokeMethod<String>('extractAudioFromVideo', {
      'videoPath': videoPath,
      'startMs': startMs,
      'endMs': endMs,
      'outputPath': outputPath,
    });
  }

  static Future<String> createLoopingMp4WithAudio({
    required List<String> framePaths,
    required int frameDurationMs,
    required String audioPath,
    required String outputPath,
  }) async {
    final result =
        await _channel.invokeMethod<String>('createLoopingMp4WithAudio', {
      'framePaths': framePaths,
      'frameDurationMs': frameDurationMs,
      'audioPath': audioPath,
      'outputPath': outputPath,
    });
    if (result == null || result.isEmpty) {
      throw Exception('Gagal membuat klip video MP4 bersuara.');
    }
    return result;
  }

  static Future<Map<String, bool>> checkWhatsAppInstalled() async {
    try {
      final result =
          await _channel.invokeMethod<Map<dynamic, dynamic>>('isWhatsAppInstalled');
      return {
        'whatsapp': result?['whatsapp'] == true,
        'whatsappBusiness': result?['whatsappBusiness'] == true,
        'any': result?['any'] == true,
      };
    } catch (_) {
      return {'whatsapp': false, 'whatsappBusiness': false, 'any': false};
    }
  }

  /// Launches the official WhatsApp ENABLE_STICKER_PACK intent.
  static Future<Map<String, dynamic>> addStickerPackToWhatsApp({
    required String identifier,
    required String name,
  }) async {
    final result = await _channel
        .invokeMethod<Map<dynamic, dynamic>>('addStickerPackToWhatsApp', {
      'identifier': identifier,
      'name': name,
    });
    return {
      'added': result?['added'] == true,
      'cancelled': result?['cancelled'] == true,
    };
  }

  /// Shares an exported MP4 or Audio file directly to WhatsApp (with share_plus fallback).
  static Future<void> shareFileToWhatsApp({
    required String filePath,
    required String mimeType,
    String caption = '',
  }) async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('shareFileToWhatsApp', {
          'filePath': filePath,
          'mimeType': mimeType,
          'caption': caption,
        });
        return;
      } catch (_) {
        // Fall through to generic system share sheet
      }
    }
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(filePath, mimeType: mimeType)],
        text: caption.isEmpty ? null : caption,
      ),
    );
  }
}
