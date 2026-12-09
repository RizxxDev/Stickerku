import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import '../models/sticker_item.dart';
import '../models/sticker_pack.dart';
import '../models/sticker_type.dart';
import 'native_bridge_service.dart';
import 'storage_service.dart';

/// Parsed RIFF WebP header and WhatsApp EXIF ("WA") metadata.
class WebpInspection {
  final bool isValidWebp;
  final bool isAnimated;
  final int width;
  final int height;
  final int fileSizeBytes;
  final bool needsNormalization;
  final Map<String, dynamic>? waExifJson;

  const WebpInspection({
    required this.isValidWebp,
    required this.isAnimated,
    required this.width,
    required this.height,
    required this.fileSizeBytes,
    required this.needsNormalization,
    this.waExifJson,
  });

  String? get soundSha256 => waExifJson?['sound-sha256']?.toString();
}

/// One candidate sticker discovered inside an imported file or archive.
class ImportCandidateSticker {
  final String name;
  final String stagedImagePath;
  final String? stagedAudioPath;
  final int audioDurationMs;
  final List<String> emojis;
  final bool isAnimated;
  final bool needsNormalization;
  final int frameDurationMs;

  const ImportCandidateSticker({
    required this.name,
    required this.stagedImagePath,
    this.stagedAudioPath,
    this.audioDurationMs = 0,
    this.emojis = const ['😀', '✨'],
    required this.isAnimated,
    required this.needsNormalization,
    this.frameDurationMs = 110,
  });

  bool get hasAudio => stagedAudioPath != null && stagedAudioPath!.isNotEmpty;
}

class ImportInspectionResult {
  final String sourceFilePath;
  final String stagingDirPath;
  final String suggestedPackName;
  final String suggestedAuthor;
  final String? stagedTrayPath;
  final List<ImportCandidateSticker> candidates;
  final bool hasStikerKuManifest;

  const ImportInspectionResult({
    required this.sourceFilePath,
    required this.stagingDirPath,
    required this.suggestedPackName,
    required this.suggestedAuthor,
    this.stagedTrayPath,
    required this.candidates,
    required this.hasStikerKuManifest,
  });

  int get staticCount => candidates.where((c) => !c.isAnimated).length;
  int get animatedCount => candidates.where((c) => c.isAnimated).length;
  int get audioCount => candidates.where((c) => c.hasAudio).length;
  int get needsNormalizationCount =>
      candidates.where((c) => c.needsNormalization).length;

  bool get willSplitMixedTypes => staticCount > 0 && animatedCount > 0;

  int get plannedPackCount {
    var packs = 0;
    if (staticCount > 0) {
      packs += (staticCount / StickerPack.maxWhatsAppStickers).ceil();
    }
    if (animatedCount > 0) {
      packs += (animatedCount / StickerPack.maxWhatsAppStickers).ceil();
    }
    return packs == 0 ? 1 : packs;
  }

  bool get isSinglePackStaticOnly => animatedCount == 0 && staticCount > 0;
  bool get isSinglePackAnimatedOnly => staticCount == 0 && animatedCount > 0;
}

class StickerArchiveService {
  static const int maxStaticWebpBytes = 98 * 1024;
  static const int maxAnimatedWebpBytes = 485 * 1024;
  static const String manifestFileName = 'stikerku_manifest.json';

  final StorageService storage;

  const StickerArchiveService({this.storage = const StorageService()});

  /// Inspects raw WebP RIFF chunks to detect dimensions, animation flags,
  /// WhatsApp size compliance, and WhatsApp EXIF ("WA") tag `0x5741`.
  static WebpInspection inspectWebpBytes(Uint8List bytes) {
    if (bytes.length < 16 ||
        ascii.decode(bytes.sublist(0, 4), allowInvalid: true) != 'RIFF' ||
        ascii.decode(bytes.sublist(8, 12), allowInvalid: true) != 'WEBP') {
      return WebpInspection(
        isValidWebp: false,
        isAnimated: false,
        width: 0,
        height: 0,
        fileSizeBytes: bytes.length,
        needsNormalization: true,
      );
    }

    final bd = ByteData.sublistView(bytes);
    var offset = 12;
    var isAnimated = false;
    var width = 0;
    var height = 0;
    Map<String, dynamic>? waExifJson;

    while (offset + 8 <= bytes.length) {
      final fourCc =
          ascii.decode(bytes.sublist(offset, offset + 4), allowInvalid: true);
      final chunkSize = bd.getUint32(offset + 4, Endian.little);
      final dataStart = offset + 8;
      final dataEnd = dataStart + chunkSize;
      if (chunkSize < 0 || dataEnd > bytes.length) break;

      if (fourCc == 'VP8X' && chunkSize >= 10) {
        final flags = bytes[dataStart];
        if ((flags & 0x02) != 0) isAnimated = true;
        width = 1 +
            (bytes[dataStart + 4] |
                (bytes[dataStart + 5] << 8) |
                (bytes[dataStart + 6] << 16));
        height = 1 +
            (bytes[dataStart + 7] |
                (bytes[dataStart + 8] << 8) |
                (bytes[dataStart + 9] << 16));
      } else if (fourCc == 'ANIM' || fourCc == 'ANMF') {
        isAnimated = true;
      } else if (fourCc == 'VP8 ' && chunkSize >= 10 && width == 0) {
        if (bytes[dataStart + 3] == 0x9D &&
            bytes[dataStart + 4] == 0x01 &&
            bytes[dataStart + 5] == 0x2A) {
          width = bd.getUint16(dataStart + 6, Endian.little) & 0x3FFF;
          height = bd.getUint16(dataStart + 8, Endian.little) & 0x3FFF;
        }
      } else if (fourCc == 'VP8L' && chunkSize >= 5 && width == 0) {
        if (bytes[dataStart] == 0x2F) {
          final bits = bd.getUint32(dataStart + 1, Endian.little);
          width = (bits & 0x3FFF) + 1;
          height = ((bits >> 14) & 0x3FFF) + 1;
        }
      } else if (fourCc == 'EXIF') {
        waExifJson ??= parseWhatsAppExifPayload(
          Uint8List.sublistView(bytes, dataStart, dataEnd),
        );
      }

      offset = dataEnd + (chunkSize & 1);
    }

    final sizeLimit = isAnimated ? maxAnimatedWebpBytes : maxStaticWebpBytes;
    final needsNorm = width != 512 || height != 512 || bytes.length > sizeLimit;

    return WebpInspection(
      isValidWebp: true,
      isAnimated: isAnimated,
      width: width,
      height: height,
      fileSizeBytes: bytes.length,
      needsNormalization: needsNorm,
      waExifJson: waExifJson,
    );
  }

  /// Parses TIFF Little-Endian ("II") or Big-Endian ("MM") EXIF payload looking
  /// for WhatsApp's custom tag `0x5741` ("WA").
  static Map<String, dynamic>? parseWhatsAppExifPayload(Uint8List exifBytes) {
    var base = 0;
    if (exifBytes.length >= 6 &&
        ascii.decode(exifBytes.sublist(0, 4), allowInvalid: true) == 'Exif') {
      base = 6;
    }
    if (base + 8 > exifBytes.length) return null;

    final b0 = exifBytes[base];
    final b1 = exifBytes[base + 1];
    Endian? endian;
    if (b0 == 0x49 && b1 == 0x49) {
      endian = Endian.little;
    } else if (b0 == 0x4D && b1 == 0x4D) {
      endian = Endian.big;
    }
    if (endian == null) return null;

    final bd = ByteData.sublistView(exifBytes, base);
    if (bd.getUint16(2, endian) != 42) return null;
    final ifdOffset = bd.getUint32(4, endian);
    if (ifdOffset + 2 > bd.lengthInBytes) return null;

    final entryCount = bd.getUint16(ifdOffset, endian);
    for (var i = 0; i < entryCount; i++) {
      final entryPos = ifdOffset + 2 + i * 12;
      if (entryPos + 12 > bd.lengthInBytes) break;
      final tag = bd.getUint16(entryPos, endian);
      if (tag == 0x5741) {
        final count = bd.getUint32(entryPos + 4, endian);
        final valOffset = bd.getUint32(entryPos + 8, endian);
        final jsonBytes = count <= 4
            ? Uint8List.sublistView(exifBytes, base + entryPos + 8, base + entryPos + 8 + count)
            : (valOffset + count <= bd.lengthInBytes
                ? Uint8List.sublistView(
                    exifBytes,
                    base + valOffset,
                    base + valOffset + count,
                  )
                : Uint8List(0));
        if (jsonBytes.isEmpty) return null;
        try {
          final decoded = jsonDecode(utf8.decode(jsonBytes));
          if (decoded is Map<String, dynamic>) return decoded;
        } catch (_) {
          return null;
        }
      }
    }
    return null;
  }

  /// Exports a full [StickerPack] into a `.wastickers` Extended ZIP archive
  /// (compatible with standard `.wastickers` apps while preserving StikerKu audio & metadata).
  Future<File> exportPackAsWastickers(StickerPack pack) async {
    final packDir = await storage.getPackDir(pack.identifier);
    final exportsDir = await storage.getExportsDir();
    final archive = Archive();

    void addUtf8(String name, String text) {
      final data = utf8.encode(text);
      archive.addFile(ArchiveFile(name, data.length, data));
    }

    addUtf8('title.txt', pack.name);
    addUtf8('author.txt', pack.author);

    final trayFile = File('${packDir.path}/${pack.trayImageFile}');
    if (await trayFile.exists()) {
      final trayBytes = await trayFile.readAsBytes();
      archive.addFile(ArchiveFile('tray.png', trayBytes.length, trayBytes));
    } else if (pack.stickers.isNotEmpty) {
      // Fallback tray icon generated purely in Dart if tray.png is missing
      final fallbackTray = _buildFallbackTrayPng(pack.stickers.first, packDir);
      if (fallbackTray != null) {
        archive.addFile(
          ArchiveFile('tray.png', fallbackTray.length, fallbackTray),
        );
      }
    }

    final manifestStickers = <Map<String, dynamic>>[];
    for (var i = 0; i < pack.stickers.length; i++) {
      final st = pack.stickers[i];
      final webpFile = File('${packDir.path}/${st.imageFile}');
      if (!await webpFile.exists()) continue;

      final webpBytes = await webpFile.readAsBytes();
      final archiveImageName = st.imageFile;
      archive.addFile(
        ArchiveFile(archiveImageName, webpBytes.length, webpBytes),
      );

      String? archiveAudioRelPath;
      if (st.hasAudio && await File(st.audioPath!).exists()) {
        final audioFile = File(st.audioPath!);
        final audioBytes = await audioFile.readAsBytes();
        final ext = st.audioPath!.split('.').last.toLowerCase();
        final safeExt = (ext == 'ogg' || ext == 'm4a' || ext == 'mp3' || ext == 'wav')
            ? ext
            : 'm4a';
        archiveAudioRelPath = 'audio/${st.id}_audio.$safeExt';
        archive.addFile(
          ArchiveFile(archiveAudioRelPath, audioBytes.length, audioBytes),
        );
      }

      manifestStickers.add({
        'id': st.id,
        'name': st.name,
        'image_file': archiveImageName,
        'emojis': st.emojis,
        'type': st.type.name,
        'audio_file': archiveAudioRelPath,
        'audio_duration_ms': st.audioDurationMs,
        'frame_duration_ms': st.frameDurationMs,
        'is_placeholder': st.isPlaceholder,
      });
    }

    final manifest = {
      'version': 1,
      'identifier': pack.identifier,
      'name': pack.name,
      'author': pack.author,
      'is_animated': pack.isAnimated,
      'stickers': manifestStickers,
    };
    addUtf8(manifestFileName, const JsonEncoder.withIndent('  ').convert(manifest));

    final zipBytes = ZipEncoder().encode(archive);
    final safeBase = _sanitizeFileName(pack.name);
    final outPath =
        '${exportsDir.path}/${safeBase}_${DateTime.now().millisecondsSinceEpoch}.wastickers';
    final outFile = File(outPath);
    await outFile.writeAsBytes(zipBytes, flush: true);
    return outFile;
  }

  Uint8List? _buildFallbackTrayPng(StickerItem first, Directory packDir) {
    final previewFile = first.previewPngPath != null
        ? File(first.previewPngPath!)
        : File('${packDir.path}/${first.imageFile}');
    if (!previewFile.existsSync()) return null;
    try {
      final decoded = img.decodeImage(previewFile.readAsBytesSync());
      if (decoded == null) return null;
      final resized = img.copyResize(decoded, width: 96, height: 96);
      return Uint8List.fromList(img.encodePng(resized));
    } catch (_) {
      return null;
    }
  }

  /// Inspects an incoming `.wastickers`, `.zip`, `.webp`, or image file and stages
  /// assets for preview before saving.
  Future<ImportInspectionResult> inspectImportFile(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw Exception('File import tidak ditemukan.');
    }
    final bytes = await file.readAsBytes();
    final lower = filePath.toLowerCase();
    final stageRoot = await _createStagingDir();
    final baseFileName =
        file.uri.pathSegments.isNotEmpty ? file.uri.pathSegments.last : 'Import';
    final cleanBaseName =
        baseFileName.replaceAll(RegExp(r'\.[^.]+$'), '').trim();

    // Detect ZIP header ('PK\x03\x04') even if extension is .wastickers / .stikerku / unknown
    final looksLikeZip = bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        (lower.endsWith('.wastickers') ||
            lower.endsWith('.stikerku') ||
            lower.endsWith('.zip') ||
            bytes[2] == 0x03);

    if (looksLikeZip) {
      return _inspectZipArchive(
        sourceFilePath: filePath,
        zipBytes: bytes,
        stageDir: stageRoot,
        fallbackName: cleanBaseName.isEmpty ? 'Pack Import' : cleanBaseName,
      );
    }

    // Single sticker (.webp) or raster image (.png / .jpg)
    final webpInfo = inspectWebpBytes(bytes);
    final ext = lower.contains('.') ? lower.split('.').last : 'png';
    final stagedImage = File('${stageRoot.path}/single_0.$ext');
    await stagedImage.writeAsBytes(bytes, flush: true);

    final exifName = webpInfo.waExifJson?['sticker-pack-name']?.toString();
    final exifAuthor =
        webpInfo.waExifJson?['sticker-pack-publisher']?.toString();
    final exifEmojis = (webpInfo.waExifJson?['emojis'] as List<dynamic>?)
        ?.map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList();

    return ImportInspectionResult(
      sourceFilePath: filePath,
      stagingDirPath: stageRoot.path,
      suggestedPackName:
          (exifName != null && exifName.trim().isNotEmpty)
              ? exifName.trim()
              : (cleanBaseName.isEmpty ? 'Stiker Import' : cleanBaseName),
      suggestedAuthor:
          (exifAuthor != null && exifAuthor.trim().isNotEmpty)
              ? exifAuthor.trim()
              : 'Import StikerKu',
      candidates: [
        ImportCandidateSticker(
          name: cleanBaseName.isEmpty ? 'Stiker Import' : cleanBaseName,
          stagedImagePath: stagedImage.path,
          emojis: (exifEmojis != null && exifEmojis.isNotEmpty)
              ? exifEmojis
              : const ['😀', '✨'],
          isAnimated: webpInfo.isAnimated,
          needsNormalization: !webpInfo.isValidWebp || webpInfo.needsNormalization,
        ),
      ],
      hasStikerKuManifest: false,
    );
  }

  Future<ImportInspectionResult> _inspectZipArchive({
    required String sourceFilePath,
    required Uint8List zipBytes,
    required Directory stageDir,
    required String fallbackName,
  }) async {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    final entriesByLowerPath = <String, ArchiveFile>{};
    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      final normalized = entry.name.replaceAll('\\', '/').trim();
      if (normalized.isEmpty || normalized.contains('..')) continue;
      entriesByLowerPath[normalized.toLowerCase()] = entry;
    }

    String packName = fallbackName;
    String author = 'Import StikerKu';
    String? stagedTrayPath;
    bool hasManifest = false;

    final titleEntry = _findEntryByBasename(entriesByLowerPath, 'title.txt');
    if (titleEntry != null) {
      final raw = utf8.decode(titleEntry.content as List<int>, allowMalformed: true).trim();
      if (raw.isNotEmpty) packName = raw;
    }
    final authorEntry = _findEntryByBasename(entriesByLowerPath, 'author.txt');
    if (authorEntry != null) {
      final raw = utf8.decode(authorEntry.content as List<int>, allowMalformed: true).trim();
      if (raw.isNotEmpty) author = raw;
    }

    final trayEntry = _findEntryByBasename(entriesByLowerPath, 'tray.png') ??
        _findEntryByBasename(entriesByLowerPath, 'tray.webp');
    if (trayEntry != null) {
      final ext = trayEntry.name.toLowerCase().endsWith('.webp') ? 'webp' : 'png';
      final trayOut = File('${stageDir.path}/tray.$ext');
      await trayOut.writeAsBytes(trayEntry.content as List<int>, flush: true);
      stagedTrayPath = trayOut.path;
    }

    final candidates = <ImportCandidateSticker>[];
    final manifestEntry = _findEntryByBasename(entriesByLowerPath, manifestFileName);

    if (manifestEntry != null) {
      try {
        final decoded = jsonDecode(
          utf8.decode(manifestEntry.content as List<int>),
        ) as Map<String, dynamic>;
        hasManifest = true;
        final mName = decoded['name']?.toString().trim();
        final mAuthor = decoded['author']?.toString().trim();
        if (mName != null && mName.isNotEmpty) packName = mName;
        if (mAuthor != null && mAuthor.isNotEmpty) author = mAuthor;

        final list = (decoded['stickers'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>();
        var idx = 0;
        for (final item in list) {
          final imgRel = item['image_file']?.toString() ?? '';
          final imgEntry = entriesByLowerPath[imgRel.toLowerCase()] ??
              _findEntryByBasename(entriesByLowerPath, imgRel.split('/').last);
          if (imgEntry == null) continue;

          final imgBytes = Uint8List.fromList(imgEntry.content as List<int>);
          final webpInfo = inspectWebpBytes(imgBytes);
          final ext = imgRel.contains('.') ? imgRel.split('.').last : 'webp';
          final imgOut = File('${stageDir.path}/stk_${idx++}.$ext');
          await imgOut.writeAsBytes(imgBytes, flush: true);

          String? audioOutPath;
          final audioRel = item['audio_file']?.toString();
          if (audioRel != null && audioRel.isNotEmpty) {
            final audioEntry = entriesByLowerPath[audioRel.toLowerCase()] ??
                _findEntryByBasename(entriesByLowerPath, audioRel.split('/').last);
            if (audioEntry != null) {
              final aExt = audioRel.contains('.') ? audioRel.split('.').last : 'm4a';
              final audioOut = File('${stageDir.path}/aud_${idx - 1}.$aExt');
              await audioOut.writeAsBytes(
                audioEntry.content as List<int>,
                flush: true,
              );
              audioOutPath = audioOut.path;
            }
          }

          final emojis = (item['emojis'] as List<dynamic>?)
                  ?.map((e) => e.toString())
                  .where((e) => e.isNotEmpty)
                  .toList() ??
              const ['😀', '✨'];

          candidates.add(
            ImportCandidateSticker(
              name: item['name']?.toString() ?? 'Stiker $idx',
              stagedImagePath: imgOut.path,
              stagedAudioPath: audioOutPath,
              audioDurationMs:
                  (item['audio_duration_ms'] as num?)?.toInt() ?? 0,
              emojis: emojis.isEmpty ? const ['😀', '✨'] : emojis,
              isAnimated: item['type'] == StickerType.animated.name ||
                  item['type'] == StickerType.animatedWithAudio.name ||
                  webpInfo.isAnimated,
              needsNormalization:
                  !webpInfo.isValidWebp || webpInfo.needsNormalization,
              frameDurationMs:
                  (item['frame_duration_ms'] as num?)?.toInt() ?? 110,
            ),
          );
        }
      } catch (_) {
        hasManifest = false;
      }
    }

    // Fallback for standard .wastickers / arbitrary ZIP without stikerku_manifest.json
    if (candidates.isEmpty) {
      var idx = 0;
      final sortedEntries = entriesByLowerPath.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      for (final pair in sortedEntries) {
        final key = pair.key;
        final baseName = key.split('/').last;
        if (baseName.startsWith('tray.')) continue;
        if (!(baseName.endsWith('.webp') ||
            baseName.endsWith('.png') ||
            baseName.endsWith('.jpg') ||
            baseName.endsWith('.jpeg'))) {
          continue;
        }
        final rawBytes = Uint8List.fromList(pair.value.content as List<int>);
        final webpInfo = inspectWebpBytes(rawBytes);
        final ext = baseName.split('.').last;
        final outFile = File('${stageDir.path}/stk_${idx++}.$ext');
        await outFile.writeAsBytes(rawBytes, flush: true);

        final exifEmojis = (webpInfo.waExifJson?['emojis'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList();

        candidates.add(
          ImportCandidateSticker(
            name: baseName.replaceAll(RegExp(r'\.[^.]+$'), ''),
            stagedImagePath: outFile.path,
            emojis: (exifEmojis != null && exifEmojis.isNotEmpty)
                ? exifEmojis
                : const ['😀', '✨'],
            isAnimated: webpInfo.isAnimated,
            needsNormalization:
                !webpInfo.isValidWebp || webpInfo.needsNormalization,
          ),
        );
      }
    }

    if (candidates.isEmpty) {
      throw Exception('Tidak ada gambar stiker yang ditemukan di dalam file.');
    }

    return ImportInspectionResult(
      sourceFilePath: sourceFilePath,
      stagingDirPath: stageDir.path,
      suggestedPackName: packName,
      suggestedAuthor: author,
      stagedTrayPath: stagedTrayPath,
      candidates: candidates,
      hasStikerKuManifest: hasManifest,
    );
  }

  ArchiveFile? _findEntryByBasename(
    Map<String, ArchiveFile> entries,
    String basename,
  ) {
    final target = basename.toLowerCase();
    for (final e in entries.entries) {
      if (e.key == target || e.key.endsWith('/$target')) {
        return e.value;
      }
    }
    return null;
  }

  /// Imports inspected candidates into [storage], normalizing non-compliant assets
  /// and automatically splitting mixed static/animated or >30 sticker batches.
  Future<List<StickerPack>> executeImport({
    required ImportInspectionResult inspection,
    required String packName,
    required String author,
    String? mergeIntoPackId,
  }) async {
    final trimmedName = packName.trim().isEmpty
        ? inspection.suggestedPackName
        : packName.trim();
    final trimmedAuthor = author.trim().isEmpty
        ? inspection.suggestedAuthor
        : author.trim();

    final savedPacks = <StickerPack>[];
    final existingPacks = await storage.loadPacks();
    final mergeTarget = mergeIntoPackId == null
        ? null
        : existingPacks
            .where((p) => p.identifier == mergeIntoPackId)
            .firstOrNull;

    final staticList =
        inspection.candidates.where((c) => !c.isAnimated).toList();
    final animatedList =
        inspection.candidates.where((c) => c.isAnimated).toList();
    final needsTypeSuffix = staticList.isNotEmpty && animatedList.isNotEmpty;

    Future<void> importGroup(
      List<ImportCandidateSticker> group, {
      required bool isAnimatedGroup,
    }) async {
      if (group.isEmpty) return;
      var cursor = 0;

      // Fill mergeTarget first if compatible and has remaining slots
      if (mergeTarget != null &&
          mergeTarget.isAnimated == isAnimatedGroup &&
          !mergeTarget.isFull) {
        final take = (StickerPack.maxWhatsAppStickers - mergeTarget.stickerCount)
            .clamp(0, group.length);
        if (take > 0) {
          final batch = group.sublist(0, take);
          final updated = await _writeBatchToPack(
            targetPack: mergeTarget,
            batch: batch,
            stagedTrayPath: inspection.stagedTrayPath,
          );
          savedPacks.add(updated);
          cursor = take;
        }
      }

      var partIndex = 1;
      while (cursor < group.length) {
        final end = (cursor + StickerPack.maxWhatsAppStickers)
            .clamp(0, group.length);
        final batch = group.sublist(cursor, end);
        final typeLabel = isAnimatedGroup ? 'Bergerak' : 'Statis';
        final suffixParts = <String>[
          if (needsTypeSuffix) typeLabel,
          if (group.length > StickerPack.maxWhatsAppStickers) 'Part $partIndex',
        ];
        final resolvedName = suffixParts.isEmpty
            ? trimmedName
            : '$trimmedName (${suffixParts.join(' • ')})';

        final newPack = StickerPack(
          identifier: StickerPack.createSafeIdentifier(resolvedName),
          name: resolvedName,
          author: trimmedAuthor,
          isAnimated: isAnimatedGroup,
          createdAtMs: DateTime.now().millisecondsSinceEpoch + partIndex,
        );
        final persisted = await _writeBatchToPack(
          targetPack: newPack,
          batch: batch,
          stagedTrayPath: inspection.stagedTrayPath,
        );
        savedPacks.add(persisted);
        cursor = end;
        partIndex++;
      }
    }

    await importGroup(staticList, isAnimatedGroup: false);
    await importGroup(animatedList, isAnimatedGroup: true);

    // Clean temporary staging dir safely
    try {
      final dir = Directory(inspection.stagingDirPath);
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {
    }

    return savedPacks;
  }

  Future<StickerPack> _writeBatchToPack({
    required StickerPack targetPack,
    required List<ImportCandidateSticker> batch,
    String? stagedTrayPath,
  }) async {
    final packDir = await storage.getPackDir(targetPack.identifier);
    final mergedStickers = List<StickerItem>.from(targetPack.stickers);

    for (var i = 0; i < batch.length; i++) {
      final candidate = batch[i];
      final stamp = DateTime.now().millisecondsSinceEpoch + i;
      final stickerId = 'imp_$stamp';
      final webpFileName = '$stickerId.webp';
      final webpOutPath = '${packDir.path}/$webpFileName';

      String? persistedAudioPath;
      if (candidate.hasAudio && await File(candidate.stagedAudioPath!).exists()) {
        final aExt = candidate.stagedAudioPath!.split('.').last;
        final destAudio = '${packDir.path}/${stickerId}_audio.$aExt';
        await File(candidate.stagedAudioPath!).copy(destAudio);
        persistedAudioPath = destAudio;
      }

      if (!candidate.isAnimated && candidate.needsNormalization) {
        await _normalizeStaticToWebp(
          inputPath: candidate.stagedImagePath,
          outputPath: webpOutPath,
          exifMetadata: {
            'packId': targetPack.identifier,
            'packName': targetPack.name,
            'publisher': targetPack.author,
            'emojis': candidate.emojis,
            'audioPath': ?persistedAudioPath,
          },
        );
      } else {
        await File(candidate.stagedImagePath).copy(webpOutPath);
      }

      final previewPngPath = '${packDir.path}/${stickerId}_preview.png';
      await _generatePreviewPng(
        webpOrImagePath: webpOutPath,
        fallbackInputPath: candidate.stagedImagePath,
        outputPngPath: previewPngPath,
      );

      final hasAudio = persistedAudioPath != null;
      mergedStickers.add(
        StickerItem(
          id: stickerId,
          name: candidate.name,
          imageFile: webpFileName,
          emojis: candidate.emojis,
          type: StickerType.fromFlags(
            isAnimated: candidate.isAnimated,
            hasAudio: hasAudio,
          ),
          audioPath: persistedAudioPath,
          audioDurationMs: candidate.audioDurationMs,
          previewPngPath: previewPngPath,
          renderedFramePaths: [previewPngPath],
          frameDurationMs: candidate.frameDurationMs,
          createdAtMs: stamp,
        ),
      );
    }

    final trayPath = '${packDir.path}/${targetPack.trayImageFile}';
    if (!await File(trayPath).exists()) {
      final traySource = stagedTrayPath ?? mergedStickers.first.previewPngPath;
      if (traySource != null && await File(traySource).exists()) {
        await _generateTrayIcon(traySource, trayPath);
      }
    }

    return storage.upsertPack(targetPack.copyWith(stickers: mergedStickers));
  }

  Future<void> _normalizeStaticToWebp({
    required String inputPath,
    required String outputPath,
    required Map<String, dynamic> exifMetadata,
  }) async {
    if (Platform.isAndroid) {
      try {
        await NativeBridgeService.encodeStaticWebP(
          inputPath: inputPath,
          outputPath: outputPath,
          exifMetadata: exifMetadata,
        );
        return;
      } catch (_) {
      }
    }
    await File(inputPath).copy(outputPath);
  }

  Future<void> _generatePreviewPng({
    required String webpOrImagePath,
    required String fallbackInputPath,
    required String outputPngPath,
  }) async {
    if (Platform.isAndroid) {
      try {
        await NativeBridgeService.renderFirstFrameToPng(
          inputPath: webpOrImagePath,
          outputPath: outputPngPath,
        );
        return;
      } catch (_) {
      }
    }
    try {
      final bytes = await File(fallbackInputPath).readAsBytes();
      final decoded = img.decodeImage(bytes);
      if (decoded != null) {
        final resized = img.copyResize(decoded, width: 512, height: 512);
        await File(outputPngPath).writeAsBytes(img.encodePng(resized));
        return;
      }
    } catch (_) {
    }
    await File(fallbackInputPath).copy(outputPngPath);
  }

  Future<void> _generateTrayIcon(String sourcePath, String trayPath) async {
    if (Platform.isAndroid) {
      try {
        await NativeBridgeService.createTrayIcon(
          inputPath: sourcePath,
          outputPath: trayPath,
        );
        return;
      } catch (_) {
      }
    }
    try {
      final decoded = img.decodeImage(await File(sourcePath).readAsBytes());
      if (decoded != null) {
        final resized = img.copyResize(decoded, width: 96, height: 96);
        await File(trayPath).writeAsBytes(img.encodePng(resized));
        return;
      }
    } catch (_) {
    }
    await File(sourcePath).copy(trayPath);
  }

  Future<Directory> _createStagingDir() async {
    Directory baseDir;
    if (storage.overrideRootDir != null) {
      baseDir = storage.overrideRootDir!.parent;
    } else {
      try {
        baseDir = await getTemporaryDirectory();
      } catch (_) {
        baseDir = Directory.systemTemp;
      }
    }
    final dir = Directory(
      '${baseDir.path}/import_stage_${DateTime.now().microsecondsSinceEpoch}',
    );
    await dir.create(recursive: true);
    return dir;
  }

  String _sanitizeFileName(String input) {
    final cleaned = input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return cleaned.isEmpty ? 'stikerku_pack' : cleaned;
  }
}
