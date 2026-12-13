import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/theme_service.dart';
import '../theme/app_theme.dart';
import 'home_screen.dart';

class OpeningSplashScreen extends StatefulWidget {
  final Duration duration;
  final WidgetBuilder? nextScreenBuilder;
  final ThemeController? themeController;

  const OpeningSplashScreen({
    super.key,
    this.duration = const Duration(milliseconds: 2200),
    this.nextScreenBuilder,
    this.themeController,
  });

  @override
  State<OpeningSplashScreen> createState() => _OpeningSplashScreenState();
}

class _OpeningSplashScreenState extends State<OpeningSplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _entryController;
  late final AnimationController _pulseController;
  late final Animation<double> _logoScale;
  late final Animation<double> _logoBounceY;
  late final Animation<double> _textFade;
  late final Animation<Offset> _textSlide;
  Timer? _navTimer;
  bool _reducedMotionChecked = false;

  @override
  void initState() {
    super.initState();

    _entryController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1150),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );

    _logoScale = CurvedAnimation(
      parent: _entryController,
      curve: const Interval(0.0, 0.65, curve: Curves.elasticOut),
    );
    _logoBounceY = Tween<double>(begin: 38, end: 0).animate(
      CurvedAnimation(
        parent: _entryController,
        curve: const Interval(0.0, 0.55, curve: Curves.easeOutBack),
      ),
    );
    _textFade = CurvedAnimation(
      parent: _entryController,
      curve: const Interval(0.4, 0.95, curve: Curves.easeOut),
    );
    _textSlide = Tween<Offset>(
      begin: const Offset(0, 0.3),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _entryController,
        curve: const Interval(0.4, 0.95, curve: Curves.easeOutCubic),
      ),
    );

    _navTimer = Timer(widget.duration, _goToHome);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reducedMotionChecked) return;
    _reducedMotionChecked = true;

    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _entryController.value = 1.0;
      _pulseController.value = 0.0;
    } else {
      _entryController.forward();
      _pulseController.repeat();
    }
  }

  void _goToHome() {
    if (!mounted) return;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 360),
        pageBuilder: (context, _, _) =>
            widget.nextScreenBuilder?.call(context) ??
            HomeScreen(themeController: widget.themeController),
        transitionsBuilder: (_, animation, _, child) {
          if (disableAnimations) return child;
          return FadeTransition(
            opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
            child: child,
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _navTimer?.cancel();
    _entryController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      backgroundColor: tokens.surfaceBase,
      body: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: _pulseController,
            builder: (context, _) {
              final pulse = disableAnimations
                  ? 0.5
                  : 0.5 + 0.5 * math.sin(_pulseController.value * 2 * math.pi);
              return Container(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.15),
                    radius: 0.72 + pulse * 0.08,
                    colors: [
                      tokens.emerald.withValues(alpha: 0.16),
                      tokens.animatedViolet.withValues(alpha: 0.06),
                      tokens.surfaceBase,
                    ],
                  ),
                ),
              );
            },
          ),
          ExcludeSemantics(
            child: AnimatedBuilder(
              animation: _pulseController,
              builder: (context, _) {
                final t = disableAnimations
                    ? 0.0
                    : _pulseController.value * 2 * math.pi;
                return Stack(
                  children: [
                    _FloatingBadge(
                      alignment: const Alignment(-0.68, -0.34),
                      offsetY: disableAnimations ? 0 : math.sin(t) * 10,
                      icon: Icons.music_note_rounded,
                      color: tokens.audioAmber,
                    ),
                    _FloatingBadge(
                      alignment: const Alignment(0.70, -0.26),
                      offsetY: disableAnimations ? 0 : math.cos(t + 0.8) * 11,
                      icon: Icons.auto_awesome_rounded,
                      color: tokens.animatedViolet,
                    ),
                    _FloatingBadge(
                      alignment: const Alignment(-0.56, 0.22),
                      offsetY: disableAnimations ? 0 : math.cos(t + 1.8) * 9,
                      icon: Icons.brush_rounded,
                      color: tokens.emeraldBright,
                    ),
                    _FloatingBadge(
                      alignment: const Alignment(0.62, 0.24),
                      offsetY: disableAnimations ? 0 : math.sin(t + 2.5) * 10,
                      icon: Icons.emoji_emotions_rounded,
                      color: tokens.cameraSky,
                    ),
                  ],
                );
              },
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedBuilder(
                  animation: Listenable.merge([
                    _entryController,
                    _pulseController,
                  ]),
                  builder: (context, child) {
                    final ringProgress = _pulseController.value;
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        if (!disableAnimations)
                          Transform.scale(
                            scale: 1.0 + ringProgress * 0.65,
                            child: Container(
                              width: 130,
                              height: 130,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: tokens.emerald.withValues(
                                    alpha: (1.0 - ringProgress) * 0.45,
                                  ),
                                  width: 2.5,
                                ),
                              ),
                            ),
                          ),
                        Transform.translate(
                          offset: Offset(
                            0,
                            disableAnimations ? 0 : _logoBounceY.value,
                          ),
                          child: Transform.scale(
                            scale: disableAnimations
                                ? 1.0
                                : _logoScale.value.clamp(0.01, 1.4),
                            child: child,
                          ),
                        ),
                      ],
                    );
                  },
                  child: _PeelingStickerLogo(size: 122, tokens: tokens),
                ),
                const SizedBox(height: 28),
                FadeTransition(
                  opacity: _textFade,
                  child: SlideTransition(
                    position: _textSlide,
                    child: Column(
                      children: [
                        Text(
                          'StikerKu',
                          style: textTheme.displaySmall?.copyWith(
                            fontSize: 36,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.surfaceCard,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: tokens.borderSubtle),
                          ),
                          child: Text(
                            'Foto • Stiker Bergerak • With Audio WA',
                            style: textTheme.labelMedium?.copyWith(
                              color: tokens.emeraldBright,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FloatingBadge extends StatelessWidget {
  final Alignment alignment;
  final double offsetY;
  final IconData icon;
  final Color color;

  const _FloatingBadge({
    required this.alignment,
    required this.offsetY,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: Transform.translate(
        offset: Offset(0, offsetY),
        child: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Icon(icon, color: color, size: 22),
        ),
      ),
    );
  }
}

class _PeelingStickerLogo extends StatelessWidget {
  final double size;
  final StikerKuTokens tokens;

  const _PeelingStickerLogo({required this.size, required this.tokens});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: 'Logo StikerKu',
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _StickerEmblemPainter(tokens: tokens),
          child: const Center(
            child: Padding(
              padding: EdgeInsets.only(right: 6, bottom: 6),
              child: Icon(
                Icons.mood_rounded,
                color: AppPrimitives.emerald950,
                size: 56,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StickerEmblemPainter extends CustomPainter {
  final StikerKuTokens tokens;

  const _StickerEmblemPainter({required this.tokens});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final peel = w * 0.28;

    final mainPath = Path()
      ..moveTo(w * 0.22, 0)
      ..lineTo(w * 0.78, 0)
      ..quadraticBezierTo(w, 0, w, h * 0.22)
      ..lineTo(w, h - peel)
      ..lineTo(w - peel, h)
      ..lineTo(w * 0.22, h)
      ..quadraticBezierTo(0, h, 0, h * 0.78)
      ..lineTo(0, h * 0.22)
      ..quadraticBezierTo(0, 0, w * 0.22, 0)
      ..close();

    canvas.drawShadow(mainPath, tokens.emerald.withValues(alpha: 0.35), 16, false);

    final gradientPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          StikerKuTokens.dark.emeraldBright,
          StikerKuTokens.dark.emerald,
          StikerKuTokens.dark.emeraldDim,
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));

    canvas.drawPath(mainPath, gradientPaint);

    canvas.drawPath(
      mainPath,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.92)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );

    final foldPath = Path()
      ..moveTo(w - peel, h)
      ..lineTo(w - peel, h - peel)
      ..lineTo(w, h - peel)
      ..close();

    canvas.drawPath(
      foldPath,
      Paint()..color = AppPrimitives.emerald200,
    );
  }

  @override
  bool shouldRepaint(covariant _StickerEmblemPainter oldDelegate) =>
      oldDelegate.tokens != tokens;
}
