// v2.3.0: more protocols (TUIC, WireGuard/WARP, VLESS xhttp), three connection methods (hidden
// subscriptions, all refreshed on open, cached), ping chip.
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

const _priv = 'yAnz5TF+lXXJte14tji3zlMNq+hd2rYUIgJBgB3fBmk=';
const _pub = 'bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo=';
const _uuid = '2b1c3e1a-1111-4222-8333-444455556666';

final _tuic = 'tuic://$_uuid:p%40ss@tuic.example.com:443?congestion_control=cubic&udp_relay_mode=quic&alpn=h3&sni=tuic.example.com#T';
final _wg = 'wireguard://${Uri.encodeComponent(_priv)}@162.159.192.1:2408'
    '?publickey=${Uri.encodeComponent(_pub)}&address=172.16.0.2/32,2606:4700:110:8a36::1/128&reserved=1,2,3&mtu=1280#WARP';
const _xhttp = 'vless://$_uuid@x.example.com:443?security=reality&type=xhttp&mode=packet-up&path=%2Fxp'
    '&sni=www.microsoft.com&pbk=Z84J2IelR9ch3k8VtlVhhs5ycBUlXA7wHBWcBrjqnAw&sid=6ba85179e30d4fc2&fp=chrome#X';
const _vision = 'vless://$_uuid@1.2.3.4:443?security=reality&type=tcp&flow=xtls-rprx-vision'
    '&sni=www.microsoft.com&pbk=Z84J2IelR9ch3k8VtlVhhs5ycBUlXA7wHBWcBrjqnAw&sid=6ba8&fp=chrome#R';
const _ss2022 = 'ss://2022-blake3-aes-128-gcm:YctPZ6U7xPPcU%2Bgp3u%2BHAw%3D%3D@5.6.7.8:8388#S';

String _vmess() => 'vmess://${base64.encode(utf8.encode(jsonEncode({
      'v': '2', 'ps': 'vm', 'add': 'vm.example.com', 'port': '443', 'id': _uuid, 'aid': '0',
      'net': 'ws', 'path': '/vm', 'host': 'vm.example.com', 'tls': 'tls', 'sni': 'vm.example.com',
    })))}';

const _wgConf = '''
[Interface]
PrivateKey = $_priv
Address = 172.16.0.2/32, 2606:4700:110:8a36::2/128
MTU = 1280

[Peer]
PublicKey = $_pub
AllowedIPs = 0.0.0.0/0, ::/0
Endpoint = engage.cloudflareclient.com:2408
''';

void main() {
  group('protocols', () {
    test('tuic v5', () {
      final n = parseLink(_tuic)!;
      expect(n.proto, Proto.tuic);
      expect(n.uuid, _uuid);
      expect(n.password, 'p@ss');
      expect(n.congestion, 'cubic');
      expect(n.udpRelayMode, 'quic');
      expect(n.sni, 'tuic.example.com');
      expect(parseLink('tuic://tokenonly@h.com:443#v4'), isNull);
    });

    test('wireguard:// / WARP link', () {
      final n = parseLink(_wg)!;
      expect(n.proto, Proto.wireguard);
      expect(n.privateKey, _priv);
      expect(n.peerPublicKey, _pub);
      expect(n.localAddresses, ['172.16.0.2/32', '2606:4700:110:8a36::1/128']);
      expect(n.reserved, [1, 2, 3]);
      expect(n.mtu, 1280);
      expect(parseLink(_wg.replaceFirst('wireguard://', 'wg://'))!.proto, Proto.wireguard);
      expect(parseLink('warp://auto'), isNull); // needs online registration
      expect(parseLink('wireguard://notakey@1.1.1.1:2408?publickey=x'), isNull);
      // reserved as base64 client id
      expect(parseLink(_wg.replaceFirst('reserved=1,2,3', 'reserved=AQID'))!.reserved, [1, 2, 3]);
    });

    test('WireGuard/WARP .conf block inside a subscription', () {
      final nodes = parseSubscription('$_wgConf\n$_ss2022\n');
      expect(nodes.map((n) => n.proto), [Proto.wireguard, Proto.shadowsocks]);
      expect(nodes.first.server, 'engage.cloudflareclient.com');
      expect(nodes.first.port, 2408);
    });

    test('vless xhttp + reality vision, vmess, ss-2022', () {
      final x = parseLink(_xhttp)!;
      expect(x.network, 'xhttp');
      expect(x.xhttpMode, 'packet-up');
      expect(x.path, '/xp');
      expect(x.security, 'reality');
      expect(parseLink(_vision)!.flow, 'xtls-rprx-vision');
      expect(parseLink(_vmess())!.network, 'ws');
      expect(parseLink(_ss2022)!.method, '2022-blake3-aes-128-gcm');
      expect(parseLink('trojan://pw@t.example.com:443?type=xhttp#t'), isNull); // xhttp: vless only
    });

    test('subscription: base64 and plain lists, junk lines skipped without crashing', () {
      final lines = [
        '#profile-title: test',
        _tuic, 'garbage line', 'vless://broken', 'vmess://%%%', 'ss://@:', _wg, 'ftp://x', _xhttp,
        'hysteria2://pw@9.9.9.9:443?sni=a.com#h', 'socks://abc', '',
      ].join('\n');
      final plain = parseSubscription(lines);
      expect(plain.map((n) => n.proto).toList(),
          [Proto.tuic, Proto.wireguard, Proto.vless, Proto.hysteria2]);
      final b64 = parseSubscription(base64.encode(utf8.encode(lines)));
      expect(b64.length, plain.length);
      expect(parseSubscription('<html>not a sub</html>'), isEmpty);
      expect(parseSubscription(''), isEmpty);
    });

    test('per-core filtering: sing-box drops xhttp, mihomo keeps it', () {
      final nodes = parseSubscription([_tuic, _wg, _xhttp, _vision].join('\n'));
      expect(nodesForCore(CoreKind.mihomo, nodes).length, 4);
      expect(nodesForCore(CoreKind.singbox, nodes).map((n) => n.network), isNot(contains('xhttp')));
      expect(nodesForCore(CoreKind.singbox, nodes).length, 3);
    });

    test('sing-box: wireguard endpoint + tuic outbound in the groups', () {
      final nodes = nodesForCore(CoreKind.singbox, parseSubscription([_wg, _tuic].join('\n')));
      final j = jsonDecode(buildSingbox(nodes, secret: 's')) as Map<String, dynamic>;
      final ep = (j['endpoints'] as List).single as Map;
      expect(ep['type'], 'wireguard');
      expect(ep['tag'], 'n0');
      expect((ep['peers'] as List).single['reserved'], [1, 2, 3]);
      final outs = (j['outbounds'] as List).cast<Map>();
      final tuic = outs.firstWhere((o) => o['tag'] == 'n1');
      expect(tuic['type'], 'tuic');
      expect(tuic['congestion_control'], 'cubic');
      expect(outs.firstWhere((o) => o['tag'] == 'auto')['outbounds'], ['n0', 'n1']);
    });

    test('mihomo: wireguard / tuic / xhttp proxies', () {
      final nodes = parseSubscription([_wg, _tuic, _xhttp].join('\n'));
      final wg = mihomoProxy(nodes[0], 'n0')!;
      expect(wg['type'], 'wireguard');
      expect(wg['ip'], '172.16.0.2');
      expect(wg['ipv6'], '2606:4700:110:8a36::1');
      expect(wg['reserved'], [1, 2, 3]);
      final tu = mihomoProxy(nodes[1], 'n1')!;
      expect(tu['type'], 'tuic');
      expect(tu['congestion-controller'], 'cubic');
      final x = mihomoProxy(nodes[2], 'n2')!;
      expect(x['network'], 'xhttp');
      expect(x['xhttp-opts'], {'path': '/xp', 'mode': 'packet-up'});
      expect(x['reality-opts'], isNotNull);
    });
  });

  group('connection methods', () {
    test('distinct hidden https URLs (all methods, all lists + mirrors), not stored as plain text', () {
      final urls = [
        for (var m = 0; m < kMethodCount; m++)
          for (final src in methodSources(m)) ...src,
      ];
      expect(urls.toSet().length, urls.length);
      expect(urls.length, 7);
      for (final u in urls) {
        expect(u, startsWith('https://'));
      }
      final src = File('lib/core/subscription.dart').readAsStringSync() +
          File('lib/l10n/strings.dart').readAsStringSync() +
          File('lib/ui/home.dart').readAsStringSync();
      for (final u in urls) {
        expect(src.contains(u), isFalse);
        expect(src.contains(Uri.parse(u).host), isFalse);
      }
    });

    test('method 0 keeps the pre-2.3 cache keys', () async {
      SharedPreferences.setMockInitialValues({'sub_body': _ss2022, 'sub_time_ms': 1});
      final s = SubscriptionStore(0);
      await s.loadCached();
      expect(s.nodes.single.proto, Proto.shadowsocks);
      final s2 = SubscriptionStore(1);
      await s2.loadCached();
      expect(s2.nodes, isEmpty);
    });

    test('all subs refresh in the background; failures keep the cached copy; method remembered', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final hits = <String>[];
      server.listen((r) {
        hits.add('${r.uri.path} ${r.headers.value('user-agent')}');
        if (r.uri.path == '/s0') {
          r.response.write(base64.encode(utf8.encode('$_tuic\n$_wg\n')));
        } else if (r.uri.path == '/s1') {
          r.response.write('$_vision\njunk\n');
        } else {
          r.response.statusCode = 500;
        }
        r.response.close();
      });
      addTearDown(() => server.close(force: true));
      SharedPreferences.setMockInitialValues({'sub_body_m2': _ss2022, 'conn_method': 2});
      final base = 'http://127.0.0.1:${server.port}';
      final stores = [for (var m = 0; m < 3; m++) SubscriptionStore(m, '$base/s$m')];
      final vpn = _ctl(stores);
      await vpn.init();
      expect(vpn.method, 2); // remembered
      expect(vpn.sub.nodes.single.proto, Proto.shadowsocks); // cache, while refresh runs
      await vpn.refreshSubscription(force: true);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(hits.where((h) => h.startsWith('/s0')).isNotEmpty, isTrue);
      expect(hits.where((h) => h.startsWith('/s1')).isNotEmpty, isTrue);
      expect(hits.where((h) => h.startsWith('/s2')).isNotEmpty, isTrue);
      expect(hits.first, contains(kSubUserAgent));
      expect(stores[0].nodes.length, 2);
      expect(stores[1].nodes.length, 1);
      expect(stores[2].nodes.single.proto, Proto.shadowsocks); // failed fetch -> cached copy kept
      await vpn.setMethod(1);
      final p = await SharedPreferences.getInstance();
      expect(p.getInt(kPrefMethod), 1);
      expect(vpn.sub.nodes.single.proto, Proto.vless);
      vpn.dispose();
    });

    test('ping is measured from the core (Clash API) and "—" (null) on failure', () async {
      var fail = false;
      final api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      api.listen((r) {
        final path = r.uri.path;
        if (path == '/proxies/proxy') {
          r.response.write('{"now":"auto"}');
        } else if (path == '/proxies/auto') {
          r.response.write('{"now":"n3"}');
        } else if (path == '/proxies/n3/delay') {
          if (fail) {
            r.response.statusCode = 504;
            r.response.write('{"message":"timeout"}');
          } else {
            r.response.write('{"delay":85}');
          }
        } else {
          r.response.write('{}');
        }
        r.response.close();
      });
      addTearDown(() => api.close(force: true));
      SharedPreferences.setMockInitialValues({'api_secret': 'x'});
      final vpn = _ctl([for (var m = 0; m < 3; m++) SubscriptionStore(m, 'http://127.0.0.1:1/none')],
          connected: true, apiPort: api.port)
        ..pingInterval = const Duration(milliseconds: 200);
      await vpn.init();
      await _until(() => vpn.ping == 85);
      expect(vpn.ping, 85);
      fail = true;
      await _until(() => vpn.ping == null);
      expect(vpn.ping, isNull);
      vpn.dispose();
    });
  });

  group('home UI', () {
    testWidgets('three method buttons under Connect: fa default «روش مستقیم», en "Direct"; no URL on screen',
        (t) async {
      SharedPreferences.setMockInitialValues({});
      final vpn = _widgetVpn(t);
      final lang = LangController();
      await t.pumpWidget(NeonApp(vpn: vpn, lang: lang, showSplash: false));
      await _frames(t);
      expect(find.text('روش مستقیم'), findsOneWidget);
      expect(find.text('روش دوم'), findsOneWidget);
      expect(find.text('روش سوم'), findsOneWidget);
      expect(find.text('روش چهارم'), findsOneWidget);
      final globeY = t.getCenter(find.byKey(const Key('globe'))).dy;
      final ys = [for (var m = 0; m < kMethodCount; m++) t.getCenter(find.byKey(Key('method-$m'))).dy];
      expect(ys.every((y) => y > globeY), isTrue);
      expect(ys.every((y) => (y - ys[0]).abs() < 1), isTrue); // side by side
      expect(find.textContaining('http'), findsNothing);
      expect(find.textContaining('://'), findsNothing);

      await t.tap(find.byKey(const Key('method-1')));
      await _frames(t, 400);
      expect(vpn.method, 1);
      final p = await SharedPreferences.getInstance();
      expect(p.getInt(kPrefMethod), 1);

      await lang.set(AppLang.en);
      await _frames(t, 400);
      expect(find.text('Direct'), findsOneWidget);
      expect(find.text('Method 2'), findsOneWidget);
      expect(find.text('Method 3'), findsOneWidget);
      expect(find.text('Method 4'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('ping chip while connected: "Ping 85 ms", "—" on failure, none when disconnected', (t) async {
      SharedPreferences.setMockInitialValues({'lang': 'en'});
      final vpn = _widgetVpn(t);
      final lang = LangController(AppLang.en);
      await t.pumpWidget(NeonApp(vpn: vpn, lang: lang, showSplash: false));
      await _frames(t, 300);
      expect(find.byKey(const Key('ping-chip')), findsNothing);
      vpn.debugSetState(phase: VpnPhase.connected, ip: const IpInfo('1.2.3.4', 'DE', 'Germany'), ping: 85);
      await _frames(t);
      expect(find.byKey(const Key('ping-chip')), findsOneWidget);
      expect(find.text('85 ms'), findsOneWidget);
      expect(find.textContaining('Ping'), findsOneWidget);
      vpn.debugSetState(clearPing: true);
      await _frames(t, 300);
      expect(find.text('—'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('small phone (360x640): no overflow with method row', (t) async {
      SharedPreferences.setMockInitialValues({});
      final vpn = _widgetVpn(t, size: const Size(1080, 1920));
      await t.pumpWidget(NeonApp(vpn: vpn, showSplash: false));
      vpn.debugSetState(phase: VpnPhase.connected, ip: const IpInfo('1.2.3.4', 'DE', 'Germany'), ping: 120);
      await _frames(t);
      expect(t.takeException(), isNull);
      expect(find.byKey(const Key('method-2')), findsOneWidget);
      expect(find.byKey(const Key('method-3')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });

  test('Persian strings exist for every new key', () {
    for (final k in ['connMethod', 'method1', 'method2', 'method3', 'method4', 'ping', 'pingMs']) {
      expect(S.table(AppLang.fa)[k], isNotNull, reason: k);
      expect(S.table(AppLang.en)[k], isNotNull, reason: k);
    }
    expect(S.table(AppLang.fa)['method1'], 'روش مستقیم');
    expect(S.table(AppLang.en)['method1'], 'Direct');
    expect(const S(AppLang.fa).t('pingMs', 85), '۸۵ میلی‌ثانیه');
  });
}

int _apiPortForTest = kApiPort;

VpnController _ctl(List<SubscriptionStore> stores, {bool connected = false, int? apiPort}) {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null; // real sockets to the local fake servers
  const ch = MethodChannel('neonvpn/vpn-test');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
    if (call.method == 'status') {
      return connected ? {'state': 'connected', 'error': '', 'core': 'mihomo'} : {'state': 'idle', 'error': '', 'core': ''};
    }
    return true;
  });
  _apiPortForTest = apiPort ?? kApiPort;
  return VpnController(channel: ch, stores: stores)..apiPort = _apiPortForTest;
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

Future<void> _until(bool Function() ok, {Duration max = const Duration(seconds: 5)}) async {
  final end = DateTime.now().add(max);
  while (!ok() && DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}
