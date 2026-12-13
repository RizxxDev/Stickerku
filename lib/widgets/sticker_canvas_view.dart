import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/editor_layer.dart';
import '../models/sticker_type.dart';
import '../services/sticker_renderer.dart';
import '../theme/app_theme.dart';
import 'checkerboard_painter.dart';

enum CutoutSubMode {
  magicWand,
  manualErase,
  manualRestore,
}

/// Interactive 512x512 sticker canvas inside a permanent Dark Studio Well:
/// - Pan/Zoom/Rotate of base photo, Text layers, and Emoji layers
/// - Center snap guides (±8px around 256, 256) with haptic feedback
/// - Selected layer bounding box + floating quick-action bar (Edit/Duplicate/Delete)
/// - Freehand Brush, Manual Eraser/Restore, Magic Wand, and live MotionPreset preview
class StickerCanvasView extends StatefulWidget {
  final EditorDocument document;
  final ui.Image? activeBaseImage;
  final ui.Image? originalUncutImage;
  final EditorTool activeTool;
  final CutoutSubMode cutoutSubMode;
  final Color brushColor;
  final double brushSize;
  final double eraserSize;
  final String? selectedLayerId;
  final double motionPhase;
  final ValueChanged<String?> onSelectLayer;
  final ValueChanged<EditorDocument> onDocumentPreviewChanged;
  final ValueChanged<EditorDocument> onDocumentCommitted;
  final ValueChanged<Offset> onMagicWandTap;
  final ValueChanged<TextLayer> onEditTextLayer;
  final VoidCallback? onDuplicateSelectedLayer;
  final VoidCallback? onDeleteSelectedLayer;

  const StickerCanvasView({
    super.key,
    required this.document,
    required this.activeBaseImage,
    required this.originalUncutImage,
    required this.activeTool,
    required this.cutoutSubMode,
    required this.brushColor,
    required this.brushSize,
    required this.eraserSize,
    required this.selectedLayerId,
    required this.motionPhase,
    required this.onSelectLayer,
    required this.onDocumentPreviewChanged,
    required this.onDocumentCommitted,
    required this.onMagicWandTap,
    required this.onEditTextLayer,
    this.onDuplicateSelectedLayer,
    this.onDeleteSelectedLayer,
  });

  @override
  State<StickerCanvasView> createState() => _StickerCanvasViewState();
}

class _StickerCanvasViewState extends State<StickerCanvasView> {
  static const double _snapThreshold = 8.0;

  BrushStroke? _liveBrush;
  EraserStroke? _liveEraser;

  Offset _startFocalCanvas = Offset.zero;
  Offset _startItemPosition = Offset.zero;
  double _startItemScale = 1.0;
  double _startItemRotation = 0.0;
  String? _draggingLayerType; // 'base', 'text', 'emoji'
  String? _draggingLayerId;
  bool _snapX = false;
  bool _snapY = false;

  bool get _isDrawingMode {
    if (widget.activeTool == EditorTool.brush) return true;
    if (widget.activeTool == EditorTool.cutout &&
        (widget.cutoutSubMode == CutoutSubMode.manualErase ||
            widget.cutoutSubMode == CutoutSubMode.manualRestore)) {
      return true;
    }
    return false;
  }

  bool get _isMagicWandMode =>
      widget.activeTool == EditorTool.cutout &&
      widget.cutoutSubMode == CutoutSubMode.magicWand;

  Offset _toCanvasCoords(Offset localPosition, double boxSide) {
    final ratio = StickerRenderer.canvasSize / boxSide;
    return Offset(localPosition.dx * ratio, localPosition.dy * ratio);
  }

  ({String type, String id})? _hitTestOverlay(Offset canvasPos) {
    for (final text in widget.document.textLayers.reversed) {
      final hitRadius = math.max(95.0, text.fontSize * 1.9) * text.scale;
      if ((canvasPos - text.position).distance <= hitRadius) {
        return (type: 'text', id: text.id);
      }
    }
    for (final emoji in widget.document.emojiLayers.reversed) {
      final hitRadius = (emoji.size * 0.65) * emoji.scale;
      if ((canvasPos - emoji.position).distance <= hitRadius) {
        return (type: 'emoji', id: emoji.id);
      }
    }
    return null;
  }

  void _handleTapUp(TapUpDetails details, double side) {
    final pos = _toCanvasCoords(details.localPosition, side);

    if (_isMagicWandMode) {
      HapticFeedback.lightImpact();
      widget.onMagicWandTap(pos);
      return;
    }

    final hit = _hitTestOverlay(pos);
    if (hit != null) {
      HapticFeedback.selectionClick();
      widget.onSelectLayer(hit.id);
    } else {
      widget.onSelectLayer(null);
    }
  }

  void _handleDoubleTap() {
    if (widget.selectedLayerId == null) return;
    final text = widget.document.textLayers
        .where((t) => t.id == widget.selectedLayerId)
        .firstOrNull;
    if (text != null) {
      widget.onEditTextLayer(text);
    }
  }

  void _handleScaleStart(ScaleStartDetails details, double side) {
    final pos = _toCanvasCoords(details.localFocalPoint, side);

    if (_isDrawingMode) {
      if (widget.activeTool == EditorTool.brush) {
        setState(() {
          _liveBrush = BrushStroke(
            points: [pos],
            color: widget.brushColor,
            strokeWidth: widget.brushSize,
          );
        });
      } else {
        setState(() {
          _liveEraser = EraserStroke(
            points: [pos],
            strokeWidth: widget.eraserSize,
            isRestore: widget.cutoutSubMode == CutoutSubMode.manualRestore,
          );
        });
      }
      return;
    }

    if (_isMagicWandMode) return;

    _startFocalCanvas = pos;
    final hit = _hitTestOverlay(pos);

    if (hit != null) {
      widget.onSelectLayer(hit.id);
      _draggingLayerType = hit.type;
      _draggingLayerId = hit.id;
      if (hit.type == 'text') {
        final layer =
            widget.document.textLayers.firstWhere((e) => e.id == hit.id);
        _startItemPosition = layer.position;
        _startItemScale = layer.scale;
        _startItemRotation = layer.rotation;
      } else {
        final layer =
            widget.document.emojiLayers.firstWhere((e) => e.id == hit.id);
        _startItemPosition = layer.position;
        _startItemScale = layer.scale;
        _startItemRotation = layer.rotation;
      }
    } else {
      widget.onSelectLayer(null);
      _draggingLayerType = 'base';
      _draggingLayerId = null;
      _startItemPosition = widget.document.imageOffset;
      _startItemScale = widget.document.imageScale;
      _startItemRotation = widget.document.imageRotation;
    }
  }

  Offset _applyCenterSnap(Offset raw) {
    const center = StickerRenderer.canvasSize / 2;
    var x = raw.dx.clamp(24.0, 488.0);
    var y = raw.dy.clamp(24.0, 488.0);

    final nextSnapX = (x - center).abs() <= _snapThreshold;
    final nextSnapY = (y - center).abs() <= _snapThreshold;

    if (nextSnapX) x = center;
    if (nextSnapY) y = center;

    if ((nextSnapX && !_snapX) || (nextSnapY && !_snapY)) {
      HapticFeedback.selectionClick();
    }
    if (nextSnapX != _snapX || nextSnapY != _snapY) {
      setState(() {
        _snapX = nextSnapX;
        _snapY = nextSnapY;
      });
    }
    return Offset(x, y);
  }

  void _handleScaleUpdate(ScaleUpdateDetails details, double side) {
    final pos = _toCanvasCoords(details.localFocalPoint, side);

    if (_isDrawingMode) {
      if (_liveBrush != null) {
        setState(() {
          _liveBrush = _liveBrush!.copyWith(
            points: [..._liveBrush!.points, pos],
          );
        });
      } else if (_liveEraser != null) {
        setState(() {
          _liveEraser = _liveEraser!.copyWith(
            points: [..._liveEraser!.points, pos],
          );
        });
      }
      return;
    }

    if (_draggingLayerType == null) return;
    final delta = pos - _startFocalCanvas;

    if (_draggingLayerType == 'base') {
      final updated = widget.document.copyWith(
        imageOffset: _startItemPosition + delta,
        imageScale: (_startItemScale * details.scale).clamp(0.35, 4.0),
        imageRotation: _startItemRotation + details.rotation,
      );
      widget.onDocumentPreviewChanged(updated);
    } else if (_draggingLayerType == 'text' && _draggingLayerId != null) {
      final snapped = _applyCenterSnap(_startItemPosition + delta);
      final list = widget.document.textLayers.map((t) {
        if (t.id != _draggingLayerId) return t;
        return t.copyWith(
          position: snapped,
          scale: (_startItemScale * details.scale).clamp(0.4, 3.2),
          rotation: _startItemRotation + details.rotation,
        );
      }).toList();
      widget.onDocumentPreviewChanged(widget.document.copyWith(textLayers: list));
    } else if (_draggingLayerType == 'emoji' && _draggingLayerId != null) {
      final snapped = _applyCenterSnap(_startItemPosition + delta);
      final list = widget.document.emojiLayers.map((e) {
        if (e.id != _draggingLayerId) return e;
        return e.copyWith(
          position: snapped,
          scale: (_startItemScale * details.scale).clamp(0.35, 3.5),
          rotation: _startItemRotation + details.rotation,
        );
      }).toList();
      widget.onDocumentPreviewChanged(
        widget.document.copyWith(emojiLayers: list),
      );
    }
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    if (_snapX || _snapY) {
      setState(() {
        _snapX = false;
        _snapY = false;
      });
    }
    if (_liveBrush != null) {
      final committed = widget.document.copyWith(
        brushStrokes: [...widget.document.brushStrokes, _liveBrush!],
      );
      setState(() => _liveBrush = null);
      widget.onDocumentCommitted(committed);
      return;
    }
    if (_liveEraser != null) {
      final committed = widget.document.copyWith(
        eraserStrokes: [...widget.document.eraserStrokes, _liveEraser!],
      );
      setState(() => _liveEraser = null);
      widget.onDocumentCommitted(committed);
      return;
    }
    if (_draggingLayerType != null) {
      _draggingLayerType = null;
      _draggingLayerId = null;
      widget.onDocumentCommitted(widget.document);
    }
  }

  TextLayer? get _selectedTextLayer {
    if (widget.selectedLayerId == null) return null;
    return widget.document.textLayers
        .where((t) => t.id == widget.selectedLayerId)
        .firstOrNull;
  }

  bool get _hasSelectedOverlay {
    final id = widget.selectedLayerId;
    if (id == null) return false;
    return widget.document.textLayers.any((t) => t.id == id) ||
        widget.document.emojiLayers.any((e) => e.id == id);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final studioBorder = _isMagicWandMode ? tokens.emerald : tokens.borderSubtle;

    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.min(constraints.maxWidth, constraints.maxHeight);
        final displayDoc = widget.document.copyWith(
          brushStrokes: _liveBrush != null
              ? [...widget.document.brushStrokes, _liveBrush!]
              : widget.document.brushStrokes,
          eraserStrokes: _liveEraser != null
              ? [...widget.document.eraserStrokes, _liveEraser!]
              : widget.document.eraserStrokes,
        );

        final selectedText = _selectedTextLayer;
        final showQuickBar =
            _hasSelectedOverlay && !_isDrawingMode && !_isMagicWandMode;

        return Center(
          child: Container(
            width: side,
            height: side,
            decoration: BoxDecoration(
              color: tokens.studioCanvasBg,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: studioBorder,
                width: _isMagicWandMode ? 2 : 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) => _handleTapUp(d, side),
                    onDoubleTap: _handleDoubleTap,
                    onScaleStart: (d) => _handleScaleStart(d, side),
                    onScaleUpdate: (d) => _handleScaleUpdate(d, side),
                    onScaleEnd: _handleScaleEnd,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CustomPaint(
                          painter: CheckerboardPainter.forTokens(
                            tokens,
                            forceDarkStudio: true,
                          ),
                        ),
                        CustomPaint(
                          painter: _StickerCanvasPainter(
                            doc: displayDoc,
                            baseImage: widget.activeBaseImage,
                            originalUncutImage: widget.originalUncutImage,
                            motionPhase: widget.motionPhase,
                            selectedLayerId: widget.selectedLayerId,
                            snapX: _snapX,
                            snapY: _snapY,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_isMagicWandMode)
                      Positioned(
                        top: 10,
                        left: 12,
                        right: 12,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.studioCanvasBg.withValues(alpha: 0.88),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: StikerKuTokens.dark.emerald
                                    .withValues(alpha: 0.7),
                              ),
                            ),
                            child: Text(
                              'Ketuk area warna latar untuk menghapus',
                              style: TextStyle(
                                color: StikerKuTokens.dark.emeraldBright,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (showQuickBar)
                      Positioned(
                        top: 8,
                        left: 8,
                        right: 8,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: StikerKuTokens.dark.surfaceCard
                                  .withValues(alpha: 0.94),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: StikerKuTokens.dark.borderSubtle,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (selectedText != null)
                                  _QuickActionButton(
                                    key: const Key('canvas_quick_edit_text'),
                                    icon: Icons.edit_rounded,
                                    label: 'Edit',
                                    color: StikerKuTokens.dark.emeraldBright,
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      widget.onEditTextLayer(selectedText);
                                    },
                                  ),
                                if (widget.onDuplicateSelectedLayer != null)
                                  _QuickActionButton(
                                    key: const Key('canvas_quick_duplicate'),
                                    icon: Icons.copy_rounded,
                                    label: 'Duplikat',
                                    color: StikerKuTokens.dark.textPrimary,
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      widget.onDuplicateSelectedLayer!();
                                    },
                                  ),
                                if (widget.onDeleteSelectedLayer != null)
                                  _QuickActionButton(
                                    key: const Key('canvas_quick_delete'),
                                    icon: Icons.delete_outline_rounded,
                                    label: 'Hapus',
                                    color: StikerKuTokens.dark.dangerCoral,
                                    onTap: () {
                                      HapticFeedback.lightImpact();
                                      widget.onDeleteSelectedLayer!();
                                    },
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
            ),
          ),
        );
      },
    );
  }
}

class _QuickActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _QuickActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$label layer terpilih',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: color),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StickerCanvasPainter extends CustomPainter {
  final EditorDocument doc;
  final ui.Image? baseImage;
  final ui.Image? originalUncutImage;
  final double motionPhase;
  final String? selectedLayerId;
  final bool snapX;
  final bool snapY;

  const _StickerCanvasPainter({
    required this.doc,
    required this.baseImage,
    required this.originalUncutImage,
    required this.motionPhase,
    required this.selectedLayerId,
    required this.snapX,
    required this.snapY,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final scaleToBox = size.width / StickerRenderer.canvasSize;
    canvas.save();
    canvas.scale(scaleToBox, scaleToBox);

    final motion =
        StickerRenderer.computeMotionTransform(doc.motionPreset, motionPhase);
    canvas.translate(
      StickerRenderer.canvasSize / 2 + motion.translation.dx,
      StickerRenderer.canvasSize / 2 + motion.translation.dy,
    );
    canvas.rotate(motion.rotation);
    canvas.scale(motion.scale);
    canvas.translate(
      -StickerRenderer.canvasSize / 2,
      -StickerRenderer.canvasSize / 2,
    );

    const fullRect = Rect.fromLTWH(0, 0, 512, 512);

    if (baseImage != null) {
      if (doc.outlineWidth > 0.5) {
        final outlinePaint = Paint()
          ..colorFilter = ColorFilter.mode(doc.outlineColor, BlendMode.srcIn);
        const directions = 12;
        for (var i = 0; i < directions; i++) {
          final theta = (i * 2 * math.pi) / directions;
          final dx = math.cos(theta) * doc.outlineWidth;
          final dy = math.sin(theta) * doc.outlineWidth;
          canvas.save();
          canvas.translate(dx, dy);
          _paintSubjectWithClipAndEraser(canvas, fullRect, outlinePaint);
          canvas.restore();
        }
      }

      _paintSubjectWithClipAndEraser(canvas, fullRect, Paint());
    }

    StickerRenderer.drawBrushStrokes(canvas, doc.brushStrokes);

    for (final emoji in doc.emojiLayers) {
      StickerRenderer.drawEmojiLayer(canvas, emoji);
      if (emoji.id == selectedLayerId) {
        final half = (emoji.size * 0.62) * emoji.scale;
        _drawSelectionBox(
          canvas,
          emoji.position,
          half * 2,
          half * 2,
          emoji.rotation,
        );
      }
    }

    for (final text in doc.textLayers) {
      StickerRenderer.drawTextLayer(canvas, text, opacity: motion.textOpacity);
      if (text.id == selectedLayerId) {
        final halfW = math.max(76.0, text.fontSize * 1.8) * text.scale;
        final halfH = math.max(36.0, text.fontSize * 0.85) * text.scale;
        _drawSelectionBox(
          canvas,
          text.position,
          halfW * 2,
          halfH * 2,
          text.rotation,
        );
      }
    }

    // Center snap guides drawn on top in canvas space
    if (snapX || snapY) {
      final guidePaint = Paint()
        ..color = StikerKuTokens.dark.emeraldBright.withValues(alpha: 0.75)
        ..strokeWidth = 1.6;
      if (snapX) {
        canvas.drawLine(const Offset(256, 0), const Offset(256, 512), guidePaint);
      }
      if (snapY) {
        canvas.drawLine(const Offset(0, 256), const Offset(512, 256), guidePaint);
      }
    }

    canvas.restore();
  }

  void _paintSubjectWithClipAndEraser(
    Canvas canvas,
    Rect fullRect,
    Paint layerPaint,
  ) {
    canvas.save();
    if (doc.cropShape != CropShape.square) {
      canvas.clipPath(
        StickerRenderer.buildCropClipPath(doc.cropShape, const Size(512, 512)),
      );
    }

    canvas.saveLayer(fullRect, layerPaint);
    StickerRenderer.drawTransformedBaseImage(
      canvas: canvas,
      image: baseImage!,
      offset: doc.imageOffset,
      scale: doc.imageScale,
      rotation: doc.imageRotation,
    );

    for (final stroke in doc.eraserStrokes) {
      if (stroke.points.isEmpty) continue;
      if (!stroke.isRestore) {
        final erasePaint = Paint()
          ..blendMode = BlendMode.dstOut
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = stroke.strokeWidth;
        _drawPoints(canvas, stroke.points, erasePaint);
      } else if (originalUncutImage != null) {
        canvas.saveLayer(fullRect, Paint());
        final maskPaint = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = stroke.strokeWidth;
        _drawPoints(canvas, stroke.points, maskPaint);
        canvas.saveLayer(fullRect, Paint()..blendMode = BlendMode.srcIn);
        StickerRenderer.drawTransformedBaseImage(
          canvas: canvas,
          image: originalUncutImage!,
          offset: doc.imageOffset,
          scale: doc.imageScale,
          rotation: doc.imageRotation,
        );
        canvas.restore();
        canvas.restore();
      }
    }

    canvas.restore();
    canvas.restore();
  }

  void _drawPoints(Canvas canvas, List<Offset> points, Paint paint) {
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

  void _drawSelectionBox(
    Canvas canvas,
    Offset center,
    double width,
    double height,
    double rotation,
  ) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rotation);

    final rect = Rect.fromCenter(center: Offset.zero, width: width, height: height);
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(14));
    final borderPaint = Paint()
      ..color = StikerKuTokens.dark.emeraldBright
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6;
    canvas.drawRRect(rrect, borderPaint);

    final handlePaint = Paint()
      ..color = StikerKuTokens.dark.emeraldBright
      ..style = PaintingStyle.fill;
    final handleStroke = Paint()
      ..color = AppPrimitives.emerald950
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;

    for (final corner in [
      rect.topLeft,
      rect.topRight,
      rect.bottomLeft,
      rect.bottomRight,
    ]) {
      canvas.drawCircle(corner, 6, handlePaint);
      canvas.drawCircle(corner, 6, handleStroke);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _StickerCanvasPainter oldDelegate) =>
      oldDelegate.doc != doc ||
      oldDelegate.baseImage != baseImage ||
      oldDelegate.motionPhase != motionPhase ||
      oldDelegate.selectedLayerId != selectedLayerId ||
      oldDelegate.snapX != snapX ||
      oldDelegate.snapY != snapY;
}
