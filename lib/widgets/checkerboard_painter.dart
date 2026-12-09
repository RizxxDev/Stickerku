import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Draws a subtle checkerboard pattern representing transparent sticker canvas pixels.
class CheckerboardPainter extends CustomPainter {
  final double cellSize;
  final Color lightColor;
  final Color darkColor;

  const CheckerboardPainter({
    this.cellSize = 14,
    this.lightColor = const Color(0xFF1F2B34),
    this.darkColor = const Color(0xFF151E25),
  });

  factory CheckerboardPainter.forTokens(
    StikerKuTokens tokens, {
    double cellSize = 14,
    bool forceDarkStudio = false,
  }) {
    if (forceDarkStudio) {
      return CheckerboardPainter(
        cellSize: cellSize,
        lightColor: StikerKuTokens.dark.checkerLight,
        darkColor: StikerKuTokens.dark.checkerDark,
      );
    }
    return CheckerboardPainter(
      cellSize: cellSize,
      lightColor: tokens.checkerLight,
      darkColor: tokens.checkerDark,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final lightPaint = Paint()..color = lightColor;
    final darkPaint = Paint()..color = darkColor;

    final cols = (size.width / cellSize).ceil();
    final rows = (size.height / cellSize).ceil();

    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < cols; col++) {
        final isEven = (row + col).isEven;
        canvas.drawRect(
          Rect.fromLTWH(
            col * cellSize,
            row * cellSize,
            cellSize,
            cellSize,
          ),
          isEven ? lightPaint : darkPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant CheckerboardPainter oldDelegate) =>
      oldDelegate.cellSize != cellSize ||
      oldDelegate.lightColor != lightColor ||
      oldDelegate.darkColor != darkColor;
}
