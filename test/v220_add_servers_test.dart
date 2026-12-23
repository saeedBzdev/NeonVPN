// v2.2.0 "Add servers": importers (share links, Base64, JSON/SIP008, Clash YAML, WireGuard .conf,
// Aether identity, manual form), the "My servers" store, the ping book / ping sort and the mihomo
// config produced for imported servers. Every key here is dummy test data - never a real key.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neonvpn/core/configs.dart';
import 'package:neonvpn/core/importers.dart';
import 'package:neonvpn/core/links.dart';
import 'package:neonvpn/core/my_servers.dart';
import 'package:neonvpn/core/subscription.dart';
import 'package:neonvpn/core/vpn_controller.dart';
import 'package:neonvpn/l10n/strings.dart';
import 'package:neonvpn/ui/add_servers.dart';
import 'package:neonvpn/ui/servers_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

final String kWgPriv = base64Encode(List<int>.generate(32, (i) => 0x10 + i));
final String kWgPub = base64Encode(List<int>.generate(32, (i) => 0x40 + i));
final String kWgPsk = base64Encode(List<int>.generate(32, (i) => 0x70 + i));

String _wgConf({String host = '203.0.113.7', int port = 51820}) => '''
[Interface]
PrivateKey = $kWgPriv
Address = 172.16.0.2/32, 2606:4700:110:8a36::1/128
DNS = 1.1.1.1

[Peer]
PublicKey = $kWgPub
PresharedKey = $kWgPsk
AllowedIPs = 0.0.0.0/0, ::/0
Endpoint = $host:$port
''';

Future<void> _loadFonts() async {
  Future<ByteData> f(String p) async => ByteData.sublistView(await File(p).readAsBytes());
  final vaz = FontLoader('Vazirmatn')
    ..addFont(f('assets/fonts/Vazirmatn-Regular.ttf'))
    ..addFont(f('assets/fonts/Vazirmatn-Medium.ttf'))
    ..addFont(f('assets/fonts/Vazirmatn-Bold.ttf'));
  await vaz.load();
  final root = Platform.environment['FLUTTER_ROOT'] ?? Platform.resolvedExecutable;
  final mat = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (mat.existsSync()) {
    final icons = FontLoader('MaterialIcons')..addFont(f(mat.path));
    await icons.load();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await _loadFonts();
  });

  group('share links', () {
    test('vless reality + ws, trojan, shadowsocks, hysteria2 and tuic in one text', () {
      final raw = '''
# comment line
vless://11111111-2222-3333-4444-555555555555@a.example.com:443?encryption=none&security=reality&sni=www.example.com&fp=chrome&pbk=abcdefghijklmnopqrstuvwxyz0123456789ABCDEFG&sid=ab12&type=tcp&flow=xtls-rprx-vision#DE%20Reality
trojan://p%40ss@b.example.com:8443?sni=b.example.com&type=ws&path=%2Fws&host=b.example.com#US-Trojan
ss://${base64Encode(utf8.encode('aes-256-gcm:secret'))}@c.example.com:8388#SS%20Node
hysteria2://pass@d.example.com:443?sni=d.example.com&insecure=1#HY2
tuic://11111111-2222-3333-4444-555555555555:tpass@e.example.com:443?sni=e.example.com&alpn=h3&congestion_control=bbr#TUIC
''';
      final r = parseImport(raw);
      expect(r.skipped, 0);
      expect(r.nodes.length, 5);

      final vless = r.nodes[0];
      expect(vless.proto, Proto.vless);
      expect(vless.server, 'a.example.com');
      expect(vless.port, 443);
      expect(vless.uuid, '11111111-2222-3333-4444-555555555555');
      expect(vless.security, 'reality');
      expect(vless.sni, 'www.example.com');
      expect(vless.realityPublicKey, startsWith('abcdefghijklmnopqrstuvwxyz'));
      expect(vless.realityShortId, 'ab12');
      expect(vless.flow, 'xtls-rprx-vision');
      expect(vless.name, 'DE Reality');

      final tr = r.nodes[1];
      expect(tr.proto, Proto.trojan);
      expect(tr.password, 'p@ss');
      expect(tr.network, 'ws');
      expect(tr.path, '/ws');
      expect(tr.host, 'b.example.com');
      expect(tr.security, 'tls');

      final ss = r.nodes[2];
      expect(ss.proto, Proto.shadowsocks);
      expect(ss.method, 'aes-256-gcm');
      expect(ss.password, 'secret');
      expect(ss.port, 8388);

      final hy = r.nodes[3];
      expect(hy.proto, Proto.hysteria2);
      expect(hy.password, 'pass');
      expect(hy.insecure, isTrue);

      final tuic = r.nodes[4];
      expect(tuic.proto, Proto.tuic);
      expect(tuic.uuid, '11111111-2222-3333-4444-555555555555');
      expect(tuic.password, 'tpass');
      expect(tuic.congestion, 'bbr');
    });

    test('vmess link (base64 JSON body)', () {
      final body = base64Encode(utf8.encode(jsonEncode({
        'v': '2',
        'ps': 'vm node',
        'add': 'v.example.com',
        'port': '443',
        'id': '11111111-2222-3333-4444-555555555555',
        'aid': '0',
        'scy': 'auto',
        'net': 'ws',
        'type': 'none',
        'host': 'cdn.example.com',
        'path': '/ray',
        'tls': 'tls',
        'sni': 'cdn.example.com',
      })));
      final r = parseImport('vmess://$body');
      final n = r.nodes.single;
      expect(n.proto, Proto.vmess);
      expect(n.server, 'v.example.com');
      expect(n.uuid, '11111111-2222-3333-4444-555555555555');
      expect(n.network, 'ws');
      expect(n.path, '/ray');
      expect(n.host, 'cdn.example.com');
      expect(n.security, 'tls');
      expect(n.name, 'vm node');
    });
  });

  group('base64', () {
    test('base64 body of several links', () {
      const links = [
        'trojan://pw1@one.example.com:443?sni=one.example.com#One',
        'trojan://pw2@two.example.com:443?sni=two.example.com#Two',
      ];
      final b64 = base64Encode(utf8.encode(links.join('\n')));
      final r = parseImport(b64);
      expect([for (final n in r.nodes) n.server], ['one.example.com', 'two.example.com']);
    });

    test('url-safe base64 without padding', () {
      const links = 'ss://YWVzLTI1Ni1nY206cGFzcw==@f.example.com:8388#F';
      final b64 = base64Url.encode(utf8.encode(links)).replaceAll('=', '');
      final r = parseImport(b64);
      expect(r.nodes.single.server, 'f.example.com');
    });
  });

  group('JSON', () {
    test('SIP008 (shadowsocks list)', () {
      const raw = '''
{
  "version": 1,
  "servers": [
    {"id": "1", "remarks": "SS Tokyo", "server": "jp.example.com", "server_port": 8388, "method": "chacha20-poly1305", "password": "pw1"},
    {"id": "2", "remarks": "SS Berlin", "server": "de.example.com", "server_port": 8389, "method": "aes-128-gcm", "password": "pw2"}
  ]
}''';
      final r = parseImport(raw);
      expect(r.nodes.length, 2);
      final a = r.nodes[0];
      expect(a.proto, Proto.shadowsocks);
      expect(a.server, 'jp.example.com');
      expect(a.port, 8388);
      expect(a.method, 'chacha20-ietf-poly1305');
      expect(a.password, 'pw1');
      expect(a.name, 'SS Tokyo');
      expect(r.nodes[1].name, 'SS Berlin');
    });

    test('v2rayN vmess entry', () {
      final raw = jsonEncode([
        {
          'remarks': 'v2ray vmess',
          'add': 'n.example.com',
          'port': 443,
          'id': '11111111-2222-3333-4444-555555555555',
          'aid': 0,
          'scy': 'auto',
          'net': 'ws',
          'path': '/ws',
          'host': 'n.example.com',
          'tls': 'tls',
        }
      ]);
      final n = parseImport(raw).nodes.single;
      expect(n.proto, Proto.vmess);
      expect(n.server, 'n.example.com');
      expect(n.path, '/ws');
    });

    test('not JSON / empty object -> nothing', () {
      expect(parseImport('{}').nodes, isEmpty);
      expect(parseImport('{"foo": 1}').nodes, isEmpty);
    });
  });

  group('Clash YAML', () {
    const raw = '''
proxies:
  - name: "Clash VLESS"
    type: vless
    server: c1.example.com
    port: 443
    uuid: 11111111-2222-3333-4444-555555555555
    tls: true
    servername: c1.example.com
    network: ws
    ws-opts:
      path: /vl
      headers:
        Host: c1.example.com
    reality-opts:
      public-key: abcdefghijklmnopqrstuvwxyz0123456789ABCDEFG
      short-id: "12ab"
    client-fingerprint: chrome
  - name: "Clash Trojan"
    type: trojan
    server: c2.example.com
    port: 8443
    password: tpw
    sni: c2.example.com
    skip-cert-verify: true
  - name: "Clash SS"
    type: ss
    server: c3.example.com
    port: 8388
    cipher: aes-256-gcm
    password: spw
    plugin: obfs
    plugin-opts:
      mode: http
      host: obfs.example.com
  - name: "Clash VMess"
    type: vmess
    server: c4.example.com
    port: 443
    uuid: 11111111-2222-3333-4444-555555555555
    alterId: 0
    cipher: auto
    tls: true
    network: ws
    ws-opts:
      path: /vm
  - name: "Clash HY2"
    type: hysteria2
    server: c5.example.com
    port: 443
    password: hpw
    sni: c5.example.com
  - name: "Unsupported"
    type: snell
    server: c6.example.com
    port: 1
    psk: x
proxy-groups:
  - name: PROXY
    type: select
    proxies: ["Clash VLESS"]
''';

    test('imports every supported proxy and counts the rest as skipped', () {
      final r = parseImport(raw);
      expect(r.nodes.length, 5);
      expect(r.skipped, 1);
      expect([for (final n in r.nodes) n.proto],
          [Proto.vless, Proto.trojan, Proto.shadowsocks, Proto.vmess, Proto.hysteria2]);

      final vl = r.nodes[0];
      expect(vl.server, 'c1.example.com');
      expect(vl.security, 'reality');
      expect(vl.realityShortId, '12ab');
      expect(vl.network, 'ws');
      expect(vl.path, '/vl');
      expect(vl.host, 'c1.example.com');
      expect(vl.fingerprint, 'chrome');

      final tr = r.nodes[1];
      expect(tr.password, 'tpw');
      expect(tr.insecure, isTrue);

      final ss = r.nodes[2];
      expect(ss.method, 'aes-256-gcm');
      expect(ss.password, 'spw');
      expect(ss.plugin, contains('obfs'));
    });

    test('invalid YAML -> nothing, no throw', () {
      expect(parseImport('proxies:\n  - [unclosed').nodes, isEmpty);
    });
  });

  group('WireGuard .conf', () {
    test('single interface/peer', () {
      final r = parseImport(_wgConf(), source: ImportSource.wireguard);
      final n = r.nodes.single;
      expect(n.proto, Proto.wireguard);
      expect(n.server, '203.0.113.7');
      expect(n.port, 51820);
      expect(n.privateKey, kWgPriv);
      expect(n.peerPublicKey, kWgPub);
      expect(n.preSharedKey, kWgPsk);
      expect(n.localAddresses, contains('172.16.0.2/32'));
      expect(n.localAddresses, contains('2606:4700:110:8a36::1/128'));
    });

    test('a share link pasted together with a .conf is not swallowed', () {
      final raw = '${_wgConf()}\nvless://11111111-2222-3333-4444-555555555555@a.example.com:443?security=tls&type=tcp#A';
      final r = parseImport(raw);
      expect([for (final n in r.nodes) n.proto], [Proto.wireguard, Proto.vless]);
    });

    test('Auto-detect picks a .conf without the WireGuard source hint', () {
      final r = parseImport(_wgConf(host: '198.51.100.9', port: 2408));
      expect(r.nodes.single.proto, Proto.wireguard);
      expect(r.nodes.single.port, 2408);
    });

    test('a .conf without a peer endpoint is rejected', () {
      const raw = '[Interface]\nPrivateKey = abc\nAddress = 10.0.0.2/32\n';
      expect(parseImport(raw, source: ImportSource.wireguard).nodes, isEmpty);
    });
  });

  group('Aether identity', () {
    test('aether.toml -> one WireGuard node with reserved bytes from client_id', () {
      final reserved = base64Encode([1, 2, 3]);
      final toml = '''
device_id = "d-123"
access_token = "tok"
ipv4 = "172.16.0.2"
ipv6 = "2606:4700:110:8a36::1"
wg_private_key = "$kWgPriv"
wg_peer_public_key = "$kWgPub"
client_id = "$reserved"
assigned_endpoint = "162.159.192.1:2408"
''';
      final r = parseImport(toml, source: ImportSource.aether);
      final n = r.nodes.single;
      expect(n.proto, Proto.wireguard);
      expect(n.server, '162.159.192.1');
      expect(n.port, 2408);
      expect(n.privateKey, kWgPriv);
      expect(n.peerPublicKey, kWgPub);
      expect(n.reserved, [1, 2, 3]);
      expect(n.localAddresses, contains('172.16.0.2/32'));
      expect(n.localAddresses, contains('2606:4700:110:8a36::1/128'));
    });

    test('missing keys -> error, not a server', () {
      expect(parseImport('device_id = "x"\nipv4 = "172.16.0.2"\n', source: ImportSource.aether).nodes, isEmpty);
    });

    test('Aether content is auto-detected in the Text tab too', () {
      final toml = 'wg_private_key = "$kWgPriv"\nwg_peer_public_key = "$kWgPub"\nipv4 = "172.16.0.2"\n';
      final n = parseImport(toml).nodes.single;
      expect(n.proto, Proto.wireguard);
      expect(n.port, 2408);
      expect(n.server, '162.159.192.1');
    });
  });

  group('optional name', () {
    test('single server gets exactly the given name', () {
      final r = parseImport('trojan://pw@a.example.com:443#Old', name: 'My server');
      expect(r.nodes.single.name, 'My server');
    });

    test('several servers are prefixed with the given name', () {
      final r = parseImport(
        'trojan://pw@a.example.com:443#One\ntrojan://pw@b.example.com:443#Two\ntrojan://pw@c.example.com:443',
        name: 'Sub',
      );
      expect([for (final n in r.nodes) n.name], ['Sub · One', 'Sub · Two', 'Sub 3']);
    });

    test('blank name keeps the original names', () {
      final r = parseImport('trojan://pw@a.example.com:443#Keep', name: '   ');
      expect(r.nodes.single.name, 'Keep');
    });
  });

  group('invalid input', () {
    for (final raw in ['', '   \n ', 'hello world', 'http://example.com/not-a-server', '{"version":1,"servers":[]}', 'proxies: []']) {
      test('"${raw.replaceAll('\n', r'\n')}" -> no servers', () {
        final r = parseImport(raw);
        expect(r.nodes, isEmpty);
      });
    }
  });

  group('manual configuration', () {
    ManualServer base(Proto p) => ManualServer(proto: p, server: 'm.example.com', port: '443');

    test('vless reality + ws', () {
      final n = manualToNode(ManualServer(
        proto: Proto.vless,
        name: 'Manual VLESS',
        server: 'm.example.com',
        port: '443',
        uuid: '11111111-2222-3333-4444-555555555555',
        network: 'ws',
        path: '/m',
        host: 'm.example.com',
        security: 'reality',
        sni: 'www.example.com',
        alpn: 'h2, http/1.1',
        fingerprint: 'chrome',
        flow: 'xtls-rprx-vision',
        realityPublicKey: 'abcdefghijklmnopqrstuvwxyz0123456789ABCDEFG',
        realityShortId: 'ab12',
      ))!;
      expect(n.proto, Proto.vless);
      expect(n.name, 'Manual VLESS');
      expect(n.security, 'reality');
      expect(n.network, 'ws');
      expect(n.alpn, ['h2', 'http/1.1']);
      expect(n.flow, 'xtls-rprx-vision');
    });

    test('vmess', () {
      final n = manualToNode(ManualServer(
        proto: Proto.vmess,
        server: 'm.example.com',
        port: '8443',
        uuid: '11111111-2222-3333-4444-555555555555',
        alterId: '0',
        vmessSecurity: 'auto',
        security: 'tls',
        sni: 'm.example.com',
        network: 'grpc',
        serviceName: 'svc',
      ))!;
      expect(n.proto, Proto.vmess);
      expect(n.port, 8443);
      expect(n.network, 'grpc');
      expect(n.serviceName, 'svc');
    });

    test('trojan, shadowsocks, hysteria2, tuic', () {
      expect(
        manualToNode(ManualServer(proto: Proto.trojan, server: 'm.example.com', port: '443', password: 'pw', security: 'tls', sni: 'm.example.com'))!
            .password,
        'pw',
      );
      final ss = manualToNode(ManualServer(
        proto: Proto.shadowsocks,
        server: 'm.example.com',
        port: '8388',
        method: 'aes-256-gcm',
        password: 'pw',
        plugin: 'obfs-local',
        pluginOpts: 'obfs=http;obfs-host=obfs.example.com',
      ))!;
      expect(ss.method, 'aes-256-gcm');
      expect(ss.plugin, isNotEmpty);
      final hy = manualToNode(ManualServer(
        proto: Proto.hysteria2,
        server: 'm.example.com',
        port: '443',
        password: 'pw',
        sni: 'm.example.com',
        obfs: 'salamander',
        obfsPassword: 'op',
        ports: '20000-50000',
      ))!;
      expect(hy.obfs, 'salamander');
      expect(hy.obfsPassword, 'op');
      expect(hy.ports, '20000-50000');
      final tuic = manualToNode(ManualServer(
        proto: Proto.tuic,
        server: 'm.example.com',
        port: '443',
        uuid: '11111111-2222-3333-4444-555555555555',
        password: 'pw',
        congestion: 'bbr',
        udpRelayMode: 'native',
      ))!;
      expect(tuic.congestion, 'bbr');
    });

    test('wireguard with reserved bytes', () {
      final n = manualToNode(ManualServer(
        proto: Proto.wireguard,
        server: '203.0.113.7',
        port: '2408',
        privateKey: kWgPriv,
        peerPublicKey: kWgPub,
        preSharedKey: kWgPsk,
        addresses: '172.16.0.2/32, 2606:4700:110:8a36::1/128',
        reserved: '1,2,3',
        mtu: '1280',
      ))!;
      expect(n.proto, Proto.wireguard);
      expect(n.reserved, [1, 2, 3]);
      expect(n.mtu, 1280);
    });

    test('missing or invalid fields -> null (form shows an error)', () {
      expect(manualToNode(base(Proto.vless)), isNull); // no uuid
      expect(manualToNode(ManualServer(proto: Proto.vless, server: 'm.example.com', port: '443', uuid: '  ')), isNull);
      expect(manualToNode(base(Proto.trojan)), isNull); // no password
      expect(manualToNode(ManualServer(proto: Proto.shadowsocks, server: 'm.example.com', port: '8388', password: 'pw', method: 'not-a-cipher')), isNull);
      expect(manualToNode(ManualServer(proto: Proto.hysteria2, server: '', port: '443', password: 'pw')), isNull);
      expect(
        manualToNode(ManualServer(proto: Proto.vless, server: 'm.example.com', port: '0', uuid: '11111111-2222-3333-4444-555555555555')),
        isNull,
      );
      expect(
        manualToNode(ManualServer(proto: Proto.vless, server: 'm.example.com', port: '70000', uuid: '11111111-2222-3333-4444-555555555555')),
        isNull,
      );
      expect(manualToNode(ManualServer(proto: Proto.wireguard, server: '203.0.113.7', port: '2408', privateKey: 'x', peerPublicKey: kWgPub)), isNull);
    });
  });

  group('My servers store', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Node n(String host) => Node(proto: Proto.trojan, server: host, port: 443, password: 'pw', security: 'tls', name: host);

    test('adds servers, skips invalid ones and duplicates, persists and reloads', () async {
      final store = MyServerStore();
      expect(await store.add([n('a.example.com'), n('a.example.com'), Node(proto: Proto.trojan, server: '', port: 443, password: 'pw')]), 1);
      expect(store.items.length, 1);
      expect(store.nodes.single.server, 'a.example.com');

      // a fresh store reads the same list back from SharedPreferences
      final again = MyServerStore();
      await again.load();
      expect(again.nodes.single.server, 'a.example.com');
      expect(again.items.single.id, store.items.single.id);

      // duplicates of an already stored server are ignored
      expect(await again.add([n('a.example.com')]), 0);
      expect(await again.add([n('b.example.com'), n('c.example.com')]), 2);
      expect(again.items.length, 3);
    });

    test('remove and clear', () async {
      final store = MyServerStore();
      await store.add([n('a.example.com'), n('b.example.com')]);
      final id = store.items.first.id;
      expect(await store.remove(id), isTrue);
      expect(store.items.single.node.server, 'b.example.com');
      await store.clear();
      expect(store.items, isEmpty);
      final again = MyServerStore();
      await again.load();
      expect(again.items, isEmpty);
    });

    test('corrupted preferences are treated as an empty list', () async {
      SharedPreferences.setMockInitialValues({MyServerStore.kPref: '{not json'});
      final store = MyServerStore();
      await store.load();
      expect(store.items, isEmpty);
    });
  });

  group('ping book and ping sort', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Node n(String host) => Node(proto: Proto.trojan, server: host, port: 443, password: 'pw', security: 'tls', name: host);

    test('sort: fastest first, failed and never-tested last (original order kept)', () async {
      final a = n('a.example.com');
      final b = n('b.example.com');
      final c = n('c.example.com');
      final d = n('d.example.com');
      final e = n('e.example.com');
      final pings = PingBook();
      await pings.putAll({a.key: 420, b.key: 80, c.key: null, d.key: 150});
      final sorted = sortByPing([a, b, c, d, e], node: (x) => x, pings: pings);
      expect([for (final x in sorted) x.server], ['b.example.com', 'd.example.com', 'a.example.com', 'c.example.com', 'e.example.com']);
    });

    test('sort by name is A→Z', () {
      final a = n('zeta.example.com');
      final b = n('alpha.example.com');
      final sorted = sortByPing([a, b], node: (x) => x, pings: PingBook(), sort: ServerSort.name);
      expect([for (final x in sorted) x.name], ['alpha.example.com', 'zeta.example.com']);
    });

    test('putAll stores ms + time, a null result means tested-and-failed, and it persists', () async {
      final a = n('a.example.com');
      final b = n('b.example.com');
      final book = PingBook();
      await book.putAll({a.key: 123, b.key: null}, now: DateTime.fromMillisecondsSinceEpoch(1000));
      expect(book.ms(a.key), 123);
      expect(book.has(a.key), isTrue);
      expect(book.has(b.key), isTrue);
      expect(book.ms(b.key), isNull);
      expect(book.at(a.key), 1000);

      final again = PingBook();
      await again.load();
      expect(again.ms(a.key), 123);
      expect(again.has(b.key), isTrue);
      expect(again.ms(b.key), isNull);

      // a later test updates the value; forget removes it
      await again.putAll({b.key: 90}, now: DateTime.fromMillisecondsSinceEpoch(2000));
      expect(again.ms(b.key), 90);
      expect(again.at(b.key), 2000);
    });
  });

  group('Add servers sheet (widget)', () {
    VpnController makeVpn(WidgetTester t) {
      t.view.physicalSize = const Size(1170, 2532);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      const ch = MethodChannel('neonvpn/vpn');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async => true);
      final vpn = VpnController(channel: ch, stores: [for (var m = 0; m < kMethodCount; m++) SubscriptionStore(m, 'http://127.0.0.1:1/x')]);
      addTearDown(vpn.dispose);
      return vpn;
    }

    Future<void> pumpApp(WidgetTester t, Widget home) async {
      await t.pumpWidget(Strings(s: const S(AppLang.en), child: MaterialApp(theme: ThemeData(fontFamily: 'Vazirmatn'), home: Scaffold(body: home))));
      await t.pump(const Duration(milliseconds: 100));
    }

    setUp(() => SharedPreferences.setMockInitialValues({'lang': 'en'}));

    testWidgets('tabs, quick actions and the supported-formats hint are all there', (t) async {
      final vpn = makeVpn(t);
      await pumpApp(t, AddServersSheet(vpn: vpn));
      for (final k in ['add-servers-sheet', 'addtab-0', 'addtab-1', 'addtab-2', 'addtab-3', 'add-manually', 'add-scan-qr', 'add-qr-image',
        'add-wg-conf', 'add-name-field', 'add-import-btn', 'add-url-paste']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      for (final label in ['URL', 'Text', 'File', 'Aether', 'Add manually', 'Scan QR code', 'QR from image', 'Import WireGuard .conf']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.textContaining('SIP008'), findsOneWidget);
      expect(find.textContaining('Clash YAML'), findsOneWidget);
      await t.tap(find.byKey(const Key('addtab-1')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('add-text-field')), findsOneWidget);
      await t.tap(find.byKey(const Key('addtab-3')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('add-aether-field')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('invalid text shows an error and adds nothing', (t) async {
      final vpn = makeVpn(t);
      await pumpApp(t, AddServersSheet(vpn: vpn));
      await t.tap(find.byKey(const Key('addtab-1')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('add-text-field')), 'just some words');
      await t.tap(find.byKey(const Key('add-import-btn')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('add-error')), findsOneWidget);
      expect(vpn.my.items, isEmpty);
      expect(find.byType(AddServersSheet), findsOneWidget); // stays open for another try
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('valid text adds both servers with the optional name and shows the snackbar', (t) async {
      final vpn = makeVpn(t);
      await pumpApp(
        t,
        Builder(
          builder: (c) => TextButton(
            key: const Key('open-add'),
            onPressed: () => showAddServersSheet(c, vpn),
            child: const Text('open'),
          ),
        ),
      );
      await t.tap(find.byKey(const Key('open-add')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('addtab-1')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const Key('add-text-field')),
        'trojan://pw@one.example.com:443#One\ntrojan://pw@two.example.com:443#Two',
      );
      await t.enterText(find.byKey(const Key('add-name-field')), 'Bundle');
      await t.tap(find.byKey(const Key('add-import-btn')));
      await t.pumpAndSettle();
      expect(find.byType(AddServersSheet), findsNothing);
      expect(vpn.my.items.length, 2);
      expect([for (final m in vpn.my.items) m.node.name], ['Bundle · One', 'Bundle · Two']);
      expect(find.text('2 server(s) added'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('Servers sheet (widget)', () {
    setUp(() => SharedPreferences.setMockInitialValues({'lang': 'en'}));

    testWidgets('lists my servers ping-sorted, failed last, delete removes, sort by name re-orders', (t) async {
      t.view.physicalSize = const Size(1170, 2532);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      const ch = MethodChannel('neonvpn/vpn');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async => true);
      final vpn = VpnController(channel: ch, stores: [for (var m = 0; m < kMethodCount; m++) SubscriptionStore(m, 'http://127.0.0.1:1/x')]);
      addTearDown(vpn.dispose);
      final slow = Node(proto: Proto.trojan, server: 'slow.example.com', port: 443, password: 'pw', security: 'tls', name: 'Slow');
      final fast = Node(proto: Proto.trojan, server: 'fast.example.com', port: 443, password: 'pw', security: 'tls', name: 'Fast');
      final dead = Node(proto: Proto.trojan, server: 'dead.example.com', port: 443, password: 'pw', security: 'tls', name: 'Dead');
      await vpn.my.add([slow, fast, dead]);
      await vpn.pings.putAll({slow.key: 410, fast.key: 60, dead.key: null});

      await t.pumpWidget(Strings(
        s: const S(AppLang.en),
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'Vazirmatn'),
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(key: const Key('open-servers'), onPressed: () => showServersSheet(c, vpn), child: const Text('open')),
            ),
          ),
        ),
      ));
      await t.tap(find.byKey(const Key('open-servers')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('servers-sheet')), findsOneWidget);
      expect(find.text('Add servers'), findsOneWidget);
      expect(find.text('Ping (low → high)'), findsOneWidget);

      // order: Fast (60 ms), Slow (410 ms), Dead (failed)
      final yFast = t.getTopLeft(find.text('Fast')).dy;
      final ySlow = t.getTopLeft(find.text('Slow')).dy;
      final yDead = t.getTopLeft(find.text('Dead')).dy;
      expect(yFast < ySlow && ySlow < yDead, isTrue);
      expect(find.text('60 ms'), findsOneWidget);
      expect(find.text('410 ms'), findsOneWidget);
      expect(find.text('Failed'), findsOneWidget);

      // v2.2.1: Test ping works without a connection: no "Connect first" gate any more.
      vpn.hostResolver = (h) async => const [];
      await t.tap(find.byKey(const Key('test-ping')));
      await t.pump(const Duration(milliseconds: 50));
      for (var i = 0; i < 60 && vpn.pingTesting; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(vpn.pingTesting, isFalse);
      expect(find.textContaining('Connect first'), findsNothing);
      // the three domains did not resolve, so every probe failed and all rows sort as failed
      expect(vpn.pings.ms(fast.key), isNull);
      await t.pump(const Duration(milliseconds: 50));
      // restore the earlier latencies so the ordering assertions below stay meaningful
      await vpn.pings.putAll({slow.key: 410, fast.key: 60, dead.key: null});
      await t.pump();

      // sort by name: Dead, Fast, Slow
      await t.tap(find.byKey(const Key('sort-name')));
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.text('Dead')).dy < t.getTopLeft(find.text('Fast')).dy, isTrue);
      expect(vpn.serverSort, ServerSort.name);

      // delete "Fast"
      final del = find.byKey(const Key('server-delete'));
      expect(del, findsNWidgets(3));
      await t.tap(del.at(1)); // second row in name order = Fast
      await t.pumpAndSettle();
      expect([for (final m in vpn.my.items) m.node.name]..sort(), ['Dead', 'Slow']);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('mihomo config', () {
    test('an imported WireGuard node and a share-link node both produce valid proxy entries', () {
      final wg = parseImport(_wgConf(), source: ImportSource.wireguard).nodes.single;
      final vl = parseImport(
        'vless://11111111-2222-3333-4444-555555555555@a.example.com:443?encryption=none&security=tls&type=ws&sni=a.example.com&path=%2Fws#VLESS',
      ).nodes.single;
      final yaml = buildConfig([wg, vl], secret: 'test-secret');
      expect(yaml, contains('"type": "wireguard"'));
      expect(yaml, contains('203.0.113.7'));
      expect(yaml, contains('"type": "vless"'));
      expect(yaml, contains('a.example.com'));
      expect(nodesForCore([wg, vl]).length, 2);

      final p = mihomoProxy(wg, 'n0')!;
      expect(p['type'], 'wireguard');
      expect(p['ip'], '172.16.0.2');
      expect(p['ipv6'], '2606:4700:110:8a36::1');
      expect(p['private-key'], kWgPriv);
      expect(p['public-key'], kWgPub);
      expect(p['pre-shared-key'], kWgPsk);
      expect(p['reserved'], isNull); // the .conf had no Reserved line
      expect(p['mtu'], 1280);

      final warp = manualToNode(ManualServer(
        proto: Proto.wireguard,
        server: '162.159.192.1',
        port: '2408',
        privateKey: kWgPriv,
        peerPublicKey: kWgPub,
        addresses: '172.16.0.2/32',
        reserved: '1, 2, 3',
      ))!;
      final wp = mihomoProxy(warp, 'n1')!;
      expect(wp['reserved'], [1, 2, 3]);
      expect(wp['ip'], '172.16.0.2');
      expect(wp.containsKey('pre-shared-key'), isFalse);
    });
  });
}
