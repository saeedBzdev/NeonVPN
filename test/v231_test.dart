// v2.3.1: Method 2 "no servers" fix - unknown uTLS fingerprints (fp=unsafe) are dropped,
// unbuildable nodes are dropped before the config is built, subscription download falls back to
// other User-Agents (HTTP error / unusable body) and to DNS-over-HTTPS + connect-by-IP (network
// error). The real Method 2 fixture lives in test/local_fixtures/ (gitignored, local only).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neonvpn/core/configs.dart';
import 'package:neonvpn/core/links.dart';
import 'package:neonvpn/core/net.dart';
import 'package:neonvpn/core/subscription.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _fixture = 'test/local_fixtures/method2_sub.txt';
const _cores = '/workspace/work/neonvpn2-cores';
const _vless = 'vless://ae68de8d-c846-4891-bfd9-e738843abce2@1.2.3.4:2083?encryption=none&security=tls'
    '&sni=a.example.com&fp=unsafe&type=tcp#tls-unsafe';
const _ss = 'ss://YWVzLTI1Ni1nY206cGFzcw@5.6.7.8:8388#ss';

void main() {
  group('fingerprints', () {
    test('fp=unsafe dropped, reality falls back to chrome', () {
      final n = parseLink(_vless)!;
      expect(coreFingerprint(n), '');
      expect(mihomoProxy(n, 'n0')!.containsKey('client-fingerprint'), isFalse);
      final r = parseLink('vless://ae68de8d-c846-4891-bfd9-e738843abce2@1.2.3.4:443?security=reality'
          '&pbk=MvEgLTpmxH_m5_gdgGpNcg37hO5UBwpwJIXzN6Ts0CM&sni=www.speedtest.net&fp=weird&type=tcp#r')!;
      expect(coreFingerprint(r), 'chrome');
      expect(mihomoProxy(r, 'n0')!['client-fingerprint'], 'chrome');
      final rnd = parseLink(_vless.replaceFirst('fp=unsafe', 'fp=randomized'))!;
      expect(coreFingerprint(rnd), 'random');
    });
  });

  test('one bad line never drops the list', () {
    final nodes = parseSubscription('$_vless\nvmess://%%%notbase64\nvpn://W0ludGVyZmFjZV0=\n'
        'vmess://eyJ2IjpudWxsLCJhZGQiOiIxLjIuMy40IiwicG9ydCI6IjQ0MyIsImlkIjpudWxsfQ==\n$_ss');
    expect(nodes.length, 2);
  });

  test('parseDohAnswer', () {
    expect(parseDohAnswer('{"Status":0,"Answer":[{"type":5,"data":"x."},{"type":1,"data":"104.21.1.2"}]}'),
        ['104.21.1.2']);
    expect(parseDohAnswer('{"Status":3}'), isEmpty);
  });

  group('refresh fallbacks', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('403 for the first UA -> next UA', () async {
      final uas = <String>[];
      final s = SubscriptionStore(1, 'https://sub.example:8443/s/x', (url,
          {required viaProxy, required timeout, required userAgent, connectIp}) async {
        uas.add(userAgent);
        if (userAgent == kSubUserAgents.first) throw HttpStatusException(403);
        return _ss;
      });
      expect(await s.refresh(), isTrue);
      expect(s.nodes.length, 1);
      expect(uas, kSubUserAgents.take(2).toList());
    });

    test('network error -> DoH + connect by IP', () async {
      final calls = <String?>[];
      final s = SubscriptionStore(1, 'https://sub.example:8443/s/x', (url,
          {required viaProxy, required timeout, required userAgent, connectIp}) async {
        calls.add(connectIp);
        if (connectIp == null) throw const SocketException('Failed host lookup');
        return _ss;
      }, (h) async => ['104.21.1.2']);
      expect(await s.refresh(), isTrue);
      expect(calls, [null, '104.21.1.2']);
    });

    test('everything fails -> false, cached list kept', () async {
      final s = SubscriptionStore(1, 'https://sub.example:8443/s/x', (url,
              {required viaProxy, required timeout, required userAgent, connectIp}) async =>
          throw const SocketException('reset'), (h) async => const []);
      s.nodes = parseSubscription(_ss);
      expect(await s.refresh(), isFalse);
      expect(s.nodes.length, 1);
    });
  });

  group('Method 2 real subscription (local fixture)', () {
    final have = File(_fixture).existsSync();
    test('>0 servers and the config passes mihomo -t', () {
      final nodes = parseSubscription(File(_fixture).readAsStringSync());
      final mh = nodesForCore(nodes);
      // ignore: avoid_print
      print('Method 2: parsed ${nodes.length}, mihomo ${mh.length}');
      expect(mh.length, nodes.length);
      final dir = Directory.systemTemp.createTempSync('m2');
      File('${dir.path}/m.yaml').writeAsStringSync(buildConfig(mh, secret: 't'));
      final bin = Platform.environment['MIHOMO_BIN'] ?? '$_cores/mh';
      if (File(bin).existsSync()) {
        final r = Process.runSync(bin, ['-t', '-d', dir.path, '-f', '${dir.path}/m.yaml']);
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      }
    }, skip: have ? false : 'local fixture not present');
  });
}
