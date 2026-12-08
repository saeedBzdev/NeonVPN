// Renders screenshot-like previews (real fonts, 1080x2340 @3x) when PREVIEW_OUT is set:
//   PREVIEW_OUT=/path/dir flutter test test/preview_test.dart
// -> preview_home.png (connected, Persian, maker box), preview_splash.png, preview_settings.png, preview_about.png
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neonvpn/core/net.dart';
import 'package:neonvpn/core/vpn_controller.dart';
import 'package:neonvpn/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

final String? _out = Platform.environment['PREVIEW_OUT'];

Future<void> _loadFonts() async {
  Future<ByteData> f(String p) async => ByteData.sublistView(await File(p).readAsBytes());
  final vaz = FontLoader('Vazirmatn')
    ..addFont(f('assets/fonts/Vazirmatn-Regular.ttf'))
    ..addFont(f('assets/fonts/Vazirmatn-Medium.ttf'))
    ..addFont(f('assets/fonts/Vazirmatn-Bold.ttf'));
  await vaz.load();
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? '/tmp/sdk/flutter';
  final icons = FontLoader('MaterialIcons')
    ..addFont(f('$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'));
  await icons.load();
  const emojiPath = '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf';
  if (File(emojiPath).existsSync()) {
    final emoji = FontLoader('NotoColorEmoji')..addFont(f(emojiPath));
    await emoji.load();
  }
}

Future<void> _shot(WidgetTester t, String name) async {
  final ro = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
  await t.runAsync(() async {
    final img = await ro.toImage(pixelRatio: 3);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    await File('$_out/$name').writeAsBytes(bytes!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('render previews', (t) async {
    await t.runAsync(_loadFonts);
    // flutter_test draws BoxShadows without blur by default (deterministic goldens); the preview
    // should look like the device.
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    t.view.padding = const FakeViewPadding(top: 72, bottom: 48);
    addTearDown(t.view.reset);
    final fixtures = await t.runAsync(() => File('test/fixtures_all.txt').readAsString());
    SharedPreferences.setMockInitialValues(
        {'sub_body': fixtures!, 'sub_time_ms': DateTime.now().millisecondsSinceEpoch - 120000});
    const ch = MethodChannel('neonvpn/vpn');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
      if (call.method == 'status') return {'state': 'idle', 'error': '', 'core': ''};
      return true;
    });
    final vpn = VpnController(channel: ch);
    await t.runAsync(vpn.sub.loadCached);

    // splash mid-animation
    await t.pumpWidget(RepaintBoundary(key: const Key('shot'), child: NeonApp(vpn: vpn)));
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 3200)); // globe built, title + maker line visible
    await _shot(t, 'preview_splash.png');
    await t.pump(const Duration(seconds: 2));
    await t.pump(const Duration(milliseconds: 900));

    vpn.debugSetState(
      phase: VpnPhase.connected,
      ip: const IpInfo('185.12.34.56', 'DE', 'Germany'),
      traffic: const TrafficStats(
          up: 3355443, down: 50331648, upSpeed: 52 * 1024, downSpeed: 1.6 * 1024 * 1024),
      ping: 85,
    );
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await _shot(t, 'preview_home.png');

    await t.tap(find.byKey(const Key('settings')));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await _shot(t, 'preview_settings.png');

    await t.tap(find.byKey(const Key('about')));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    // decode the app icon asset for real (image decoding needs runAsync in widget tests)
    await t.runAsync(() => precacheImage(
        const AssetImage('assets/images/app_icon.png'), t.element(find.byKey(const Key('about-sheet')))));
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await _shot(t, 'preview_about.png');
    await t.pumpWidget(const SizedBox());
  }, skip: _out == null);
}
