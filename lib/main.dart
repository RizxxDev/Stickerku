import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'screens/opening_splash_screen.dart';
import 'services/theme_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final themeController = ThemeController();
  await themeController.loadSavedMode();
  runApp(StikerKuApp(themeController: themeController));
}

class StikerKuApp extends StatefulWidget {
  final Duration splashDuration;
  final ThemeController? themeController;

  const StikerKuApp({
    super.key,
    this.splashDuration = const Duration(milliseconds: 2200),
    this.themeController,
  });

  @override
  State<StikerKuApp> createState() => _StikerKuAppState();
}

class _StikerKuAppState extends State<StikerKuApp> {
  late final ThemeController _themeController;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.themeController == null;
    _themeController = widget.themeController ?? ThemeController();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _themeController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: _themeController,
      builder: (context, mode, _) {
        final platformBrightness =
            WidgetsBinding.instance.platformDispatcher.platformBrightness;
        final isDark = mode == ThemeMode.dark ||
            (mode == ThemeMode.system && platformBrightness == Brightness.dark);
        final tokens = isDark ? StikerKuTokens.dark : StikerKuTokens.light;

        SystemChrome.setSystemUIOverlayStyle(
          SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness:
                isDark ? Brightness.light : Brightness.dark,
            systemNavigationBarColor: tokens.surfaceBase,
            systemNavigationBarIconBrightness:
                isDark ? Brightness.light : Brightness.dark,
          ),
        );

        return MaterialApp(
          title: 'StikerKu',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme(),
          darkTheme: AppTheme.darkTheme(),
          themeMode: mode,
          home: OpeningSplashScreen(
            duration: widget.splashDuration,
            themeController: _themeController,
          ),
        );
      },
    );
  }
}
