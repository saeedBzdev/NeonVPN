import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neonvpn/core/net.dart';
import 'package:neonvpn/core/vpn_controller.dart';
import 'package:neonvpn/l10n/strings.dart';
import 'package:neonvpn/main.dart';
import 'package:neonvpn/ui/maker.dart';
import 'package:neonvpn/ui/splash.dart';
import 'package:shared_preferences/shared_preferences.dart';

VpnController _vpn(WidgetTester t) {
  // phone-sized surface (390x844 dp)
  t.view.physicalSize = const Size(1170, 2532);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  const ch = MethodChannel('neonvpn/vpn');
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
    if (call.method == 'status') return {'state': 'idle', 'error': '', 'core': ''};
    if (call.method == 'systemDns') return <String>[];
    return true;
  });
  return VpnController(channel: ch);
}

/// The globe ticker never settles, so step frames manually (first frame starts the animations).
Future<void> _frames(WidgetTester t, [int ms = 800]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('Persian when chosen: RTL, «قطع شد», globe, no sub URL on screen', (t) async {
    SharedPreferences.setMockInitialValues({});
    final vpn = _vpn(t);
    await t.pumpWidget(NeonApp(vpn: vpn, lang: LangController(AppLang.fa), showSplash: false));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('قطع شد'), findsOneWidget);
    expect(find.text('نئون وی‌پی‌ان'), findsOneWidget);
    expect(Directionality.of(t.element(find.text('قطع شد'))), TextDirection.rtl);
    expect(find.byKey(const Key('globe')), findsOneWidget);
    expect(find.textContaining('workers.dev'), findsNothing);
    await t.tap(find.byKey(const Key('settings')));
    await _frames(t);
    expect(find.text('sing-box'), findsNothing); // core picker removed: Mihomo only
    expect(find.byKey(const Key('core-mihomo')), findsNothing);
    expect(find.byKey(const Key('core-version')), findsOneWidget);
    expect(find.textContaining('Mihomo v$kMihomoVersion'), findsOneWidget);
    expect(find.textContaining('workers.dev'), findsNothing);

    // switch to English in the settings sheet
    await t.tap(find.byKey(const Key('lang-en')));
    await _frames(t);
    expect(find.text('Disconnected'), findsOneWidget);
    expect(Directionality.of(t.element(find.text('Disconnected'))), TextDirection.ltr);
    final p = await SharedPreferences.getInstance();
    expect(p.getString(LangController.prefsKey), 'en');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('connected: «وصل شد», masked IP, upload/download cards', (t) async {
    SharedPreferences.setMockInitialValues({});
    final vpn = _vpn(t);
    await t.pumpWidget(NeonApp(vpn: vpn, lang: LangController(AppLang.fa), showSplash: false));
    await t.pump(const Duration(milliseconds: 100));
    vpn.debugSetState(
      phase: VpnPhase.connected,
      ip: const IpInfo('185.12.34.56', 'DE', 'Germany'),
      traffic: const TrafficStats(
        up: 3 * 1024 * 1024,
        down: 48 * 1024 * 1024,
        upSpeed: 52 * 1024,
        downSpeed: 1.6 * 1024 * 1024,
      ),
    );
    await _frames(t, 1000);
    expect(find.text('وصل شد'), findsOneWidget);
    expect(find.text('185.•••.•••.56'), findsOneWidget);
    expect(find.textContaining('185.12'), findsNothing);
    expect(find.byKey(const Key('traffic-up')), findsOneWidget);
    expect(find.byKey(const Key('traffic-down')), findsOneWidget);
    expect(find.text('آپلود'), findsOneWidget);
    expect(find.text('دانلود'), findsOneWidget);
    expect(find.text('۱٫۶ MB/s'), findsOneWidget);
    expect(find.text('۴۸ MB'), findsOneWidget);
    // traffic cards sit above the IP card
    expect(
      t.getBottomLeft(find.byKey(const Key('traffic-down'))).dy,
      lessThan(t.getTopLeft(find.byKey(const Key('ip-text'))).dy),
    );
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('4 s animated splash with maker line, then home', (t) async {
    SharedPreferences.setMockInitialValues({});
    final vpn = _vpn(t);
    await t.pumpWidget(NeonApp(vpn: vpn, lang: LangController(AppLang.fa)));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('splash-globe')), findsOneWidget);
    expect(find.byKey(const Key('splash-title')), findsOneWidget);
    expect(find.byKey(const Key('globe')), findsNothing);
    await t.pump(const Duration(milliseconds: 3000));
    expect(find.byKey(const Key('globe')), findsNothing); // still splashing at 3.1 s
    expect(find.byKey(const Key('splash-maker')), findsOneWidget);
    expect(find.text('ساخته شده توسط saeedbzdev'), findsOneWidget);
    expect(find.byType(TelegramGlassIcon), findsOneWidget);
    expect(kSplashDuration, const Duration(seconds: 4));
    await t.pump(kSplashDuration);
    await t.pump(const Duration(milliseconds: 800));
    expect(find.byKey(const Key('splash-globe')), findsNothing);
    expect(find.byKey(const Key('globe')), findsOneWidget);
    expect(find.text('قطع شد'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
