// v2.3.1 (code 9): new public lists for Method 2 / Method 4, connect candidate cap, local-address
// filtering, Xray fingerprint names, DoH pre-resolved server names in the mihomo config.
// Real list contents live only in test/local_fixtures/ (gitignored, local only).
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:neonvpn/core/configs.dart';
import 'package:neonvpn/core/links.dart';
import 'package:neonvpn/core/net.dart';
import 'package:neonvpn/core/subscription.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _cores = '/workspace/work/neonvpn2-cores';
const _m2 = 'test/local_fixtures/m2_new.txt';
const _m4 = 'test/local_fixtures/m4_new.txt';

String _vl(String host, {int port = 443, String sni = 'a.example.com', String id = '11111111-2222-3333-4444-555555555555', String fp = 'chrome'}) =>
    'vless://$id@$host:$port?encryption=none&security=tls&type=ws&host=$sni&path=%2Fws&sni=$sni&fp=$fp#x';
String _ss(String host, int port) => 'ss://YWVzLTI1Ni1nY206cGFzcw@$host:$port#s';
String _hy(String host) => 'hysteria2://pw@$host:443?sni=h.example.com#h';

/// mihomo binary for `mihomo -t` (linux build of the bundled version); MIHOMO_BIN overrides.
String get _mihomoBin => Platform.environment['MIHOMO_BIN'] ?? '$_cores/mh';

void _check(List<Node> mh, {Map<String, List<String>> hosts = const {}}) {
  final dir = Directory.systemTemp.createTempSync('lists');
  File('${dir.path}/m.yaml').writeAsStringSync(buildConfig(mh, secret: 't', hosts: hosts));
  if (File(_mihomoBin).existsSync()) {
    final r = Process.runSync(_mihomoBin, ['-t', '-d', dir.path, '-f', '${dir.path}/m.yaml']);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
  }
}

void main() {
  group('local / private server addresses are skipped', () {
    test('isLocalAddress', () {
      for (final h in ['127.0.0.1', 'localhost', '0.0.0.0', '10.10.34.35', '192.168.1.1', '172.16.0.1',
        '172.31.9.9', '169.254.1.1', '100.64.0.1', '::1', '[::1]', '::', 'fd00::1']) {
        expect(isLocalAddress(h), isTrue, reason: h);
      }
      for (final h in ['1.1.1.1', '172.111.146.64', '172.32.0.1', '188.114.98.0', 'example.com',
        '2a06:98c1:3120::7', '[2606:4700::1]']) {
        expect(isLocalAddress(h), isFalse, reason: h);
      }
    });

    test('"SNI spoofing" entries at 127.0.0.1 are dropped, the real ones kept', () {
      final nodes = parseSubscription([_vl('127.0.0.1', port: 40443), _vl('188.114.98.0'), _vl('[::1]')].join('\n'));
      expect(nodes.single.server, '188.114.98.0');
    });
  });

  test('Xray fingerprint names map to the plain uTLS name; unknown -> none', () {
    Node n(String fp) => parseLink(_vl('1.2.3.4', fp: fp))!;
    expect(coreFingerprint(n('hellochrome_120')), 'chrome');
    expect(coreFingerprint(n('HelloFirefox_Auto')), 'firefox');
    expect(coreFingerprint(n('unsafe')), '');
    expect(coreFingerprint(n('randomized')), 'random');
    expect(coreFingerprint(n('random')), 'random');
  });

  group('pickCandidates', () {
    test('caps at max, interleaves protocols, keeps order without rng', () {
      final lines = [
        for (var i = 0; i < 100; i++) _vl('9.9.${i ~/ 250}.${i % 250 + 1}'),
        for (var i = 0; i < 30; i++) _ss('8.8.1.${i + 1}', 8388),
        for (var i = 0; i < 5; i++) _hy('7.7.7.${i + 1}'),
      ];
      final nodes = parseSubscription(lines.join('\n'));
      expect(nodes.length, 135);
      final c = pickCandidates(nodes, max: 20);
      expect(c.length, 20);
      expect(c.take(3).map((n) => n.proto).toList(), [Proto.vless, Proto.shadowsocks, Proto.hysteria2]);
      expect(c.where((n) => n.proto == Proto.hysteria2).length, 5);
      expect(c.first.server, '9.9.0.1');
      expect(pickCandidates(nodes).length, kMaxCandidates);
      expect(kMaxCandidates, inInclusiveRange(40, 80));
    });

    test('same backend with cosmetic variants counts once; other SNI/uuid on a shared CDN IP kept', () {
      final nodes = parseSubscription([
        _vl('188.114.98.0', fp: 'chrome'),
        '${_vl('188.114.98.0', fp: 'firefox')}&alpn=h2', // variant: other fp/alpn -> same backend
        _vl('188.114.98.0', sni: 'b.example.com'), // another worker behind the same CF IP
        _vl('188.114.98.0', id: '99999999-2222-3333-4444-555555555555'),
      ].join('\n'));
      expect(pickCandidates(nodes).length, 3);
    });

    test('only buildable nodes (xhttp kept with mihomo), shuffle stays within the set', () {
      final nodes = parseSubscription([
        _vl('1.1.1.1'),
        'vless://11111111-2222-3333-4444-555555555555@2.2.2.2:443?security=tls&type=xhttp&sni=x.example.com&path=%2F#x',
        for (var i = 0; i < 10; i++) _ss('3.3.3.${i + 1}', 443),
      ].join('\n'));
      final mh = pickCandidates(nodes, rng: Random(1));
      expect(mh.any((n) => n.network == 'xhttp'), isTrue);
      expect(mh.length, 12);
      expect(mh.map((n) => n.key).toSet(), nodesForCore(nodes).map((n) => n.key).toSet());
    });
  });

  group('DoH pre-resolved server names', () {
    test('preResolve keeps public answers, drops poisoned/private ones and failures, is bounded', () async {
      final r = await preResolve(['good.example', 'poisoned.example', 'dead.example', 'slow.example'],
          resolve: (h) async {
            switch (h) {
              case 'good.example':
                return ['203.0.113.5', '10.10.34.35'];
              case 'poisoned.example':
                return ['10.10.34.36'];
              case 'slow.example':
                await Future<void>.delayed(const Duration(seconds: 5));
                return ['203.0.113.9'];
              default:
                throw const SocketException('x');
            }
          },
          overall: const Duration(milliseconds: 300));
      expect(r, {
        'good.example': ['203.0.113.5']
      });
    });

    test('serverDomains skips IP literals', () {
      final nodes = parseSubscription([_vl('1.2.3.4'), _vl('srv.example.com'), _vl('[2606:4700::1]')].join('\n'));
      expect(serverDomains(nodes), {'srv.example.com'});
    });

    test('config carries the hosts; SNI unchanged; mihomo accepts it', () {
      final nodes = parseSubscription([_vl('srv.example.com'), _ss('1.2.3.4', 8388)].join('\n'));
      final hosts = {
        'srv.example.com': ['203.0.113.7', '203.0.113.8']
      };
      final mh = buildConfig(nodes, secret: 't', hosts: hosts);
      expect(mh, contains('"hosts":'));
      expect(mh, contains('"srv.example.com":\n    - "203.0.113.7"'));
      expect(mh, contains('"use-hosts": true'));
      expect(mh, contains('"server": "srv.example.com"'));
      expect(mh, contains('"servername": "a.example.com"'));
      expect(buildConfig(nodes, secret: 't'), isNot(contains('"hosts":')));
      _check(nodes, hosts: hosts);
    });
  });

  test('cached copies of the replaced Method 2 / Method 4 lists are dropped; Direct / Method 3 kept', () async {
    // SecureStore.read goes over the platform channel: the test binding must exist so the call
    // throws MissingPluginException (host VM fallback) instead of a generic error.
    TestWidgetsFlutterBinding.ensureInitialized();
    const old = 'ss://YWVzLTI1Ni1nY206cGFzcw@5.5.5.5:8388#old';
    SharedPreferences.setMockInitialValues(
        {'sub_body': old, 'sub_body_m1': old, 'sub_body_m2': old, 'sub_body_m3': old, 'sub_time_ms_m1': 1});
    final stores = [for (var m = 0; m < kMethodCount; m++) SubscriptionStore(m)];
    for (final s in stores) {
      await s.loadCached();
    }
    expect([for (final s in stores) s.nodes.length], [1, 0, 1, 0]);
    final p = await SharedPreferences.getInstance();
    expect(p.containsKey('sub_body_m1'), isFalse);
    expect(p.containsKey('sub_body_m3'), isFalse);
    expect(p.containsKey('sub_time_ms_m1'), isFalse);
  });

  group('real lists (local fixtures)', () {
    for (final (name, path, minParsed) in [('Method 2', _m2, 300), ('Method 4', _m4, 30)]) {
      final have = File(path).existsSync();
      test('$name: parses, candidates capped, config passes mihomo -t', () {
        final nodes = parseSubscription(File(path).readAsStringSync());
        expect(nodes.length, greaterThanOrEqualTo(minParsed));
        expect(nodes.any((n) => isLocalAddress(n.server)), isFalse);
        final mhAll = nodesForCore(nodes);
        final mh = pickCandidates(nodes, rng: Random(7));
        Map<String, int> by(List<Node> l) {
          final m = <String, int>{};
          for (final n in l) {
            m[n.proto.name] = (m[n.proto.name] ?? 0) + 1;
          }
          return m;
        }
        // ignore: avoid_print
        print('$name: parsed ${nodes.length} ${by(nodes)}; mihomo ${mhAll.length} '
            '(candidates ${mh.length} ${by(mh)})');
        expect(mhAll.length, nodes.length, reason: 'every parsed node must build for mihomo');
        expect(mh.length, lessThanOrEqualTo(kMaxCandidates));
        expect(mh, isNotEmpty);
        _check(mh, hosts: {for (final d in serverDomains(mh).take(5)) d: ['203.0.113.7']});
        _check(mhAll); // even the full lists are valid configs
      }, skip: have ? false : 'local fixtures not present');
    }
  });
}
