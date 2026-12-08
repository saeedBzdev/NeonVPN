// v2.1.0: IP masking, Persian strings, traffic parsing/metering, core default + migration,
// sing-box DNS fix.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:neonvpn/core/configs.dart';
import 'package:neonvpn/core/format.dart';
import 'package:neonvpn/core/links.dart';
import 'package:neonvpn/core/net.dart';
import 'package:neonvpn/core/vpn_controller.dart';
import 'package:neonvpn/l10n/strings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('maskIp', () {
    test('IPv4 keeps first and last octet', () {
      expect(maskIp('185.12.34.56'), '185.•••.•••.56');
      expect(maskIp(' 1.2.3.4 '), '1.•••.•••.4');
    });
    test('IPv6 keeps first and last group', () {
      expect(maskIp('2a01:4f8:c0c:1234:0:0:0:1'), '2a01:•••:1');
      expect(maskIp('2001:db8::8a2e:370:7334'), '2001:•••:7334');
      expect(maskIp('2001:db8::'), '2001:•••:0');
      expect(maskIp('fe80::1%wlan0'), 'fe80:•••:1');
    });
    test('IPv4-mapped IPv6 is masked as IPv4', () {
      expect(maskIp('::ffff:9.8.7.6'), '9.•••.•••.6');
    });
    test('non-IP is unchanged', () {
      expect(maskIp('Checking'), 'Checking');
      expect(maskIp(''), '');
    });
    test('the middle never leaks', () {
      final m = maskIp('185.12.34.56');
      expect(m.contains('12'), isFalse);
      expect(m.contains('34'), isFalse);
    });
  });

  group('Persian strings', () {
    const fa = S(AppLang.fa), en = S(AppLang.en);
    test('status words', () {
      expect(fa.t('connected'), 'وصل شد');
      expect(fa.t('disconnected'), 'قطع شد');
      expect(fa.t('connecting'), 'در حال اتصال…');
      expect(en.t('connected'), 'Connected');
      expect(en.t('disconnected'), 'Disconnected');
    });
    test('fa is default and RTL', () {
      expect(LangController().value, AppLang.fa);
      expect(fa.dir.name, 'rtl');
      expect(en.dir.name, 'ltr');
      expect(fa.t('appName'), 'نئون وی‌پی‌ان');
    });
    test('every key and message is translated', () {
      expect(S.table(AppLang.fa).keys.toSet(), S.table(AppLang.en).keys.toSet());
      for (final m in Msg.values) {
        expect(S.msgTable(AppLang.fa).containsKey(m), isTrue, reason: '$m');
        expect(S.msgTable(AppLang.en).containsKey(m), isTrue, reason: '$m');
      }
      final latin = RegExp(r'[A-Za-z]');
      for (final e in S.table(AppLang.fa).entries) {
        final v = e.value.replaceAll(RegExp(r'\b(IP|VPN)\b'), '');
        expect(latin.hasMatch(v), isFalse, reason: 'untranslated fa string ${e.key}: ${e.value}');
      }
      for (final e in S.msgTable(AppLang.fa).entries) {
        final v = e.value.replaceAll(RegExp(r'\b(IP|VPN)\b'), '');
        expect(latin.hasMatch(v), isFalse, reason: 'untranslated fa message ${e.key}');
      }
    });
    test('Persian digits', () {
      expect(toFaDigits('12.5 MB/s'), '۱۲٫۵ MB/s');
      expect(fa.t('servers', 5), contains('۵'));
      expect(en.t('servers', 5), contains('5'));
      final now = DateTime(2026, 12, 3, 12);
      expect(fa.ago(now.subtract(const Duration(minutes: 3)), now: now), '۳ دقیقه پیش');
      expect(fa.msg(Msg.startingCore, 'Mihomo'), 'در حال راه‌اندازی Mihomo…');
    });
  });

  group('core default + migration', () {
    test('fresh install -> mihomo', () async {
      SharedPreferences.setMockInitialValues({});
      final p = await SharedPreferences.getInstance();
      expect(await loadCoreWithMigration(p), CoreKind.mihomo);
      expect(p.getString(kPrefCore), 'mihomo');
      expect(kDefaultCore, CoreKind.mihomo);
    });
    test('v2.0.0 saved sing-box -> switched to mihomo once', () async {
      SharedPreferences.setMockInitialValues({'core': 'singbox'});
      final p = await SharedPreferences.getInstance();
      expect(await loadCoreWithMigration(p), CoreKind.mihomo);
      expect(p.getString(kPrefCore), 'mihomo');
      expect(p.getBool(kPrefCoreMigrated), isTrue);
    });
    test('choosing sing-box after the upgrade is kept', () async {
      SharedPreferences.setMockInitialValues({'core': 'singbox', kPrefCoreMigrated: true});
      final p = await SharedPreferences.getInstance();
      expect(await loadCoreWithMigration(p), CoreKind.singbox);
    });
    test('controller starts with mihomo', () {
      expect(VpnController().core, CoreKind.mihomo);
    });
  });

  group('traffic', () {
    test('parse /connections totals (sing-box + mihomo shapes)', () {
      expect(parseTrafficTotals('{"connections":[],"downloadTotal":0,"memory":8560640,"uploadTotal":144}'), (144, 0));
      expect(
          parseTrafficTotals(
              '{"downloadTotal":123456,"uploadTotal":789,"connections":[{"id":"x","upload":5,"download":6}],"memory":1}'),
          (789, 123456));
      expect(parseTrafficTotals('{"connections":null}'), isNull);
    });
    test('meter: session totals and speed', () {
      final m = TrafficMeter();
      final t0 = DateTime(2026);
      m.add(1000, 5000, t0);
      final v = m.add(1000 + 2048, 5000 + 1048576, t0.add(const Duration(seconds: 1)));
      expect(v.up, 2048);
      expect(v.down, 1048576);
      expect(v.downSpeed, greaterThan(500000));
      // core restart: counters go back -> new baseline, no negative numbers
      final r = m.add(10, 20, t0.add(const Duration(seconds: 2)));
      expect(r.up, 0);
      expect(r.down, 0);
    });
    test('formatting', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(1536), '1.5 KB');
      expect(formatBytes(34 * 1024 * 1024), '34 MB');
      expect(formatSpeed(2.5 * 1024 * 1024), '2.5 MB/s');
    });
  });

  group('sing-box Android DNS fix', () {
    final nodes = parseSubscription('ss://${base64Url.encode(utf8.encode('aes-256-gcm:pw'))}@example.com:8388#a');
    test('never uses the "local" DNS type (no /etc/resolv.conf on Android)', () {
      final cfg = jsonDecode(buildSingbox(nodes, secret: 's')) as Map<String, dynamic>;
      final servers = (cfg['dns'] as Map)['servers'] as List;
      expect(servers.any((s) => (s as Map)['type'] == 'local'), isFalse);
      final local = servers.firstWhere((s) => (s as Map)['tag'] == 'local') as Map;
      expect(local['type'], 'udp');
      expect(local['server'], kFallbackLocalDns);
      expect((cfg['route'] as Map)['default_domain_resolver'], 'local');
    });
    test('uses the phone resolver when given', () {
      final cfg = jsonDecode(buildSingbox(nodes, secret: 's', systemDns: ['fe80::1%wlan0', '192.168.1.1']))
          as Map<String, dynamic>;
      final local = ((cfg['dns'] as Map)['servers'] as List).firstWhere((s) => (s as Map)['tag'] == 'local') as Map;
      expect(local['server'], '192.168.1.1');
    });
    test('pickLocalDns', () {
      expect(pickLocalDns([]), kFallbackLocalDns);
      expect(pickLocalDns(['127.0.0.1', '10.0.0.1']), '10.0.0.1');
      expect(pickLocalDns(['2001:4860:4860::8888']), '2001:4860:4860::8888');
      expect(pickLocalDns(['fe80::1']), kFallbackLocalDns);
    });
  });
}
