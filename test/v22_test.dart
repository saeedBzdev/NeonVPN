// v2.2.0: maker credit, glass Telegram icon, maker box on home, About sheet, openUrl channel.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neonvpn/core/about.dart';
import 'package:neonvpn/core/net.dart';
import 'package:neonvpn/core/vpn_controller.dart';
import 'package:neonvpn/l10n/strings.dart';
import 'package:neonvpn/main.dart';
import 'package:neonvpn/ui/maker.dart';
import 'package:shared_preferences/shared_preferences.dart';

final List<String> _opened = [];

VpnController _vpn(WidgetTester t, {bool openOk = true}) {
  t.view.physicalSize = const Size(1170, 2532); // 390x844 dp
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  _opened.clear();
  const ch = MethodChannel('neonvpn/vpn');
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
    if (call.method == 'status') return {'state': 'idle', 'error': '', 'core': ''};
    if (call.method == 'systemDns') return <String>[];
    if (call.method == 'openUrl') {
      _opened.add((call.arguments as Map)['url'] as String);
      return openOk;
    }
    return true;
  });
  return VpnController(channel: ch);
}

Future<void> _frames(WidgetTester t, [int ms = 800]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('about info', () {
    test('version, maker and links', () {
      expect(kAppVersion, '2.2.0');
      expect(kAppBuild, 15);
      expect(File('pubspec.yaml').readAsStringSync(), contains('version: $kAppVersion+$kAppBuild'));
      expect(kMakerId, 'saeedbzdev');
      expect(kTelegramUrl, 'https://t.me/neonappsupdate');
      expect(kGithubUrl, 'https://github.com/saeedBzdev');
      expect(linkLabel(kTelegramUrl), 't.me/neonappsupdate');
      expect(linkLabel(kGithubUrl), 'github.com/saeedBzdev');
    });

    test('maker line + about strings in Persian and English', () {
      const fa = S(AppLang.fa), en = S(AppLang.en);
      expect(fa.t('madeBy', kMakerId), 'ساخته شده توسط saeedbzdev');
      expect(en.t('madeBy', kMakerId), 'Made by saeedbzdev');
      expect(fa.t('about'), 'درباره');
      expect(en.t('about'), 'About');
      for (final k in ['madeBy', 'about', 'aboutTitle', 'maker', 'github', 'telegram', 'aboutDesc', 'linkFailed']) {
        expect(S.table(AppLang.fa).containsKey(k), isTrue, reason: k);
        expect(S.table(AppLang.en).containsKey(k), isTrue, reason: k);
      }
    });

    test('openUrl only passes https links to the platform', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const ch = MethodChannel('neonvpn/vpn');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async {
        calls.add(c);
        return true;
      });
      final vpn = VpnController(channel: ch);
      expect(await vpn.openUrl('javascript:alert(1)'), isFalse);
      expect(await vpn.openUrl('http://t.me/x'), isFalse);
      expect(calls, isEmpty);
      expect(await vpn.openUrl(kTelegramUrl), isTrue);
      expect(calls.single.method, 'openUrl');
      expect(calls.single.arguments, {'url': kTelegramUrl});
    });
  });

  testWidgets('maker box: bottom of home, under the IP card, opens Telegram', (t) async {
    SharedPreferences.setMockInitialValues({});
    final vpn = _vpn(t);
    await t.pumpWidget(NeonApp(vpn: vpn, lang: LangController(AppLang.fa), showSplash: false));
    await t.pump(const Duration(milliseconds: 100));
    // visible while disconnected too
    expect(find.byKey(const Key('maker-box')), findsOneWidget);
    vpn.debugSetState(phase: VpnPhase.connected, ip: const IpInfo('185.12.34.56', 'DE', 'Germany'));
    await _frames(t, 1000);
    final box = find.byKey(const Key('maker-box'));
    expect(box, findsOneWidget);
    expect(find.descendant(of: box, matching: find.text('ساخته شده توسط saeedbzdev')), findsOneWidget);
    expect(find.descendant(of: box, matching: find.byType(TelegramGlassIcon)), findsOneWidget);
    expect(t.getTopLeft(box).dy, greaterThan(t.getBottomLeft(find.byKey(const Key('ip-text'))).dy));
    expect(t.getBottomLeft(box).dy, lessThanOrEqualTo(844)); // fully on screen
    expect(t.takeException(), isNull); // no overflow
    await t.tap(box);
    await t.pump();
    expect(_opened, [kTelegramUrl]);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('settings → About sheet (fa): name, version, maker, links open externally', (t) async {
    SharedPreferences.setMockInitialValues({});
    final vpn = _vpn(t);
    await t.pumpWidget(NeonApp(vpn: vpn, lang: LangController(AppLang.fa), showSplash: false));
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('settings')));
    await _frames(t);
    expect(find.text('درباره'), findsOneWidget);
    await t.drag(find.text('امنیت'), const Offset(0, -400));
    await t.pump();
    await t.tap(find.byKey(const Key('about')));
    await _frames(t, 1000);
    expect(find.byKey(const Key('about-sheet')), findsOneWidget);
    expect(find.byKey(const Key('lang-fa')), findsNothing); // settings sheet closed
    expect(find.descendant(of: find.byKey(const Key('about-sheet')), matching: find.text('نئون وی‌پی‌ان')),
        findsOneWidget);
    expect(find.text('Neon VPN'), findsOneWidget);
    expect(find.text('نسخه‌ی 2.2.0'), findsOneWidget);
    expect(find.byKey(const Key('about-core')), findsOneWidget);
    expect(find.text('کلاینت سبک و ساده‌ی VPN با میهومو، اتر (وارپ، سایفون، تور) و OpenVPN'), findsOneWidget);
    expect(find.text('saeedbzdev'), findsOneWidget);
    expect(find.text('github.com/saeedBzdev'), findsOneWidget);
    expect(find.text('t.me/neonappsupdate'), findsOneWidget);
    await t.tap(find.byKey(const Key('about-github')));
    await t.pump();
    await t.tap(find.byKey(const Key('about-telegram')));
    await t.pump();
    expect(_opened, [kGithubUrl, kTelegramUrl]);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('About sheet in English + failed link shows a message', (t) async {
    SharedPreferences.setMockInitialValues({'lang': 'en'});
    final vpn = _vpn(t, openOk: false);
    final lang = LangController(AppLang.fa);
    await t.runAsync(lang.load);
    await t.pumpWidget(NeonApp(vpn: vpn, lang: lang, showSplash: false));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Made by saeedbzdev'), findsOneWidget);
    await t.tap(find.byKey(const Key('settings')));
    await _frames(t);
    await t.drag(find.text('Security'), const Offset(0, -400));
    await t.pump();
    await t.tap(find.byKey(const Key('about')));
    await _frames(t, 1000);
    expect(find.text('Neon VPN v2.2.0'), findsOneWidget);
    expect(find.text('A simple VPN client with Mihomo, Aether (WARP, Psiphon, Tor) and OpenVPN'), findsOneWidget);
    expect(find.text('Mihomo v$kMihomoVersion'), findsOneWidget); // real bundled core version
    expect(find.textContaining('sing-box'), findsNothing);
    expect(find.text('Maker'), findsOneWidget);
    expect(find.text('GitHub'), findsOneWidget);
    expect(find.text('Telegram'), findsOneWidget);
    await t.tap(find.byKey(const Key('about-telegram')));
    await _frames(t, 300);
    expect(_opened, [kTelegramUrl]);
    expect(find.text('Could not open the link'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
