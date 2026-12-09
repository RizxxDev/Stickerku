import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

class CapCutVideoTimeline extends StatefulWidget {
  final double totalSeconds;
  final double startSeconds;
  final double endSeconds;
  final double currentPositionSeconds;
  final double minClipSeconds;
  final double maxClipSeconds;
  final List<String> thumbnailPaths;
  final ValueChanged<RangeValues> onRangeChanged;
  final ValueChanged<double>? onScrub;
  final VoidCallback? onDragEnd;

  const CapCutVideoTimeline({
    super.key,
    required this.totalSeconds,
    required this.startSeconds,
    required this.endSeconds,
    required this.currentPositionSeconds,
    this.minClipSeconds = 0.4,
    this.maxClipSeconds = 10.0,
    required this.thumbnailPaths,
    required this.onRangeChanged,
    this.onScrub,
    this.onDragEnd,
  });

  @override
  State<CapCutVideoTimeline> createState() => _CapCutVideoTimelineState();
}

class _CapCutVideoTimelineState extends State<CapCutVideoTimeline> {
  static const double _handleWidth = 20.0;
  static const double _trackHeight = 56.0;

  double _dragAccumDx = 0.0;
  double _anchorStart = 0.0;
  double _anchorEnd = 0.0;

  String _formatTick(double sec) {
    final totalTenths = (sec * 10).round().clamp(0, 36000);
    final mins = (totalTenths ~/ 600).toString().padLeft(2, '0');
    final secs = ((totalTenths % 600) ~/ 10).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  void _beginDrag() {
    HapticFeedback.selectionClick();
    _dragAccumDx = 0.0;
    _anchorStart = widget.startSeconds;
    _anchorEnd = widget.endSeconds;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;
    final total = math.max(widget.totalSeconds, 0.4);
    final minLen = math.min(widget.minClipSeconds, total);
    final maxLen = math.min(widget.maxClipSeconds, total);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final totalWidth = math.max(constraints.maxWidth, 120.0);
            final innerWidth =
                math.max(totalWidth - _handleWidth * 2, 40.0);

            double timeToX(double sec) =>
                (sec.clamp(0.0, total) / total) * innerWidth;

            final clampedStart = widget.startSeconds
                .clamp(0.0, math.max(0.0, total - minLen))
                .toDouble();
            final clampedEnd = widget.endSeconds
                .clamp(clampedStart + minLen, total)
                .toDouble();

            final startPx = timeToX(clampedStart);
            final endPx = timeToX(clampedEnd);
            final selectionWidth = math.max(endPx - startPx, 8.0);

            final playSec =
                widget.currentPositionSeconds.clamp(0.0, total);
            final playX = _handleWidth + timeToX(playSec);

            return SizedBox(
              height: _trackHeight + 12,
              width: totalWidth,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // Filmstrip background thumbnails inside handle padding
                  Positioned(
                    left: _handleWidth,
                    right: _handleWidth,
                    top: 6,
                    height: _trackHeight,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (details) {
                          if (widget.onScrub == null) return;
                          final frac = (details.localPosition.dx / innerWidth)
                              .clamp(0.0, 1.0);
                          final targetSec = (frac * total)
                              .clamp(clampedStart, clampedEnd)
                              .toDouble();
                          HapticFeedback.selectionClick();
                          widget.onScrub!(targetSec);
                        },
                        child: _FilmstripRow(
                          thumbnailPaths: widget.thumbnailPaths,
                          tokens: tokens,
                        ),
                      ),
                    ),
                  ),

                  // Left outside darkened scrim
                  if (startPx > 0)
                    Positioned(
                      left: _handleWidth,
                      top: 6,
                      width: startPx,
                      height: _trackHeight,
                      child: IgnorePointer(
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            borderRadius: const BorderRadius.horizontal(
                              left: Radius.circular(8),
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Right outside darkened scrim
                  if (endPx < innerWidth)
                    Positioned(
                      left: _handleWidth + endPx,
                      top: 6,
                      width: innerWidth - endPx,
                      height: _trackHeight,
                      child: IgnorePointer(
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            borderRadius: const BorderRadius.horizontal(
                              right: Radius.circular(8),
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Middle draggable clip window (slides entire selection preserving duration)
                  Positioned(
                    left: _handleWidth + startPx,
                    top: 6,
                    width: selectionWidth,
                    height: _trackHeight,
                    child: GestureDetector(
                      key: const Key('capcut_middle_window'),
                      behavior: HitTestBehavior.translucent,
                      onHorizontalDragStart: (_) => _beginDrag(),
                      onHorizontalDragUpdate: (details) {
                        _dragAccumDx += details.delta.dx;
                        final deltaSec = (_dragAccumDx / innerWidth) * total;
                        final clipLen = (_anchorEnd - _anchorStart)
                            .clamp(minLen, maxLen);
                        final newStart =
                            (_anchorStart + deltaSec).clamp(0.0, total - clipLen);
                        final newEnd = newStart + clipLen;
                        widget.onRangeChanged(RangeValues(newStart, newEnd));
                      },
                      onHorizontalDragEnd: (_) => widget.onDragEnd?.call(),
                      child: Container(
                        decoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(
                              color: tokens.emeraldBright,
                              width: 3.0,
                            ),
                            bottom: BorderSide(
                              color: tokens.emeraldBright,
                              width: 3.0,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Left trim handle
                  Positioned(
                    left: startPx,
                    top: 6,
                    width: _handleWidth,
                    height: _trackHeight,
                    child: GestureDetector(
                      key: const Key('capcut_left_handle'),
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: (_) => _beginDrag(),
                      onHorizontalDragUpdate: (details) {
                        _dragAccumDx += details.delta.dx;
                        final deltaSec = (_dragAccumDx / innerWidth) * total;
                        final minAllowedStart =
                            math.max(0.0, _anchorEnd - maxLen);
                        final maxAllowedStart =
                            math.max(0.0, _anchorEnd - minLen);
                        final newStart = (_anchorStart + deltaSec)
                            .clamp(minAllowedStart, maxAllowedStart);
                        widget.onRangeChanged(
                          RangeValues(newStart, _anchorEnd),
                        );
                      },
                      onHorizontalDragEnd: (_) => widget.onDragEnd?.call(),
                      child: Container(
                        decoration: BoxDecoration(
                          color: tokens.emeraldBright,
                          borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(8),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.35),
                              blurRadius: 4,
                            ),
                          ],
                        ),
                        child: Center(
                          child: Container(
                            width: 3,
                            height: 22,
                            decoration: BoxDecoration(
                              color: tokens.onEmerald,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Right trim handle
                  Positioned(
                    left: _handleWidth + endPx,
                    top: 6,
                    width: _handleWidth,
                    height: _trackHeight,
                    child: GestureDetector(
                      key: const Key('capcut_right_handle'),
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: (_) => _beginDrag(),
                      onHorizontalDragUpdate: (details) {
                        _dragAccumDx += details.delta.dx;
                        final deltaSec = (_dragAccumDx / innerWidth) * total;
                        final minAllowedEnd =
                            math.min(total, _anchorStart + minLen);
                        final maxAllowedEnd =
                            math.min(total, _anchorStart + maxLen);
                        final newEnd = (_anchorEnd + deltaSec)
                            .clamp(minAllowedEnd, maxAllowedEnd);
                        widget.onRangeChanged(
                          RangeValues(_anchorStart, newEnd),
                        );
                      },
                      onHorizontalDragEnd: (_) => widget.onDragEnd?.call(),
                      child: Container(
                        decoration: BoxDecoration(
                          color: tokens.emeraldBright,
                          borderRadius: const BorderRadius.horizontal(
                            right: Radius.circular(8),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.35),
                              blurRadius: 4,
                            ),
                          ],
                        ),
                        child: Center(
                          child: Container(
                            width: 3,
                            height: 22,
                            decoration: BoxDecoration(
                              color: tokens.onEmerald,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Synced white playhead line with top dot
                  Positioned(
                    left: playX - 6,
                    top: 0,
                    bottom: 0,
                    width: 12,
                    child: IgnorePointer(
                      child: Column(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.black.withValues(alpha: 0.45),
                                width: 1,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Container(
                              width: 2.5,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(2),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.55),
                                    blurRadius: 3,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: _handleWidth),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _formatTick(0),
                style: textTheme.labelSmall?.copyWith(
                  color: tokens.textSecondary,
                  fontSize: 12,
                ),
              ),
              Text(
                _formatTick(total / 2),
                style: textTheme.labelSmall?.copyWith(
                  color: tokens.textSecondary,
                  fontSize: 12,
                ),
              ),
              Text(
                _formatTick(total),
                style: textTheme.labelSmall?.copyWith(
                  color: tokens.textSecondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FilmstripRow extends StatelessWidget {
  final List<String> thumbnailPaths;
  final StikerKuTokens tokens;

  const _FilmstripRow({
    required this.thumbnailPaths,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    if (thumbnailPaths.isEmpty) {
      return Row(
        children: List.generate(
          8,
          (idx) => Expanded(
            child: Container(
              margin: EdgeInsets.only(right: idx == 7 ? 0 : 1),
              color: idx.isEven ? tokens.surfaceElevated : tokens.studioCanvasBg,
              child: Icon(
                Icons.movie_rounded,
                size: 14,
                color: tokens.textSecondary.withValues(alpha: 0.35),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: thumbnailPaths.map((path) {
        final file = File(path);
        return Expanded(
          child: file.existsSync()
              ? Image.file(
                  file,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                )
              : Container(color: tokens.surfaceElevated),
        );
      }).toList(),
    );
  }
}
