// v2.0.0: engines (Mihomo, Aether 2.5.0 modes: WARP / gool / Psiphon / Tor), smart reconnect (app side), split tunneling,
// licence, new strings in every language.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neonvpn/core/engines.dart';
import 'package:neonvpn/core/notices.dart';
import 'package:neonvpn/core/reconnect.dart';
import 'package:neonvpn/core/split.dart';
import 'package:neonvpn/core/subscription.dart';
import 'package:neonvpn/core/vpn_controller.dart';
import 'package:neonvpn/l10n/strings.dart';
import 'package:neonvpn/main.dart';
import 'package:neonvpn/ui/split_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSplitStore extends SplitStore {
  _FakeSplitStore(this.list);
  final List<AppEntry> list;
  SplitConfig saved = SplitConfig.none;

  @override
  Future<List<AppEntry>> apps() async => list;
  @override
  Future<Uint8List?> icon(String pkg) async => null;
  @override
  Future<SplitConfig> load() async => saved;
  @override
  Future<void> save(SplitConfig c) async => saved = c;
}

const _apps = [
  AppEntry(package: 'org.example.chat', label: 'Chat'),
  AppEntry(package: 'org.example.maps', label: 'Maps'),
  AppEntry(package: 'org.example.bank', label: 'Bank'),
  AppEntry(package: 'android.example.settings', label: 'Settings', system: true),
];

void main() {
  group('smart reconnect (LinkWatcher)', () {
    test('connected -> reconnecting -> connected refreshes once', () {
      final w = LinkWatcher();
      expect(w.onStatus('connected', reconnects: 0), LinkEvent.none);
      expect(w.onStatus('reconnecting', reconnects: 0), LinkEvent.reconnecting);
      expect(w.reconnecting, isTrue);
      expect(w.onStatus('reconnecting', reconnects: 0), LinkEvent.none);
      expect(w.onStatus('connected', reconnects: 1), LinkEvent.reconnected);
      expect(w.reconnecting, isFalse);
      expect(w.onStatus('connected', reconnects: 1), LinkEvent.none);
    });

    test('a reconnect that happened between two polls is still noticed', () {
      final w = LinkWatcher();
      w.onStatus('connected', reconnects: 0);
      expect(w.onStatus('connected', reconnects: 1), LinkEvent.reconnected);
      expect(w.onStatus('connected', reconnects: 1), LinkEvent.none);
    });

    test('idle / error drop the session', () {
      final w = LinkWatcher();
      expect(w.onStatus('reconnecting'), LinkEvent.reconnecting);
      expect(w.onStatus('error'), LinkEvent.dropped);
      expect(w.reconnecting, isFalse);
      expect(w.onStatus('idle'), LinkEvent.dropped);
      expect(w.onStatus(null), LinkEvent.none);
    });
  });

  group('split tunneling config', () {
    test('include with nothing selected behaves as off', () {
      final c = SplitConfig(mode: SplitMode.include);
      expect(c.effectiveMode, SplitMode.off);
      expect(c.routesThroughVpn('org.example.chat'), isTrue);
      final c2 = c.toggle('org.example.chat');
      expect(c2.effectiveMode, SplitMode.include);
      expect(c2.routesThroughVpn('org.example.chat'), isTrue);
      expect(c2.routesThroughVpn('org.example.maps'), isFalse);
    });

    test('exclude bypasses the selected apps; own package never routed', () {
      final c = SplitConfig(mode: SplitMode.exclude, apps: ['org.example.bank']);
      expect(c.routesThroughVpn('org.example.bank'), isFalse);
      expect(c.routesThroughVpn('org.example.chat'), isTrue);
      expect(c.routesThroughVpn('com.neonvpn.neonvpn'), isFalse);
    });

    test('toggle / clear / invalid names / map round trip', () {
      var c = SplitConfig(mode: SplitMode.include, apps: ['org.example.chat', 'bad name', ' org.example.maps ']);
      expect(c.apps, {'org.example.chat', 'org.example.maps'});
      c = c.toggle('org.example.chat');
      expect(c.apps, {'org.example.maps'});
      final m = c.toMap();
      expect(m, {'mode': 'include', 'apps': ['org.example.maps']});
      expect(SplitConfig.fromMap(m), c);
      expect(SplitConfig.fromMap({'mode': 'nonsense', 'apps': 3}), SplitConfig.none);
      expect(c.clear().apps, isEmpty);
      expect(c.clear().mode, SplitMode.include);
    });

    test('app search and order: selected first, system apps hidden unless asked', () {
      final sel = {'org.example.maps'};
      expect(filterApps(_apps, '', sel, showSystem: false).map((a) => a.label), ['Maps', 'Bank', 'Chat']);
      expect(filterApps(_apps, '', sel).map((a) => a.label), ['Maps', 'Bank', 'Chat', 'Settings']);
      expect(filterApps(_apps, 'ch', sel).map((a) => a.label), ['Chat']);
      expect(filterApps(_apps, 'example.bank', sel).map((a) => a.label), ['Bank']);
    });
  });

  group('engines', () {
    test('ids, families, migration of old ids, timeouts', () {
      expect(engineFromName('tor'), Engine.torOnly);
      expect(engineFromName('aether'), Engine.warpH3);
      expect(engineFromName('no_such_engine'), Engine.mihomo);
      expect(engineFromName('psiphon_reverse'), Engine.psiphonReverse);
      expect(engineFromName('nope'), Engine.mihomo);
      expect(engineFromName(null), Engine.mihomo);
      expect(Engine.values.map((e) => e.id).toSet().length, Engine.values.length);
      expect(modesOf(EngineFamily.psiphon), [Engine.psiphonInside, Engine.psiphonReverse, Engine.psiphonOnly]);
      expect(modesOf(EngineFamily.tor), [Engine.torInside, Engine.torReverse, Engine.torOnly]);
      expect(modesOf(EngineFamily.warp), [Engine.warpH3, Engine.warpH2, Engine.wireguard]);
      expect(Engine.torOnly.startTimeout > Engine.warpH3.startTimeout, isTrue);
      expect(Engine.mihomo.usesServerLists, isTrue);
      expect(Engine.gool.usesServerLists, isFalse);
      expect(Engine.torOnly.usesBridges && Engine.torReverse.usesBridges && !Engine.torInside.usesBridges, isTrue);
      expect(Engine.psiphonOnly.label, 'Psiphon');
    });

    test('Aether options: normalised and passed to the native start call', () {
      const o = AetherOptions(nat64: 'GB', handshakeVia: 'DE', masqueSni: 'www.cloudflare.com, bad!, a.example', torBridges: 'now');
      expect(o.toArgs(), {
        'nat64': 'GB',
        'handshakeVia': 'DE',
        'masqueSni': 'www.cloudflare.com,a.example',
        'torBridges': 'now',
        'torBridgeLine': '',
      });
      const bad = AetherOptions(nat64: 'XX', handshakeVia: 'Mars', torBridges: 'maybe', torBridgeLine: 'obfs4 x\nsecond');
      expect(bad.normalized(), const AetherOptions(torBridgeLine: 'obfs4 x'));
      expect(AetherOptions.nat64Choices, ['auto', 'NL', 'GB', 'FI', 'US', 'off']);
    });

    test('chain config: one SOCKS5 proxy on the aux port, DoH through it', () {
      final y = buildChainConfig(secret: 'abc');
      expect(y, contains('"type": "socks5"'));
      expect(y, contains('"port": $kAuxPort'));
      expect(y, contains('"server": "127.0.0.1"'));
      expect(y, contains('https://1.1.1.1/dns-query#proxy'));
      expect(y, contains('"secret": "abc"'));
      expect(y, contains('"MATCH,proxy"'));
      final bin = Platform.environment['MIHOMO_BIN'];
      if (bin != null && File(bin).existsSync()) {
        final dir = Directory.systemTemp.createTempSync('chain');
        File('${dir.path}/m.yaml').writeAsStringSync(y);
        final r = Process.runSync(bin, ['-t', '-d', dir.path, '-f', '${dir.path}/m.yaml']);
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        dir.deleteSync(recursive: true);
      }
    });

    test('setEngine is remembered and limited to the engines the build ships', () async {
      SharedPreferences.setMockInitialValues({'engine': 'aether'}); // id of an earlier 2.0.0 build
      TestWidgetsFlutterBinding.ensureInitialized();
      const ch = MethodChannel('neonvpn/vpn-engines-test');
      final starts = <Map>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
        switch (call.method) {
          case 'status':
            return {'state': 'idle'};
          case 'engines':
            return ['mihomo', 'warp_h3', 'warp_h2', 'tor_only'];
          case 'getSplit':
            return {'mode': 'exclude', 'apps': ['org.example.bank']};
          case 'start':
            starts.add(call.arguments as Map);
        }
        return true;
      });
      final vpn = VpnController(
          channel: ch, stores: [for (var m = 0; m < kMethodCount; m++) SubscriptionStore(m, 'http://127.0.0.1:1/x')]);
      await vpn.init();
      expect(vpn.engines, [Engine.mihomo, Engine.warpH3, Engine.warpH2, Engine.torOnly]);
      expect(vpn.engine, Engine.warpH3); // migrated
      expect(vpn.split.mode, SplitMode.exclude);
      await vpn.setEngine(Engine.psiphonOnly); // not shipped
      expect(vpn.engine, Engine.warpH3);
      await vpn.setEngine(Engine.torOnly);
      expect(vpn.engine, Engine.torOnly);
      expect(vpn.lastAether, Engine.torOnly);
      final p = await SharedPreferences.getInstance();
      expect(p.getString(kPrefEngine), 'tor_only');
      expect(vpn.coreLabel, 'Tor · Aether · Mihomo');
      await vpn.setAetherOptions(const AetherOptions(nat64: 'FI'));
      expect(p.getString('aether_nat64'), 'FI');
      expect(vpn.aether.nat64, 'FI');
    });
  });

  group('strings', () {
    test('every key and message exists in every language', () {
      final langs = AppLang.values;
      final keys = {for (final l in langs) ...S.table(l).keys};
      for (final l in langs) {
        for (final k in keys) {
          expect(S.table(l)[k], isNotNull, reason: '${l.name}: $k');
        }
        for (final m in Msg.values) {
          expect(S.msgTable(l)[m], isNotNull, reason: '${l.name}: $m');
        }
      }
      for (final e in Engine.values) {
        expect(S.table(AppLang.en)['engineHint_${e.id}'], isNotNull, reason: e.id);
        if (e.isAether) expect(S.table(AppLang.fa)[e.modeKey], isNotNull, reason: e.modeKey);
      }
      expect(S.table(AppLang.en).keys.where((k) => k.startsWith('fx')), isEmpty);
    });

    test('licence notices list every bundled core, texts are bundled', () {
      final names = kThirdParty.map((t) => t.name).join(' ');
      for (final n in ['Mihomo', 'Aether', 'psiphon-tunnel-core', 'lyrebird', 'tun2socks']) {
        expect(names, contains(n));
      }
      expect(names.toLowerCase(), isNot(contains('firefox')));
      expect(kThirdParty.firstWhere((t) => t.name == 'Aether').license, 'AGPL-3.0');
      expect(kThirdParty.firstWhere((t) => t.name == 'Aether').url, 'https://github.com/CluvexStudio/Aether');
      expect(kThirdParty.firstWhere((t) => t.name == 'psiphon-tunnel-core').license, 'GPL-3.0');
      for (final t in kThirdParty) {
        for (final a in t.texts) {
          expect(File(a).existsSync(), isTrue, reason: a);
        }
      }
      expect(File('LICENSE').readAsStringSync(), contains('GNU AFFERO GENERAL PUBLIC LICENSE'));
      final notices = File('THIRD_PARTY_NOTICES.md').readAsStringSync();
      expect(notices, contains('CluvexStudio/Aether'));
      expect(notices, contains('psiphon-tunnel-core'));
      expect(notices, contains('lyrebird'));
    });
  });

  group('UI', () {
    VpnController widgetVpn(WidgetTester t, {Size size = const Size(1080, 2400)}) {
      t.view.physicalSize = size;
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
          split: _FakeSplitStore(_apps));
    }

    Future<void> frames(WidgetTester t, [int ms = 800]) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('engine picker: Mihomo / Aether, families and modes; server lists only for Mihomo; RTL', (t) async {
      SharedPreferences.setMockInitialValues({});
      final vpn = widgetVpn(t);
      final lang = LangController(AppLang.en);
      await t.pumpWidget(NeonApp(vpn: vpn, lang: lang, showSplash: false));
      await frames(t);
      expect(find.text('Mihomo'), findsOneWidget);
      expect(find.text('Aether'), findsOneWidget);
      expect(find.byKey(const Key('family-tor')), findsNothing); // only while Aether is selected
      expect(find.byKey(const Key('method-card')), findsOneWidget);
      final xm = t.getCenter(find.byKey(const Key('engine-mihomo'))).dx;
      final xa = t.getCenter(find.byKey(const Key('engine-aether'))).dx;
      expect(xm < xa, isTrue);
      await t.tap(find.byKey(const Key('engine-aether')));
      await frames(t, 600);
      expect(vpn.engine, Engine.warpH3);
      expect(find.byKey(const Key('method-card')), findsNothing);
      for (final l in ['WARP', 'gool', 'Psiphon', 'Tor', 'HTTP/3', 'HTTP/2', 'WireGuard']) {
        expect(find.text(l), findsOneWidget, reason: l);
      }
      await t.tap(find.byKey(const Key('family-tor')));
      await frames(t, 600);
      expect(vpn.engine, Engine.torInside);
      await t.tap(find.byKey(const Key('mode-tor_only')));
      await frames(t, 600);
      expect(vpn.engine, Engine.torOnly);
      expect(find.text('Plain Tor, bridges obfs4 · webtunnel · snowflake'), findsOneWidget);
      await t.tap(find.byKey(const Key('family-psiphon')));
      await frames(t, 600);
      await t.tap(find.byKey(const Key('mode-psiphon_reverse')));
      await frames(t, 600);
      expect(vpn.engine, Engine.psiphonReverse);
      await t.tap(find.byKey(const Key('engine-mihomo')));
      await frames(t, 600);
      expect(vpn.engine, Engine.mihomo);
      await t.tap(find.byKey(const Key('engine-aether')));
      await frames(t, 600);
      expect(vpn.engine, Engine.psiphonReverse); // back to the last Aether mode

      await lang.set(AppLang.fa);
      await frames(t, 400);
      final xm2 = t.getCenter(find.byKey(const Key('engine-mihomo'))).dx;
      final xa2 = t.getCenter(find.byKey(const Key('engine-aether'))).dx;
      expect(xm2 > xa2, isTrue); // RTL
      final xw = t.getCenter(find.byKey(const Key('family-warp'))).dx;
      final xt = t.getCenter(find.byKey(const Key('family-tor'))).dx;
      expect(xw > xt, isTrue);
      expect(find.text('وارپ از سایفون'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('split page: modes, search, toggle saves', (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final store = _FakeSplitStore(_apps);
      SplitConfig? last;
      await t.pumpWidget(NeonTestShell(
        lang: AppLang.en,
        child: SplitTunnelPage(
          initial: SplitConfig.none,
          store: store,
          animate: false,
          onSaved: (c) async => last = c,
        ),
      ));
      await frames(t, 300);
      expect(find.text('Every app uses the VPN'), findsOneWidget);
      expect(find.byKey(const Key('split-list')), findsNothing);
      await t.tap(find.byKey(const Key('split-mode-include')));
      await frames(t, 300);
      expect(find.byKey(const Key('split-list')), findsOneWidget);
      expect(find.text('Chat'), findsOneWidget);
      expect(find.text('Settings'), findsNothing); // system app hidden
      await t.tap(find.byKey(const Key('app-org.example.chat')));
      await frames(t, 200);
      expect(last?.mode, SplitMode.include);
      expect(last?.apps, {'org.example.chat'});
      expect(find.text('1 selected'), findsOneWidget);
      await t.enterText(find.byKey(const Key('split-search')), 'ban');
      await frames(t, 200);
      expect(find.text('Bank'), findsOneWidget);
      expect(find.text('Maps'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('settings: split tunneling, licence rows; licence sheet lists components', (t) async {
      SharedPreferences.setMockInitialValues({});
      final vpn = widgetVpn(t);
      await t.pumpWidget(NeonApp(vpn: vpn, lang: LangController(AppLang.en), showSplash: false));
      await frames(t);
      await t.tap(find.byKey(const Key('settings')));
      await frames(t);
      expect(find.text('Split tunneling'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      expect(find.byKey(const Key('aether-settings')), findsOneWidget);
      expect(find.byKey(const Key('fx-accounts')), findsNothing);
      await t.tap(find.byKey(const Key('aether-settings')));
      await frames(t);
      expect(find.byKey(const Key('aether-sheet')), findsOneWidget);
      await t.tap(find.byKey(const Key('nat64-GB')));
      await t.tap(find.byKey(const Key('bridges-now')));
      await t.enterText(find.byKey(const Key('aether-sni')), 'www.cloudflare.com');
      await frames(t, 200);
      await t.ensureVisible(find.byKey(const Key('aether-save')));
      await t.tap(find.byKey(const Key('aether-save')));
      await frames(t);
      expect(vpn.aether, const AetherOptions(nat64: 'GB', torBridges: 'now', masqueSni: 'www.cloudflare.com'));
      expect(find.byKey(const Key('aether-sheet')), findsNothing);
      await t.ensureVisible(find.byKey(const Key('licence')));
      await frames(t, 200);
      await t.tap(find.byKey(const Key('licence')));
      await frames(t);
      expect(find.byKey(const Key('licence-sheet')), findsOneWidget);
      expect(find.text('Aether'), findsWidgets);
      expect(find.text('AGPL-3.0'), findsWidgets);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  });
}
