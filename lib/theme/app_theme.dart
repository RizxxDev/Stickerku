import 'package:material_ui/material_ui.dart';

class AppSpacing {
  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
  static const double xl = 20.0;
  static const double xxl = 24.0;
}

class AppRadius {
  static const double sm = 10.0;
  static const double md = 14.0;
  static const double lg = 20.0;
  static const double xl = 24.0;
}

class AppMotion {
  static const Duration fast = Duration(milliseconds: 120);
  static const Duration normal = Duration(milliseconds: 220);
  static const Duration sheet = Duration(milliseconds: 280);
}

/// Layer 1 — Raw color primitives. UI components must reference [StikerKuTokens]
/// (or semantic constants derived from [AppPrimitives]) rather than raw hex literals.
class AppPrimitives {
  static const Color slate950 = Color(0xFF0A0F14);
  static const Color slate925 = Color(0xFF0D141B);
  static const Color slate900 = Color(0xFF121A22);
  static const Color slate850 = Color(0xFF16212C);
  static const Color slate800 = Color(0xFF1A2632);
  static const Color slate775 = Color(0xFF1F2B34);
  static const Color slate750 = Color(0xFF1E2C3A);
  static const Color slate725 = Color(0xFF151E25);
  static const Color slate700 = Color(0xFF263642);
  static const Color slate600 = Color(0xFF334756);
  static const Color slate500 = Color(0xFF6E8290);
  static const Color slate400 = Color(0xFF9FB3BF);
  static const Color slate100 = Color(0xFFF2F6F8);

  static const Color mint50 = Color(0xFFF4F7F5);
  static const Color mint75 = Color(0xFFF6FAF7);
  static const Color mint100 = Color(0xFFEBF1ED);
  static const Color mint150 = Color(0xFFE2ECE6);
  static const Color mint200 = Color(0xFFD2DDD6);
  static const Color mint250 = Color(0xFFDDE5E0);
  static const Color mint300 = Color(0xFFC2D4C9);
  static const Color mint350 = Color(0xFFCBD6CF);
  static const Color forest600 = Color(0xFF4A5F54);
  static const Color forest500 = Color(0xFF6E8277);
  static const Color forest950 = Color(0xFF0F1C15);

  static const Color emerald200 = Color(0xFFD9FFE8);
  static const Color emerald400 = Color(0xFF34E87A);
  static const Color emerald500 = Color(0xFF25D366);
  static const Color emerald600 = Color(0xFF128C7E);
  static const Color emerald700 = Color(0xFF0F8A47);
  static const Color emerald800 = Color(0xFF0C7A3E);
  static const Color emerald900 = Color(0xFF0B6B36);
  static const Color emerald950 = Color(0xFF052010);

  static const Color amber500 = Color(0xFFFFB300);
  static const Color amber700 = Color(0xFFB46900);
  static const Color amber950 = Color(0xFF1A1000);

  static const Color violet400 = Color(0xFF9D85FF);
  static const Color violet700 = Color(0xFF6344E8);

  static const Color sky400 = Color(0xFF38BDF8);
  static const Color sky700 = Color(0xFF0277BD);

  static const Color coral400 = Color(0xFFFF5C5C);
  static const Color coral700 = Color(0xFFD32F2F);

  static const Color shadowDark = Color(0x66000000);
  static const Color shadowLight = Color(0x140F1C15);
  static const Color scrimDark = Color(0xCC0A0F14);
  static const Color scrimLight = Color(0xA60F1C15);

  static const Color white = Color(0xFFFFFFFF);
  static const Color black = Color(0xFF000000);
}

/// Layer 2 — Semantic tokens bound per brightness theme.
@immutable
class StikerKuTokens extends ThemeExtension<StikerKuTokens> {
  final Color surfaceBase;
  final Color surfaceCard;
  final Color surfaceElevated;
  final Color surfaceGlass;
  final Color surfaceInteractive;
  final Color studioCanvasBg;
  final Color borderSubtle;
  final Color borderHighlight;
  final Color borderActive;
  final Color shadowColor;
  final Color scrimOverlay;
  final Color emerald;
  final Color onEmerald;
  final Color emeraldBright;
  final Color emeraldDim;
  final Color audioAmber;
  final Color onAudioAmber;
  final Color animatedViolet;
  final Color cameraSky;
  final Color dangerCoral;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color checkerLight;
  final Color checkerDark;

  const StikerKuTokens({
    required this.surfaceBase,
    required this.surfaceCard,
    required this.surfaceElevated,
    required this.surfaceGlass,
    required this.surfaceInteractive,
    required this.studioCanvasBg,
    required this.borderSubtle,
    required this.borderHighlight,
    required this.borderActive,
    required this.shadowColor,
    required this.scrimOverlay,
    required this.emerald,
    required this.onEmerald,
    required this.emeraldBright,
    required this.emeraldDim,
    required this.audioAmber,
    required this.onAudioAmber,
    required this.animatedViolet,
    required this.cameraSky,
    required this.dangerCoral,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.checkerLight,
    required this.checkerDark,
  });

  static const StikerKuTokens dark = StikerKuTokens(
    surfaceBase: AppPrimitives.slate950,
    surfaceCard: AppPrimitives.slate900,
    surfaceElevated: AppPrimitives.slate800,
    surfaceGlass: AppPrimitives.slate850,
    surfaceInteractive: AppPrimitives.slate750,
    studioCanvasBg: AppPrimitives.slate925,
    borderSubtle: AppPrimitives.slate700,
    borderHighlight: AppPrimitives.slate600,
    borderActive: AppPrimitives.emerald500,
    shadowColor: AppPrimitives.shadowDark,
    scrimOverlay: AppPrimitives.scrimDark,
    emerald: AppPrimitives.emerald500,
    onEmerald: AppPrimitives.emerald950,
    emeraldBright: AppPrimitives.emerald400,
    emeraldDim: AppPrimitives.emerald600,
    audioAmber: AppPrimitives.amber500,
    onAudioAmber: AppPrimitives.amber950,
    animatedViolet: AppPrimitives.violet400,
    cameraSky: AppPrimitives.sky400,
    dangerCoral: AppPrimitives.coral400,
    textPrimary: AppPrimitives.slate100,
    textSecondary: AppPrimitives.slate400,
    textMuted: AppPrimitives.slate500,
    checkerLight: AppPrimitives.slate775,
    checkerDark: AppPrimitives.slate725,
  );

  static const StikerKuTokens light = StikerKuTokens(
    surfaceBase: AppPrimitives.mint50,
    surfaceCard: AppPrimitives.white,
    surfaceElevated: AppPrimitives.mint100,
    surfaceGlass: AppPrimitives.mint75,
    surfaceInteractive: AppPrimitives.mint150,
    studioCanvasBg: AppPrimitives.slate925,
    borderSubtle: AppPrimitives.mint200,
    borderHighlight: AppPrimitives.mint300,
    borderActive: AppPrimitives.emerald700,
    shadowColor: AppPrimitives.shadowLight,
    scrimOverlay: AppPrimitives.scrimLight,
    emerald: AppPrimitives.emerald700,
    onEmerald: AppPrimitives.white,
    emeraldBright: AppPrimitives.emerald800,
    emeraldDim: AppPrimitives.emerald900,
    audioAmber: AppPrimitives.amber700,
    onAudioAmber: AppPrimitives.white,
    animatedViolet: AppPrimitives.violet700,
    cameraSky: AppPrimitives.sky700,
    dangerCoral: AppPrimitives.coral700,
    textPrimary: AppPrimitives.forest950,
    textSecondary: AppPrimitives.forest600,
    textMuted: AppPrimitives.forest500,
    checkerLight: AppPrimitives.mint250,
    checkerDark: AppPrimitives.mint350,
  );

  @override
  StikerKuTokens copyWith({
    Color? surfaceBase,
    Color? surfaceCard,
    Color? surfaceElevated,
    Color? surfaceGlass,
    Color? surfaceInteractive,
    Color? studioCanvasBg,
    Color? borderSubtle,
    Color? borderHighlight,
    Color? borderActive,
    Color? shadowColor,
    Color? scrimOverlay,
    Color? emerald,
    Color? onEmerald,
    Color? emeraldBright,
    Color? emeraldDim,
    Color? audioAmber,
    Color? onAudioAmber,
    Color? animatedViolet,
    Color? cameraSky,
    Color? dangerCoral,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? checkerLight,
    Color? checkerDark,
  }) {
    return StikerKuTokens(
      surfaceBase: surfaceBase ?? this.surfaceBase,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      surfaceGlass: surfaceGlass ?? this.surfaceGlass,
      surfaceInteractive: surfaceInteractive ?? this.surfaceInteractive,
      studioCanvasBg: studioCanvasBg ?? this.studioCanvasBg,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      borderHighlight: borderHighlight ?? this.borderHighlight,
      borderActive: borderActive ?? this.borderActive,
      shadowColor: shadowColor ?? this.shadowColor,
      scrimOverlay: scrimOverlay ?? this.scrimOverlay,
      emerald: emerald ?? this.emerald,
      onEmerald: onEmerald ?? this.onEmerald,
      emeraldBright: emeraldBright ?? this.emeraldBright,
      emeraldDim: emeraldDim ?? this.emeraldDim,
      audioAmber: audioAmber ?? this.audioAmber,
      onAudioAmber: onAudioAmber ?? this.onAudioAmber,
      animatedViolet: animatedViolet ?? this.animatedViolet,
      cameraSky: cameraSky ?? this.cameraSky,
      dangerCoral: dangerCoral ?? this.dangerCoral,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      checkerLight: checkerLight ?? this.checkerLight,
      checkerDark: checkerDark ?? this.checkerDark,
    );
  }

  @override
  StikerKuTokens lerp(covariant ThemeExtension<StikerKuTokens>? other, double t) {
    if (other is! StikerKuTokens) return this;
    return StikerKuTokens(
      surfaceBase: Color.lerp(surfaceBase, other.surfaceBase, t)!,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      surfaceGlass: Color.lerp(surfaceGlass, other.surfaceGlass, t)!,
      surfaceInteractive:
          Color.lerp(surfaceInteractive, other.surfaceInteractive, t)!,
      studioCanvasBg: Color.lerp(studioCanvasBg, other.studioCanvasBg, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      borderHighlight: Color.lerp(borderHighlight, other.borderHighlight, t)!,
      borderActive: Color.lerp(borderActive, other.borderActive, t)!,
      shadowColor: Color.lerp(shadowColor, other.shadowColor, t)!,
      scrimOverlay: Color.lerp(scrimOverlay, other.scrimOverlay, t)!,
      emerald: Color.lerp(emerald, other.emerald, t)!,
      onEmerald: Color.lerp(onEmerald, other.onEmerald, t)!,
      emeraldBright: Color.lerp(emeraldBright, other.emeraldBright, t)!,
      emeraldDim: Color.lerp(emeraldDim, other.emeraldDim, t)!,
      audioAmber: Color.lerp(audioAmber, other.audioAmber, t)!,
      onAudioAmber: Color.lerp(onAudioAmber, other.onAudioAmber, t)!,
      animatedViolet: Color.lerp(animatedViolet, other.animatedViolet, t)!,
      cameraSky: Color.lerp(cameraSky, other.cameraSky, t)!,
      dangerCoral: Color.lerp(dangerCoral, other.dangerCoral, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      checkerLight: Color.lerp(checkerLight, other.checkerLight, t)!,
      checkerDark: Color.lerp(checkerDark, other.checkerDark, t)!,
    );
  }
}

/// Layer 3 — Application Theme & Component State Specs.
class AppTheme {
  static const String displayFont = 'CabinetGrotesk';
  static const String bodyFont = 'PlusJakartaSans';

  // Backward-compatible Dark Studio static color aliases
  static const Color bgDark = AppPrimitives.slate950;
  static const Color surfaceCard = AppPrimitives.slate900;
  static const Color surfaceElevated = AppPrimitives.slate800;
  static const Color borderSubtle = AppPrimitives.slate700;

  static const Color emerald = AppPrimitives.emerald500;
  static const Color emeraldBright = AppPrimitives.emerald400;
  static const Color emeraldDim = AppPrimitives.emerald600;

  static const Color audioAmber = AppPrimitives.amber500;
  static const Color animatedViolet = AppPrimitives.violet400;
  static const Color dangerCoral = AppPrimitives.coral400;

  static const Color textPrimary = AppPrimitives.slate100;
  static const Color textSecondary = AppPrimitives.slate400;

  static StikerKuTokens tokens(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<StikerKuTokens>() ??
        (theme.brightness == Brightness.light
            ? StikerKuTokens.light
            : StikerKuTokens.dark);
  }

  static ThemeData darkTheme() =>
      _buildTheme(Brightness.dark, StikerKuTokens.dark);

  static ThemeData lightTheme() =>
      _buildTheme(Brightness.light, StikerKuTokens.light);

  static TextTheme _buildTextTheme(StikerKuTokens t) {
    return TextTheme(
      displaySmall: TextStyle(
        fontFamily: displayFont,
        fontSize: 32,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
        height: 1.15,
        color: t.textPrimary,
      ),
      headlineMedium: TextStyle(
        fontFamily: displayFont,
        fontSize: 24,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        height: 1.2,
        color: t.textPrimary,
      ),
      headlineSmall: TextStyle(
        fontFamily: displayFont,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        height: 1.25,
        color: t.textPrimary,
      ),
      titleLarge: TextStyle(
        fontFamily: displayFont,
        fontSize: 18,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        height: 1.3,
        color: t.textPrimary,
      ),
      titleMedium: TextStyle(
        fontFamily: bodyFont,
        fontSize: 16,
        fontWeight: FontWeight.w700,
        height: 1.35,
        color: t.textPrimary,
      ),
      titleSmall: TextStyle(
        fontFamily: bodyFont,
        fontSize: 14,
        fontWeight: FontWeight.w700,
        height: 1.35,
        color: t.textPrimary,
      ),
      bodyLarge: TextStyle(
        fontFamily: bodyFont,
        fontSize: 15,
        fontWeight: FontWeight.w500,
        height: 1.45,
        color: t.textPrimary,
      ),
      bodyMedium: TextStyle(
        fontFamily: bodyFont,
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        height: 1.45,
        color: t.textPrimary,
      ),
      bodySmall: TextStyle(
        fontFamily: bodyFont,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        height: 1.4,
        color: t.textSecondary,
      ),
      labelLarge: TextStyle(
        fontFamily: bodyFont,
        fontSize: 14,
        fontWeight: FontWeight.w700,
        height: 1.25,
        color: t.textPrimary,
      ),
      labelMedium: TextStyle(
        fontFamily: bodyFont,
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        height: 1.25,
        color: t.textPrimary,
      ),
      labelSmall: TextStyle(
        fontFamily: bodyFont,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        height: 1.25,
        color: t.textSecondary,
      ),
    );
  }

  static ThemeData _buildTheme(Brightness brightness, StikerKuTokens t) {
    final isDark = brightness == Brightness.dark;
    final base = isDark
        ? ThemeData.dark(useMaterial3: true)
        : ThemeData.light(useMaterial3: true);
    final textTheme = _buildTextTheme(t);

    return base.copyWith(
      scaffoldBackgroundColor: t.surfaceBase,
      extensions: [t],
      textTheme: textTheme,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: t.emerald,
        onPrimary: t.onEmerald,
        secondary: t.emeraldBright,
        onSecondary: t.onEmerald,
        tertiary: t.animatedViolet,
        onTertiary: Colors.white,
        surface: t.surfaceCard,
        onSurface: t.textPrimary,
        error: t.dangerCoral,
        onError: Colors.white,
        outline: t.borderSubtle,
      ),
      dividerColor: t.borderSubtle,
      appBarTheme: AppBarTheme(
        backgroundColor: t.surfaceBase,
        foregroundColor: t.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.headlineSmall,
      ),
      cardTheme: CardThemeData(
        color: t.surfaceCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: t.borderSubtle, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: t.surfaceCard,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          side: BorderSide(color: t.borderSubtle),
        ),
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: t.surfaceCard,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: Colors.black.withValues(alpha: isDark ? 0.65 : 0.45),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: t.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: t.borderHighlight),
        ),
        textStyle: textTheme.labelMedium,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: t.emerald,
        foregroundColor: t.onEmerald,
        elevation: 4,
        highlightElevation: 6,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadius.lg)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: t.surfaceGlass,
        hintStyle: TextStyle(color: t.textSecondary, fontSize: 13.5),
        labelStyle: TextStyle(color: t.textSecondary, fontSize: 13.5),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: t.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: t.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: t.borderActive, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: t.dangerCoral, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return t.surfaceElevated;
            }
            if (states.contains(WidgetState.pressed)) {
              return isDark ? t.emeraldBright : t.emeraldDim;
            }
            return t.emerald;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return t.textMuted;
            }
            return t.onEmerald;
          }),
          elevation: const WidgetStatePropertyAll(0),
          minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
          textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return t.textMuted;
            }
            return t.textPrimary;
          }),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.pressed)) {
              return t.surfaceInteractive;
            }
            return Colors.transparent;
          }),
          side: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return BorderSide(color: t.borderSubtle);
            }
            if (states.contains(WidgetState.focused) ||
                states.contains(WidgetState.pressed)) {
              return BorderSide(color: t.borderActive, width: 1.4);
            }
            return BorderSide(color: t.borderHighlight, width: 1.2);
          }),
          minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
          textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: t.emeraldBright,
          minimumSize: const Size(48, 48),
          textStyle: textTheme.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: t.textPrimary,
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: t.surfaceGlass,
        selectedColor: t.emerald.withValues(alpha: isDark ? 0.22 : 0.16),
        labelStyle: textTheme.labelMedium,
        secondaryLabelStyle: textTheme.labelMedium?.copyWith(color: t.emeraldBright),
        side: WidgetStateBorderSide.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return BorderSide(color: t.borderActive, width: 1.2);
          }
          return BorderSide(color: t.borderSubtle);
        }),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: t.emerald,
        inactiveTrackColor: t.borderSubtle,
        thumbColor: t.emeraldBright,
        overlayColor: t.emerald.withValues(alpha: 0.18),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark ? t.surfaceElevated : t.textPrimary,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: isDark ? t.textPrimary : Colors.white,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
    );
  }
}

/// Smooth studio page route with subtle fade + vertical slide that honors reduced motion.
class AppPageRoute {
  static Route<T> route<T>(Widget page) {
    return PageRouteBuilder<T>(
      transitionDuration: AppMotion.normal,
      reverseTransitionDuration: AppMotion.fast,
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (context, animation, _, child) {
        if (MediaQuery.disableAnimationsOf(context)) {
          return child;
        }
        final fade = CurvedAnimation(parent: animation, curve: Curves.easeOut);
        final slide = Tween<Offset>(
          begin: const Offset(0, 0.03),
          end: Offset.zero,
        ).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        );
        return FadeTransition(
          opacity: fade,
          child: SlideTransition(position: slide, child: child),
        );
      },
    );
  }

  static Future<T?> push<T>(BuildContext context, Widget page) {
    return Navigator.push<T>(context, route<T>(page));
  }
}
