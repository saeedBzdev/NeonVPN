// v2.1.0: OpenVPN engine in the picker (360 dp phone, EN + FA), settings row, connect hand-off.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neonvpn/core/openvpn.dart';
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

final String vg = File('cores/ovpn/testdata/vpngate_tcp443.ovpn').readAsStringSync();

/// A fake source: the GeorgeXie2333 pool with [n] servers.
OvpnFetcher fakePool(int n) {
  String cfg(int i) => vg.replaceAll(RegExp(r'^remote 219\.100\.37\.176 443\r?$', multiLine: true), 'remote 10.0.$i.1 443');
  String sha(String s) => crypto.sha256.convert(utf8.encode(s)).toString();
  return (url, {required timeout}) async {
    if (url.endsWith('/pool/servers.json')) {
      return jsonEncode({
        'servers': [
          for (var i = 1; i <= n; i++)
            {
              'ip': '10.0.$i.1',
              'country_code': 'JP',
              'probe_targets': [
                {'ip': '10.0.$i.1', 'port': 443}
              ],
              'openvpn_config_sha256': sha(cfg(i)),
              'config': {'path': 'pool/configs/${sha(cfg(i))}.json'},
              'vpn_probe': {'status': 'verified', 'protocol': 'tcp', 'connect_ms': 100 + i},
            }
        ]
      });
    }
    for (var i = 1; i <= n; i++) {
      if (url.endsWith('/pool/configs/${sha(cfg(i))}.json')) {
        return jsonEncode({'openvpn_config_base64': base64.encode(utf8.encode(cfg(i)))});
      }
    }
    throw const SocketException('offline');
  };
}

void main() {
  VpnController widgetVpn(WidgetTester t, {double width = 360}) {
    t.view.physicalSize = Size(width * 3, 800 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    const ch = MethodChannel('neonvpn/vpn');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
      if (call.method == 'status') return {'state': 'idle', 'error': '', 'core': ''};
      return true;
    });
    return VpnController(
        channel: ch,
        stores: [for (var m = 0; m < kMethodCount; m++) SubscriptionStore(m, 'http://127.0.0.1:1/x')],
        split: _NoSplit(),
        openvpn: OpenVpnStore(fetch: fakePool(3)));
  }

  Future<void> frames(WidgetTester t, [int ms = 800]) async {
    for (var i = 0; i < ms ~/ 100; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  for (final lang in AppLang.values) {
    testWidgets('picker on a 360 dp phone (${lang.name}): Mihomo | Aether | OpenVPN, no overflow', (t) async {
      SharedPreferences.setMockInitialValues({});
      final vpn = widgetVpn(t);
      await t.pumpWidget(NeonApp(vpn: vpn, lang: LangController(lang), showSplash: false));
      await frames(t);
      expect(t.takeException(), isNull);
      for (final k in ['engine-mihomo', 'engine-aether', 'engine-openvpn']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      expect(find.text('OpenVPN'), findsOneWidget);
      final xs = [
        for (final k in ['engine-mihomo', 'engine-aether', 'engine-openvpn']) t.getCenter(find.byKey(Key(k))).dx
      ];
      if (lang == AppLang.en) {
        expect(xs[0] < xs[1] && xs[1] < xs[2], isTrue);
      } else {
        expect(xs[0] > xs[1] && xs[1] > xs[2], isTrue); // RTL
      }
      // all three tiles fit inside the screen
      for (final k in ['engine-mihomo', 'engine-aether', 'engine-openvpn']) {
        final r = t.getRect(find.byKey(Key(k)));
        expect(r.left >= 0 && r.right <= 360, isTrue, reason: '$k $r');
      }

      await t.tap(find.byKey(const Key('engine-openvpn')));
      await frames(t, 600);
      expect(vpn.engine, Engine.openvpn);
      expect(find.byKey(const Key('method-card')), findsNothing); // server lists are Mihomo's
      expect(find.text(S.table(lang)['engineHint_openvpn']!), findsOneWidget);
      expect(find.byKey(const Key('family-warp')), findsNothing);
      expect(t.takeException(), isNull);

      // Aether still works as before, and comes back to OpenVPN
      await t.tap(find.byKey(const Key('engine-aether')));
      await frames(t, 600);
      expect(vpn.engine, Engine.warpH3);
      expect(find.byKey(const Key('family-warp')), findsOneWidget);
      await t.tap(find.byKey(const Key('engine-openvpn')));
      await frames(t, 600);
      expect(vpn.engine, Engine.openvpn);

      // settings: the OpenVPN server list row with an update button
      await t.tap(find.byKey(const Key('settings')));
      await frames(t);
      await t.ensureVisible(find.byKey(const Key('ovpn-servers')));
      await frames(t, 200);
      expect(find.byKey(const Key('update-ovpn')), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }

  test('connect with OpenVPN: candidates (TCP 443 first) handed to the engine, then the engine starts', () async {
    SharedPreferences.setMockInitialValues({'engine': 'openvpn'});
    TestWidgetsFlutterBinding.ensureInitialized();
    const ch = MethodChannel('neonvpn/vpn-ovpn-test');
    final calls = <MethodCall>[];
    var started = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'status':
          // the native side reports a failure after start, so connect ends here
          return started ? {'state': 'error', 'error': 'test stop'} : {'state': 'idle'};
        case 'engines':
          return ['mihomo', 'warp_h3', 'openvpn'];
        case 'prepareVpn':
          return true;
        case 'start':
          started = true;
      }
      return true;
    });
    final vpn = VpnController(
        channel: ch,
        stores: [for (var m = 0; m < kMethodCount; m++) SubscriptionStore(m, 'http://127.0.0.1:1/x')],
        split: _NoSplit(),
        openvpn: OpenVpnStore(fetch: fakePool(20)));
    await vpn.init();
    expect(vpn.engine, Engine.openvpn);
    await vpn.connect();
    final write = calls.firstWhere((c) => c.method == 'writeOpenVpnCandidates');
    final list = jsonDecode((write.arguments as Map)['json'] as String) as List;
    expect(list.length, kOvpnCandidates);
    expect(list.first['id'], '10.0.1.1-tcp-443'); // lowest connect time first
    expect(list.first['user'], 'vpn');
    expect(list.first['config'], contains('remote 10.0.1.1 443'));
    expect(list.first['config'], isNot(contains('script-security')));
    final start = calls.firstWhere((c) => c.method == 'start');
    expect((start.arguments as Map)['engine'], 'openvpn');
    final cfg = calls.firstWhere((c) => c.method == 'writeConfig');
    expect((cfg.arguments as Map)['config'], contains('"port": 10818'));
    expect(calls.indexOf(write) < calls.indexOf(start), isTrue);
    expect(vpn.phase, VpnPhase.disconnected);
    expect(vpn.detailArg, 'test stop');
    vpn.dispose();
  });

  test('no OpenVPN servers anywhere: connect stops with "no servers"', () async {
    SharedPreferences.setMockInitialValues({'engine': 'openvpn'});
    TestWidgetsFlutterBinding.ensureInitialized();
    const ch = MethodChannel('neonvpn/vpn-ovpn-empty');
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
      calls.add(call.method);
      if (call.method == 'status') return {'state': 'idle'};
      if (call.method == 'engines') return ['mihomo', 'openvpn'];
      return true;
    });
    final vpn = VpnController(
        channel: ch,
        stores: [for (var m = 0; m < kMethodCount; m++) SubscriptionStore(m, 'http://127.0.0.1:1/x')],
        split: _NoSplit(),
        openvpn: OpenVpnStore(fetch: (url, {required timeout}) async => throw const SocketException('offline')));
    await vpn.init();
    await vpn.connect();
    expect(vpn.detail, Msg.noServers);
    expect(calls, isNot(contains('start')));
    vpn.dispose();
  });
}
