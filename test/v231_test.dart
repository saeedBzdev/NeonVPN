// v2.3.1: Method 2 "no servers" fix - unknown uTLS fingerprints (fp=unsafe) no longer break the
// sing-box config, unbuildable nodes are dropped per core, subscription download falls back to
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
    test('fp=unsafe dropped for both cores, reality falls back to chrome', () {
      final n = parseLink(_vless)!;
      expect(coreFingerprint(CoreKind.singbox, n), '');
      expect(coreFingerprint(CoreKind.mihomo, n), '');
      final o = singboxOutbound(n, 'n0')!;
      expect((o['tls'] as Map).containsKey('utls'), isFalse);
      final r = parseLink('vless://ae68de8d-c846-4891-bfd9-e738843abce2@1.2.3.4:443?security=reality'
          '&pbk=MvEgLTpmxH_m5_gdgGpNcg37hO5UBwpwJIXzN6Ts0CM&sni=www.speedtest.net&fp=weird&type=tcp#r')!;
      expect(coreFingerprint(CoreKind.singbox, r), 'chrome');
      final rnd = parseLink(_vless.replaceFirst('fp=unsafe', 'fp=random'))!;
      expect(coreFingerprint(CoreKind.singbox, rnd), 'randomized');
      expect(coreFingerprint(CoreKind.mihomo, rnd), 'random');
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
    test('>0 servers per core and configs pass each core\'s own check', () {
      final nodes = parseSubscription(File(_fixture).readAsStringSync());
      final sb = nodesForCore(CoreKind.singbox, nodes);
      final mh = nodesForCore(CoreKind.mihomo, nodes);
      // ignore: avoid_print
      print('Method 2: parsed ${nodes.length}, sing-box ${sb.length}, mihomo ${mh.length}');
      expect(sb, isNotEmpty);
      expect(mh, isNotEmpty);
      final dir = Directory.systemTemp.createTempSync('m2');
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
    }, skip: have ? false : 'local fixture not present');
  });
}
