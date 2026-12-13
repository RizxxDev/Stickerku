import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:image/image.dart' as img;

import '../models/editor_layer.dart';
import '../models/sticker_type.dart';

class MotionFrameTransform {
  final Offset translation;
  final double scale;
  final double rotation;
  final double textOpacity;

  const MotionFrameTransform({
    this.translation = Offset.zero,
    this.scale = 1.0,
    this.rotation = 0.0,
    this.textOpacity = 1.0,
  });
}

class StickerRenderer {
  static const double canvasSize = 512.0;

  /// Computes deterministic transform for any animation phase [t] in [0.0, 1.0).
  /// Used identically by both the interactive preview canvas and WebP exporter.
  static MotionFrameTransform computeMotionTransform(
    MotionPreset preset,
    double t,
  ) {
    final angle = t * 2 * math.pi;
    switch (preset) {
      case MotionPreset.none:
        return const MotionFrameTransform();
      case MotionPreset.bounce:
        final y = -math.sin(angle).abs() * 34.0 + 10.0;
        final stretch = 1.0 + math.sin(angle * 2) * 0.04;
        return MotionFrameTransform(
          translation: Offset(0, y),
          scale: stretch,
        );
      case MotionPreset.shake:
        final x = math.sin(angle * 2) * 22.0;
        final rot = math.sin(angle * 2) * 0.07;
        return MotionFrameTransform(
          translation: Offset(x, 0),
          rotation: rot,
        );
      case MotionPreset.pulse:
        final sc = 0.90 + (math.sin(angle) * 0.5 + 0.5) * 0.18;
        return MotionFrameTransform(scale: sc);
      case MotionPreset.wiggle:
        final rot = math.sin(angle) * 0.18;
        final sc = 0.94 + math.cos(angle) * 0.04;
        return MotionFrameTransform(scale: sc, rotation: rot);
      case MotionPreset.blinkText:
        final textOpacity = (math.sin(angle * 2) >= -0.25) ? 1.0 : 0.12;
        final sc = 0.97 + math.sin(angle) * 0.03;
        return MotionFrameTransform(scale: sc, textOpacity: textOpacity);
    }
  }

  /// Builds clipping path for the selected [CropShape] in [size].
  static Path buildCropClipPath(CropShape shape, Size size) {
    final w = size.width;
    final h = size.height;
    final pad = w * 0.05;
    final rect = Rect.fromLTWH(pad, pad, w - pad * 2, h - pad * 2);

    switch (shape) {
      case CropShape.square:
        return Path()..addRect(Rect.fromLTWH(0, 0, w, h));
      case CropShape.rounded:
        return Path()
          ..addRRect(
            RRect.fromRectAndRadius(rect, Radius.circular(w * 0.16)),
          );
      case CropShape.circle:
        return Path()..addOval(rect);
      case CropShape.heart:
        final path = Path();
        final cx = w / 2;
        path.moveTo(cx, h * 0.86);
        path.cubicTo(
          w * 0.08,
          h * 0.58,
          w * 0.06,
          h * 0.18,
          cx,
          h * 0.30,
        );
        path.cubicTo(
          w * 0.94,
          h * 0.18,
          w * 0.92,
          h * 0.58,
          cx,
          h * 0.86,
        );
        path.close();
        return path;
      case CropShape.star:
        final path = Path();
        final cx = w / 2;
        final cy = h / 2;
        final outerR = w * 0.45;
        final innerR = w * 0.21;
        const points = 5;
        for (var i = 0; i < points * 2; i++) {
          final r = i.isEven ? outerR : innerR;
          final a = -math.pi / 2 + i * math.pi / points;
          final px = cx + r * math.cos(a);
          final py = cy + r * math.sin(a);
          if (i == 0) {
            path.moveTo(px, py);
          } else {
            path.lineTo(px, py);
          }
        }
        path.close();
        return path;
    }
  }

  /// Decodes an animated GIF file into 512x512 PNG frames inside [outputDir]
  /// on a background isolate so the UI stays responsive.
  static Future<({List<String> framePaths, int frameDurationMs})> decodeGifToFrames({
    required String gifPath,
    required String outputDir,
  }) {
    return Isolate.run(() async {
      final bytes = File(gifPath).readAsBytesSync();
      final decoder = img.GifDecoder();
      final decoded = decoder.decode(bytes);
      if (decoded == null) {
        throw Exception('Gagal membaca file GIF.');
      }

      final dir = Directory(outputDir);
      if (!dir.existsSync()) dir.createSync(recursive: true);

      final frames = decoded.frames;
      final maxFrames = math.min(frames.length, 24);
      final stride = frames.length > 24 ? (frames.length / 24).ceil() : 1;
      final paths = <String>[];

      var totalDur = 0;
      var count = 0;
      for (var i = 0; i < frames.length && paths.length < maxFrames; i += stride) {
        final frame = frames[i];
        final resized = img.copyResizeCropSquare(frame, size: 512);
        final outPath =
            '${dir.path}/gif_frame_${paths.length.toString().padLeft(3, '0')}.png';
        File(outPath).writeAsBytesSync(img.encodePng(resized));
        paths.add(outPath);
        final dur = frame.frameDuration > 0 ? frame.frameDuration : 100;
        totalDur += dur * stride;
        count++;
      }

      final avgDur = count > 0 ? (totalDur ~/ count).clamp(60, 400) : 100;
      return (framePaths: paths, frameDurationMs: avgDur);
    });
  }

  static Future<ui.Image> decodeUiImage(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    return frame.image;
  }

  /// Renders a single [EditorDocument] frame (512x512 RGBA PNG) for either static
  /// export or one frame of an animated sticker sequence.
  static Future<Uint8List> renderDocumentFrame({
    required EditorDocument doc,
    required ui.Image baseImage,
    ui.Image? originalUncutImage,
    double motionPhase = 0.0,
  }) async {
    // 1. Render base image + crop shape + manual eraser/restore into an offscreen 512x512 image
    final cutoutLayerImage = await _renderBaseSubjectLayer(
      doc: doc,
      baseImage: baseImage,
      originalUncutImage: originalUncutImage,
    );

    // 2. Compose final 512x512 canvas with motion transform, white outline, brush, emoji, and text
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      const Rect.fromLTWH(0, 0, canvasSize, canvasSize),
    );
    final motion = computeMotionTransform(doc.motionPreset, motionPhase);

    canvas.save();
    canvas.translate(canvasSize / 2 + motion.translation.dx,
        canvasSize / 2 + motion.translation.dy);
    canvas.rotate(motion.rotation);
    canvas.scale(motion.scale);
    canvas.translate(-canvasSize / 2, -canvasSize / 2);

    // Draw outline around the opaque pixels of the base subject
    if (doc.outlineWidth > 0.5) {
      drawSilhouetteOutline(
        canvas: canvas,
        subject: cutoutLayerImage,
        outlineWidth: doc.outlineWidth,
        outlineColor: doc.outlineColor,
      );
    }

    // Draw subject
    canvas.drawImage(
      cutoutLayerImage,
      Offset.zero,
      Paint()..filterQuality = FilterQuality.high,
    );

    // Draw freehand brush strokes
    drawBrushStrokes(canvas, doc.brushStrokes);

    // Draw emoji layers
    for (final emoji in doc.emojiLayers) {
      drawEmojiLayer(canvas, emoji);
    }

    // Draw text layers
    for (final text in doc.textLayers) {
      drawTextLayer(canvas, text, opacity: motion.textOpacity);
    }

    canvas.restore();

    final picture = recorder.endRecording();
    final finalImage = await picture.toImage(512, 512);
    final byteData =
        await finalImage.toByteData(format: ui.ImageByteFormat.png);

    cutoutLayerImage.dispose();
    finalImage.dispose();

    if (byteData == null) {
      throw Exception('Gagal merender kanvas stiker ke PNG.');
    }
    return byteData.buffer.asUint8List();
  }

  /// Renders all frames required for export (1 frame if static, 12 frames if photo+MotionPreset,
  /// or N frames if video/GIF source) and writes them as PNG files in [outputDir].
  static Future<({List<String> pngPaths, int frameDurationMs})> renderAllExportFrames({
    required EditorDocument doc,
    required String outputDir,
  }) async {
    final dir = Directory(outputDir);
    if (!await dir.exists()) await dir.create(recursive: true);

    final outPaths = <String>[];

    if (doc.isMultiFrameSource) {
      final total = doc.sourceFramePaths.length;
      final hasNoEdits = doc.cropShape == CropShape.square &&
          doc.imageOffset == Offset.zero &&
          (doc.imageScale - 1.0).abs() < 0.001 &&
          doc.imageRotation.abs() < 0.001 &&
          doc.cutoutPngBytes == null &&
          doc.outlineWidth <= 0.5 &&
          doc.brushStrokes.isEmpty &&
          doc.eraserStrokes.isEmpty &&
          doc.textLayers.isEmpty &&
          doc.emojiLayers.isEmpty &&
          doc.motionPreset == MotionPreset.none;

      if (hasNoEdits) {
        for (var i = 0; i < total; i++) {
          final srcPath = doc.sourceFramePaths[i];
          final ext = srcPath.toLowerCase().endsWith('.jpg') ||
                  srcPath.toLowerCase().endsWith('.jpeg')
              ? 'jpg'
              : 'png';
          final outPath =
              '${dir.path}/exp_${i.toString().padLeft(3, '0')}.$ext';
          await File(srcPath).copy(outPath);
          outPaths.add(outPath);
        }
        return (pngPaths: outPaths, frameDurationMs: doc.sourceFrameDurationMs);
      }

      for (var i = 0; i < total; i++) {
        final rawBytes = await File(doc.sourceFramePaths[i]).readAsBytes();
        final uiImg = await decodeUiImage(rawBytes);
        try {
          final png = await renderDocumentFrame(
            doc: doc,
            baseImage: uiImg,
            motionPhase: total > 1 ? i / total : 0.0,
          );
          final outPath =
              '${dir.path}/exp_${i.toString().padLeft(3, '0')}.png';
          await File(outPath).writeAsBytes(png);
          outPaths.add(outPath);
        } finally {
          uiImg.dispose();
        }
      }
      return (pngPaths: outPaths, frameDurationMs: doc.sourceFrameDurationMs);
    }

    // Single image source (either static or animated via MotionPreset)
    final originalBytes = await File(doc.sourceFramePaths.first).readAsBytes();
    final originalImg = await decodeUiImage(originalBytes);
    final baseImg = doc.cutoutPngBytes != null
        ? await decodeUiImage(doc.cutoutPngBytes!)
        : originalImg;

    try {
      if (doc.motionPreset == MotionPreset.none) {
        final png = await renderDocumentFrame(
          doc: doc,
          baseImage: baseImg,
          originalUncutImage: originalImg,
          motionPhase: 0.0,
        );
        final outPath = '${dir.path}/exp_000.png';
        await File(outPath).writeAsBytes(png);
        outPaths.add(outPath);
        return (pngPaths: outPaths, frameDurationMs: 120);
      } else {
        const frameCount = 12;
        for (var i = 0; i < frameCount; i++) {
          final png = await renderDocumentFrame(
            doc: doc,
            baseImage: baseImg,
            originalUncutImage: originalImg,
            motionPhase: i / frameCount,
          );
          final outPath =
              '${dir.path}/exp_${i.toString().padLeft(3, '0')}.png';
          await File(outPath).writeAsBytes(png);
          outPaths.add(outPath);
        }
        return (pngPaths: outPaths, frameDurationMs: 90);
      }
    } finally {
      if (!identical(baseImg, originalImg)) baseImg.dispose();
      originalImg.dispose();
    }
  }

  static Future<ui.Image> _renderBaseSubjectLayer({
    required EditorDocument doc,
    required ui.Image baseImage,
    ui.Image? originalUncutImage,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      const Rect.fromLTWH(0, 0, canvasSize, canvasSize),
    );
    const fullRect = Rect.fromLTWH(0, 0, canvasSize, canvasSize);

    // Apply shape clip first
    canvas.save();
    if (doc.cropShape != CropShape.square) {
      canvas.clipPath(buildCropClipPath(doc.cropShape, const Size(512, 512)));
    }

    // Use saveLayer so BlendMode.dstOut punches clean transparent holes
    canvas.saveLayer(fullRect, Paint());

    drawTransformedBaseImage(
      canvas: canvas,
      image: baseImage,
      offset: doc.imageOffset,
      scale: doc.imageScale,
      rotation: doc.imageRotation,
    );

    // Apply manual eraser & restore strokes sequentially
    for (final stroke in doc.eraserStrokes) {
      if (stroke.points.isEmpty) continue;
      if (!stroke.isRestore) {
        final erasePaint = Paint()
          ..blendMode = BlendMode.dstOut
          ..color = const Color(0xFFFFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = stroke.strokeWidth;
        _drawPolyline(canvas, stroke.points, erasePaint);
      } else if (originalUncutImage != null) {
        // Restore strokes paint pixels back from the original image inside a clipped stroke layer
        canvas.saveLayer(fullRect, Paint());
        final maskPaint = Paint()
          ..color = const Color(0xFFFFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = stroke.strokeWidth;
        _drawPolyline(canvas, stroke.points, maskPaint);

        canvas.saveLayer(
          fullRect,
          Paint()..blendMode = BlendMode.srcIn,
        );
        drawTransformedBaseImage(
          canvas: canvas,
          image: originalUncutImage,
          offset: doc.imageOffset,
          scale: doc.imageScale,
          rotation: doc.imageRotation,
        );
        canvas.restore();
        canvas.restore();
      }
    }

    canvas.restore(); // end saveLayer
    canvas.restore(); // end clipPath

    final picture = recorder.endRecording();
    return picture.toImage(512, 512);
  }

  static void drawTransformedBaseImage({
    required Canvas canvas,
    required ui.Image image,
    required Offset offset,
    required double scale,
    required double rotation,
  }) {
    final imgW = image.width.toDouble();
    final imgH = image.height.toDouble();
    // Fit nicely inside 512x512 with subtle safe margin so outline fits cleanly
    final fitScale = math.min(464.0 / imgW, 464.0 / imgH);
    final drawW = imgW * fitScale;
    final drawH = imgH * fitScale;

    canvas.save();
    canvas.translate(canvasSize / 2 + offset.dx, canvasSize / 2 + offset.dy);
    canvas.rotate(rotation);
    canvas.scale(scale);
    final dst = Rect.fromCenter(
      center: Offset.zero,
      width: drawW,
      height: drawH,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, imgW, imgH),
      dst,
      Paint()..filterQuality = FilterQuality.high,
    );
    canvas.restore();
  }

  /// Draws a smooth WhatsApp-style outer border hugging transparent edges of [subject].
  static void drawSilhouetteOutline({
    required Canvas canvas,
    required ui.Image subject,
    required double outlineWidth,
    required Color outlineColor,
  }) {
    final paint = Paint()
      ..colorFilter = ColorFilter.mode(outlineColor, BlendMode.srcIn)
      ..filterQuality = FilterQuality.medium;

    const steps = 16;
    final rings = outlineWidth > 10 ? [outlineWidth * 0.5, outlineWidth] : [outlineWidth];
    for (final r in rings) {
      for (var i = 0; i < steps; i++) {
        final theta = (i * 2 * math.pi) / steps;
        final dx = math.cos(theta) * r;
        final dy = math.sin(theta) * r;
        canvas.drawImage(subject, Offset(dx, dy), paint);
      }
    }
  }

  static void drawBrushStrokes(Canvas canvas, List<BrushStroke> strokes) {
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;
      final paint = Paint()
        ..color = stroke.color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = stroke.strokeWidth;
      _drawPolyline(canvas, stroke.points, paint);
    }
  }

  static void _drawPolyline(Canvas canvas, List<Offset> points, Paint paint) {
    if (points.length == 1) {
      canvas.drawCircle(
        points.first,
        paint.strokeWidth / 2,
        Paint()
          ..color = paint.color
          ..blendMode = paint.blendMode
          ..style = PaintingStyle.fill,
      );
      return;
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }
    canvas.drawPath(path, paint);
  }

  static void drawEmojiLayer(Canvas canvas, EmojiLayer layer) {
    canvas.save();
    canvas.translate(layer.position.dx, layer.position.dy);
    canvas.rotate(layer.rotation);
    canvas.scale(layer.scale);

    final painter = TextPainter(
      text: TextSpan(
        text: layer.emoji,
        style: TextStyle(fontSize: layer.size),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
  }

  static void drawTextLayer(
    Canvas canvas,
    TextLayer layer, {
    double opacity = 1.0,
  }) {
    if (layer.text.trim().isEmpty || opacity <= 0.01) return;

    canvas.save();
    canvas.translate(layer.position.dx, layer.position.dy);
    canvas.rotate(layer.rotation);
    canvas.scale(layer.scale);

    final fontFamily = switch (layer.fontStyleKey) {
      'serif' => 'serif',
      'mono' => 'monospace',
      _ => null,
    };

    final fillStyle = TextStyle(
      fontSize: layer.fontSize,
      fontWeight: layer.isBold ? FontWeight.w900 : FontWeight.w600,
      fontStyle:
          layer.fontStyleKey == 'italic' ? FontStyle.italic : FontStyle.normal,
      fontFamily: fontFamily,
      color: layer.textColor.withValues(alpha: opacity),
      height: 1.15,
    );

    final strokeStyle = TextStyle(
      fontSize: layer.fontSize,
      fontWeight: layer.isBold ? FontWeight.w900 : FontWeight.w600,
      fontStyle:
          layer.fontStyleKey == 'italic' ? FontStyle.italic : FontStyle.normal,
      fontFamily: fontFamily,
      height: 1.15,
      foreground: Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (layer.fontSize * 0.16).clamp(3.0, 12.0)
        ..strokeJoin = StrokeJoin.round
        ..color = layer.strokeColor.withValues(alpha: opacity),
    );

    final fillPainter = TextPainter(
      text: TextSpan(text: layer.text, style: fillStyle),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 440);

    final strokePainter = TextPainter(
      text: TextSpan(text: layer.text, style: strokeStyle),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 440);

    final offset = Offset(-fillPainter.width / 2, -fillPainter.height / 2);

    if (layer.backgroundColor != null) {
      final bgRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset.zero,
          width: fillPainter.width + 36,
          height: fillPainter.height + 22,
        ),
        const Radius.circular(18),
      );
      canvas.drawRRect(
        bgRect,
        Paint()..color = layer.backgroundColor!.withValues(alpha: 0.9 * opacity),
      );
    }

    strokePainter.paint(canvas, offset);
    fillPainter.paint(canvas, offset);
    canvas.restore();
  }

  /// Renders a cute 512x512 StikerKu placeholder badge PNG when filling <3 packs.
  static Future<Uint8List> renderPlaceholderPng({
    required String label,
    required Color accentColor,
    double phase = 0.0,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 512, 512));

    final scale = 0.92 + math.sin(phase * 2 * math.pi) * 0.06;
    final rot = math.sin(phase * 2 * math.pi) * 0.08;

    canvas.save();
    canvas.translate(256, 256);
    canvas.rotate(rot);
    canvas.scale(scale);
    canvas.translate(-256, -256);

    final outer = RRect.fromRectAndRadius(
      const Rect.fromLTWH(60, 100, 392, 312),
      const Radius.circular(64),
    );
    canvas.drawRRect(outer, Paint()..color = Colors.white);

    final inner = RRect.fromRectAndRadius(
      const Rect.fromLTWH(76, 116, 360, 280),
      const Radius.circular(52),
    );
    canvas.drawRRect(inner, Paint()..color = const Color(0xFF141D24));

    final badge = RRect.fromRectAndRadius(
      const Rect.fromLTWH(106, 150, 300, 120),
      const Radius.circular(32),
    );
    canvas.drawRRect(badge, Paint()..color = accentColor);

    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(
          color: Color(0xFF06160D),
          fontSize: 42,
          fontWeight: FontWeight.w900,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 280);
    tp.paint(canvas, Offset(256 - tp.width / 2, 210 - tp.height / 2));

    final sub = TextPainter(
      text: const TextSpan(
        text: 'Slot Sementara • Bisa Dihapus',
        style: TextStyle(
          color: Color(0xFF9AAEB9),
          fontSize: 22,
          fontWeight: FontWeight.w600,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 320);
    sub.paint(canvas, Offset(256 - sub.width / 2, 316));

    canvas.restore();

    final pic = recorder.endRecording();
    final image = await pic.toImage(512, 512);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }
}
