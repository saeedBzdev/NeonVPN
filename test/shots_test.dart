// Store screenshots with fictional data only (1080x2400 @3x) when SHOTS_OUT is set:
//   SHOTS_OUT=out flutter test test/shots_test.dart
// -> shot1.png / shot1_fa.png (engine picker: Mihomo / Aether with WARP, gool, Psiphon, Tor), shot3.png /
//    shot3_fa.png (OpenVPN engine, v2.1.0), shot2.png (split
//    tunneling list), icons_check.png (glass engine icons on light / dark, LTR / RTL, two sizes).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neonvpn/core/subscription.dart';
import 'package:neonvpn/core/vpn_controller.dart';
import 'package:neonvpn/l10n/strings.dart';
import 'package:neonvpn/main.dart';
import 'package:neonvpn/ui/engine_icons.dart';
import 'package:neonvpn/ui/split_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

final String? _out = Platform.environment['SHOTS_OUT'];

class _Store extends SplitStore {
  _Store() : super(const MethodChannel('neonvpn/shots'));
  @override
  Future<List<AppEntry>> apps() async => const [
        AppEntry(package: 'com.example.chatter', label: 'Chatter'),
        AppEntry(package: 'com.example.mapsy', label: 'Mapsy'),
        AppEntry(package: 'com.example.bankly', label: 'Bankly'),
        AppEntry(package: 'com.example.tubeview', label: 'TubeView'),
        AppEntry(package: 'com.example.photogram', label: 'Photogram'),
        AppEntry(package: 'com.example.newsroom', label: 'Newsroom'),
        AppEntry(package: 'com.example.musicbox', label: 'MusicBox'),
        AppEntry(package: 'com.example.mailbird', label: 'Mailbird'),
        AppEntry(package: 'com.example.notes', label: 'Notes Plus'),
        AppEntry(package: 'com.example.gamehub', label: 'GameHub'),
      ];
  @override
  Future<Uint8List?> icon(String pkg) async => null;
  @override
  Future<SplitConfig> load() async => SplitConfig(mode: SplitMode.include, apps: const ['com.example.chatter', 'com.example.tubeview']);
  @override
  Future<void> save(SplitConfig c) async {}
}

Future<void> _loadFonts() async {
  Future<ByteData> f(String p) async => ByteData.sublistView(await File(p).readAsBytes());
  final vaz = FontLoader('Vazirmatn')
    ..addFont(f('assets/fonts/Vazirmatn-Regular.ttf'))
    ..addFont(f('assets/fonts/Vazirmatn-Medium.ttf'))
    ..addFont(f('assets/fonts/Vazirmatn-Bold.ttf'));
  await vaz.load();
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter';
  final icons = FontLoader('MaterialIcons')
    ..addFont(f('$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

Future<void> _shot(WidgetTester t, String name) async {
  final ro = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
  await t.runAsync(() async {
    final img = await ro.toImage(pixelRatio: 3);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    await File('$_out/$name').writeAsBytes(bytes!.buffer.asUint8List());
  });
}

Future<void> _frames(WidgetTester t, int n) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  void view(WidgetTester t, Size size) {
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 3;
    t.view.padding = const FakeViewPadding(top: 72, bottom: 48);
    addTearDown(t.view.reset);
  }

  testWidgets('shot1: engine picker', (t) async {
    await t.runAsync(_loadFonts);
    view(t, const Size(1080, 2400));
    SharedPreferences.setMockInitialValues({'engine': 'tor_only', 'last_aether': 'tor_only'});
    const ch = MethodChannel('neonvpn/vpn');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
      if (call.method == 'status') return {'state': 'idle', 'error': '', 'core': ''};
      return true;
    });
    final vpn = VpnController(
        channel: ch, stores: [for (var m = 0; m < kMethodCount; m++) SubscriptionStore(m, 'http://127.0.0.1:1/x')]);
    await t.pumpWidget(RepaintBoundary(
        key: const Key('shot'), child: NeonApp(vpn: vpn, lang: LangController(AppLang.en), showSplash: false)));
    await _frames(t, 10);
    await t.runAsync(() => vpn.setEngine(Engine.torOnly));
    await _frames(t, 15);
    expect(vpn.engine, Engine.torOnly);
    await _shot(t, 'shot1.png');
    await t.pumpWidget(const SizedBox());
  }, skip: _out == null);

  testWidgets('shot1_fa: engine picker (Persian, RTL)', (t) async {
    await t.runAsync(_loadFonts);
    view(t, const Size(1080, 2400));
    SharedPreferences.setMockInitialValues({'engine': 'psiphon_reverse', 'last_aether': 'psiphon_reverse'});
    const ch = MethodChannel('neonvpn/vpn');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
      if (call.method == 'status') return {'state': 'idle', 'error': '', 'core': ''};
      return true;
    });
    final vpn = VpnController(
        channel: ch, stores: [for (var m = 0; m < kMethodCount; m++) SubscriptionStore(m, 'http://127.0.0.1:1/x')]);
    await t.pumpWidget(RepaintBoundary(
        key: const Key('shot'), child: NeonApp(vpn: vpn, lang: LangController(AppLang.fa), showSplash: false)));
    await _frames(t, 10);
    await t.runAsync(() => vpn.setEngine(Engine.psiphonReverse));
    await _frames(t, 15);
    expect(vpn.engine, Engine.psiphonReverse);
    await _shot(t, 'shot1_fa.png');
    await t.pumpWidget(const SizedBox());
  }, skip: _out == null);

  for (final lang in AppLang.values) {
    testWidgets('shot3: OpenVPN engine (${lang.name})', (t) async {
      await t.runAsync(_loadFonts);
      view(t, const Size(1080, 2400));
      SharedPreferences.setMockInitialValues({'engine': 'openvpn'});
      const ch = MethodChannel('neonvpn/vpn');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
        if (call.method == 'status') return {'state': 'idle', 'error': '', 'core': ''};
        return true;
      });
      final vpn = VpnController(
          channel: ch, stores: [for (var m = 0; m < kMethodCount; m++) SubscriptionStore(m, 'http://127.0.0.1:1/x')]);
      await t.pumpWidget(RepaintBoundary(
          key: const Key('shot'), child: NeonApp(vpn: vpn, lang: LangController(lang), showSplash: false)));
      await _frames(t, 10);
      await t.runAsync(() => vpn.setEngine(Engine.openvpn));
      await _frames(t, 15);
      expect(vpn.engine, Engine.openvpn);
      await _shot(t, lang == AppLang.en ? 'shot3.png' : 'shot3_fa.png');
      await t.pumpWidget(const SizedBox());
    }, skip: _out == null);
  }

  testWidgets('shot2: split tunneling', (t) async {
    await t.runAsync(_loadFonts);
    view(t, const Size(1080, 2400));
    SharedPreferences.setMockInitialValues({});
    final store = _Store();
    final cfg = await store.load();
    await t.pumpWidget(RepaintBoundary(
      key: const Key('shot'),
      child: NeonTestShell(
        lang: AppLang.en,
        child: SplitTunnelPage(initial: cfg, store: store, animate: false, onSaved: (_) async {}),
      ),
    ));
    await _frames(t, 10);
    await _shot(t, 'shot2.png');
    await t.pumpWidget(const SizedBox());
  }, skip: _out == null);

  testWidgets('icons check: light / dark, LTR / RTL', (t) async {
    await t.runAsync(_loadFonts);
    view(t, const Size(1080, 2400));
    Widget row(bool active, double size) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [for (final g in EngineGlyph.values) GlassEngineIcon(g, size: size, active: active)],
        );
    Widget panel(Color bg, TextDirection dir) => Directionality(
          textDirection: dir,
          child: Container(
            color: bg,
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(children: [
              row(true, 30),
              const SizedBox(height: 10),
              row(false, 30),
              const SizedBox(height: 12),
              row(true, 54),
            ]),
          ),
        );
    await t.pumpWidget(RepaintBoundary(
      key: const Key('shot'),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Column(children: [
          Expanded(child: panel(const Color(0xFFFFFFFF), TextDirection.ltr)),
          Expanded(child: panel(const Color(0xFF12142B), TextDirection.ltr)),
          Expanded(child: panel(const Color(0xFFF1F3FA), TextDirection.rtl)),
          Expanded(child: panel(const Color(0xFF000000), TextDirection.rtl)),
        ]),
      ),
    ));
    await t.pump();
    await _shot(t, 'icons_check.png');
    await t.pumpWidget(const SizedBox());
  }, skip: _out == null);
}
