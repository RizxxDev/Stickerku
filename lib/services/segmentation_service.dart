import 'dart:collection';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:google_mlkit_selfie_segmentation/google_mlkit_selfie_segmentation.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

enum AutoCutoutMethod { portraitAi, smartObjectFallback }

class AutoCutoutResult {
  final Uint8List pngBytes;
  final AutoCutoutMethod method;

  const AutoCutoutResult({
    required this.pngBytes,
    required this.method,
  });
}

class SegmentationService {
  static const int _maxProcessingDim = 1024;

  static img.Image _decodeBakeAndCap(Uint8List bytes) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw const FormatException('Gagal membaca gambar sumber.');
    }
    final baked = img.bakeOrientation(decoded);
    if (baked.width <= _maxProcessingDim && baked.height <= _maxProcessingDim) {
      return baked;
    }
    return img.copyResize(
      baked,
      width: baked.width >= baked.height ? _maxProcessingDim : null,
      height: baked.height > baked.width ? _maxProcessingDim : null,
    );
  }

  /// Runs Google ML Kit Selfie Segmentation offline for human portraits and
  /// returns transparent PNG bytes, falling back to smart border background
  /// removal for non-human subjects (objects, memes, pets, logos).
  static Future<Uint8List?> autoCutoutPortrait(Uint8List sourceImageBytes) async {
    final res = await autoCutoutSmart(sourceImageBytes);
    return res?.pngBytes;
  }

  static Future<AutoCutoutResult?> autoCutoutSmart(
    Uint8List sourceImageBytes,
  ) async {
    Uint8List normalizedPng;
    try {
      normalizedPng = await Isolate.run(() {
        final working = _decodeBakeAndCap(sourceImageBytes);
        return Uint8List.fromList(img.encodePng(working));
      });
    } on FormatException {
      return null;
    }

    final mlResult = await _tryMlKitPortraitMask(normalizedPng);
    if (mlResult != null) {
      return AutoCutoutResult(
        pngBytes: mlResult,
        method: AutoCutoutMethod.portraitAi,
      );
    }

    final fallbackBytes = await smartBorderCutout(normalizedPng);
    if (fallbackBytes != null) {
      return AutoCutoutResult(
        pngBytes: fallbackBytes,
        method: AutoCutoutMethod.smartObjectFallback,
      );
    }
    return null;
  }

  static Future<Uint8List?> _tryMlKitPortraitMask(Uint8List normalizedPng) async {
    File? tempFile;
    SelfieSegmenter? segmenter;
    try {
      final tempDir = await getTemporaryDirectory();
      tempFile = File(
        '${tempDir.path}/seg_in_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await tempFile.writeAsBytes(normalizedPng);

      segmenter = SelfieSegmenter(
        mode: SegmenterMode.single,
        enableRawSizeMask: true,
      );
      final inputImage = InputImage.fromFilePath(tempFile.path);
      final mask = await segmenter.processImage(inputImage);
      if (mask == null ||
          mask.confidences.isEmpty ||
          mask.width <= 0 ||
          mask.height <= 0) {
        return null;
      }

      final conf = Float64List.fromList(mask.confidences);
      final maskW = mask.width;
      final maskH = mask.height;

      return await Isolate.run(
        () => _applyBilinearMask(normalizedPng, conf, maskW, maskH),
      );
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    } finally {
      try {
        await segmenter?.close();
      } catch (_) {}
      try {
        if (tempFile != null && await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {}
    }
  }

  static Uint8List? _applyBilinearMask(
    Uint8List normalizedPng,
    Float64List conf,
    int maskW,
    int maskH,
  ) {
    final decoded = img.decodeImage(normalizedPng);
    if (decoded == null) return null;
    final rgba = decoded.convert(numChannels: 4);
    final w = rgba.width;
    final h = rgba.height;
    final totalPixels = w * h;
    if (totalPixels == 0 || conf.length < maskW * maskH) return null;

    var foregroundPixels = 0;
    for (var y = 0; y < h; y++) {
      final fy = ((y + 0.5) * maskH / h - 0.5).clamp(0.0, maskH - 1.0);
      final y0 = fy.floor();
      final y1 = math.min(y0 + 1, maskH - 1);
      final wy = fy - y0;

      for (var x = 0; x < w; x++) {
        final fx = ((x + 0.5) * maskW / w - 0.5).clamp(0.0, maskW - 1.0);
        final x0 = fx.floor();
        final x1 = math.min(x0 + 1, maskW - 1);
        final wx = fx - x0;

        final c00 = conf[y0 * maskW + x0];
        final c10 = conf[y0 * maskW + x1];
        final c01 = conf[y1 * maskW + x0];
        final c11 = conf[y1 * maskW + x1];

        final top = c00 + (c10 - c00) * wx;
        final bottom = c01 + (c11 - c01) * wx;
        final score = top + (bottom - top) * wy;

        double factor;
        if (score <= 0.30) {
          factor = 0.0;
        } else if (score >= 0.72) {
          factor = 1.0;
        } else {
          final t = (score - 0.30) / 0.42;
          factor = t * t * (3.0 - 2.0 * t); // smoothstep edge feathering
        }

        if (factor >= 0.45) {
          foregroundPixels++;
        }

        final pixel = rgba.getPixel(x, y);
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

    // Must detect a portrait subject AND actually remove a meaningful portion of background.
    if (foregroundPixels < totalPixels * 0.015 ||
        foregroundPixels > totalPixels * 0.985) {
      return null;
    }
    return Uint8List.fromList(img.encodePng(rgba));
  }

  /// Smart offline fallback for non-human subjects (cats, memes, logos, products):
  /// samples perimeter colors, computes an adaptive border tolerance, flood-fills
  /// contiguous background inward with edge feathering, and smooths silhouette alpha.
  static Future<Uint8List?> smartBorderCutout(Uint8List sourceImageBytes) {
    return Isolate.run(() => _smartBorderCutoutSync(sourceImageBytes));
  }

  static Uint8List? _smartBorderCutoutSync(Uint8List sourceImageBytes) {
    img.Image working;
    try {
      working = _decodeBakeAndCap(sourceImageBytes);
    } on FormatException {
      return null;
    }

    final rgba = working.convert(numChannels: 4);
    final w = rgba.width;
    final h = rgba.height;
    final total = w * h;
    if (w < 8 || h < 8) return null;

    // Collect opaque perimeter samples to identify dominant border color(s).
    final borderR = <int>[];
    final borderG = <int>[];
    final borderB = <int>[];
    final borderIndices = <int>[];

    void addPerimeter(int x, int y) {
      final p = rgba.getPixel(x, y);
      final idx = y * w + x;
      borderIndices.add(idx);
      if (p.a > 20) {
        borderR.add(p.r.toInt());
        borderG.add(p.g.toInt());
        borderB.add(p.b.toInt());
      }
    }

    for (var x = 0; x < w; x++) {
      addPerimeter(x, 0);
      addPerimeter(x, h - 1);
    }
    for (var y = 1; y < h - 1; y++) {
      addPerimeter(0, y);
      addPerimeter(w - 1, y);
    }
    if (borderR.isEmpty) return null;

    // Primary cluster = median border RGB; secondary cluster = furthest strong border color.
    int medianChannel(List<int> vals) {
      final sorted = List<int>.from(vals)..sort();
      return sorted[sorted.length ~/ 2];
    }

    final bg1R = medianChannel(borderR);
    final bg1G = medianChannel(borderG);
    final bg1B = medianChannel(borderB);

    final dists1 = <double>[];
    var farIdx = -1;
    var maxDistSq = 0;
    for (var i = 0; i < borderR.length; i++) {
      final dr = borderR[i] - bg1R;
      final dg = borderG[i] - bg1G;
      final db = borderB[i] - bg1B;
      final dSq = dr * dr + dg * dg + db * db;
      dists1.add(math.sqrt(dSq.toDouble()));
      if (dSq > maxDistSq) {
        maxDistSq = dSq;
        farIdx = i;
      }
    }

    // Estimate spread from lower 70% of perimeter samples for adaptive tolerance.
    final sortedDists = List<double>.from(dists1)..sort();
    final refDist = sortedDists[(sortedDists.length * 0.70).floor()];
    final tolerance = (refDist * 1.45 + 28.0).clamp(28.0, 68.0);
    final tolSq = tolerance * tolerance * 3.0;
    final stepTolSq = 46 * 46 * 3; // prevents bleed across crisp foreground edges

    int? bg2R;
    int? bg2G;
    int? bg2B;
    if (farIdx >= 0 && maxDistSq > tolSq) {
      final candR = borderR[farIdx];
      final candG = borderG[farIdx];
      final candB = borderB[farIdx];
      var support = 0;
      for (var i = 0; i < borderR.length; i++) {
        final dr = borderR[i] - candR;
        final dg = borderG[i] - candG;
        final db = borderB[i] - candB;
        if (dr * dr + dg * dg + db * db <= tolSq) support++;
      }
      if (support >= borderR.length * 0.15) {
        bg2R = candR;
        bg2G = candG;
        bg2B = candB;
      }
    }

    double minClusterDistSq(int r, int g, int b) {
      final dr1 = r - bg1R;
      final dg1 = g - bg1G;
      final db1 = b - bg1B;
      final d1 = (dr1 * dr1 + dg1 * dg1 + db1 * db1).toDouble();
      if (bg2R == null) return d1;
      final dr2 = r - bg2R;
      final dg2 = g - bg2G!;
      final db2 = b - bg2B!;
      final d2 = (dr2 * dr2 + dg2 * dg2 + db2 * db2).toDouble();
      return d1 < d2 ? d1 : d2;
    }

    final visited = Uint8List(total);
    final queue = Queue<int>();
    for (final idx in borderIndices) {
      if (visited[idx] != 0) continue;
      final x = idx % w;
      final y = idx ~/ w;
      final p = rgba.getPixel(x, y);
      if (p.a == 0 ||
          minClusterDistSq(p.r.toInt(), p.g.toInt(), p.b.toInt()) <= tolSq) {
        visited[idx] = 1;
        queue.add(idx);
      }
    }

    if (queue.isEmpty) return null;

    var removedPixels = 0;
    while (queue.isNotEmpty) {
      final idx = queue.removeFirst();
      final cx = idx % w;
      final cy = idx ~/ w;
      final p = rgba.getPixel(cx, cy);
      if (p.a == 0) {
        // Still allow traversal across transparent margin to reach background.
      } else {
        final distSq =
            minClusterDistSq(p.r.toInt(), p.g.toInt(), p.b.toInt());
        if (distSq > tolSq) continue;

        final ratio = math.sqrt(distSq / tolSq);
        final newAlpha =
            ratio > 0.78 ? ((ratio - 0.78) / 0.22 * 135).round() : 0;
        rgba.setPixelRgba(
          cx,
          cy,
          p.r.toInt(),
          p.g.toInt(),
          p.b.toInt(),
          newAlpha.clamp(0, p.a.toInt()),
        );
        if (newAlpha < 128) removedPixels++;
      }

      void tryEnqueue(int nx, int ny) {
        final nIdx = ny * w + nx;
        if (visited[nIdx] != 0) return;
        final np = rgba.getPixel(nx, ny);
        if (p.a > 0 && np.a > 0) {
          final dr = np.r.toInt() - p.r.toInt();
          final dg = np.g.toInt() - p.g.toInt();
          final db = np.b.toInt() - p.b.toInt();
          if (dr * dr + dg * dg + db * db > stepTolSq) return;
        }
        visited[nIdx] = 1;
        queue.add(nIdx);
      }

      if (cx > 0) tryEnqueue(cx - 1, cy);
      if (cx + 1 < w) tryEnqueue(cx + 1, cy);
      if (cy > 0) tryEnqueue(cx, cy - 1);
      if (cy + 1 < h) tryEnqueue(cx, cy + 1);
    }

    // Require meaningful background removal while keeping the subject intact.
    final remainingPixels = total - removedPixels;
    if (removedPixels < total * 0.05 || remainingPixels < total * 0.04) {
      return null;
    }

    // One-pass 3x3 edge alpha smoothing to soften remaining jagged boundary pixels.
    final origAlpha = Uint8List(total);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        origAlpha[y * w + x] = rgba.getPixel(x, y).a.toInt();
      }
    }
    for (var y = 1; y < h - 1; y++) {
      for (var x = 1; x < w - 1; x++) {
        final aCenter = origAlpha[y * w + x];
        final hasZeroNeighbor = origAlpha[(y - 1) * w + x] == 0 ||
            origAlpha[(y + 1) * w + x] == 0 ||
            origAlpha[y * w + (x - 1)] == 0 ||
            origAlpha[y * w + (x + 1)] == 0;
        if (!hasZeroNeighbor || aCenter == 0) continue;

        var sum = 0;
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            sum += origAlpha[(y + dy) * w + (x + dx)];
          }
        }
        final blended = ((aCenter * 3 + (sum ~/ 9) * 2) ~/ 5).clamp(0, 255);
        final p = rgba.getPixel(x, y);
        rgba.setPixelRgba(
          x,
          y,
          p.r.toInt(),
          p.g.toInt(),
          p.b.toInt(),
          blended,
        );
      }
    }

    return Uint8List.fromList(img.encodePng(rgba));
  }

  /// Asynchronous isolate-offloaded Magic Wand cutout (recommended for UI).
  static Future<Uint8List?> magicWandCutoutAsync({
    required Uint8List sourceImageBytes,
    required Offset normalizedTap,
    int tolerance = 48,
  }) {
    final dx = normalizedTap.dx;
    final dy = normalizedTap.dy;
    return Isolate.run(
      () => _magicWandCutoutCore(
        sourceImageBytes: sourceImageBytes,
        dx: dx,
        dy: dy,
        tolerance: tolerance,
      ),
    );
  }

  /// Magic Wand background removal: flood-fills contiguous pixels similar in
  /// color to the tapped coordinate (`normalizedTap` in 0.0..1.0) and sets alpha = 0.
  static Uint8List? magicWandCutout({
    required Uint8List sourceImageBytes,
    required Offset normalizedTap,
    int tolerance = 48,
  }) {
    return _magicWandCutoutCore(
      sourceImageBytes: sourceImageBytes,
      dx: normalizedTap.dx,
      dy: normalizedTap.dy,
      tolerance: tolerance,
    );
  }

  static Uint8List? _magicWandCutoutCore({
    required Uint8List sourceImageBytes,
    required double dx,
    required double dy,
    required int tolerance,
  }) {
    img.Image working;
    try {
      working = _decodeBakeAndCap(sourceImageBytes);
    } on FormatException {
      return null;
    }

    final rgba = working.convert(numChannels: 4);
    final w = rgba.width;
    final h = rgba.height;

    final startX = (dx * w).round().clamp(0, w - 1);
    final startY = (dy * h).round().clamp(0, h - 1);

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
      final newAlpha =
          ratio > 0.82 ? ((ratio - 0.82) / 0.18 * 140).round() : 0;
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
