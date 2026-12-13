import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class IncomingFilePayload {
  final String path;
  final String fileName;
  final String mimeType;

  const IncomingFilePayload({
    required this.path,
    required this.fileName,
    required this.mimeType,
  });
}

class TrimmedAudioResult {
  final String path;
  final int durationMs;
  final String sha256Base64;
  final String format;

  const TrimmedAudioResult({
    required this.path,
    required this.durationMs,
    required this.sha256Base64,
    required this.format,
  });
}

class ExtractedVideoResult {
  final List<String> framePaths;
  final int frameDurationMs;
  final int clipDurationMs;

  const ExtractedVideoResult({
    required this.framePaths,
    required this.frameDurationMs,
    this.clipDurationMs = 0,
  });
}

class WaNativeStatus {
  final String status;
  final bool paired;
  final bool connected;
  final String? userJid;
  final String? userName;
  final int cooldownSec;
  final int rateLimitSec;
  final String? lastError;
  final List<String> logs;

  const WaNativeStatus({
    required this.status,
    required this.paired,
    required this.connected,
    this.userJid,
    this.userName,
    this.cooldownSec = 0,
    this.rateLimitSec = 0,
    this.lastError,
    this.logs = const [],
  });

  bool get isPaired => paired || connected;
  bool get isConnected => connected;

  factory WaNativeStatus.fromJson(Map<String, dynamic> json) {
    final rawErr = json['lastError']?.toString();
    final rawLogs = json['logs'] as List<dynamic>?;
    return WaNativeStatus(
      status: json['status']?.toString() ?? 'unpaired',
      paired: json['paired'] == true,
      connected: json['connected'] == true,
      userJid: json['userJid']?.toString(),
      userName: json['userName']?.toString(),
      cooldownSec: (json['cooldownSec'] as num?)?.toInt() ?? 0,
      rateLimitSec: (json['rateLimitSec'] as num?)?.toInt() ?? 0,
      lastError: (rawErr != null && rawErr.isNotEmpty) ? rawErr : null,
      logs: rawLogs?.map((e) => e.toString()).toList() ?? const [],
    );
  }
}

class WaNativeSendResult {
  final bool ok;
  final String? messageId;
  final String? targetJid;
  final String? soundSha256;

  const WaNativeSendResult({
    required this.ok,
    this.messageId,
    this.targetJid,
    this.soundSha256,
  });

  factory WaNativeSendResult.fromJson(Map<String, dynamic> json) {
    return WaNativeSendResult(
      ok: json['ok'] == true,
      messageId: json['messageId']?.toString(),
      targetJid: json['targetJid']?.toString(),
      soundSha256: json['soundSha256']?.toString(),
    );
  }
}

class NativeBridgeService {
  static const MethodChannel _channel =
      MethodChannel('com.stikerku.stikerku/native');
  static const String _targetPhonePrefKey = 'stikerku_wa_target_phone';
  static void Function(IncomingFilePayload payload)? _incomingListener;
  static bool _handlerRegistered = false;
  static Future<bool> Function()? connectivityCheckerOverride;

  static void _ensureMethodCallHandler() {
    if (_handlerRegistered) return;
    _handlerRegistered = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onIncomingFile' && call.arguments is Map) {
        final map = call.arguments as Map<dynamic, dynamic>;
        final path = map['path']?.toString() ?? '';
        final fileName = map['fileName']?.toString() ?? 'import.wastickers';
        final mimeType =
            map['mimeType']?.toString() ?? 'application/octet-stream';
        if (path.isNotEmpty) {
          _incomingListener?.call(
            IncomingFilePayload(
              path: path,
              fileName: fileName,
              mimeType: mimeType,
            ),
          );
        }
      }
    });
  }

  static void setIncomingFileListener(
    void Function(IncomingFilePayload payload)? listener,
  ) {
    _ensureMethodCallHandler();
    _incomingListener = listener;
  }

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
    Map<String, dynamic>? exifMetadata,
  }) async {
    final result = await _channel.invokeMethod<int>('encodeStaticWebP', {
      'inputPath': inputPath,
      'outputPath': outputPath,
      'exifMetadata': ?exifMetadata,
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
    Map<String, dynamic>? exifMetadata,
    int? maxBytes,
  }) async {
    final result = await _channel.invokeMethod<int>('encodeAnimatedWebP', {
      'framePaths': framePaths,
      'frameDurationMs': frameDurationMs,
      'outputPath': outputPath,
      'exifMetadata': ?exifMetadata,
      'maxBytes': ?maxBytes,
    });
    return result ?? 0;
  }

  static Future<String> renderFirstFrameToPng({
    required String inputPath,
    required String outputPath,
  }) async {
    final res = await _channel.invokeMethod<String>('renderFirstFrameToPng', {
      'inputPath': inputPath,
      'outputPath': outputPath,
    });
    return res ?? outputPath;
  }

  static Future<int> getAudioDurationMs(String audioPath) async {
    try {
      final ms = await _channel.invokeMethod<int>('getAudioDurationMs', {
        'audioPath': audioPath,
      });
      return ms ?? 3000;
    } on MissingPluginException {
      return 3000;
    }
  }

  static Future<TrimmedAudioResult> trimAudioForSticker({
    required String inputPath,
    required int startMs,
    required int endMs,
    required String outputBasePath,
  }) async {
    final res = await _channel
        .invokeMethod<Map<dynamic, dynamic>>('trimAudioForSticker', {
      'inputPath': inputPath,
      'startMs': startMs,
      'endMs': endMs,
      'outputBasePath': outputBasePath,
    });
    if (res == null || res['path'] == null) {
      throw Exception('Gagal memotong audio stiker.');
    }
    return TrimmedAudioResult(
      path: res['path'].toString(),
      durationMs: (res['durationMs'] as num?)?.toInt() ?? (endMs - startMs),
      sha256Base64: res['sha256Base64']?.toString() ?? '',
      format: res['format']?.toString() ?? 'm4a',
    );
  }

  static Future<List<double>> extractAudioWaveform(
    String audioPath, {
    int sampleCount = 48,
  }) async {
    try {
      final raw = await _channel
          .invokeMethod<List<dynamic>>('extractAudioWaveform', {
        'audioPath': audioPath,
        'sampleCount': sampleCount,
      });
      if (raw == null || raw.isEmpty) {
        return List<double>.filled(sampleCount, 0.35);
      }
      return raw.map((e) => (e as num).toDouble().clamp(0.08, 1.0)).toList();
    } catch (_) {
      return List<double>.filled(sampleCount, 0.35);
    }
  }

  static Future<String> saveFileToDownloads({
    required String sourcePath,
    required String fileName,
    required String mimeType,
    String subFolder = 'StikerKu',
  }) async {
    if (!Platform.isAndroid) {
      return sourcePath;
    }
    final res = await _channel.invokeMethod<String>('saveFileToDownloads', {
      'sourcePath': sourcePath,
      'fileName': fileName,
      'mimeType': mimeType,
      'subFolder': subFolder,
    });
    return res ?? 'Downloads/$subFolder/$fileName';
  }

  static Future<String> saveSoundStickerClipToGallery({
    required List<String> framePaths,
    required int frameDurationMs,
    required String audioPath,
    required String fileName,
  }) async {
    final res =
        await _channel.invokeMethod<String>('saveSoundStickerClipToGallery', {
      'framePaths': framePaths,
      'frameDurationMs': frameDurationMs,
      'audioPath': audioPath,
      'fileName': fileName,
    });
    return res ?? 'Movies/StikerKu/$fileName';
  }

  static Future<bool> openWhatsApp() async {
    try {
      final ok = await _channel.invokeMethod<bool>('openWhatsApp');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  /// Checks whether the device has validated internet connectivity.
  static Future<bool> isInternetAvailable() async {
    final override = connectivityCheckerOverride;
    if (override != null) {
      return override();
    }
    if (Platform.isAndroid) {
      try {
        final ok = await _channel.invokeMethod<bool>('isInternetAvailable');
        return ok ?? false;
      } on MissingPluginException {
        return true;
      } catch (_) {
        return false;
      }
    }
    try {
      final result = await InternetAddress.lookup('github.com')
          .timeout(const Duration(seconds: 2));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Opens an external HTTP/HTTPS URL using Android's browser intent.
  static Future<bool> openExternalUrl(String url) async {
    final trimmed = url.trim();
    if (!(trimmed.startsWith('https://') || trimmed.startsWith('http://'))) {
      return false;
    }
    try {
      final ok = await _channel.invokeMethod<bool>('openExternalUrl', {
        'url': trimmed,
      });
      return ok == true;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<IncomingFilePayload?> consumePendingIncomingFile() async {
    if (!Platform.isAndroid) return null;
    try {
      final map = await _channel
          .invokeMethod<Map<dynamic, dynamic>>('consumePendingIncomingFile');
      if (map == null || map['path'] == null) return null;
      return IncomingFilePayload(
        path: map['path'].toString(),
        fileName: map['fileName']?.toString() ?? 'import.wastickers',
        mimeType: map['mimeType']?.toString() ?? 'application/octet-stream',
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> shareFileGeneric({
    required String filePath,
    required String mimeType,
    String? text,
    String? subject,
  }) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(filePath, mimeType: mimeType)],
        text: (text == null || text.isEmpty) ? null : text,
        subject: (subject == null || subject.isEmpty) ? null : subject,
      ),
    );
  }

  static Future<List<String>> extractVideoTimelineThumbnails({
    required String videoPath,
    int count = 10,
    required String outputDir,
  }) async {
    try {
      final result = await _channel.invokeMethod<List<dynamic>>(
        'extractVideoTimelineThumbnails',
        {
          'videoPath': videoPath,
          'count': count,
          'outputDir': outputDir,
        },
      );
      return result?.map((e) => e.toString()).toList() ?? [];
    } catch (_) {
      return [];
    }
  }

  static Future<ExtractedVideoResult> extractVideoFrames({
    required String videoPath,
    required int startMs,
    required int endMs,
    required int fps,
    required String outputDir,
    String fitMode = 'crop',
  }) async {
    final result = await _channel.invokeMethod<dynamic>(
      'extractVideoFrames',
      {
        'videoPath': videoPath,
        'startMs': startMs,
        'endMs': endMs,
        'fps': fps,
        'outputDir': outputDir,
        'fitMode': fitMode,
      },
    );
    if (result is Map) {
      final rawFrames = result['framePaths'] as List<dynamic>? ?? const [];
      final frames = rawFrames.map((e) => e.toString()).toList();
      final dur = (result['frameDurationMs'] as num?)?.toInt() ?? 110;
      final clip = (result['clipDurationMs'] as num?)?.toInt() ??
          (endMs - startMs).clamp(300, 10000);
      return ExtractedVideoResult(
        framePaths: frames,
        frameDurationMs: dur,
        clipDurationMs: clip,
      );
    }
    if (result is List) {
      final frames = result.map((e) => e.toString()).toList();
      final clip = (endMs - startMs).clamp(300, 10000);
      final dur = frames.isNotEmpty ? (clip ~/ frames.length).clamp(33, 350) : 110;
      return ExtractedVideoResult(
        framePaths: frames,
        frameDurationMs: dur,
        clipDurationMs: clip,
      );
    }
    return const ExtractedVideoResult(framePaths: [], frameDurationMs: 110);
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

  static Future<String> getSavedWaTargetPhone() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_targetPhonePrefKey) ?? '';
  }

  static Future<void> saveWaTargetPhone(String phone) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_targetPhonePrefKey, phone.trim());
  }

  static Future<WaNativeStatus> waBridgeGetStatus() async {
    try {
      final raw = await _channel.invokeMethod<dynamic>('waBridgeGetStatus');
      if (raw is String && raw.isNotEmpty) {
        return WaNativeStatus.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      }
      if (raw is Map) {
        return WaNativeStatus.fromJson(Map<String, dynamic>.from(raw));
      }
    } on MissingPluginException {
      return const WaNativeStatus(
        status: 'unpaired',
        paired: false,
        connected: false,
      );
    } catch (_) {
      // Fallback below
    }
    return const WaNativeStatus(
      status: 'unpaired',
      paired: false,
      connected: false,
    );
  }

  static Future<String> waBridgeRequestPairingCode(String phone) async {
    try {
      final code = await _channel.invokeMethod<String>(
        'waBridgeRequestPairingCode',
        {'phone': phone.trim()},
      );
      if (code == null || code.isEmpty) {
        throw Exception('Gagal mendapatkan kode pairing dari WhatsApp.');
      }
      return code;
    } on PlatformException catch (e) {
      throw Exception(e.message ?? e.code);
    }
  }

  static Future<void> waBridgeLogout() async {
    try {
      await _channel.invokeMethod('waBridgeLogout');
    } on PlatformException catch (e) {
      throw Exception(e.message ?? e.code);
    }
  }

  static Future<WaNativeSendResult> waBridgeSendSoundSticker({
    required String webpPath,
    required String audioPath,
    required String packId,
    required String packName,
    required String publisher,
    required List<String> emojis,
    required int durationMs,
    String targetPhone = '',
    Duration timeout = const Duration(seconds: 120),
  }) async {
    try {
      final raw = await _channel.invokeMethod<dynamic>(
        'waBridgeSendSoundSticker',
        {
          'webpPath': webpPath,
          'audioPath': audioPath,
          'packId': packId,
          'packName': packName,
          'publisher': publisher,
          'emojis': emojis,
          'durationMs': durationMs,
          'targetPhone': targetPhone.trim(),
        },
      ).timeout(timeout);
      if (raw is String && raw.isNotEmpty) {
        return WaNativeSendResult.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      }
      if (raw is Map) {
        return WaNativeSendResult.fromJson(Map<String, dynamic>.from(raw));
      }
      throw Exception('Respons pengiriman Sound Sticker kosong.');
    } on TimeoutException {
      throw PlatformException(
        code: 'SEND_TIMEOUT',
        message:
            'Pengiriman stiker melebihi batas waktu (${timeout.inSeconds} detik). Periksa Log Koneksi atau pakai Jalur Galeri (Offline).',
      );
    } on PlatformException {
      rethrow;
    }
  }
}
