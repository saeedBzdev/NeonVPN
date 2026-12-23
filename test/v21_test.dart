// v2.1.0: IP masking, Persian strings, traffic parsing/metering, core pref migration
// (mihomo-only since v2.3.1+10), mihomo DNS.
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
      expect(LangController().value, AppLang.en);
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
      // protocol / transport names stay Latin (v2.0.0 Aether modes and options, plus v2.2.0
      // share-link schemes, import formats and the manual-form field names)
      final tech = RegExp(r'\b(IP|VPN|HTTP|HTTPS|http|https|MASQUE|WireGuard|WARP|NAT64|SNI|TCP|obfs4|webtunnel|snowflake|lyrebird|OpenVPN'
          r'|Aether|aether|toml|Base64|JSON|YAML|Clash|SIP008|QR|UUID|TLS|ALPN|Reality|Obfs|obfs|UDP|MTU|gRPC|Flow|ID|Alter'
          r'|vless|vmess|ss|trojan|hy2|tuic|xhttp|txt|conf|json|yaml|masque|wg|gool|peer|scan|turbo|balanced|thorough|verified|ironclad)\b');
      for (final e in S.table(AppLang.fa).entries) {
        final v = e.value.replaceAll(tech, '');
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

  group('core pref migration (mihomo only)', () {
    test('fresh install -> mihomo', () async {
      SharedPreferences.setMockInitialValues({});
      final p = await SharedPreferences.getInstance();
      await migrateCorePref(p);
      expect(p.getString(kPrefCore), 'mihomo');
      expect(p.getBool(kPrefCoreMigrated), isTrue);
    });
    test('a saved sing-box choice (even after the 2.1 migration) maps to mihomo', () async {
      SharedPreferences.setMockInitialValues({'core': 'singbox', kPrefCoreMigrated: true});
      final p = await SharedPreferences.getInstance();
      await migrateCorePref(p);
      expect(p.getString(kPrefCore), 'mihomo');
    });
    test('a broken (non-string) saved value does not crash', () async {
      SharedPreferences.setMockInitialValues({'core': 3});
      final p = await SharedPreferences.getInstance();
      await migrateCorePref(p);
      expect(p.getString(kPrefCore), 'mihomo');
    });
    test('only core is Mihomo', () {
      expect(kCoreLabel, 'Mihomo');
      expect(kMihomoVersion, matches(RegExp(r'^\d+\.\d+\.\d+$')));
    });
  });

  group('traffic', () {
    test('parse /connections totals (mihomo shapes)', () {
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

  group('mihomo DNS', () {
    final nodes = parseSubscription('ss://${base64Url.encode(utf8.encode('aes-256-gcm:pw'))}@example.com:8388#a');
    test('server names: system resolver, tunnel DNS over TCP through the proxy', () {
      final y = buildMihomo(nodes, secret: 's');
      expect(y, contains('"proxy-server-nameserver":\n    - "system"'));
      expect(y, contains('"tcp://1.1.1.1#proxy"'));
      expect(y, contains('"DST-PORT,53,dns-out"'));
    });
  });
}
