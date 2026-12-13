import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../models/editor_layer.dart';
import '../services/native_bridge_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/capcut_video_timeline.dart';
import '../widgets/stiker_ui.dart';
import 'editor_screen.dart';

class VideoTrimScreen extends StatefulWidget {
  final String videoPath;
  final String? targetPackId;

  const VideoTrimScreen({
    super.key,
    required this.videoPath,
    this.targetPackId,
  });

  /// Mirrors native `VideoMediaHelper.extractVideoFrames` frame budget math:
  /// `selectedFps <= 0` uses Auto adaptive FPS (15/12/10 FPS, max 100 frames);
  /// `selectedFps > 0` targets 6..20 FPS up to 200 frames.
  static int estimateFrameCount(double clipSeconds, int selectedFps) {
    final safeClip = clipSeconds.clamp(0.3, 10.0);
    if (selectedFps <= 0) {
      if (safeClip <= 3.0) {
        return (safeClip * 15).round().clamp(8, 45);
      } else if (safeClip <= 6.0) {
        return (safeClip * 12).round().clamp(24, 72);
      } else {
        return (safeClip * 10).round().clamp(48, 100);
      }
    }
    final clampedFps = selectedFps.clamp(6, 20);
    return (safeClip * clampedFps).round().clamp(8, 200);
  }

  @override
  State<VideoTrimScreen> createState() => _VideoTrimScreenState();
}

class _VideoTrimScreenState extends State<VideoTrimScreen> {
  static const double _maxClipSeconds = 10.0;
  static const List<int> _fpsOptions = [0, 10, 12, 15, 20];

  int _selectedFps = 0; // 0 = Auto (10-15 FPS)

  late VideoPlayerController _controller;
  bool _initialized = false;
  bool _isPlaying = false;
  bool _isExtracting = false;
  bool _isSeeking = false;
  bool _includeVideoAudio = true;
  bool _highQualitySoundSticker = false;
  String _fitMode = 'crop'; // 'crop' = Penuh 1:1, 'contain' = Fit Utuh
  double _totalSeconds = 5.0;
  double _currentPositionSeconds = 0.0;
  RangeValues _range = const RangeValues(0.0, 4.0);
  List<String> _thumbnailPaths = [];

  @override
  void initState() {
    super.initState();
    _initVideo();
  }

  Future<void> _initVideo() async {
    _controller = VideoPlayerController.file(File(widget.videoPath));
    try {
      await _controller.initialize();
      await _controller.setLooping(false);
      _controller.addListener(_onVideoTick);
      final totalMs = _controller.value.duration.inMilliseconds;
      final totalSec = (totalMs / 1000.0).clamp(0.5, 600.0);
      final initialEnd = totalSec.clamp(0.4, 5.0);
      setState(() {
        _totalSeconds = totalSec;
        _range = RangeValues(0.0, initialEnd);
        _currentPositionSeconds = 0.0;
        _initialized = true;
        _isPlaying = true;
      });
      await _controller.play();
      _loadTimelineThumbnails();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memuat video: $e')),
        );
        Navigator.pop(context);
      }
    }
  }

  Future<void> _loadTimelineThumbnails() async {
    try {
      final tempDir = await getTemporaryDirectory();
      final thumbDir =
          '${tempDir.path}/vid_thumbs_${DateTime.now().millisecondsSinceEpoch}';
      final paths = await NativeBridgeService.extractVideoTimelineThumbnails(
        videoPath: widget.videoPath,
        count: 10,
        outputDir: thumbDir,
      );
      if (mounted && paths.isNotEmpty) {
        setState(() => _thumbnailPaths = paths);
      }
    } catch (_) {
      // Optional filmstrip thumbnails — timeline works cleanly without them
    }
  }

  void _onVideoTick() {
    if (!mounted || !_initialized || _isExtracting) return;
    final val = _controller.value;
    final posSec = val.position.inMilliseconds / 1000.0;

    if (!_isSeeking &&
        (posSec >= _range.end || posSec < _range.start - 0.15)) {
      _seekStrictTo(_range.start, resumeIfPlaying: _isPlaying);
      return;
    }

    if ((posSec - _currentPositionSeconds).abs() >= 0.04) {
      setState(() => _currentPositionSeconds = posSec);
    }
  }

  Future<void> _seekStrictTo(double seconds, {bool resumeIfPlaying = true}) async {
    if (!_initialized || _isSeeking) return;
    _isSeeking = true;
    try {
      final targetMs = (seconds.clamp(0.0, _totalSeconds) * 1000).round();
      await _controller.seekTo(Duration(milliseconds: targetMs));
      if (mounted) {
        setState(() => _currentPositionSeconds = seconds);
      }
      if (resumeIfPlaying && !_controller.value.isPlaying) {
        await _controller.play();
      }
    } finally {
      _isSeeking = false;
    }
  }

  Future<void> _togglePlayPause() async {
    if (!_initialized) return;
    HapticFeedback.selectionClick();
    if (_controller.value.isPlaying) {
      await _controller.pause();
      setState(() => _isPlaying = false);
    } else {
      if (_currentPositionSeconds < _range.start ||
          _currentPositionSeconds >= _range.end - 0.05) {
        await _controller.seekTo(
          Duration(milliseconds: (_range.start * 1000).round()),
        );
      }
      await _controller.play();
      setState(() => _isPlaying = true);
    }
  }

  String _formatTimestamp(double seconds) {
    final totalTenths = (seconds * 10).round().clamp(0, 36000);
    final mins = (totalTenths ~/ 600).toString().padLeft(2, '0');
    final secs = ((totalTenths % 600) ~/ 10).toString().padLeft(2, '0');
    final tenths = (totalTenths % 10).toString();
    return '$mins:$secs.$tenths';
  }

  @override
  void dispose() {
    _controller.removeListener(_onVideoTick);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _proceedToEditor() async {
    if (_isExtracting) return;
    HapticFeedback.lightImpact();
    setState(() {
      _isExtracting = true;
      _isPlaying = false;
    });
    await _controller.pause();

    try {
      final tempDir = await getTemporaryDirectory();
      final sessionDir =
          '${tempDir.path}/vid_frames_${DateTime.now().millisecondsSinceEpoch}';
      final startMs = (_range.start * 1000).round();
      final endMs = (_range.end * 1000).round();

      final extracted = await NativeBridgeService.extractVideoFrames(
        videoPath: widget.videoPath,
        startMs: startMs,
        endMs: endMs,
        fps: _selectedFps,
        outputDir: sessionDir,
        fitMode: _fitMode,
      );

      if (extracted.framePaths.isEmpty) {
        throw Exception('Tidak ada frame video yang berhasil diekstrak.');
      }

      String? extractedAudioPath;
      int audioDurationMs = 0;
      if (_includeVideoAudio) {
        final audioDir = await const StorageService().getAudioDir();
        final outAudio =
            '${audioDir.path}/vid_audio_${DateTime.now().millisecondsSinceEpoch}.m4a';
        extractedAudioPath = await NativeBridgeService.extractAudioFromVideo(
          videoPath: widget.videoPath,
          startMs: startMs,
          endMs: endMs,
          outputPath: outAudio,
        );
        if (extractedAudioPath != null) {
          audioDurationMs = (endMs - startMs).clamp(400, 15000);
        }
      }

      final doc = EditorDocument(
        sourceFramePaths: extracted.framePaths,
        sourceFrameDurationMs: extracted.frameDurationMs,
        audioPath: extractedAudioPath,
        audioDurationMs: audioDurationMs,
        audioTitle: extractedAudioPath != null ? 'Audio dari Video' : null,
        highQualitySoundSticker:
            _includeVideoAudio && _highQualitySoundSticker,
      );

      if (!mounted) return;
      final result = await AppPageRoute.push<Object?>(
        context,
        EditorScreen(
          initialDocument: doc,
          targetPackId: widget.targetPackId,
        ),
      );
      if (mounted) {
        Navigator.pop(context, result);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isExtracting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memproses video: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;
    final clipLen = (_range.end - _range.start).clamp(0.4, _maxClipSeconds);
    final estFrames = VideoTrimScreen.estimateFrameCount(clipLen, _selectedFps);
    final estFps = (estFrames / clipLen).round().clamp(1, 30);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Potong Video Stiker'),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          child: Column(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight:
                      (MediaQuery.sizeOf(context).height * 0.35).clamp(180.0, 320.0),
                ),
                child: Center(
                  child: _initialized
                      ? AspectRatio(
                          aspectRatio: 1,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(AppRadius.xl),
                              border: Border.all(color: tokens.borderHighlight),
                              boxShadow: [
                                BoxShadow(
                                  color: tokens.shadowColor,
                                  blurRadius: 18,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius:
                                  BorderRadius.circular(AppRadius.xl - 1),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Container(
                                    color: tokens.studioCanvasBg,
                                    child: FittedBox(
                                      fit: _fitMode == 'contain'
                                          ? BoxFit.contain
                                          : BoxFit.cover,
                                      child: SizedBox(
                                        width: _controller.value.size.width,
                                        height: _controller.value.size.height,
                                        child: VideoPlayer(_controller),
                                      ),
                                    ),
                                  ),
                                  Center(
                                    child: Semantics(
                                      button: true,
                                      label: _isPlaying
                                          ? 'Jeda preview video'
                                          : 'Putar preview video',
                                      child: Material(
                                        color: Colors.black.withValues(
                                          alpha: _isPlaying ? 0.38 : 0.68,
                                        ),
                                        shape: const CircleBorder(),
                                        child: InkWell(
                                          key: const Key(
                                            'video_trim_play_pause_btn',
                                          ),
                                          customBorder: const CircleBorder(),
                                          onTap: _togglePlayPause,
                                          child: SizedBox(
                                            width: 56,
                                            height: 56,
                                            child: Icon(
                                              _isPlaying
                                                  ? Icons.pause_rounded
                                                  : Icons.play_arrow_rounded,
                                              color: Colors.white,
                                              size: 32,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    bottom: 10,
                                    left: 10,
                                    right: 10,
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.black
                                                .withValues(alpha: 0.72),
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            border: Border.all(
                                              color: Colors.white
                                                  .withValues(alpha: 0.14),
                                            ),
                                          ),
                                          child: Text(
                                            '${_formatTimestamp(_range.start)} – ${_formatTimestamp(_range.end)}',
                                            style:
                                                textTheme.labelSmall?.copyWith(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppPrimitives.slate950
                                                .withValues(alpha: 0.78),
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            border: Border.all(
                                              color: AppPrimitives.emerald400
                                                  .withValues(alpha: 0.40),
                                            ),
                                          ),
                                          child: Text(
                                            '~$estFrames frame • $estFps FPS • ${clipLen.toStringAsFixed(1)}s',
                                            style:
                                                textTheme.labelSmall?.copyWith(
                                              color: AppPrimitives.emerald400,
                                              fontWeight: FontWeight.w700,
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
                        )
                      : const CircularProgressIndicator(),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Expanded(
                child: SingleChildScrollView(
                  child: StudioSurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        StudioSectionHeader(
                          title: 'Rentang Klip (Maks 10 dtk)',
                          trailing: StatusPill(
                            dense: true,
                            label: '${clipLen.toStringAsFixed(1)} detik',
                            color: tokens.animatedViolet,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        CapCutVideoTimeline(
                          totalSeconds: _totalSeconds,
                          startSeconds: _range.start,
                          endSeconds: _range.end,
                          currentPositionSeconds: _currentPositionSeconds,
                          minClipSeconds: 0.4,
                          maxClipSeconds: _maxClipSeconds,
                          thumbnailPaths: _thumbnailPaths,
                          onRangeChanged: (vals) {
                            setState(() {
                              _range = vals;
                              _currentPositionSeconds = vals.start;
                            });
                          },
                          onScrub: (sec) {
                            _seekStrictTo(sec, resumeIfPlaying: _isPlaying);
                          },
                          onDragEnd: () {
                            _seekStrictTo(
                              _range.start,
                              resumeIfPlaying: _isPlaying,
                            );
                          },
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Row(
                          children: [
                            Text(
                              'Rasio:',
                              style: textTheme.labelMedium?.copyWith(
                                color: tokens.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            ChoiceChip(
                              key: const Key('video_trim_fit_crop'),
                              label: const Text('Penuh 1:1'),
                              selected: _fitMode == 'crop',
                              onSelected: (_) {
                                HapticFeedback.selectionClick();
                                setState(() => _fitMode = 'crop');
                              },
                            ),
                            const SizedBox(width: 8),
                            ChoiceChip(
                              key: const Key('video_trim_fit_contain'),
                              label: const Text('Fit Utuh'),
                              selected: _fitMode == 'contain',
                              onSelected: (_) {
                                HapticFeedback.selectionClick();
                                setState(() => _fitMode = 'contain');
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              Text(
                                'FPS:',
                                style: textTheme.labelMedium?.copyWith(
                                  color: tokens.textSecondary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              for (final fpsOpt in _fpsOptions) ...[
                                ChoiceChip(
                                  key: Key('video_trim_fps_$fpsOpt'),
                                  label: Text(
                                    fpsOpt == 0 ? 'Auto' : '$fpsOpt FPS',
                                  ),
                                  selected: _selectedFps == fpsOpt,
                                  onSelected: (_) {
                                    HapticFeedback.selectionClick();
                                    setState(() => _selectedFps = fpsOpt);
                                  },
                                ),
                                if (fpsOpt != _fpsOptions.last)
                                  const SizedBox(width: 6),
                              ],
                            ],
                          ),
                        ),
                        if (_selectedFps >= 15 && clipLen > 5.0)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              'Tips: Aktifkan Mode HD di bawah agar 15–20 FPS tetap tajam di klip panjang.',
                              style: textTheme.bodySmall?.copyWith(
                                color: tokens.audioAmber,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: _includeVideoAudio,
                          onChanged: (v) {
                            HapticFeedback.selectionClick();
                            setState(() => _includeVideoAudio = v);
                          },
                          title: Text(
                            'Sertakan Audio Video (With Audio)',
                            style: textTheme.titleSmall,
                          ),
                          subtitle: Text(
                            'Ekstrak suara video untuk Sound Sticker WA ber-ikon speaker',
                            style: textTheme.bodySmall?.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                        ),
                        if (_includeVideoAudio)
                          SwitchListTile(
                            key: const Key('video_trim_hd_toggle'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: _highQualitySoundSticker,
                            onChanged: (v) {
                              HapticFeedback.selectionClick();
                              setState(() => _highQualitySoundSticker = v);
                            },
                            title: Text(
                              'Mode HD Sound Sticker (≤ 950 KB)',
                              style: textTheme.titleSmall,
                            ),
                            subtitle: Text(
                              'Lebih tajam untuk Kirim Langsung 🔊; Pack WA standar tetap ≤ 495 KB',
                              style: textTheme.bodySmall?.copyWith(
                                color: tokens.textSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: (_initialized && !_isExtracting)
                      ? _proceedToEditor
                      : null,
                  icon: _isExtracting
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: tokens.onEmerald,
                          ),
                        )
                      : const Icon(Icons.auto_fix_high_rounded),
                  label: Text(
                    _isExtracting
                        ? 'Mengekstrak Frame PTS Akurat...'
                        : 'Lanjut ke Editor Stiker',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
