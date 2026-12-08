import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:neonvpn/core/configs.dart';
import 'package:neonvpn/core/links.dart';
import 'package:neonvpn/core/net.dart';
import 'package:neonvpn/core/vpn_controller.dart';

const sampleSub = '''
vless://632a4f96-e02f-4f9f-a995-8a5f1ffffd04@63.189.192.83:443?encryption=none&type=tcp&flow=xtls-rprx-vision#%F0%9F%87%A9%F0%9F%87%AA%20Germany
hysteria2://6e0e018e8a694191159c1cba0715b2f4ea0bbde8f40cb0773c91c97aca466674@104.105.78.22:31443?#%F0%9F%87%AE%F0%9F%87%B9%20Italy
hysteria2://af828bc85b7b76679275f01882816a8cf1055e5c12d17e74382efe2e0c1f331c@172.234.104.206:31443?#Sweden
ss://MjAyMi1ibGFrZTMtY2hhY2hhMjAtcG9seTEzMDU6Q2cyRHc0T2hkQlpocWJlTzlaVEEzZy9Hay9BdnNyWVpHaEFKZUduUUl4ND0@35.178.211.183:443#Germany%20SS
ss://MjAyMi1ibGFrZTMtY2hhY2hhMjAtcG9seTEzMDU6Q2cyRHc0T2hkQlpocWJlTzlaVEEzZy9Hay9BdnNyWVpHaEFKZUduUUl4ND0@35.178.211.183:443#dup
''';

void main() {
  group('subscription', () {
    test('plain list: 4 unique nodes, duplicate dropped', () {
      final nodes = parseSubscription(sampleSub);
      expect(nodes.map((e) => e.proto), [Proto.vless, Proto.hysteria2, Proto.hysteria2, Proto.shadowsocks]);
      expect(nodes.first.name, '🇩🇪 Germany');
    });
    test('base64-encoded list', () {
      final nodes = parseSubscription(base64.encode(utf8.encode(sampleSub)));
      expect(nodes, hasLength(4));
    });
    test('garbage lines ignored', () {
      expect(parseSubscription('hello\nfoo://bar\nvless://broken'), isEmpty);
    });
  });

  group('ss', () {
    test('SS-2022 base64 userinfo', () {
      final n = parseLink(sampleSub.split('\n')[3])!;
      expect(n.method, '2022-blake3-chacha20-poly1305');
      expect(n.password, 'Cg2Dw4OhdBZhqbeO9ZTA3g/Gk/AvsrYZGhAJeGnQIx4=');
      expect(n.server, '35.178.211.183');
      expect(n.port, 443);
    });
    test('SS-2022 plain userinfo with url-encoded key', () {
      final n = parseLink('ss://2022-blake3-aes-128-gcm:YctPZ6U7xPPcU%2Bgp3u%2B0tx%3D%3D@1.2.3.4:8388#x')!;
      expect(n.method, '2022-blake3-aes-128-gcm');
      expect(n.password, 'YctPZ6U7xPPcU+gp3u+0tx==');
    });
    test('legacy fully-encoded form', () {
      final enc = base64.encode(utf8.encode('aes-256-gcm:pa:ss@example.com:8443'));
      final n = parseLink('ss://$enc#legacy')!;
      expect(n.method, 'aes-256-gcm');
      expect(n.password, 'pa:ss');
      expect(n.server, 'example.com');
      expect(n.port, 8443);
    });
    test('obfs plugin', () {
      final n = parseLink('ss://YWVzLTEyOC1nY206dGVzdA@1.1.1.1:80/?plugin=obfs-local%3Bobfs%3Dhttp%3Bobfs-host%3Dbing.com#p')!;
      expect(n.plugin, 'obfs-local');
      final m = mihomoProxy(n, 'n0')!;
      expect(m['plugin'], 'obfs');
      expect(m['plugin-opts'], {'mode': 'http', 'host': 'bing.com'});
    });
    test('unknown cipher rejected', () {
      expect(parseLink('ss://${base64.encode(utf8.encode('foo-cipher:x'))}@1.1.1.1:1'), isNull);
    });
  });

  group('hysteria2', () {
    test('bare IP without sni -> insecure, h3', () {
      final n = parseLink(sampleSub.split('\n')[1])!;
      expect(n.password, startsWith('6e0e018e'));
      expect(n.port, 31443);
      expect(n.insecure, isTrue);
      final o = mihomoProxy(n, 'n0')!;
      expect(o['type'], 'hysteria2');
      expect(o['sni'], '104.105.78.22');
      expect(o['skip-cert-verify'], isTrue);
      expect(o['alpn'], ['h3']);
    });
    test('hy2 alias, sni, obfs, port hopping', () {
      final n = parseLink('hy2://user:pw@ex.com:443,20000-30000/?sni=a.com&obfs=salamander&obfs-password=ob#h')!;
      expect(n.password, 'user:pw');
      expect(n.sni, 'a.com');
      expect(n.insecure, isFalse);
      expect(n.ports, '443,20000-30000');
      final m = mihomoProxy(n, 'n0')!;
      expect(m['ports'], '443,20000-30000');
      expect(m['obfs-password'], 'ob');
      expect(m.containsKey('skip-cert-verify'), isFalse);
    });
  });

  group('vless / trojan / vmess', () {
    test('reality + vision', () {
      final n = parseLink(
          'vless://uuid-1@1.2.3.4:443?security=reality&sni=www.amazon.com&fp=chrome&pbk=PUBKEY&sid=ab12&type=tcp&flow=xtls-rprx-vision#r')!;
      final m = mihomoProxy(n, 'n0')!;
      expect(m['flow'], 'xtls-rprx-vision');
      expect(m['tls'], isTrue);
      expect(m['servername'], 'www.amazon.com');
      expect(m['reality-opts'], {'public-key': 'PUBKEY', 'short-id': 'ab12'});
      expect(m['client-fingerprint'], 'chrome');
    });
    test('ws + tls + early data', () {
      final n = parseLink('vless://u@h.com:443?security=tls&type=ws&host=cdn.com&path=%2Fws%3Fed%3D2048&sni=cdn.com#w')!;
      expect(n.path, '/ws');
      final m = mihomoProxy(n, 'n0')!;
      expect(m.containsKey('flow'), isFalse);
      expect(m['network'], 'ws');
      expect((m['ws-opts'] as Map)['path'], '/ws');
      expect((m['ws-opts'] as Map)['headers'], {'Host': 'cdn.com'});
      expect((m['ws-opts'] as Map)['max-early-data'], 2048);
    });
    test('grpc', () {
      final n = parseLink('vless://u@h.com:443?security=tls&type=grpc&serviceName=gun&sni=h.com#g')!;
      expect(mihomoProxy(n, 'n0')!['grpc-opts'], {'grpc-service-name': 'gun'});
    });
    test('kcp unsupported -> skipped (xhttp is parsed since 2.3.0, mihomo only)', () {
      expect(parseLink('vless://u@h.com:443?security=tls&type=xhttp#x')!.network, 'xhttp');
      expect(parseLink('vless://u@h.com:443?type=kcp#x'), isNull);
    });
    test('trojan defaults to tls, allowInsecure', () {
      final n = parseLink('trojan://p%40ss@t.com:443?allowInsecure=1#t')!;
      expect(n.password, 'p@ss');
      final m = mihomoProxy(n, 'n0')!;
      expect(m['type'], 'trojan');
      expect(m['skip-cert-verify'], isTrue);
      expect(m.containsKey('tls'), isFalse);
    });
    test('vmess json', () {
      final j = {
        'v': '2', 'ps': 'vm', 'add': 'v.com', 'port': '8443', 'id': 'uuid-v', 'aid': '0', 'scy': 'auto',
        'net': 'ws', 'host': 'v.com', 'path': '/p', 'tls': 'tls', 'sni': 'v.com',
      };
      final n = parseLink('vmess://${base64.encode(utf8.encode(jsonEncode(j)))}')!;
      expect(n.proto, Proto.vmess);
      expect(n.port, 8443);
      final m = mihomoProxy(n, 'n0')!;
      expect(m['type'], 'vmess');
      expect((m['ws-opts'] as Map)['path'], '/p');
      expect(m['cipher'], 'auto');
      expect(m['alterId'], 0);
      expect(m['tls'], isTrue);
    });
  });

  group('configs', () {
    final nodes = parseSubscription(sampleSub);
    test('mihomo: selector/url-test/mixed port/clash api', () {
      final y = buildMihomo(nodes, secret: 's');
      expect(y, contains('"external-controller": "127.0.0.1:$kApiPort"'));
      expect(y, contains('"mixed-port": $kMixedPort'));
      expect(y, contains('"proxies":\n      - "auto"\n      - "n0"\n      - "n1"\n      - "n2"\n      - "n3"\n'));
      expect(y, isNot(contains('sing')));
    });
    test('mihomo yaml shape', () {
      final y = buildMihomo(nodes, secret: 'sec"ret');
      expect(y, contains('"mixed-port": 10808'));
      expect(y, contains('"secret": "sec\\"ret"'));
      expect(y, contains('  - "name": "n3"\n'));
      expect(y, contains('"cipher": "2022-blake3-chacha20-poly1305"'));
      expect(y, contains('- "MATCH,proxy"'));
      expect(y, contains('"type": "url-test"'));
    });
    test('yaml emitter nests lists of maps', () {
      expect(toYaml({'a': [{'b': 1, 'c': {'d': 'x'}}], 'e': []}),
          '"a":\n  - "b": 1\n    "c":\n      "d": "x"\n"e": []\n');
    });
  });

  test('rankByDelay', () {
    expect(rankByDelay({'n0': null, 'n1': 300, 'n2': 120, 'n3': 0}), ['n2', 'n1']);
  });
  test('flag emoji', () {
    expect(flagEmoji('de'), '🇩🇪');
    expect(flagEmoji(''), '🌐');
  });
}
