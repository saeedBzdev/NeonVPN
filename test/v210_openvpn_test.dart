// v2.1.0: OpenVPN engine - config sanitising, server-list parsing, ranking, source fallback.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:neonvpn/core/engines.dart';
import 'package:neonvpn/core/openvpn.dart';
import 'package:neonvpn/l10n/strings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A real VPN Gate config (SoftEther, TCP 443, AES-128-CBC, inline ca/cert/key, CRLF).
final String vg = File('cores/ovpn/testdata/vpngate_tcp443.ovpn').readAsStringSync();

String setLine(String cfg, String from, String to) =>
    cfg.replaceAll(RegExp('^${RegExp.escape(from)}\r?\$', multiLine: true), to);

String withRemote(String host, int port, String proto) =>
    setLine(setLine(vg, 'remote 219.100.37.176 443', 'remote $host $port'), 'proto tcp', 'proto $proto');

String sha(String s) => crypto.sha256.convert(utf8.encode(s)).toString();

void main() {
  group('sanitizeOvpn', () {
    test('VPN Gate config is kept usable', () {
      final c = sanitizeOvpn(vg)!;
      expect(c.host, '219.100.37.176');
      expect(c.port, 443);
      expect(c.proto, 'tcp');
      expect(c.cipher, 'AES-128-CBC');
      expect(c.text, contains('remote 219.100.37.176 443\n'));
      expect(c.text, contains('data-ciphers AES-128-CBC:AES-128-CBC'));
      expect(c.text, contains('<ca>'));
      expect(c.text, contains('<cert>'));
      expect(c.text, contains('<key>'));
      expect(c.text, isNot(contains('\r')));
      expect(c.text, isNot(contains('#')));
    });

    test('dangerous directives are removed', () {
      const evil = 'script-security 2\nup /system/bin/sh\ndown "/bin/rm -rf /"\nplugin /data/x.so\n'
          'route-up /x\nmanagement 0.0.0.0 7505\nlog /sdcard/x\nconfig /etc/o.conf\nsetenv A b\n'
          'auth-user-pass /data/secret.txt\nredirect-gateway def1\ntls-verify /x\n';
      final c = sanitizeOvpn(evil + vg)!;
      for (final bad in ['script-security', '\nup ', 'down ', 'plugin', 'route-up', 'management', 'log ', 'config ',
        'setenv', '/data/secret', 'redirect-gateway', 'tls-verify']) {
        expect(c.text.contains(bad), isFalse, reason: bad);
      }
      expect(c.dropped, containsAll(['script-security', 'up', 'down', 'plugin', 'management', 'config']));
    });

    test('cipher fallback: data-ciphers, then data-ciphers-fallback, then AES-128-CBC', () {
      var cfg = setLine(vg, 'cipher AES-128-CBC', 'cipher BF-CBC');
      cfg = setLine(cfg, 'data-ciphers AES-128-CBC', 'data-ciphers CHACHA20-POLY1305:AES-256-GCM');
      expect(sanitizeOvpn(cfg)!.cipher, 'AES-256-GCM');
      cfg = setLine(setLine(vg, 'cipher AES-128-CBC', 'data-ciphers-fallback AES-256-CBC'), 'data-ciphers AES-128-CBC', '');
      expect(sanitizeOvpn(cfg)!.cipher, 'AES-256-CBC');
      cfg = setLine(setLine(vg, 'cipher AES-128-CBC', ''), 'data-ciphers AES-128-CBC', '');
      expect(sanitizeOvpn(cfg)!.cipher, 'AES-128-CBC');
    });

    test('UDP and the remote proto argument', () {
      final u = sanitizeOvpn(withRemote('1.2.3.4', 1195, 'udp'))!;
      expect((u.proto, u.port), ('udp', 1195));
      final r = sanitizeOvpn(setLine(vg, 'remote 219.100.37.176 443', 'remote 1.2.3.4 1194 udp'))!;
      expect(r.proto, 'udp');
    });

    test('unusable configs are rejected', () {
      expect(sanitizeOvpn('$vg\n<tls-auth>\nx\n</tls-auth>\n'), isNull);
      expect(sanitizeOvpn(setLine(vg, 'dev tun', 'dev tap')), isNull);
      expect(sanitizeOvpn(setLine(vg, 'remote 219.100.37.176 443', '')), isNull);
      expect(sanitizeOvpn(setLine(vg, 'remote 219.100.37.176 443', 'remote ../../etc 443')), isNull);
      expect(sanitizeOvpn(setLine(vg, 'remote 219.100.37.176 443', 'remote 1.2.3.4 70000')), isNull);
      expect(sanitizeOvpn(setLine(vg, 'remote 219.100.37.176 443', 'remote 300.1.1.1 443')), isNull);
      expect(sanitizeOvpn(setLine(vg, 'dev tun', 'dev tun\ncompress lzo')), isNull);
      expect(sanitizeOvpn(vg.replaceFirst('</key>', '')), isNull);
      expect(sanitizeOvpn('remote 1.2.3.4 443\nproto tcp\n'), isNull); // no certificates
    });
  });

  group('server lists', () {
    final poolCfg = withRemote('9.9.9.1', 443, 'tcp');
    final poolSha = sha(poolCfg);
    Map<String, dynamic> poolEntry(String ip, int port, String proto, String status, String cfgSha,
            {bool latest = true, int ms = 100}) =>
        {
          'ip': ip,
          'country_code': 'jp',
          'score': 1000,
          'speed_bps': 5000000,
          'ping_ms': 9,
          'present_in_latest_source': latest,
          'probe_targets': [
            {'ip': ip, 'port': port}
          ],
          'openvpn_config_sha256': cfgSha,
          'config': {'path': 'pool/configs/$cfgSha.json'},
          'vpn_probe': {'status': status, 'protocol': proto, 'connect_ms': ms},
        };
    final pool = jsonEncode({
      'servers': [
        poolEntry('9.9.9.1', 443, 'tcp', 'verified', poolSha),
        poolEntry('9.9.9.2', 995, 'tcp', 'failed', poolSha),
        poolEntry('9.9.9.3', 1194, 'udp', 'unknown', poolSha),
        poolEntry('9.9.9.4', 1194, 'udp', 'unknown', poolSha, latest: false),
        {'ip': 'not an ip', 'vpn_probe': {'status': 'verified'}},
      ]
    });

    test('pool: verified + unprobed-but-listed servers, endpoint from the probe', () {
      final l = parsePoolServers(pool);
      expect(l.map((s) => s.id), ['9.9.9.1-tcp-443', '9.9.9.3-udp-1194']);
      expect(l.first.verified, isTrue);
      expect(l.first.country, 'JP');
      expect(l.first.configRef, 'pool/configs/$poolSha.json');
      expect(l.first.pingMs, 100);
    });

    test('pool config: base64 + sha-256 check', () {
      final body = jsonEncode({'openvpn_config_base64': base64.encode(utf8.encode(poolCfg))});
      expect(parsePoolConfig(body, sha: poolSha), poolCfg);
      expect(parsePoolConfig(body, sha: '0' * 64), isNull);
      expect(parsePoolLatestSha(jsonEncode({
        'files': {
          'pool/servers.json': {'sha256': poolSha}
        }
      })), poolSha);
      expect(parsePoolLatestSha('{}'), isNull);
    });

    test('data/servers.json (inline configs)', () {
      final body = jsonEncode({
        'servers': [
          {'country_code': 'KR', 'ping_ms': 5, 'openvpn_config_base64': base64.encode(utf8.encode(withRemote('8.8.4.1', 1300, 'tcp')))},
          {'country_code': 'KR', 'openvpn_config_base64': '!!notbase64'},
        ]
      });
      final l = parseDataServers(body);
      expect(l.single.id, '8.8.4.1-tcp-1300');
      expect(l.single.config, contains('remote 8.8.4.1 1300'));
    });

    test('ovpn-pipeline index', () {
      final body = jsonEncode({
        'servers': [
          {'name': 'JP_81a7bfbf45.ovpn', 'ip': '219.100.37.176', 'countryCC': 'JP', 'ping': 13, 'speedMbps': '22.90', 'score': '27.9', 'proto': 'tcp', 'port': 443},
          {'name': '../../etc/passwd', 'ip': '1.1.1.1', 'proto': 'tcp', 'port': 443},
        ]
      });
      final l = parsePipelineServers(body);
      expect(l.single.configRef, 'configs/JP_81a7bfbf45.ovpn');
      expect(l.single.speedBps, 22900000);
    });

    test('VPN Gate CSV', () {
      final b64 = base64.encode(utf8.encode(vg));
      final csv = '*vpn_servers\r\n#HostName,IP,Score,Ping,Speed,CountryLong,CountryShort,NumVpnSessions,Uptime,'
          'TotalUsers,TotalTraffic,LogType,Operator,Message,OpenVPN_ConfigData_Base64\r\n'
          'public-vpn-1,219.100.37.176,100,13,22900000,Japan,JP,10,1,1,1,2weeks,op,,$b64\r\n'
          'bad,1.2.3.4,1,1,1,X,XX,1,1,1,1,x,x,,AAAA\r\n*\r\n';
      final l = parseVpnGateCsv(csv);
      expect(l.single.id, '219.100.37.176-tcp-443');
      expect(l.single.country, 'JP');
      expect(l.single.pingMs, 13);
    });

    test('ranking: TCP 443, then TCP, then UDP; verified first; duplicates dropped', () {
      OvpnServer s(String ip, int port, String proto, {bool v = false, int? ping}) => OvpnServer(
          id: ovpnId(ip, proto, port), country: 'JP', host: ip, port: port, proto: proto, verified: v, pingMs: ping, config: 'x');
      final r = rankOvpn([
        s('1.0.0.1', 1194, 'udp', v: true),
        s('1.0.0.2', 995, 'tcp', v: true, ping: 5),
        s('1.0.0.3', 443, 'tcp', ping: 50),
        s('1.0.0.4', 443, 'tcp', v: true, ping: 90),
        s('1.0.0.4', 443, 'tcp', v: true, ping: 90),
      ]);
      expect(r.map((e) => e.host), ['1.0.0.4', '1.0.0.3', '1.0.0.2', '1.0.0.1']);
    });

    test('candidates: at most 3 per /24 first, only servers with configs, JSON for the engine', () {
      final l = [
        for (var i = 1; i <= 6; i++)
          OvpnServer(id: 'a$i', country: 'JP', host: '219.100.37.$i', port: 443, proto: 'tcp', config: 'cfg$i'),
        const OvpnServer(id: 'b1', country: 'KR', host: '5.5.5.5', port: 443, proto: 'tcp', config: 'cfgb'),
        const OvpnServer(id: 'c1', country: 'KR', host: '6.6.6.6', port: 443, proto: 'tcp'),
      ];
      final p = pickOvpnCandidates(l, max: 5);
      expect(p.map((e) => e.id), ['a1', 'a2', 'a3', 'b1', 'a4']);
      final j = jsonDecode(candidatesJson(p)) as List;
      expect(j.first, {'id': 'a1', 'label': 'JP 219.100.37.1 tcp/443', 'config': 'cfg1', 'user': 'vpn', 'pass': 'vpn'});
    });

    test('cache round trip', () {
      const s = OvpnServer(id: 'x', country: 'JP', host: '1.2.3.4', port: 443, proto: 'tcp', pingMs: 3, verified: true, config: 'c');
      final back = OvpnServer.fromJson(jsonDecode(jsonEncode(s.toJson())))!;
      expect((back.id, back.host, back.port, back.proto, back.pingMs, back.verified, back.config),
          ('x', '1.2.3.4', 443, 'tcp', 3, true, 'c'));
      expect(OvpnServer.fromJson({'id': 1}), isNull);
    });
  });

  group('OpenVpnStore source fallback', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    final cfg = withRemote('9.9.9.1', 443, 'tcp');
    final cfgSha = sha(cfg);
    final poolBody = jsonEncode({
      'servers': [
        {
          'ip': '9.9.9.1',
          'country_code': 'JP',
          'probe_targets': [
            {'ip': '9.9.9.1', 'port': 443}
          ],
          'openvpn_config_sha256': cfgSha,
          'config': {'path': 'pool/configs/$cfgSha.json'},
          'vpn_probe': {'status': 'verified', 'protocol': 'tcp'},
        }
      ]
    });
    final cfgBody = jsonEncode({'openvpn_config_base64': base64.encode(utf8.encode(cfg))});

    test('raw GitHub fails -> jsDelivr mirror serves the pool', () async {
      final asked = <String>[];
      final store = OpenVpnStore(fetch: (url, {required timeout}) async {
        asked.add(url);
        if (url.startsWith('https://raw.githubusercontent.com')) throw const SocketException('blocked');
        if (url.endsWith('/pool/servers.json')) return poolBody;
        if (url.contains('/pool/configs/')) return cfgBody;
        throw const HttpException('404');
      });
      expect(await store.refresh(), isTrue);
      expect(store.source, 'pool');
      expect(store.servers.single.id, '9.9.9.1-tcp-443');
      expect(store.servers.single.config, contains('remote 9.9.9.1 443'));
      expect(asked.any((u) => u.startsWith('https://cdn.jsdelivr.net/gh/GeorgeXie2333/vpngate-list-mirror@latest/pool/servers.json')),
          isTrue);
      // cached
      final again = OpenVpnStore(fetch: (url, {required timeout}) async => throw const SocketException('offline'));
      await again.loadCached();
      expect(again.servers.single.id, '9.9.9.1-tcp-443');
      expect(again.stale, isFalse);
      expect(await again.refresh(), isFalse);
      expect(again.servers, isNotEmpty, reason: 'failed refresh keeps the cache');
    });

    test('config whose sha-256 or endpoint does not match is not used', () async {
      final wrong = jsonEncode({'openvpn_config_base64': base64.encode(utf8.encode(withRemote('6.6.6.6', 443, 'tcp')))});
      final store = OpenVpnStore(fetch: (url, {required timeout}) async {
        if (url.endsWith('/pool/servers.json')) return poolBody;
        if (url.contains('/pool/configs/')) return wrong;
        throw const SocketException('x');
      });
      expect(await store.refresh(), isFalse);
      expect(store.servers, isEmpty);
    });

    test('pool down -> data/servers.json -> pipeline -> VPN Gate API', () async {
      final b64 = base64.encode(utf8.encode(vg));
      final csv = '*vpn_servers\n#HostName,IP,Score,Ping,Speed,CountryLong,CountryShort,OpenVPN_ConfigData_Base64\n'
          'h,219.100.37.176,1,1,1,Japan,JP,$b64\n*\n';
      final store = OpenVpnStore(fetch: (url, {required timeout}) async {
        if (url.contains('vpngate.net')) return csv;
        throw const SocketException('blocked');
      });
      expect(await store.refresh(), isTrue);
      expect(store.source, 'vpngate');
      expect(store.servers.single.host, '219.100.37.176');

      final pipe = OpenVpnStore(fetch: (url, {required timeout}) async {
        if (url.endsWith('ovpn-pipeline/main/json/servers.json')) {
          return jsonEncode({
            'servers': [
              {'name': 'JP_1.ovpn', 'ip': '219.100.37.176', 'countryCC': 'JP', 'proto': 'tcp', 'port': 443}
            ]
          });
        }
        if (url.endsWith('ovpn-pipeline/main/configs/JP_1.ovpn')) return vg;
        throw const SocketException('blocked');
      });
      expect(await pipe.refresh(), isTrue);
      expect(pipe.source, 'pipeline');
    });

    test('unchanged pool (latest.json sha) skips the big download', () async {
      final cfgs = {for (var i = 1; i <= 8; i++) i: withRemote('9.9.9.$i', 443, 'tcp')};
      var big = 0;
      Future<String> fetch(String url, {required Duration timeout}) async {
        if (url.endsWith('/pool/latest.json')) {
          return jsonEncode({
            'files': {
              'pool/servers.json': {'sha256': 'a' * 64}
            }
          });
        }
        if (url.endsWith('/pool/servers.json')) {
          big++;
          return jsonEncode({
            'servers': [
              for (final e in cfgs.entries)
                {
                  'ip': '9.9.9.${e.key}',
                  'probe_targets': [
                    {'ip': '9.9.9.${e.key}', 'port': 443}
                  ],
                  'openvpn_config_sha256': sha(e.value),
                  'config': {'path': 'pool/configs/${sha(e.value)}.json'},
                  'vpn_probe': {'status': 'verified', 'protocol': 'tcp'},
                }
            ]
          });
        }
        for (final c in cfgs.values) {
          if (url.endsWith('/pool/configs/${sha(c)}.json')) {
            return jsonEncode({'openvpn_config_base64': base64.encode(utf8.encode(c))});
          }
        }
        throw const SocketException('x');
      }

      final store = OpenVpnStore(fetch: fetch);
      expect(await store.refresh(), isTrue);
      expect(store.servers.length, 8);
      expect(big, 1);
      expect(await store.refresh(), isTrue);
      expect(big, 1, reason: 'same sha: list kept, not downloaded again');
      expect(store.servers.length, 8);
    });
  });

  group('engine', () {
    test('OpenVPN is a separate engine', () {
      expect(engineFromName('openvpn'), Engine.openvpn);
      expect(Engine.openvpn.isAether, isFalse);
      expect(Engine.openvpn.isOpenVpn, isTrue);
      expect(Engine.openvpn.usesServerLists, isFalse);
      expect(Engine.openvpn.label, 'OpenVPN');
      expect(Engine.openvpn.coreLabel, 'OpenVPN · Mihomo');
      expect(modesOf(EngineFamily.openvpn), [Engine.openvpn]);
      for (final e in Engine.values.where((e) => e.family == EngineFamily.warp)) {
        expect(e.isAether, isTrue);
      }
      expect(Engine.mihomo.isAether, isFalse);
    });

    test('strings EN + FA', () {
      for (final l in AppLang.values) {
        for (final k in ['engineHint_openvpn', 'ovpnActive', 'ovpnServers']) {
          expect(S.table(l)[k], isNotNull, reason: '$l $k');
        }
      }
    });
  });
}
