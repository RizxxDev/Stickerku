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

@immutable
class StikerKuTokens extends ThemeExtension<StikerKuTokens> {
  final Color surfaceBase;
  final Color surfaceCard;
  final Color surfaceElevated;
  final Color studioCanvasBg;
  final Color borderSubtle;
  final Color emerald;
  final Color onEmerald;
  final Color emeraldBright;
  final Color emeraldDim;
  final Color audioAmber;
  final Color onAudioAmber;
  final Color animatedViolet;
  final Color dangerCoral;
  final Color textPrimary;
  final Color textSecondary;
  final Color checkerLight;
  final Color checkerDark;

  const StikerKuTokens({
    required this.surfaceBase,
    required this.surfaceCard,
    required this.surfaceElevated,
    required this.studioCanvasBg,
    required this.borderSubtle,
    required this.emerald,
    required this.onEmerald,
    required this.emeraldBright,
    required this.emeraldDim,
    required this.audioAmber,
    required this.onAudioAmber,
    required this.animatedViolet,
    required this.dangerCoral,
    required this.textPrimary,
    required this.textSecondary,
    required this.checkerLight,
    required this.checkerDark,
  });

  static const StikerKuTokens dark = StikerKuTokens(
    surfaceBase: Color(0xFF0A0F14),
    surfaceCard: Color(0xFF121A22),
    surfaceElevated: Color(0xFF1A2632),
    studioCanvasBg: Color(0xFF0D141B),
    borderSubtle: Color(0xFF263642),
    emerald: Color(0xFF25D366),
    onEmerald: Color(0xFF052010),
    emeraldBright: Color(0xFF34E87A),
    emeraldDim: Color(0xFF128C7E),
    audioAmber: Color(0xFFFFB300),
    onAudioAmber: Color(0xFF1A1000),
    animatedViolet: Color(0xFF9D85FF),
    dangerCoral: Color(0xFFFF5C5C),
    textPrimary: Color(0xFFF2F6F8),
    textSecondary: Color(0xFF9FB3BF),
    checkerLight: Color(0xFF1F2B34),
    checkerDark: Color(0xFF151E25),
  );

  static const StikerKuTokens light = StikerKuTokens(
    surfaceBase: Color(0xFFF4F7F5),
    surfaceCard: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFEBF1ED),
    studioCanvasBg: Color(0xFF0D141B),
    borderSubtle: Color(0xFFD2DDD6),
    emerald: Color(0xFF0F8A47),
    onEmerald: Color(0xFFFFFFFF),
    emeraldBright: Color(0xFF0C7A3E),
    emeraldDim: Color(0xFF0B6B36),
    audioAmber: Color(0xFFB46900),
    onAudioAmber: Color(0xFFFFFFFF),
    animatedViolet: Color(0xFF6344E8),
    dangerCoral: Color(0xFFD32F2F),
    textPrimary: Color(0xFF0F1C15),
    textSecondary: Color(0xFF4A5F54),
    checkerLight: Color(0xFFDDE5E0),
    checkerDark: Color(0xFFCBD6CF),
  );

  @override
  StikerKuTokens copyWith({
    Color? surfaceBase,
    Color? surfaceCard,
    Color? surfaceElevated,
    Color? studioCanvasBg,
    Color? borderSubtle,
    Color? emerald,
    Color? onEmerald,
    Color? emeraldBright,
    Color? emeraldDim,
    Color? audioAmber,
    Color? onAudioAmber,
    Color? animatedViolet,
    Color? dangerCoral,
    Color? textPrimary,
    Color? textSecondary,
    Color? checkerLight,
    Color? checkerDark,
  }) {
    return StikerKuTokens(
      surfaceBase: surfaceBase ?? this.surfaceBase,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      studioCanvasBg: studioCanvasBg ?? this.studioCanvasBg,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      emerald: emerald ?? this.emerald,
      onEmerald: onEmerald ?? this.onEmerald,
      emeraldBright: emeraldBright ?? this.emeraldBright,
      emeraldDim: emeraldDim ?? this.emeraldDim,
      audioAmber: audioAmber ?? this.audioAmber,
      onAudioAmber: onAudioAmber ?? this.onAudioAmber,
      animatedViolet: animatedViolet ?? this.animatedViolet,
      dangerCoral: dangerCoral ?? this.dangerCoral,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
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
      studioCanvasBg: Color.lerp(studioCanvasBg, other.studioCanvasBg, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      emerald: Color.lerp(emerald, other.emerald, t)!,
      onEmerald: Color.lerp(onEmerald, other.onEmerald, t)!,
      emeraldBright: Color.lerp(emeraldBright, other.emeraldBright, t)!,
      emeraldDim: Color.lerp(emeraldDim, other.emeraldDim, t)!,
      audioAmber: Color.lerp(audioAmber, other.audioAmber, t)!,
      onAudioAmber: Color.lerp(onAudioAmber, other.onAudioAmber, t)!,
      animatedViolet: Color.lerp(animatedViolet, other.animatedViolet, t)!,
      dangerCoral: Color.lerp(dangerCoral, other.dangerCoral, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      checkerLight: Color.lerp(checkerLight, other.checkerLight, t)!,
      checkerDark: Color.lerp(checkerDark, other.checkerDark, t)!,
    );
  }
}

class AppTheme {
  static const String displayFont = 'CabinetGrotesk';
  static const String bodyFont = 'PlusJakartaSans';

  // Backward-compatible Dark Studio static color aliases
  static const Color bgDark = Color(0xFF0A0F14);
  static const Color surfaceCard = Color(0xFF121A22);
  static const Color surfaceElevated = Color(0xFF1A2632);
  static const Color borderSubtle = Color(0xFF263642);

  static const Color emerald = Color(0xFF25D366);
  static const Color emeraldBright = Color(0xFF34E87A);
  static const Color emeraldDim = Color(0xFF128C7E);

  static const Color audioAmber = Color(0xFFFFB300);
  static const Color animatedViolet = Color(0xFF9D85FF);
  static const Color dangerCoral = Color(0xFFFF5C5C);

  static const Color textPrimary = Color(0xFFF2F6F8);
  static const Color textSecondary = Color(0xFF9FB3BF);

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
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: t.emerald,
        foregroundColor: t.onEmerald,
        elevation: 6,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadius.lg)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: t.surfaceElevated,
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
          borderSide: BorderSide(color: t.emerald, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: t.dangerCoral, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: t.emerald,
          foregroundColor: t.onEmerald,
          minimumSize: const Size(48, 48),
          textStyle: textTheme.labelLarge,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: t.textPrimary,
          minimumSize: const Size(48, 48),
          side: BorderSide(color: t.borderSubtle, width: 1.3),
          textStyle: textTheme.labelLarge,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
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
        backgroundColor: t.surfaceCard,
        selectedColor: t.emerald.withValues(alpha: isDark ? 0.22 : 0.16),
        labelStyle: textTheme.labelMedium,
        secondaryLabelStyle: textTheme.labelMedium?.copyWith(color: t.emeraldBright),
        side: BorderSide(color: t.borderSubtle),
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
