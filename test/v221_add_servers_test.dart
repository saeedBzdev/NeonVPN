// v2.2.1 follow-up on "Add servers": `aether://` share links, ping testing without a VPN
// connection, removing weak/broken servers, "My servers" separated from the subscription, the
// dark/light theme and the home "My servers" tile. Every key / host here is dummy test data.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neonvpn/core/aether_uri.dart';
import 'package:neonvpn/core/configs.dart';
import 'package:neonvpn/core/engines.dart';
import 'package:neonvpn/core/importers.dart';
import 'package:neonvpn/core/links.dart';
import 'package:neonvpn/core/my_servers.dart';
import 'package:neonvpn/core/ping.dart';
import 'package:neonvpn/core/subscription.dart';
import 'package:neonvpn/core/vpn_controller.dart';
import 'package:neonvpn/l10n/strings.dart';
import 'package:neonvpn/ui/add_servers.dart';
import 'package:neonvpn/ui/engine_picker.dart';
import 'package:neonvpn/ui/glass.dart';
import 'package:neonvpn/ui/servers_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFonts() async {
  Future<ByteData> f(String p) async => ByteData.sublistView(await File(p).readAsBytes());
  final vaz = FontLoader('Vazirmatn')
    ..addFont(f('assets/fonts/Vazirmatn-Regular.ttf'))
    ..addFont(f('assets/fonts/Vazirmatn-Medium.ttf'))
    ..addFont(f('assets/fonts/Vazirmatn-Bold.ttf'));
  await vaz.load();
  final root = Platform.environment['FLUTTER_ROOT'] ?? Platform.resolvedExecutable;
  final mat = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (mat.existsSync()) {
    final icons = FontLoader('MaterialIcons')..addFont(f(mat.path));
    await icons.load();
  }
}

const String kExampleAether = 'aether://162.159.198.37:443?protocol=masque&scan=balanced&ip=v4&transport=h2#A';

VpnController _makeVpnPlain() {
  const ch = MethodChannel('neonvpn/vpn');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async => true);
  final vpn = VpnController(channel: ch, stores: [for (var m = 0; m < kMethodCount; m++) SubscriptionStore(m, 'http://127.0.0.1:1/x')]);
  addTearDown(vpn.dispose);
  return vpn;
}

VpnController _makeVpn(WidgetTester t) {
  t.view.physicalSize = const Size(1170, 2532);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  const ch = MethodChannel('neonvpn/vpn');
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async => true);
  final vpn = VpnController(channel: ch, stores: [for (var m = 0; m < kMethodCount; m++) SubscriptionStore(m, 'http://127.0.0.1:1/x')]);
  addTearDown(vpn.dispose);
  return vpn;
}

Future<void> _pumpApp(WidgetTester t, Widget home) async {
  await t.pumpWidget(Strings(s: const S(AppLang.en), child: MaterialApp(theme: ThemeData(fontFamily: 'Vazirmatn'), home: Scaffold(body: home))));
  await t.pump(const Duration(milliseconds: 100));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await _loadFonts();
  });

  group('aether:// URI', () {
    test('the full example link keeps every option and the name', () {
      expect(isAetherUri(kExampleAether), isTrue);
      final r = parseAetherUri(kExampleAether)!;
      expect(r.ok, isTrue, reason: '${r.error} ${r.errorArg}');
      final n = r.node!;
      expect(n.proto, Proto.aether);
      expect(n.server, '162.159.198.37');
      expect(n.port, 443);
      expect(n.name, 'A');
      expect(n.aetherProtocol, 'masque');
      expect(n.aetherScan, 'balanced');
      expect(n.aetherIp, 'v4');
      expect(n.aetherTransport, 'h2');
      expect(isValidNode(n), isTrue);
      // the mihomo builder has nothing for it (it is an Aether-engine profile, not a proxy)
      expect(mihomoProxy(n, 'A'), isNull);
    });

    test('defaults: protocol masque, no scan/ip/transport, unnamed, IPv6 host', () {
      final r = parseAetherUri('aether://[2606:4700:110::1]:2408')!;
      expect(r.ok, isTrue);
      final n = r.node!;
      expect(n.server, '2606:4700:110::1');
      expect(n.port, 2408);
      expect(n.aetherProtocol, 'masque');
      expect(n.aetherScan, '');
      expect(n.aetherIp, '');
      expect(n.aetherTransport, '');
      expect(n.name, 'Aether');
      expect(n.sni, '');
      expect(aetherPeerOf(n)!.peer, '[2606:4700:110::1]:2408');
    });

    test('percent-encoded fragment, sni and the other protocols/transports', () {
      final wg = parseAetherUri('aether://wg.example.com:2408?protocol=wg&scan=turbo&ip=both#Berlin%20WG')!.node!;
      expect(wg.name, 'Berlin WG');
      expect(wg.aetherProtocol, 'wg');
      expect(aetherEngineFor(wg), Engine.wireguard);
      final gool = parseAetherUri('aether://g.example.com:443?protocol=gool&ip=v6#G')!.node!;
      expect(aetherEngineFor(gool), Engine.gool);
      final h3 = parseAetherUri('aether://h3.example.com:443?sni=cloudflare.example&transport=h3#H3')!.node!;
      expect(h3.sni, 'cloudflare.example');
      expect(h3.aetherTransport, 'h3');
      expect(aetherEngineFor(h3), Engine.warpH3);
      expect(aetherEngineFor(parseAetherUri(kExampleAether)!.node!), Engine.warpH2);
    });

    test('AetherPeer maps to native --peer / --scan / --ip arguments', () {
      final n = parseAetherUri(kExampleAether)!.node!;
      final peer = aetherPeerOf(n)!;
      expect(peer.toArgs(), {'peer': '162.159.198.37:443', 'scan': 'balanced', 'ip': 'v4'});
      expect(peer.masqueSni, '');
      expect(aetherPeerOf(Node(proto: Proto.trojan, server: 'a', port: 1, password: 'p')), isNull);
    });

    test('bad links give a specific error key, not a silent drop', () {
      AetherUriResult bad(String s) => parseAetherUri(s)!;
      expect(bad('aether://162.159.198.37#A').error, 'errAetherPeer'); // no port
      expect(bad('aether://:443#A').error, 'errAetherPeer'); // no host
      expect(bad('aether://1.2.3.4:443?protocol=mim#A').error, 'errAetherProtocol');
      expect(bad('aether://1.2.3.4:443?protocol=mim#A').errorArg, 'mim');
      expect(bad('aether://1.2.3.4:443?scan=fast#A').error, 'errAetherOption');
      expect(bad('aether://1.2.3.4:443?ip=v5#A').error, 'errAetherOption');
      expect(bad('aether://1.2.3.4:443?transport=h4#A').error, 'errAetherOption');
      expect(bad('aether://1.2.3.4:443?protocol=wg&transport=h2#A').error, 'errAetherOption'); // h2 is MASQUE only
      expect(bad('aether://1.2.3.4:443?foo=bar#A').error, 'errAetherOption');
      expect(bad('aether://1.2.3.4:443?sni=bad%20name#A').error, 'errAetherOption');
      expect(parseAetherUri('vless://x@a:443#n'), isNull);
      // error keys exist in both languages
      for (final k in ['errAetherPeer', 'errAetherProtocol', 'errAetherOption']) {
        expect(S.table(AppLang.fa).containsKey(k), isTrue, reason: k);
        expect(S.table(AppLang.en).containsKey(k), isTrue, reason: k);
      }
    });

    test('several links in one input: valid ones kept, skipped counted, first error kept', () {
      final r = parseAetherLinksAll('''
$kExampleAether
# comment
aether://second.example.com:443?protocol=wg#Two
aether://bad.example.com:443?protocol=mim#Bad
''');
      expect(r.nodes.length, 2);
      expect(r.skipped, 1);
      expect(r.error, 'errAetherProtocol');
      expect(r.errorArg, 'mim');
    });

    test('parseImport picks up aether:// links with their options, also mixed with share links', () {
      final one = parseImport(kExampleAether);
      expect(one.skipped, 0);
      expect(one.nodes.single.proto, Proto.aether);
      expect(one.error, '');
      final mixed = parseImport('$kExampleAether\ntrojan://pw@t.example.com:443#T');
      expect([for (final n in mixed.nodes) n.proto], [Proto.aether, Proto.trojan]);
      expect(mixed.skipped, 0);
    });
  });

  group('ping without a VPN connection', () {
    test('which protocols can be judged by a TCP connect', () {
      expect(tcpProbeable(Proto.trojan), isTrue);
      expect(tcpProbeable(Proto.vless), isTrue);
      expect(tcpProbeable(Proto.shadowsocks), isTrue);
      expect(tcpProbeable(Proto.hysteria2), isFalse);
      expect(tcpProbeable(Proto.tuic), isFalse);
      expect(tcpProbeable(Proto.wireguard), isFalse);
      expect(tcpProbeable(Proto.aether), isTrue);
    });

    test('weak means failed or at/above the threshold', () {
      expect(isWeakPing(null), isTrue);
      expect(isWeakPing(0), isTrue);
      expect(isWeakPing(899), isFalse);
      expect(isWeakPing(900), isTrue);
      expect(isWeakPing(1500), isTrue);
      expect(isWeakPing(950, maxMs: 1000), isFalse);
    });

    test('a plain TCP connect measures a local listener and times out on a closed port', () async {
      final srv = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(srv.close);
      final listening = await tcpProbe('127.0.0.1', srv.port);
      expect(listening, isNotNull);
      expect(listening! >= 1, isTrue);

      final tmp = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final closed = tmp.port;
      await tmp.close();
      expect(await tcpProbe('127.0.0.1', closed, timeoutMs: 500), isNull);
      expect(await tcpProbe('127.0.0.1', 0), isNull);
    });

    test('host names go through the resolver (DoH in the app); an empty answer fails', () async {
      final srv = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(srv.close);
      final ok = await tcpProbe('node.test', srv.port, resolve: (h) async => ['127.0.0.1']);
      expect(ok, isNotNull);
      final none = await tcpProbe('node.test', srv.port, resolve: (h) async => const []);
      expect(none, isNull);
    });

    test('probeNodes pings TCP nodes in parallel, reports progress, skips UDP-only ones', () async {
      final srv = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(srv.close);
      final tcp = Node(proto: Proto.trojan, server: 'a.test', port: srv.port, password: 'p');
      final udp = Node(proto: Proto.hysteria2, server: 'b.test', port: srv.port, password: 'p');
      final progress = <int>[];
      final out = await probeNodes([tcp, udp], resolve: (h) async => ['127.0.0.1'], onProgress: (done, total) {
        progress.add(done);
        expect(total, 1);
      });
      expect(out.keys, [tcp.key]);
      expect(out[tcp.key], isNotNull);
      expect(out.containsKey(udp.key), isFalse);
      expect(progress, [1]);
    });

    test('VpnController.testPings works while disconnected and leaves UDP-only servers untested', () async {
      SharedPreferences.setMockInitialValues({});
      final vpn = _makeVpnPlain();
      final srv = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(srv.close);
      final tmp = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final closed = tmp.port;
      await tmp.close();
      final good = Node(proto: Proto.trojan, server: 'good.test', port: srv.port, password: 'p', name: 'Good');
      final dead = Node(proto: Proto.vless, server: 'dead.test', port: closed, uuid: '11111111-2222-3333-4444-555555555555', name: 'Dead');
      final udp = Node(proto: Proto.wireguard, server: 'udp.test', port: 51820, name: 'UDP');
      await vpn.my.add([good, dead, udp]);
      vpn.hostResolver = (h) async => h == 'udp.test' ? const ['127.0.0.1'] : const ['127.0.0.1'];

      expect(vpn.phase, VpnPhase.disconnected);
      final n = await vpn.testPings(timeoutMs: 800);
      expect(n, 2); // good + dead; the UDP-only one was not tested
      expect(vpn.pingTesting, isFalse);
      expect(vpn.pings.ms(good.key), isNotNull);
      expect(vpn.pings.has(dead.key), isTrue);
      expect(vpn.pings.ms(dead.key), isNull);
      expect(vpn.pings.has(udp.key), isFalse);

      final weak = vpn.weakServers();
      expect([for (final s in weak) s.node.name], ['Dead']);
      final removed = await vpn.removeWeakServers();
      expect(removed, 1);
      expect([for (final s in vpn.my.items) s.node.name], ['Good', 'UDP']);
      expect(vpn.pings.has(dead.key), isFalse);
    });

    test('weak threshold: a server at/above maxMs is listed and removed, an untested one stays', () async {
      SharedPreferences.setMockInitialValues({});
      final vpn = _makeVpnPlain();
      final a = Node(proto: Proto.trojan, server: 'a.example.com', port: 443, password: 'p', name: 'Slow');
      final b = Node(proto: Proto.trojan, server: 'b.example.com', port: 443, password: 'p', name: 'Fast');
      final c = Node(proto: Proto.trojan, server: 'c.example.com', port: 443, password: 'p', name: 'Never');
      await vpn.my.add([a, b, c]);
      await vpn.pings.putAll({a.key: 1200, b.key: 40});
      expect([for (final s in vpn.weakServers()) s.node.name], ['Slow']);
      expect([for (final s in vpn.weakServers(maxMs: 1500)) s.node.name], isEmpty); // 1200 < 1500
      expect([for (final s in vpn.weakServers(maxMs: 1200)) s.node.name], ['Slow']); // at the line counts
      expect(await vpn.removeWeakServers(maxMs: 1500), 0);
      expect(vpn.weakServers(maxMs: 1200).length, 1);
      expect(await vpn.removeWeakServers(), 1);
      expect([for (final s in vpn.my.items) s.node.name], ['Fast', 'Never']);
      expect(await vpn.removeWeakServers(), 0); // nothing left to remove
    });
  });

  group('My servers store helpers', () {
    test('forget drops pings by key, including null (failed) entries', () async {
      SharedPreferences.setMockInitialValues({});
      final book = PingBook();
      await book.load();
      await book.putAll({'k1': 120, 'k2': null, 'k3': 300});
      await book.forget(['k1', 'k2', 'missing']);
      expect(book.has('k1'), isFalse);
      expect(book.has('k2'), isFalse);
      expect(book.ms('k3'), 300);
      // survives a reload (persisted)
      final again = PingBook();
      await again.load();
      expect(again.has('k1'), isFalse);
      expect(again.ms('k3'), 300);
    });

    test('removeMany removes only the given ids and keeps the rest', () async {
      SharedPreferences.setMockInitialValues({});
      final store = MyServerStore();
      await store.load();
      await store.add([
        Node(proto: Proto.trojan, server: 'a.example.com', port: 443, password: 'p', name: 'A'),
        Node(proto: Proto.trojan, server: 'b.example.com', port: 443, password: 'p', name: 'B'),
        Node(proto: Proto.trojan, server: 'c.example.com', port: 443, password: 'p', name: 'C'),
      ]);
      final ids = [for (final s in store.items) s.id];
      expect(await store.removeMany([ids[0], ids[2], 'no-such-id']), 2);
      expect([for (final s in store.items) s.node.name], ['B']);
      expect(await store.removeMany([]), 0);
    });
  });

  group('Aether profile selection', () {
    test('an aether:// import auto-selects the matching engine mode', () async {
      SharedPreferences.setMockInitialValues({'engine': 'mihomo'});
      final vpn = _makeVpnPlain();
      expect(vpn.engine, Engine.mihomo);
      expect(await vpn.useAetherServers(), isFalse); // nothing added yet

      final h3 = parseAetherUri('aether://h3.example.com:443?transport=h3#H3')!.node!;
      await vpn.my.add([h3]);
      expect(vpn.aetherProfile()!.name, 'H3');
      expect(await vpn.useAetherServers(), isTrue);
      expect(vpn.engine, Engine.warpH3);

      final wg = parseAetherUri('aether://wg.example.com:2408?protocol=wg#WG')!.node!;
      await vpn.my.add([wg]);
      await vpn.pings.putAll({wg.key: 30});
      expect(vpn.aetherProfile()!.name, 'WG'); // fastest measured wins
      expect(await vpn.useAetherServers(), isTrue);
      expect(vpn.engine, Engine.wireguard);
    });
  });

  group('dark / light theme', () {
    tearDown(() => NeonTheme.instance.debugSet(false));

    test('toggle persists neon_dark and flips the palette colours', () async {
      SharedPreferences.setMockInitialValues({});
      final th = NeonTheme.instance;
      expect(await th.load(), isFalse);
      final lightInk = kInk, lightPage = kPageTop, lightViolet = kViolet;
      await th.toggle();
      expect(th.value, isTrue);
      expect((await SharedPreferences.getInstance()).getBool(NeonTheme.prefsKey), isTrue);
      expect(kInk, isNot(lightInk));
      expect(kPageTop, isNot(lightPage));
      expect(kViolet, isNot(lightViolet));
      // a fresh start reads the saved choice back
      th.debugSet(false);
      expect(await th.load(), isTrue);
      expect(kInk, isNot(lightInk));
      await th.toggle();
      expect(th.value, isFalse);
      expect(kInk, lightInk);
      expect((await SharedPreferences.getInstance()).getBool(NeonTheme.prefsKey), isFalse);
    });
  });

  group('My servers tile and sheet (widget)', () {
    setUp(() => SharedPreferences.setMockInitialValues({'lang': 'en'}));

    testWidgets('home engine row shows the My servers tile with its count and opens the sheet', (t) async {
      var opened = 0;
      await _pumpApp(
        t,
        EngineRow(
          engines: const [Engine.mihomo, Engine.warpH3, Engine.openvpn],
          selected: Engine.mihomo,
          myServers: 3,
          onMyServers: () => opened++,
          onSelect: (_) {},
        ),
      );
      expect(find.byKey(const Key('my-servers-tile')), findsOneWidget);
      expect(find.textContaining('3'), findsWidgets);
      await t.tap(find.byKey(const Key('my-servers-tile')));
      await t.pump();
      expect(opened, 1);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('the servers sheet lists only My servers; a subscription-only session shows the empty state', (t) async {
      final vpn = _makeVpn(t);
      final sub = Node(proto: Proto.trojan, server: 'sub.example.com', port: 443, password: 'p', name: 'SubNode');
      vpn.subs[0].nodes = [sub];
      await vpn.my.add([Node(proto: Proto.trojan, server: 'mine.example.com', port: 443, password: 'p', name: 'Mine')]);
      await _pumpApp(
        t,
        Builder(
          builder: (c) => TextButton(key: const Key('open-servers'), onPressed: () => showServersSheet(c, vpn), child: const Text('open')),
        ),
      );
      await t.tap(find.byKey(const Key('open-servers')));
      await t.pumpAndSettle();
      expect(find.text('Mine'), findsOneWidget);
      expect(find.text('SubNode'), findsNothing);
      await t.pumpWidget(const SizedBox());

      // a fresh controller with a subscription but no own servers
      final vpn2 = _makeVpn(t);
      vpn2.subs[0].nodes = [sub];
      await _pumpApp(
        t,
        Builder(
          builder: (c) => TextButton(key: const Key('open-servers'), onPressed: () => showServersSheet(c, vpn2), child: const Text('open')),
        ),
      );
      await t.tap(find.byKey(const Key('open-servers')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('my-empty')), findsOneWidget);
      expect(find.text('SubNode'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('after a ping round the remove-weak chip appears with its count; confirming removes', (t) async {
      final vpn = _makeVpn(t);
      final weak = Node(proto: Proto.trojan, server: 'weak.example.com', port: 443, password: 'p', name: 'Weak');
      final ok = Node(proto: Proto.trojan, server: 'ok.example.com', port: 443, password: 'p', name: 'OK');
      await vpn.my.add([weak, ok]);
      await vpn.pings.putAll({weak.key: null, ok.key: 50});
      await _pumpApp(
        t,
        Builder(
          builder: (c) => TextButton(key: const Key('open-servers'), onPressed: () => showServersSheet(c, vpn), child: const Text('open')),
        ),
      );
      await t.tap(find.byKey(const Key('open-servers')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('remove-weak')), findsOneWidget);
      expect(find.textContaining('(1)'), findsOneWidget);
      await t.tap(find.byKey(const Key('remove-weak')));
      await t.pumpAndSettle();
      // confirmation dialog, not an instant delete
      expect([for (final s in vpn.my.items) s.node.name], ['Weak', 'OK']);
      await t.tap(find.byKey(const Key('remove-weak-yes')));
      await t.pumpAndSettle();
      expect([for (final s in vpn.my.items) s.node.name], ['OK']);
      expect(find.byKey(const Key('remove-weak')), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('Add servers sheet: URL tab with an aether:// link (widget)', () {
    setUp(() => SharedPreferences.setMockInitialValues({'lang': 'en', 'engine': 'mihomo'}));

    testWidgets('an aether:// link in the URL tab is accepted, added and selects the Aether mode', (t) async {
      final vpn = _makeVpn(t);
      await _pumpApp(
        t,
        Builder(
          builder: (c) => TextButton(key: const Key('open-add'), onPressed: () => showAddServersSheet(c, vpn), child: const Text('open')),
        ),
      );
      await t.tap(find.byKey(const Key('open-add')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('add-url-field')), kExampleAether);
      await t.tap(find.byKey(const Key('add-import-btn')));
      await t.pumpAndSettle();
      expect(find.byType(AddServersSheet), findsNothing);
      expect(vpn.my.items.length, 1);
      expect(vpn.my.items.single.node.proto, Proto.aether);
      expect(vpn.my.items.single.node.name, 'A');
      expect(vpn.engine, Engine.warpH2);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('an unsupported aether:// option shows its own error and adds nothing', (t) async {
      final vpn = _makeVpn(t);
      await _pumpApp(t, AddServersSheet(vpn: vpn));
      await t.enterText(find.byKey(const Key('add-url-field')), 'aether://1.2.3.4:443?protocol=mim#X');
      await t.tap(find.byKey(const Key('add-import-btn')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('add-error')), findsOneWidget);
      expect(find.textContaining('mim'), findsWidgets);
      expect(vpn.my.items, isEmpty);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('CHANGELOG & strings', () {
    test('every v2.2.1 string exists in Persian and English', () {
      final fa = S.table(AppLang.fa), en = S.table(AppLang.en);
      for (final k in ['aetherAdded', 'removeWeak', 'removeWeakQ', 'removeWeakDone', 'themeDark', 'themeLight', 'pingUdpUntestable', 'myServersEmpty', 'myServersCount']) {
        expect(fa.containsKey(k), isTrue, reason: 'fa $k');
        expect(en.containsKey(k), isTrue, reason: 'en $k');
      }
      expect(utf8.decode(utf8.encode(fa['removeWeak']!)), isNotEmpty);
    });
  });
}
