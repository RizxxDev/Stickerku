import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/audio_service.dart';
import '../services/native_bridge_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';

class AudioTrimSheet extends StatefulWidget {
  final String sourcePath;
  final String title;
  final int totalDurationMs;
  final AudioService? audioService;
  final StorageService storage;
  final List<double>? initialWaveform;

  const AudioTrimSheet({
    super.key,
    required this.sourcePath,
    required this.title,
    required this.totalDurationMs,
    this.audioService,
    this.storage = const StorageService(),
    this.initialWaveform,
  });

  static Future<AudioPickResult?> show(
    BuildContext context, {
    required String sourcePath,
    required String title,
    required int totalDurationMs,
    StorageService storage = const StorageService(),
  }) {
    return showModalBottomSheet<AudioPickResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.tokens(context).surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => AudioTrimSheet(
        sourcePath: sourcePath,
        title: title,
        totalDurationMs: totalDurationMs,
        storage: storage,
      ),
    );
  }

  @override
  State<AudioTrimSheet> createState() => _AudioTrimSheetState();
}

class _AudioTrimSheetState extends State<AudioTrimSheet> {
  static const int _minClipMs = 1000;
  static const int _maxClipMs = 10000;

  late final AudioService _audio;
  late final bool _ownsAudio;
  late final int _safeTotalMs;
  late int _startMs;
  late int _endMs;
  int? _playheadMs;
  bool _isPlaying = false;
  bool _isSaving = false;
  List<double> _waveform = const [];
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _posSub;

  @override
  void initState() {
    super.initState();
    _ownsAudio = widget.audioService == null;
    _audio = widget.audioService ?? AudioService();
    _safeTotalMs = widget.totalDurationMs.clamp(1000, 3600000);
    _startMs = 0;
    _endMs = _safeTotalMs <= _maxClipMs ? _safeTotalMs : 6000;
    _waveform = widget.initialWaveform ??
        List<double>.generate(
          48,
          (i) => 0.25 + ((i * 7 % 11) / 15.0),
        );

    _stateSub = _audio.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() {
        _isPlaying = state == PlayerState.playing;
        if (!_isPlaying) _playheadMs = null;
      });
    });
    _posSub = _audio.onPositionChanged.listen((pos) {
      if (!mounted || !_isPlaying) return;
      setState(() {
        _playheadMs = pos.inMilliseconds.clamp(_startMs, _endMs);
      });
    });

    if (widget.initialWaveform == null) {
      _loadWaveform();
    }
  }

  Future<void> _loadWaveform() async {
    if (!Platform.isAndroid) return;
    final bars = await NativeBridgeService.extractAudioWaveform(
      widget.sourcePath,
      sampleCount: 48,
    );
    if (mounted) {
      setState(() => _waveform = bars);
    }
  }

  void _applyQuickDuration(int clipMs) {
    HapticFeedback.selectionClick();
    final targetSpan = clipMs.clamp(_minClipMs, _safeTotalMs.clamp(_minClipMs, _maxClipMs));
    var newStart = _startMs;
    var newEnd = newStart + targetSpan;
    if (newEnd > _safeTotalMs) {
      newEnd = _safeTotalMs;
      newStart = (newEnd - targetSpan).clamp(0, _safeTotalMs);
    }
    setState(() {
      _startMs = newStart;
      _endMs = newEnd;
    });
  }

  void _onRangeChanged(RangeValues values) {
    var s = values.start.round();
    var e = values.end.round();
    final minSpan = _safeTotalMs < _minClipMs ? _safeTotalMs : _minClipMs;

    if (e - s < minSpan) {
      if (s != _startMs) {
        s = (e - minSpan).clamp(0, _safeTotalMs - minSpan);
      } else {
        e = (s + minSpan).clamp(minSpan, _safeTotalMs);
      }
    } else if (e - s > _maxClipMs) {
      if (s != _startMs) {
        e = s + _maxClipMs;
      } else {
        s = e - _maxClipMs;
      }
    }
    setState(() {
      _startMs = s.clamp(0, _safeTotalMs);
      _endMs = e.clamp(_startMs + minSpan, _safeTotalMs);
    });
  }

  Future<void> _togglePreview() async {
    HapticFeedback.selectionClick();
    if (_isPlaying) {
      await _audio.stopPlayback();
      return;
    }
    await _audio.playRange(
      widget.sourcePath,
      startMs: _startMs,
      endMs: _endMs,
    );
  }

  Future<void> _applyTrim() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    await _audio.stopPlayback();

    try {
      final audioDir = await widget.storage.getAudioDir();
      final outBase =
          '${audioDir.path}/trim_${DateTime.now().millisecondsSinceEpoch}';
      if (Platform.isAndroid) {
        final trimmed = await NativeBridgeService.trimAudioForSticker(
          inputPath: widget.sourcePath,
          startMs: _startMs,
          endMs: _endMs,
          outputBasePath: outBase,
        );
        if (!mounted) return;
        Navigator.pop(
          context,
          AudioPickResult(
            path: trimmed.path,
            title:
                '${widget.title} (${(trimmed.durationMs / 1000).toStringAsFixed(1)} dtk)',
            durationMs: trimmed.durationMs,
          ),
        );
      } else {
        final ext = widget.sourcePath.split('.').last;
        final dest = '$outBase.$ext';
        await File(widget.sourcePath).copy(dest);
        if (!mounted) return;
        final clipMs = (_endMs - _startMs).clamp(500, 15000);
        Navigator.pop(
          context,
          AudioPickResult(
            path: dest,
            title: '${widget.title} (${(clipMs / 1000).toStringAsFixed(1)} dtk)',
            durationMs: clipMs,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memotong audio: $e')),
        );
      }
    }
  }

  String _fmtMs(int ms) {
    final totalTenths = (ms / 100).round();
    final sec = totalTenths ~/ 10;
    final tenths = totalTenths % 10;
    return '${sec.toString().padLeft(2, '0')}.$tenths dtk';
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _posSub?.cancel();
    if (_ownsAudio) {
      _audio.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;
    final clipMs = (_endMs - _startMs).clamp(500, _maxClipMs);
    final quickOptions = [3000, 5000, 8000, 10000];

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.md,
          AppSpacing.xl,
          MediaQuery.of(context).viewInsets.bottom + AppSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: tokens.borderSubtle,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                Icon(Icons.graphic_eq_rounded, color: tokens.audioAmber),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Potong Audio Stiker', style: textTheme.titleMedium),
                      Text(
                        '${widget.title} • Pilih 1–10 detik terbaik',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Container(
              height: 88,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(
                color: tokens.studioCanvasBg,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: tokens.borderSubtle),
              ),
              child: CustomPaint(
                painter: _WaveformPainter(
                  bars: _waveform,
                  startFrac: _startMs / _safeTotalMs,
                  endFrac: _endMs / _safeTotalMs,
                  playheadFrac:
                      _playheadMs == null ? null : (_playheadMs! / _safeTotalMs),
                  activeColor: tokens.audioAmber,
                  inactiveColor: tokens.borderSubtle,
                  playheadColor: tokens.emeraldBright,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            RangeSlider(
              key: const Key('audio_trim_range_slider'),
              min: 0,
              max: _safeTotalMs.toDouble(),
              values: RangeValues(_startMs.toDouble(), _endMs.toDouble()),
              activeColor: tokens.audioAmber,
              inactiveColor: tokens.surfaceElevated,
              onChanged: _onRangeChanged,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${_fmtMs(_startMs)} – ${_fmtMs(_endMs)}',
                  style: textTheme.labelMedium?.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: tokens.audioAmber.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Text(
                    'Durasi: ${(clipMs / 1000).toStringAsFixed(1)} dtk',
                    style: textTheme.labelSmall?.copyWith(
                      color: tokens.audioAmber,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: quickOptions.map((ms) {
                final disabled = _safeTotalMs < ms && ms > 3000;
                return ChoiceChip(
                  key: Key('audio_trim_chip_${ms ~/ 1000}s'),
                  label: Text('${ms ~/ 1000} dtk'),
                  selected: (clipMs - ms).abs() <= 250,
                  onSelected: disabled ? null : (_) => _applyQuickDuration(ms),
                );
              }).toList(),
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                OutlinedButton.icon(
                  key: const Key('audio_trim_play_btn'),
                  onPressed: _togglePreview,
                  icon: Icon(
                    _isPlaying ? Icons.stop_rounded : Icons.play_arrow_rounded,
                    color: tokens.audioAmber,
                  ),
                  label: Text(_isPlaying ? 'Stop' : 'Putar Klip'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    key: const Key('audio_trim_apply_btn'),
                    onPressed: _isSaving ? null : _applyTrim,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: tokens.audioAmber,
                      foregroundColor: tokens.onAudioAmber,
                    ),
                    icon: _isSaving
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: tokens.onAudioAmber,
                            ),
                          )
                        : const Icon(Icons.content_cut_rounded),
                    label: Text(
                      _isSaving ? 'Memotong Audio...' : 'Terapkan Potongan',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  final List<double> bars;
  final double startFrac;
  final double endFrac;
  final double? playheadFrac;
  final Color activeColor;
  final Color inactiveColor;
  final Color playheadColor;

  _WaveformPainter({
    required this.bars,
    required this.startFrac,
    required this.endFrac,
    required this.playheadFrac,
    required this.activeColor,
    required this.inactiveColor,
    required this.playheadColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;

    // Shaded active window
    final leftX = (startFrac.clamp(0.0, 1.0) * size.width);
    final rightX = (endFrac.clamp(0.0, 1.0) * size.width);
    final windowPaint = Paint()..color = activeColor.withValues(alpha: 0.14);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(leftX, 0, rightX, size.height),
        const Radius.circular(6),
      ),
      windowPaint,
    );

    final count = bars.length;
    final slotW = size.width / count;
    final barW = (slotW * 0.56).clamp(2.0, 8.0);
    final midY = size.height / 2;

    for (var i = 0; i < count; i++) {
      final frac = (i + 0.5) / count;
      final inRange = frac >= startFrac && frac <= endFrac;
      final paint = Paint()
        ..color = inRange ? activeColor : inactiveColor
        ..strokeCap = StrokeCap.round;

      final amp = bars[i].clamp(0.1, 1.0);
      final h = amp * (size.height * 0.82);
      final cx = i * slotW + slotW / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx, midY), width: barW, height: h),
          Radius.circular(barW / 2),
        ),
        paint,
      );
    }

    if (playheadFrac != null) {
      final px = playheadFrac!.clamp(0.0, 1.0) * size.width;
      final linePaint = Paint()
        ..color = playheadColor
        ..strokeWidth = 2.5;
      canvas.drawLine(Offset(px, 0), Offset(px, size.height), linePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) {
    return oldDelegate.startFrac != startFrac ||
        oldDelegate.endFrac != endFrac ||
        oldDelegate.playheadFrac != playheadFrac ||
        oldDelegate.bars != bars;
  }
}
