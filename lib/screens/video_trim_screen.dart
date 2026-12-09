import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../models/editor_layer.dart';
import '../services/native_bridge_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import 'editor_screen.dart';

class VideoTrimScreen extends StatefulWidget {
  final String videoPath;
  final String? targetPackId;

  const VideoTrimScreen({
    super.key,
    required this.videoPath,
    this.targetPackId,
  });

  @override
  State<VideoTrimScreen> createState() => _VideoTrimScreenState();
}

class _VideoTrimScreenState extends State<VideoTrimScreen> {
  static const double _maxClipSeconds = 7.0;
  static const int _targetFps = 8;

  late VideoPlayerController _controller;
  bool _initialized = false;
  bool _isPlaying = false;
  bool _isExtracting = false;
  bool _includeVideoAudio = true;
  double _totalSeconds = 5.0;
  RangeValues _range = const RangeValues(0.0, 4.0);

  @override
  void initState() {
    super.initState();
    _initVideo();
  }

  Future<void> _initVideo() async {
    _controller = VideoPlayerController.file(File(widget.videoPath));
    try {
      await _controller.initialize();
      await _controller.setLooping(true);
      await _controller.play();
      final totalMs = _controller.value.duration.inMilliseconds;
      final totalSec = (totalMs / 1000.0).clamp(0.5, 300.0);
      setState(() {
        _totalSeconds = totalSec;
        _range = RangeValues(0.0, totalSec.clamp(0.5, 4.0));
        _initialized = true;
        _isPlaying = true;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memuat video: $e')),
        );
        Navigator.pop(context);
      }
    }
  }

  Future<void> _togglePlayPause() async {
    if (!_initialized) return;
    HapticFeedback.selectionClick();
    if (_controller.value.isPlaying) {
      await _controller.pause();
      setState(() => _isPlaying = false);
    } else {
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

      final framePaths = await NativeBridgeService.extractVideoFrames(
        videoPath: widget.videoPath,
        startMs: startMs,
        endMs: endMs,
        fps: _targetFps,
        outputDir: sessionDir,
      );

      if (framePaths.isEmpty) {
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
          audioDurationMs = (endMs - startMs).clamp(500, 15000);
        }
      }

      final doc = EditorDocument(
        sourceFramePaths: framePaths,
        sourceFrameDurationMs: 125,
        audioPath: extractedAudioPath,
        audioDurationMs: audioDurationMs,
        audioTitle: extractedAudioPath != null ? 'Audio dari Video' : null,
      );

      if (!mounted) return;
      final result = await Navigator.push<Object?>(
        context,
        MaterialPageRoute(
          builder: (_) => EditorScreen(
            initialDocument: doc,
            targetPackId: widget.targetPackId,
          ),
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
    final clipLen = (_range.end - _range.start).clamp(0.3, _maxClipSeconds);
    final estFrames = (clipLen * _targetFps).round().clamp(1, 24);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Potong Video Stiker'),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: _initialized
                      ? AspectRatio(
                          aspectRatio: 1,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(AppRadius.xl),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Container(
                                  color: tokens.studioCanvasBg,
                                  child: FittedBox(
                                    fit: BoxFit.cover,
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
                                        alpha: _isPlaying ? 0.35 : 0.65,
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
                                        ),
                                        child: Text(
                                          '${_formatTimestamp(_range.start)} – ${_formatTimestamp(_range.end)}',
                                          style: textTheme.labelSmall?.copyWith(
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
                                          color: Colors.black
                                              .withValues(alpha: 0.72),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          '~$estFrames frame • $_targetFps fps',
                                          style: textTheme.labelSmall?.copyWith(
                                            color:
                                                StikerKuTokens.dark.emeraldBright,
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
                        )
                      : const CircularProgressIndicator(),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Container(
                padding: const EdgeInsets.all(AppSpacing.lg),
                decoration: BoxDecoration(
                  color: tokens.surfaceCard,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Rentang Klip (Maks 7 dtk)',
                            style: textTheme.titleSmall,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.animatedViolet.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                          ),
                          child: Text(
                            '${clipLen.toStringAsFixed(1)} detik',
                            style: textTheme.labelSmall?.copyWith(
                              color: tokens.animatedViolet,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    RangeSlider(
                      values: _range,
                      min: 0.0,
                      max: _totalSeconds,
                      onChanged: _initialized
                          ? (vals) {
                              var start = vals.start;
                              var end = vals.end;
                              if (end - start < 0.4) {
                                end = (start + 0.4).clamp(0.4, _totalSeconds);
                              }
                              if (end - start > _maxClipSeconds) {
                                end = start + _maxClipSeconds;
                              }
                              setState(() {
                                _range = RangeValues(start, end);
                              });
                              _controller.seekTo(
                                Duration(milliseconds: (start * 1000).round()),
                              );
                            }
                          : null,
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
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
                        'Audio bisa diputar di aplikasi & dibagikan sebagai klip bersuara ke WA',
                        style: textTheme.bodySmall?.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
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
                        ? 'Mengekstrak Frame Stiker...'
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
