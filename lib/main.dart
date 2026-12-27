import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'core/vpn_controller.dart';
import 'l10n/strings.dart';
import 'ui/glass.dart';
import 'ui/home.dart';
import 'ui/splash.dart';

const SystemUiOverlayStyle kLightBars = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark, // Android: dark icons on the white page
  statusBarBrightness: Brightness.light, // iOS naming
  systemNavigationBarColor: kPageBottom,
  systemNavigationBarDividerColor: kPageBottom,
  systemNavigationBarIconBrightness: Brightness.dark,
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(kLightBars);
  final lang = LangController();
  await lang.load();
  final vpn = VpnController();
  vpn.init(); // starts the hidden subscription refresh - runs while the splash plays
  vpn.applyLanguage(S(lang.value));
  runApp(NeonApp(vpn: vpn, lang: lang));
}

ThemeData neonTheme() => ThemeData(
      brightness: Brightness.light,
      fontFamily: 'Vazirmatn',
      // colour emoji (flags) - on Android the system emoji font is used anyway
      fontFamilyFallback: const ['NotoColorEmoji'],
      scaffoldBackgroundColor: kPageTop,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF7B6CF6),
        brightness: Brightness.light,
        surface: Colors.white,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: const Color(0xFF00A57F)),
      ),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );

/// Bare app shell (theme, strings, text direction) around [child], for tests and screenshots.
class NeonTestShell extends StatelessWidget {
  const NeonTestShell({super.key, required this.lang, required this.child});
  final AppLang lang;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = S(lang);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: neonTheme(),
      builder: (context, c) => Strings(s: s, child: Directionality(textDirection: s.dir, child: c!)),
      home: child,
    );
  }
}

class NeonApp extends StatefulWidget {
  const NeonApp({super.key, required this.vpn, this.lang, this.showSplash = true});
  final VpnController vpn;
  final LangController? lang;
  final bool showSplash;

  @override
  State<NeonApp> createState() => _NeonAppState();
}

class _NeonAppState extends State<NeonApp> {
  late final LangController lang = widget.lang ?? LangController();
  late bool _splash = widget.showSplash;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppLang>(
      valueListenable: lang,
      builder: (context, l, _) {
        final s = S(l);
        return MaterialApp(
          title: s.t('appName'),
          debugShowCheckedModeBanner: false,
          theme: neonTheme(),
          // TODO(i18n): RTL is set manually via Directionality; built-in widget localizations
          //  (Material strings, date/number formats) still default to English. To follow the
          //  system locale fully, add flutter_localizations + localizationsDelegates and
          //  supportedLocales here — needs a UI test pass, deliberately not done in the
          //  security-hardening change set.
          builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: kLightBars,
            child: Strings(
              s: s,
              child: Directionality(textDirection: s.dir, child: child!),
            ),
          ),
          home: AnimatedSwitcher(
            duration: const Duration(milliseconds: 650),
            switchInCurve: Curves.easeOut,
            transitionBuilder: (c, a) => FadeTransition(
              opacity: a,
              child: ScaleTransition(scale: Tween(begin: 1.04, end: 1.0).animate(a), child: c),
            ),
            child: _splash
                ? SplashScreen(key: const ValueKey('splash'), onDone: () => setState(() => _splash = false))
                : HomePage(key: const ValueKey('home'), vpn: widget.vpn, lang: lang),
          ),
        );
      },
    );
  }
}
