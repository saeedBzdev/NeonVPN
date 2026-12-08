// v2.3.1: Method 4 («روش چهارم») = two public lists (hysteria2 + wireguard) merged into one method;
// each list is fetched from its primary URL first, then from a CDN mirror. The method buttons sit
// together in one premium glass card. Real list contents live only in test/local_fixtures/
// (gitignored, local only).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neonvpn/core/configs.dart';
import 'package:neonvpn/core/links.dart';
import 'package:neonvpn/core/net.dart';
import 'package:neonvpn/core/subscription.dart';
import 'package:neonvpn/core/vpn_controller.dart';
import 'package:neonvpn/l10n/strings.dart';
import 'package:neonvpn/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _cores = '/workspace/work/neonvpn2-cores';
const _hyFix = 'test/local_fixtures/m4_hysteria2.txt';
const _wgFix = 'test/local_fixtures/m4_wireguard.txt';

const _hy = 'hysteria2://pass@9.9.9.1:443?sni=a.example.com#h';
const _hyDup = 'hy2://pass@9.9.9.1:443?sni=a.example.com#same-server-other-name';
const _hy2 = 'hysteria2://pass@9.9.9.2:8443?sni=b.example.com&obfs=salamander&obfs-password=x#h2';
const _pub = 'bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo=';
const _priv = 'yAnz5TF+lXXJte14tji3zlMNq+hd2rYUIgJBgB3fBmk=';
final _wg = 'wireguard://${Uri.encodeComponent(_priv)}@162.159.192.1:2408'
    '?publickey=${Uri.encodeComponent(_pub)}&address=172.16.0.2/32&reserved=1,2,3&mtu=1280#wg';

void main() {
  group('method 4 sources', () {
    test('two lists, each primary then CDN mirror, all https and hidden', () {
      expect(kMethodCount, 4);
      final src = methodSources(3);
      expect(src.length, 2);
      for (final mirrors in src) {
        expect(mirrors.length, 2);
        expect(Uri.parse(mirrors[0]).host, 'raw.githubusercontent.com');
        expect(Uri.parse(mirrors[1]).host, 'cdn.jsdelivr.net');
        expect(mirrors.every((u) => u.startsWith('https://')), isTrue);
      }
      expect(src[0][0], endsWith('/hysteria2.txt'));
      expect(src[1][0], endsWith('/wireguard.txt'));
      expect(methodUrl(3), src[0][0]);
      // single-list methods are unchanged
      for (var m = 0; m < 3; m++) {
        expect(methodSources(m), [
          [methodUrl(m)]
        ]);
      }
      final code = File('lib/core/subscription.dart').readAsStringSync();
      for (final u in src.expand((m) => m)) {
        final uri = Uri.parse(u);
        expect(code.contains(u), isFalse);
        expect(code.contains(uri.host), isFalse);
        for (final seg in uri.pathSegments.where((x) => x.length > 6)) {
          expect(code.contains(seg), isFalse, reason: 'path segment in plain text');
        }
      }
    });

    test('mergeSubBodies: plain + base64, no trailing newline, duplicates dropped', () {
      final merged = mergeSubBodies(['$_hy\n$_hyDup', base64.encode(utf8.encode('$_wg\n$_hy'))]);
      expect(merged.split('\n'), [_hy, _hyDup, _wg]);
      final nodes = parseSubscription(merged);
      expect(nodes.length, 2); // hy2:// and hysteria2:// of the same server are one node
      expect(nodes.map((n) => n.proto).toSet(), {Proto.hysteria2, Proto.wireguard});
    });
  });

  group('method 4 refresh', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('primary fails -> mirror; both lists merged and cached under sub_body_m3', () async {
      final calls = <String>[];
      final s = SubscriptionStore.sources(3, const [
        ['https://p.example/hy.txt', 'https://m.example/hy.txt'],
        ['https://p.example/wg.txt', 'https://m.example/wg.txt'],
      ], fetch: (url, {required viaProxy, required timeout, required userAgent, connectIp}) async {
        calls.add(url);
        if (url == 'https://p.example/hy.txt') throw const SocketException('reset');
        if (url == 'https://m.example/hy.txt') return '$_hy\n$_hy2';
        if (url == 'https://p.example/wg.txt') return _wg;
        throw StateError('unexpected $url');
      }, resolve: (h) async => const []);
      expect(await s.refresh(), isTrue);
      expect(s.nodes.length, 3);
      expect(calls, containsAll(['https://p.example/hy.txt', 'https://m.example/hy.txt', 'https://p.example/wg.txt']));
      expect(calls.contains('https://m.example/wg.txt'), isFalse);
      final p = await SharedPreferences.getInstance();
      expect(p.getString('sub_body_m3'), isNotNull);
      final again = SubscriptionStore(3);
      await again.loadCached();
      expect(again.nodes.length, 3);
    });

    test('one list down everywhere -> the other list is still used', () async {
      final s = SubscriptionStore.sources(3, const [
        ['https://p.example/hy.txt', 'https://m.example/hy.txt'],
        ['https://p.example/wg.txt', 'https://m.example/wg.txt'],
      ], fetch: (url, {required viaProxy, required timeout, required userAgent, connectIp}) async {
        if (url.endsWith('wg.txt')) throw const SocketException('reset');
        return _hy;
      }, resolve: (h) async => const []);
      expect(await s.refresh(), isTrue);
      expect(s.nodes.single.proto, Proto.hysteria2);
    });

    test('everything down -> false, cached list kept', () async {
      SharedPreferences.setMockInitialValues({'sub_body_m3': _hy});
      final s = SubscriptionStore.sources(3, const [
        ['https://p.example/hy.txt', 'https://m.example/hy.txt'],
        ['https://p.example/wg.txt'],
      ], fetch: (url, {required viaProxy, required timeout, required userAgent, connectIp}) async =>
          throw const SocketException('reset'), resolve: (h) async => const []);
      await s.loadCached();
      expect(await s.refresh(), isFalse);
      expect(s.nodes.length, 1);
    });
  });

  group('method 4 real lists (local fixtures)', () {
    final have = File(_hyFix).existsSync() && File(_wgFix).existsSync();
    test('merged list builds for both cores and passes sing-box check + mihomo -t', () {
      final merged = mergeSubBodies([File(_hyFix).readAsStringSync(), File(_wgFix).readAsStringSync()]);
      final nodes = parseSubscription(merged);
      final sb = nodesForCore(CoreKind.singbox, nodes);
      final mh = nodesForCore(CoreKind.mihomo, nodes);
      // ignore: avoid_print
      print('Method 4: lines ${merged.split('\n').length}, parsed ${nodes.length} '
          '(hy2 ${nodes.where((n) => n.proto == Proto.hysteria2).length}, '
          'wg ${nodes.where((n) => n.proto == Proto.wireguard).length}), sing-box ${sb.length}, mihomo ${mh.length}');
      expect(sb, isNotEmpty);
      expect(mh, isNotEmpty);
      expect(nodes.any((n) => n.proto == Proto.wireguard), isTrue);
      expect(nodes.any((n) => n.proto == Proto.hysteria2), isTrue);
      final dir = Directory.systemTemp.createTempSync('m4');
      File('${dir.path}/s.json').writeAsStringSync(buildConfig(CoreKind.singbox, sb, secret: 't'));
      File('${dir.path}/m.yaml').writeAsStringSync(buildConfig(CoreKind.mihomo, mh, secret: 't'));
      final sbBin = '$_cores/sing-box-1.14.7-linux-arm64/sing-box';
      if (File(sbBin).existsSync()) {
        final r = Process.runSync(sbBin, ['check', '-c', '${dir.path}/s.json']);
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      }
      if (File('$_cores/mh').existsSync()) {
        final r = Process.runSync('$_cores/mh', ['-t', '-d', dir.path, '-f', '${dir.path}/m.yaml']);
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      }
    }, skip: have ? false : 'local fixtures not present');
  });

  group('method card UI', () {
    testWidgets('four buttons in one glass card; RTL in Persian, LTR in English; fits 360x640', (t) async {
      SharedPreferences.setMockInitialValues({});
      final vpn = _widgetVpn(t, size: const Size(1080, 1920)); // 360x640 dp
      final lang = LangController();
      await t.pumpWidget(NeonApp(vpn: vpn, lang: lang, showSplash: false));
      await _frames(t);
      expect(t.takeException(), isNull);
      final card = find.byKey(const Key('method-card'));
      expect(card, findsOneWidget);
      final cardRect = t.getRect(card);
      for (var m = 0; m < kMethodCount; m++) {
        final b = find.byKey(Key('method-$m'));
        expect(find.descendant(of: card, matching: b), findsOneWidget);
        final r = t.getRect(b);
        expect(cardRect.contains(r.topLeft) && cardRect.contains(r.bottomRight - const Offset(0.1, 0.1)), isTrue);
        expect(r.width, greaterThan(60)); // readable on a 360 dp phone
      }
      expect(cardRect.right <= 360 && cardRect.left >= 0, isTrue);
      expect(find.text('روش چهارم'), findsOneWidget);
      double x(int m) => t.getCenter(find.byKey(Key('method-$m'))).dx;
      expect(x(0) > x(1) && x(1) > x(2) && x(2) > x(3), isTrue); // RTL: Direct right-most

      await t.tap(find.byKey(const Key('method-3')));
      await _frames(t, 400);
      expect(vpn.method, 3);

      await lang.set(AppLang.en);
      await _frames(t, 400);
      expect(find.text('Method 4'), findsOneWidget);
      expect(x(0) < x(1) && x(1) < x(2) && x(2) < x(3), isTrue);

      vpn.debugSetState(phase: VpnPhase.connected, ip: const IpInfo('1.2.3.4', 'DE', 'Germany'), ping: 90);
      await _frames(t);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  });
}

VpnController _widgetVpn(WidgetTester t, {Size size = const Size(1170, 2532)}) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  const ch = MethodChannel('neonvpn/vpn');
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
    if (call.method == 'status') return {'state': 'idle', 'error': '', 'core': ''};
    return true;
  });
  return VpnController(channel: ch, stores: [for (var m = 0; m < kMethodCount; m++) SubscriptionStore(m, 'http://127.0.0.1:1/x')]);
}

Future<void> _frames(WidgetTester t, [int ms = 800]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}
