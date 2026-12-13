import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/editor_layer.dart';
import '../models/sticker_type.dart';
import '../services/audio_service.dart';
import '../services/segmentation_service.dart';
import '../services/sticker_renderer.dart';
import '../theme/app_theme.dart';
import '../widgets/audio_trim_sheet.dart';
import '../widgets/editor_tool_panels.dart';
import '../widgets/sticker_canvas_view.dart';
import 'finalize_sticker_screen.dart';

class EditorScreen extends StatefulWidget {
  final EditorDocument initialDocument;
  final String? targetPackId;

  const EditorScreen({
    super.key,
    required this.initialDocument,
    this.targetPackId,
  });

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen>
    with SingleTickerProviderStateMixin {
  late EditorDocument _doc;
  final List<EditorDocument> _undoStack = [];
  final List<EditorDocument> _redoStack = [];
  EditorDocument? _outlineDragStartDoc;

  EditorTool _activeTool = EditorTool.crop;
  CutoutSubMode _cutoutSubMode = CutoutSubMode.manualErase;
  Color _brushColor = const Color(0xFF25D366);
  double _brushSize = 14.0;
  double _eraserSize = 26.0;
  String? _selectedLayerId;

  final List<ui.Image> _sourceUiFrames = [];
  ui.Image? _cutoutUiImage;
  int _activeFrameIndex = 0;
  Timer? _frameCycleTimer;
  bool _isLoadingImages = true;
  bool _isSegmenting = false;

  late final AnimationController _motionController;

  final AudioService _audioService = AudioService();
  StreamSubscription<PlayerState>? _playerStateSub;
  bool _isRecording = false;
  bool _isPlayingAudio = false;
  int _recordingSeconds = 0;
  Timer? _recordTimer;

  @override
  void initState() {
    super.initState();
    _doc = widget.initialDocument;

    _motionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );

    _playerStateSub = _audioService.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() {
        _isPlayingAudio = state == PlayerState.playing;
      });
    });

    _loadSourceImages();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotionLoop();
  }

  Future<void> _loadSourceImages() async {
    try {
      final paths = _doc.sourceFramePaths;
      final previewStride = paths.length > 60 ? (paths.length / 60).ceil() : 1;
      for (var i = 0; i < paths.length; i += previewStride) {
        final bytes = await File(paths[i]).readAsBytes();
        final decoded = await StickerRenderer.decodeUiImage(bytes);
        _sourceUiFrames.add(decoded);
      }
      if (_doc.cutoutPngBytes != null) {
        _cutoutUiImage =
            await StickerRenderer.decodeUiImage(_doc.cutoutPngBytes!);
      }
      if (_sourceUiFrames.length > 1) {
        _frameCycleTimer = Timer.periodic(
          Duration(
            milliseconds:
                (_doc.sourceFrameDurationMs * previewStride).clamp(33, 400),
          ),
          (_) {
            if (!mounted || _sourceUiFrames.isEmpty) return;
            setState(() {
              _activeFrameIndex =
                  (_activeFrameIndex + 1) % _sourceUiFrames.length;
            });
          },
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memuat gambar editor: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingImages = false);
      }
    }
  }

  void _syncMotionLoop() {
    final disableAnimations =
        mounted ? MediaQuery.disableAnimationsOf(context) : false;
    if (_doc.motionPreset != MotionPreset.none && !disableAnimations) {
      if (!_motionController.isAnimating) {
        _motionController.repeat();
      }
    } else {
      _motionController.stop();
      _motionController.value = 0.0;
    }
  }

  void _pushUndoSnapshot(EditorDocument snapshot) {
    _undoStack.add(snapshot);
    if (_undoStack.length > 30) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  void _commitDoc(EditorDocument next) {
    _pushUndoSnapshot(_doc);
    setState(() {
      _doc = next;
    });
    _syncMotionLoop();
    _refreshCutoutUiImage();
  }

  void _handleOutlineWidthChanged(double width) {
    _outlineDragStartDoc ??= _doc;
    setState(() {
      _doc = _doc.copyWith(outlineWidth: width);
    });
  }

  void _handleOutlineWidthChangeEnd(double width) {
    final startDoc = _outlineDragStartDoc;
    _outlineDragStartDoc = null;
    if (startDoc == null) {
      _commitDoc(_doc.copyWith(outlineWidth: width));
      return;
    }
    if ((startDoc.outlineWidth - width).abs() < 0.01) return;
    _pushUndoSnapshot(startDoc);
    HapticFeedback.selectionClick();
    setState(() {
      _doc = _doc.copyWith(outlineWidth: width);
    });
  }

  Future<void> _refreshCutoutUiImage() async {
    final bytes = _doc.cutoutPngBytes;
    if (bytes == null) {
      _cutoutUiImage?.dispose();
      if (mounted) setState(() => _cutoutUiImage = null);
      return;
    }
    final decoded = await StickerRenderer.decodeUiImage(bytes);
    if (!mounted) {
      decoded.dispose();
      return;
    }
    final old = _cutoutUiImage;
    setState(() => _cutoutUiImage = decoded);
    old?.dispose();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    HapticFeedback.selectionClick();
    _redoStack.add(_doc);
    setState(() {
      _doc = _undoStack.removeLast();
    });
    _syncMotionLoop();
    _refreshCutoutUiImage();
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    HapticFeedback.selectionClick();
    _undoStack.add(_doc);
    setState(() {
      _doc = _redoStack.removeLast();
    });
    _syncMotionLoop();
    _refreshCutoutUiImage();
  }

  Future<void> _runAutoCutout() async {
    if (_isSegmenting || _doc.isMultiFrameSource) return;
    HapticFeedback.lightImpact();
    setState(() => _isSegmenting = true);
    try {
      final rawBytes = _doc.cutoutPngBytes ??
          await File(_doc.sourceFramePaths.first).readAsBytes();
      final result = await SegmentationService.autoCutoutPortrait(rawBytes);
      if (!mounted) return;
      if (result == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Subjek potret tidak terdeteksi otomatis. Coba fitur Magic Wand atau Hapus Manual!',
            ),
          ),
        );
      } else {
        HapticFeedback.mediumImpact();
        _commitDoc(_doc.copyWith(cutoutPngBytes: result));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Background berhasil dihapus dengan Auto Cutout AI!'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Auto Cutout gagal: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSegmenting = false);
    }
  }

  Future<void> _handleMagicWandTap(Offset canvasPos) async {
    if (_doc.isMultiFrameSource || _isSegmenting) return;
    setState(() => _isSegmenting = true);
    try {
      final Uint8List sourceBytes = _doc.cutoutPngBytes ??
          await File(_doc.sourceFramePaths.first).readAsBytes();
      final norm = Offset(
        (canvasPos.dx / StickerRenderer.canvasSize).clamp(0.0, 1.0),
        (canvasPos.dy / StickerRenderer.canvasSize).clamp(0.0, 1.0),
      );
      final updatedBytes = SegmentationService.magicWandCutout(
        sourceImageBytes: sourceBytes,
        normalizedTap: norm,
      );
      if (updatedBytes != null && mounted) {
        HapticFeedback.lightImpact();
        _commitDoc(_doc.copyWith(cutoutPngBytes: updatedBytes));
      }
    } finally {
      if (mounted) setState(() => _isSegmenting = false);
    }
  }

  Future<void> _addOrEditText({TextLayer? existing}) async {
    final result = await showTextLayerDialog(context, existing: existing);
    if (result == null || !mounted) return;

    if (existing == null) {
      _commitDoc(
        _doc.copyWith(textLayers: [..._doc.textLayers, result]),
      );
      setState(() => _selectedLayerId = result.id);
    } else {
      final updated = _doc.textLayers
          .map((t) => t.id == existing.id ? result : t)
          .toList();
      _commitDoc(_doc.copyWith(textLayers: updated));
    }
  }

  void _addEmoji(String emoji) {
    final layer = EmojiLayer(
      id: 'emj_${DateTime.now().millisecondsSinceEpoch}',
      emoji: emoji,
    );
    _commitDoc(_doc.copyWith(emojiLayers: [..._doc.emojiLayers, layer]));
    setState(() => _selectedLayerId = layer.id);
  }

  void _duplicateSelectedLayer() {
    final id = _selectedLayerId;
    if (id == null) return;
    final stamp = DateTime.now().millisecondsSinceEpoch;

    final text = _doc.textLayers.where((t) => t.id == id).firstOrNull;
    if (text != null) {
      final copy = text.copyWith(
        id: 'txt_dup_$stamp',
        position: Offset(
          (text.position.dx + 24).clamp(24.0, 488.0),
          (text.position.dy + 24).clamp(24.0, 488.0),
        ),
      );
      _commitDoc(_doc.copyWith(textLayers: [..._doc.textLayers, copy]));
      setState(() => _selectedLayerId = copy.id);
      return;
    }

    final emoji = _doc.emojiLayers.where((e) => e.id == id).firstOrNull;
    if (emoji != null) {
      final copy = emoji.copyWith(
        id: 'emj_dup_$stamp',
        position: Offset(
          (emoji.position.dx + 24).clamp(24.0, 488.0),
          (emoji.position.dy + 24).clamp(24.0, 488.0),
        ),
      );
      _commitDoc(_doc.copyWith(emojiLayers: [..._doc.emojiLayers, copy]));
      setState(() => _selectedLayerId = copy.id);
    }
  }

  void _deleteSelectedLayer() {
    if (_selectedLayerId == null) return;
    final id = _selectedLayerId!;
    _commitDoc(
      _doc.copyWith(
        textLayers: _doc.textLayers.where((t) => t.id != id).toList(),
        emojiLayers: _doc.emojiLayers.where((e) => e.id != id).toList(),
      ),
    );
    setState(() => _selectedLayerId = null);
  }

  Future<void> _toggleRecordAudio() async {
    if (_isRecording) {
      _recordTimer?.cancel();
      final result = await _audioService.stopRecording();
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _isRecording = false;
        _recordingSeconds = 0;
      });
      if (result != null) {
        _commitDoc(
          _doc.copyWith(
            audioPath: result.path,
            audioDurationMs: result.durationMs,
            audioTitle: result.title,
          ),
        );
      }
      return;
    }

    final started = await _audioService.startRecording();
    if (!mounted) return;
    if (!started) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Izin mikrofon diperlukan untuk merekam suara stiker.'),
        ),
      );
      return;
    }

    HapticFeedback.lightImpact();
    setState(() {
      _isRecording = true;
      _recordingSeconds = 0;
    });
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _recordingSeconds++);
      if (_recordingSeconds >= 15) {
        _toggleRecordAudio();
      }
    });
  }

  Future<void> _pickAudioFile() async {
    final raw = await _audioService.pickAudioFileRaw();
    if (raw == null || !mounted) return;
    await _openAudioTrimAndApply(raw);
  }

  Future<void> _pickAudioFromVideo() async {
    final extracted = await _audioService.pickVideoAndExtractAudio();
    if (!mounted) return;
    if (extracted == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Video tidak memiliki track audio atau batal dipilih.'),
        ),
      );
      return;
    }
    await _openAudioTrimAndApply(extracted);
  }

  Future<void> _trimCurrentAudio() async {
    if (!_doc.hasAudio) return;
    final totalMs = await _audioService.probeFullDurationMs(_doc.audioPath!);
    if (!mounted) return;
    await _openAudioTrimAndApply(
      AudioPickResult(
        path: _doc.audioPath!,
        title: _doc.audioTitle ?? 'Audio Stiker',
        durationMs: totalMs,
      ),
    );
  }

  Future<void> _openAudioTrimAndApply(AudioPickResult source) async {
    final trimmed = await AudioTrimSheet.show(
      context,
      sourcePath: source.path,
      title: source.title,
      totalDurationMs: source.durationMs,
    );
    if (trimmed == null || !mounted) return;
    _commitDoc(
      _doc.copyWith(
        audioPath: trimmed.path,
        audioDurationMs: trimmed.durationMs,
        audioTitle: trimmed.title,
      ),
    );
  }

  Future<void> _togglePlayAudio() async {
    if (!_doc.hasAudio) return;
    if (_isPlayingAudio) {
      await _audioService.stopPlayback();
    } else {
      // Sync animation loop start with audio playback start
      if (mounted && _doc.motionPreset != MotionPreset.none) {
        _motionController.repeat();
        _motionController.forward(from: 0.0);
        _motionController.repeat();
      }
      if (_sourceUiFrames.length > 1) {
        setState(() => _activeFrameIndex = 0);
      }
      await _audioService.playAudio(_doc.audioPath!);
    }
  }

  Future<void> _goToFinalize() async {
    if (_isRecording) {
      await _toggleRecordAudio();
    }
    await _audioService.stopPlayback();
    if (!mounted) return;
    HapticFeedback.lightImpact();

    final result = await Navigator.push<Object?>(
      context,
      MaterialPageRoute(
        builder: (_) => FinalizeStickerScreen(
          document: _doc,
          targetPackId: widget.targetPackId,
        ),
      ),
    );
    if (EditorFlowResult.didSave(result) && mounted) {
      Navigator.pop(context, result);
    }
  }

  Future<void> _confirmDiscardExit() async {
    if (_undoStack.isEmpty) {
      Navigator.pop(context);
      return;
    }
    final tokens = AppTheme.tokens(context);
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: tokens.surfaceCard,
        title: const Text('Keluar dari Editor?'),
        content: const Text(
          'Perubahan pada stiker ini belum disimpan ke pack. Yakin ingin keluar?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Lanjut Edit'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: tokens.dangerCoral,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Buang Perubahan'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) {
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    _frameCycleTimer?.cancel();
    _recordTimer?.cancel();
    _playerStateSub?.cancel();
    _motionController.dispose();
    _audioService.dispose();
    _cutoutUiImage?.dispose();
    for (final img in _sourceUiFrames) {
      img.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;

    final activeBaseImg = _doc.isMultiFrameSource
        ? (_sourceUiFrames.isNotEmpty ? _sourceUiFrames[_activeFrameIndex] : null)
        : (_cutoutUiImage ??
            (_sourceUiFrames.isNotEmpty ? _sourceUiFrames.first : null));
    final originalImg =
        _sourceUiFrames.isNotEmpty ? _sourceUiFrames[_activeFrameIndex] : null;

    final modeBadgeColor = _doc.isAnimated
        ? tokens.animatedViolet
        : (_doc.hasAudio ? tokens.audioAmber : tokens.emeraldBright);

    return PopScope(
      canPop: _undoStack.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _confirmDiscardExit();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: 'Kembali',
            onPressed: _confirmDiscardExit,
          ),
          titleSpacing: 0,
          title: Row(
            children: [
              IconButton(
                key: const Key('editor_undo_btn'),
                onPressed: _undoStack.isEmpty ? null : _undo,
                icon: const Icon(Icons.undo_rounded),
                tooltip: 'Undo',
              ),
              IconButton(
                key: const Key('editor_redo_btn'),
                onPressed: _redoStack.isEmpty ? null : _redo,
                icon: const Icon(Icons.redo_rounded),
                tooltip: 'Redo',
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: modeBadgeColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: modeBadgeColor.withValues(alpha: 0.5),
                  ),
                ),
                child: Text(
                  _doc.stickerType.label,
                  style: textTheme.labelSmall?.copyWith(
                    color: modeBadgeColor,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12, left: 6),
              child: ElevatedButton(
                key: const Key('editor_next_btn'),
                onPressed: _isLoadingImages ? null : _goToFinalize,
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  minimumSize: const Size(48, 48),
                ),
                child: const Text('Lanjut'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                  child: _isLoadingImages
                      ? const Center(child: CircularProgressIndicator())
                      : AnimatedBuilder(
                          animation: _motionController,
                          builder: (context, _) {
                            return StickerCanvasView(
                              document: _doc,
                              activeBaseImage: activeBaseImg,
                              originalUncutImage: originalImg,
                              activeTool: _activeTool,
                              cutoutSubMode: _cutoutSubMode,
                              brushColor: _brushColor,
                              brushSize: _brushSize,
                              eraserSize: _eraserSize,
                              selectedLayerId: _selectedLayerId,
                              motionPhase: _motionController.value,
                              onSelectLayer: (id) =>
                                  setState(() => _selectedLayerId = id),
                              onDocumentPreviewChanged: (next) =>
                                  setState(() => _doc = next),
                              onDocumentCommitted: _commitDoc,
                              onMagicWandTap: _handleMagicWandTap,
                              onEditTextLayer: (layer) =>
                                  _addOrEditText(existing: layer),
                              onDuplicateSelectedLayer: _duplicateSelectedLayer,
                              onDeleteSelectedLayer: _deleteSelectedLayer,
                            );
                          },
                        ),
                ),
              ),
              EditorToolPanel(
                activeTool: _activeTool,
                doc: _doc,
                cutoutSubMode: _cutoutSubMode,
                isSegmenting: _isSegmenting,
                brushColor: _brushColor,
                brushSize: _brushSize,
                eraserSize: _eraserSize,
                isRecording: _isRecording,
                isPlayingAudio: _isPlayingAudio,
                recordingSeconds: _recordingSeconds,
                selectedLayerId: _selectedLayerId,
                onCropShapeChanged: (shape) =>
                    _commitDoc(_doc.copyWith(cropShape: shape)),
                onResetTransform: () => _commitDoc(
                  _doc.copyWith(
                    imageOffset: Offset.zero,
                    imageScale: 1.0,
                    imageRotation: 0.0,
                    cropShape: CropShape.square,
                  ),
                ),
                onAutoCutout: _runAutoCutout,
                onResetCutout: () => _commitDoc(
                  _doc.copyWith(clearCutout: true, eraserStrokes: const []),
                ),
                onCutoutSubModeChanged: (m) =>
                    setState(() => _cutoutSubMode = m),
                onEraserSizeChanged: (v) => setState(() => _eraserSize = v),
                onOutlineWidthChanged: _handleOutlineWidthChanged,
                onOutlineWidthChangeEnd: _handleOutlineWidthChangeEnd,
                onOutlineColorChanged: (c) =>
                    _commitDoc(_doc.copyWith(outlineColor: c)),
                onBrushColorChanged: (c) => setState(() => _brushColor = c),
                onBrushSizeChanged: (v) => setState(() => _brushSize = v),
                onClearBrush: () =>
                    _commitDoc(_doc.copyWith(brushStrokes: const [])),
                onAddText: () => _addOrEditText(),
                onDeleteSelectedLayer: _deleteSelectedLayer,
                onAddEmoji: _addEmoji,
                onMotionPresetChanged: (preset) =>
                    _commitDoc(_doc.copyWith(motionPreset: preset)),
                onToggleRecordAudio: _toggleRecordAudio,
                onPickAudioFile: _pickAudioFile,
                onPickAudioFromVideo: _pickAudioFromVideo,
                onTrimCurrentAudio: _trimCurrentAudio,
                onTogglePlayAudio: _togglePlayAudio,
                onRemoveAudio: () async {
                  await _audioService.stopPlayback();
                  _commitDoc(_doc.copyWith(clearAudio: true));
                },
              ),
              Container(
                height: 76,
                color: tokens.surfaceBase,
                child: Row(
                  children: [
                    Expanded(
                      child: ShaderMask(
                        shaderCallback: (bounds) {
                          return const LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: [
                              Colors.white,
                              Colors.white,
                              Colors.transparent,
                            ],
                            stops: [0.0, 0.9, 1.0],
                          ).createShader(bounds);
                        },
                        blendMode: BlendMode.dstIn,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(12, 8, 20, 8),
                          itemCount: EditorTool.values.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (_, idx) {
                            final tool = EditorTool.values[idx];
                            final isSelected = _activeTool == tool;
                            final icon = _iconForTool(tool);
                            final hasIndicator =
                                (tool == EditorTool.audio && _doc.hasAudio) ||
                                    (tool == EditorTool.motion &&
                                        _doc.isAnimated) ||
                                    (tool == EditorTool.outline &&
                                        _doc.outlineWidth > 0.5);

                            return Semantics(
                              button: true,
                              selected: isSelected,
                              label: 'Alat ${tool.label}',
                              child: InkWell(
                                key: Key('editor_tool_${tool.name}'),
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _activeTool = tool);
                                },
                                borderRadius:
                                    BorderRadius.circular(AppRadius.md),
                                child: Container(
                                  width: 78,
                                  constraints: const BoxConstraints(minHeight: 56),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? tokens.emerald.withValues(alpha: 0.18)
                                        : tokens.surfaceCard,
                                    borderRadius:
                                        BorderRadius.circular(AppRadius.md),
                                    border: Border.all(
                                      color: isSelected
                                          ? tokens.emerald
                                          : tokens.borderSubtle,
                                    ),
                                  ),
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            icon,
                                            size: 20,
                                            color: isSelected
                                                ? tokens.emeraldBright
                                                : tokens.textSecondary,
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            tool.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: textTheme.labelSmall?.copyWith(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: isSelected
                                                  ? tokens.emeraldBright
                                                  : tokens.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (hasIndicator)
                                        Positioned(
                                          top: 6,
                                          right: 8,
                                          child: Container(
                                            width: 8,
                                            height: 8,
                                            decoration: BoxDecoration(
                                              color: tool == EditorTool.audio
                                                  ? tokens.audioAmber
                                                  : (tool == EditorTool.motion
                                                      ? tokens.animatedViolet
                                                      : tokens.emeraldBright),
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ExcludeSemantics(
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: tokens.textSecondary.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _iconForTool(EditorTool tool) {
    switch (tool) {
      case EditorTool.crop:
        return Icons.crop_rounded;
      case EditorTool.cutout:
        return Icons.auto_fix_high_rounded;
      case EditorTool.outline:
        return Icons.border_outer_rounded;
      case EditorTool.brush:
        return Icons.brush_rounded;
      case EditorTool.text:
        return Icons.text_fields_rounded;
      case EditorTool.emoji:
        return Icons.emoji_emotions_rounded;
      case EditorTool.motion:
        return Icons.animation_rounded;
      case EditorTool.audio:
        return Icons.graphic_eq_rounded;
    }
  }
}
