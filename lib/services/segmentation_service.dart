import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:google_mlkit_selfie_segmentation/google_mlkit_selfie_segmentation.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

class SegmentationService {
  /// Runs Google ML Kit Selfie Segmentation offline to automatically remove
  /// background from portraits/people and returns a transparent PNG byte array.
  static Future<Uint8List?> autoCutoutPortrait(Uint8List sourceImageBytes) async {
    final decoded = img.decodeImage(sourceImageBytes);
    if (decoded == null) return null;

    // Normalize size to max 1024px for fast accurate ML Kit segmentation
    final working = (decoded.width > 1024 || decoded.height > 1024)
        ? img.copyResize(
            decoded,
            width: decoded.width >= decoded.height ? 1024 : null,
            height: decoded.height > decoded.width ? 1024 : null,
          )
        : decoded;

    final tempDir = await getTemporaryDirectory();
    final tempFile = File(
      '${tempDir.path}/seg_in_${DateTime.now().millisecondsSinceEpoch}.png',
    );
    await tempFile.writeAsBytes(img.encodePng(working));

    final segmenter = SelfieSegmenter(
      mode: SegmenterMode.single,
      enableRawSizeMask: false,
    );

    try {
      final inputImage = InputImage.fromFilePath(tempFile.path);
      final mask = await segmenter.processImage(inputImage);
      if (mask == null || mask.confidences.isEmpty) {
        return null;
      }

      final rgba = working.convert(numChannels: 4);
      final w = rgba.width;
      final h = rgba.height;
      final maskW = mask.width;
      final maskH = mask.height;
      final conf = mask.confidences;

      var foregroundPixels = 0;
      for (var y = 0; y < h; y++) {
        final my = ((y * maskH) ~/ h).clamp(0, maskH - 1);
        for (var x = 0; x < w; x++) {
          final mx = ((x * maskW) ~/ w).clamp(0, maskW - 1);
          final score = conf[my * maskW + mx];
          final pixel = rgba.getPixel(x, y);
          // Smooth edge feathering between 0.35 and 0.65 confidence
          double factor;
          if (score <= 0.35) {
            factor = 0.0;
          } else if (score >= 0.65) {
            factor = 1.0;
            foregroundPixels++;
          } else {
            factor = (score - 0.35) / 0.30;
            foregroundPixels++;
          }
          final newAlpha = (pixel.a * factor).round().clamp(0, 255);
          rgba.setPixelRgba(
            x,
            y,
            pixel.r.toInt(),
            pixel.g.toInt(),
            pixel.b.toInt(),
            newAlpha,
          );
        }
      }

      // If ML Kit didn't detect any human/foreground subject, return null so UI notifies user
      if (foregroundPixels < (w * h * 0.01)) {
        return null;
      }

      return Uint8List.fromList(img.encodePng(rgba));
    } finally {
      await segmenter.close();
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
    }
  }

  /// Magic Wand background removal: flood-fills contiguous pixels similar in
  /// color to the tapped coordinate (`normalizedTap` in 0.0..1.0) and sets alpha = 0.
  static Uint8List? magicWandCutout({
    required Uint8List sourceImageBytes,
    required Offset normalizedTap,
    int tolerance = 48,
  }) {
    final decoded = img.decodeImage(sourceImageBytes);
    if (decoded == null) return null;

    final rgba = decoded.convert(numChannels: 4);
    final w = rgba.width;
    final h = rgba.height;

    final startX = (normalizedTap.dx * w).round().clamp(0, w - 1);
    final startY = (normalizedTap.dy * h).round().clamp(0, h - 1);

    final seed = rgba.getPixel(startX, startY);
    if (seed.a == 0) {
      return Uint8List.fromList(img.encodePng(rgba));
    }

    final seedR = seed.r.toInt();
    final seedG = seed.g.toInt();
    final seedB = seed.b.toInt();
    final tolSq = tolerance * tolerance * 3;

    final visited = Uint8List(w * h);
    final queue = Queue<int>();
    final startIdx = startY * w + startX;
    visited[startIdx] = 1;
    queue.add(startIdx);

    while (queue.isNotEmpty) {
      final idx = queue.removeFirst();
      final cx = idx % w;
      final cy = idx ~/ w;
      final p = rgba.getPixel(cx, cy);
      if (p.a == 0) continue;

      final dr = p.r.toInt() - seedR;
      final dg = p.g.toInt() - seedG;
      final db = p.b.toInt() - seedB;
      final distSq = dr * dr + dg * dg + db * db;
      if (distSq > tolSq) continue;

      // Softly feather pixels near the tolerance threshold
      final ratio = math.sqrt(distSq / tolSq);
      final newAlpha = ratio > 0.82 ? ((ratio - 0.82) / 0.18 * 140).round() : 0;
      rgba.setPixelRgba(cx, cy, p.r.toInt(), p.g.toInt(), p.b.toInt(), newAlpha);

      if (cx > 0) {
        final n = idx - 1;
        if (visited[n] == 0) {
          visited[n] = 1;
          queue.add(n);
        }
      }
      if (cx + 1 < w) {
        final n = idx + 1;
        if (visited[n] == 0) {
          visited[n] = 1;
          queue.add(n);
        }
      }
      if (cy > 0) {
        final n = idx - w;
        if (visited[n] == 0) {
          visited[n] = 1;
          queue.add(n);
        }
      }
      if (cy + 1 < h) {
        final n = idx + w;
        if (visited[n] == 0) {
          visited[n] = 1;
          queue.add(n);
        }
      }
    }

    return Uint8List.fromList(img.encodePng(rgba));
  }
}
