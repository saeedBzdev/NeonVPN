import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'core/vpn_controller.dart';
import 'l10n/strings.dart';
import 'ui/glass.dart';
import 'ui/home.dart';
import 'ui/splash.dart';

/// Status / navigation bar icons for the light or the dark page.
SystemUiOverlayStyle systemBars(bool dark) => SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark, // Android
      statusBarBrightness: dark ? Brightness.dark : Brightness.light, // iOS naming
      systemNavigationBarColor: dark ? const Color(0xFF070A18) : const Color(0xFFF1F3FA),
      systemNavigationBarDividerColor: dark ? const Color(0xFF070A18) : const Color(0xFFF1F3FA),
      systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    );

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dark = await NeonTheme.instance.load();
  SystemChrome.setSystemUIOverlayStyle(systemBars(dark));
  final lang = LangController();
  await lang.load();
  final vpn = VpnController();
  vpn.init(); // starts the hidden subscription refresh - runs while the splash plays
  vpn.applyLanguage(S(lang.value));
  runApp(NeonApp(vpn: vpn, lang: lang));
}

ThemeData neonTheme({bool dark = false}) => ThemeData(
      brightness: dark ? Brightness.dark : Brightness.light,
      fontFamily: 'Vazirmatn',
      // colour emoji (flags) - on Android the system emoji font is used anyway
      fontFamilyFallback: const ['NotoColorEmoji'],
      scaffoldBackgroundColor: dark ? const Color(0xFF0B0F22) : const Color(0xFFFFFFFF),
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF7B6CF6),
        brightness: dark ? Brightness.dark : Brightness.light,
        surface: dark ? const Color(0xFF151A36) : Colors.white,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: const Color(0xFF00A57F)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? const Color(0xFF2A3160) : null,
        contentTextStyle: dark ? const TextStyle(color: Color(0xFFECEEFF)) : null,
      ),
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
      builder: (context, l, _) => ValueListenableBuilder<bool>(
        valueListenable: NeonTheme.instance,
        builder: (context, dark, _) {
          final s = S(l);
          // the whole tree rebuilds on a theme flip: the palette getters in glass.dart read it
          // synchronously, so no const widget holding a colour may be reused here.
          return MaterialApp(
            title: s.t('appName'),
            debugShowCheckedModeBanner: false,
            theme: neonTheme(dark: dark),
            // RTL for Persian (no flutter_localizations needed: the whole navigator sits in here).
            builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
              value: systemBars(dark),
              child: Strings(
                s: s,
                child: Directionality(textDirection: s.dir, child: child!),
              ),
            ),
            home: AnimatedSwitcher(
              key: ValueKey('theme-${dark ? 'dark' : 'light'}'),
              duration: const Duration(milliseconds: 650),
              switchInCurve: Curves.easeOut,
              transitionBuilder: (c, a) => FadeTransition(
                opacity: a,
                child: ScaleTransition(scale: Tween(begin: 1.04, end: 1.0).animate(a), child: c),
              ),
              child: _splash
                  ? SplashScreen(key: const ValueKey('splash'), onDone: () => setState(() => _splash = false))
                  : HomePage(
                      key: ValueKey('home-${dark ? 'dark' : 'light'}'),
                      vpn: widget.vpn,
                      lang: lang,
                    ),
            ),
          );
        },
      ),
    );
  }
}
