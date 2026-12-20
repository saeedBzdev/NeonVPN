// v2.1.0 (build 14): the OpenVPN engine's measured speed of the server in use, shown next to the
// server in the engine card (360 dp phone, EN + FA).
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neonvpn/core/format.dart';
import 'package:neonvpn/core/subscription.dart';
import 'package:neonvpn/core/vpn_controller.dart';
import 'package:neonvpn/l10n/strings.dart';
import 'package:neonvpn/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoSplit extends SplitStore {
  @override
  Future<SplitConfig> load() async => SplitConfig.none;
  @override
  Future<void> save(SplitConfig c) async {}
}

const _server = OvpnServer(id: '121.178.234.19-tcp-443', country: 'KR', host: '121.178.234.19', port: 443, proto: 'tcp');

void main() {
  test('speed label strings exist in both languages, digits follow the language', () {
    for (final lang in AppLang.values) {
      expect(S.table(lang)['ovpnSpeed'], contains('{}'), reason: lang.name);
    }
    expect(formatSpeed(158034), '154 KB/s');
  });

  for (final lang in AppLang.values) {
    testWidgets('connected OpenVPN shows server and measured speed on a 360 dp phone (${lang.name})', (t) async {
      SharedPreferences.setMockInitialValues({'engine': 'openvpn'});
      t.view.physicalSize = const Size(360 * 3, 800 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      const ch = MethodChannel('neonvpn/vpn');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
        if (call.method == 'status') return {'state': 'idle', 'error': '', 'core': ''};
        if (call.method == 'engines') return ['mihomo', 'warp_h3', 'openvpn'];
        return true;
      });
      final vpn = VpnController(
          channel: ch,
          stores: [for (var m = 0; m < kMethodCount; m++) SubscriptionStore(m, 'http://127.0.0.1:1/x')],
          split: _NoSplit(),
          openvpn: OpenVpnStore(fetch: (url, {required timeout}) async => throw const SocketException('offline')));
      await t.pumpWidget(NeonApp(vpn: vpn, lang: LangController(lang), showSplash: false));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.tap(find.byKey(const Key('engine-openvpn')));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(vpn.engine, Engine.openvpn);
      final s = S(lang);

      // connected, speed not measured yet: server only
      vpn.ovpnActive = _server;
      vpn.debugSetState(phase: VpnPhase.connected, ping: 120);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      final hint = find.byKey(const Key('engine-hint'));
      expect((t.widget<Text>(hint)).data, s.t('ovpnActive', _server.label));

      // measured
      vpn.ovpnSpeed = 158034;
      vpn.debugSetState(phase: VpnPhase.connected);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      final text = (t.widget<Text>(hint)).data!;
      expect(text, startsWith(s.t('ovpnActive', _server.label)));
      expect(text, contains(lang == AppLang.fa ? 'سرعت ۱۵۴ KB/s' : 'speed 154 KB/s'));
      final r = t.getRect(hint);
      expect(r.left >= 0 && r.right <= 360, isTrue, reason: '$r');
      expect(r.height < 40, isTrue, reason: 'at most two lines: $r');
      expect(t.takeException(), isNull);

      // switch to another server: the old speed is not shown for the new one
      vpn.ovpnSpeed = null;
      vpn.debugSetState(phase: VpnPhase.connected);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect((t.widget<Text>(hint)).data, isNot(contains('KB/s')));
      vpn.debugSetState(phase: VpnPhase.disconnected);
      await t.pumpWidget(const SizedBox());
    });
  }
}
