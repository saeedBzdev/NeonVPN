// mihomo (YAML) config generator. Mihomo is the only core since v2.3.1+10.
//
// Local surface used by the Android side:
//   * mixed (SOCKS5 + HTTP) inbound on 127.0.0.1:[kMixedPort]  -> tun2socks + in-app IP lookup
//   * Clash API on 127.0.0.1:[kApiPort] with a per-session secret -> delay tests / node switching
//   * proxies named "n0".."nN", a url-test group "auto" over all of them and a
//     selector "proxy" = [auto, n0..nN] that everything is routed through (default: auto).
//   * DNS from the phone (UDP/TCP :53 into the tunnel) is answered by the core over TCP DNS
//     through the proxy (A records only), private ranges go direct.
import 'dart:convert';
import 'dart:math';

import 'links.dart';

const int kMixedPort = 10808;
const int kApiPort = 19090;

/// Local inbound ports of the current session. Chosen as random free high ports (49152-65535) at
/// config-generation time ([pick]) and written into the config; the fallbacks above are only used
/// before the first pick / when the ports file is missing (fail-open, same behaviour as before).
class LocalPorts {
  static int mixed = kMixedPort;
  static int api = kApiPort;

  /// Picks random high ports for a new session. [apiForced] keeps a caller-provided port (tests).
  static void pick({int? apiForced}) {
    final r = Random.secure();
    const low = 49152, span = 65536 - 49152;
    mixed = low + r.nextInt(span);
    api = apiForced ?? low + r.nextInt(span);
  }
}

const String kTestUrl = 'https://www.gstatic.com/generate_204';

String nodeTag(int i) => 'n$i';

const Set<String> _knownFingerprints = {
  'chrome', 'firefox', 'edge', 'safari', '360', 'qq', 'ios', 'android', 'random', 'randomized',
};

/// uTLS fingerprint for mihomo: unknown values from panels (e.g. `fp=unsafe`) are dropped;
/// Xray-style names are mapped; Reality always needs one, so it falls back to chrome.
/// `randomized` -> mihomo's `random`. '' = no uTLS.
String coreFingerprint(Node n) {
  var fp = n.fingerprint.trim().toLowerCase();
  // Xray-style names ("hellochrome_120", "HelloFirefox_Auto") -> the plain browser name
  final hello = RegExp(r'^hello([a-z0-9]+)').firstMatch(fp);
  if (hello != null) fp = hello.group(1)!;
  if (!_knownFingerprints.contains(fp)) fp = '';
  if (fp.isEmpty && n.security == 'reality') fp = 'chrome';
  if (fp == 'randomized') fp = 'random';
  return fp;
}

/// The nodes of a server list that mihomo can run (order kept).
/// Nodes whose proxy cannot be built are dropped here (never inside the
/// config), so one odd entry can not break the whole config or shift the n<i> tags.
List<Node> nodesForCore(List<Node> nodes) => [for (final n in nodes) if (_buildable(n)) n];

/// Most servers a connect attempt starts the core with and delay-tests (in parallel). Big public
/// lists (hundreds of links) are never tested in full.
const int kMaxCandidates = 64;

/// Same backend: one entry per server/port/SNI/Host/protocol (lists often repeat a server with
/// cosmetic variants - other names, client-side tweaks the cores ignore).
String _backendKey(Node n) =>
    '${n.proto.name}|${n.server.toLowerCase()}|${n.port}|${n.sni.toLowerCase()}|${n.host.toLowerCase()}|${n.path}|${n.uuid}|${n.password}';

/// Connect candidates: buildable nodes, de-duplicated per backend, protocols
/// interleaved round-robin (so a list that starts with 100 links of one kind still yields a mix),
/// each protocol's order lightly shuffled with [rng] (so repeated connects do not always pick the
/// same dead servers at the top), capped at [max]. Tag nX == result[X].
List<Node> pickCandidates(List<Node> nodes, {int max = kMaxCandidates, Random? rng}) {
  final seen = <String>{};
  final byProto = <Proto, List<Node>>{};
  for (final n in nodesForCore(nodes)) {
    if (seen.add(_backendKey(n))) (byProto[n.proto] ??= []).add(n);
  }
  if (rng != null) {
    for (final l in byProto.values) {
      l.shuffle(rng);
    }
  }
  final queues = byProto.values.toList();
  final out = <Node>[];
  for (var i = 0; out.length < max; i++) {
    var any = false;
    for (final q in queues) {
      if (i < q.length) {
        any = true;
        out.add(q[i]);
        if (out.length >= max) break;
      }
    }
    if (!any) break;
  }
  return out;
}

/// Server host names of [nodes] that a core would have to resolve (IP literals left out).
Set<String> serverDomains(List<Node> nodes) => {
      for (final n in nodes)
        if (!_isIpLiteral(n.server)) n.server.toLowerCase(),
    };

bool _isIpLiteral(String h) =>
    RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(h) || h.contains(':') || h.startsWith('[');

bool _buildable(Node n) {
  try {
    return mihomoProxy(n, 'x') != null;
  } catch (_) {
    return false;
  }
}

// ------------------------------------------------------------------ mihomo

Map<String, dynamic>? mihomoProxy(Node n, String name) {
  final p = <String, dynamic>{'name': name, 'server': n.server, 'port': n.port, 'udp': true};
  switch (n.proto) {
    case Proto.wireguard:
      p['type'] = 'wireguard';
      final v4 = n.localAddresses.where((a) => !a.contains(':')).map((a) => a.split('/').first);
      final v6 = n.localAddresses.where((a) => a.contains(':')).map((a) => a.split('/').first);
      p['ip'] = v4.isNotEmpty ? v4.first : '172.16.0.2';
      if (v6.isNotEmpty) p['ipv6'] = v6.first;
      p['private-key'] = n.privateKey;
      p['public-key'] = n.peerPublicKey;
      if (n.preSharedKey.isNotEmpty) p['pre-shared-key'] = n.preSharedKey;
      if (n.reserved.length == 3) p['reserved'] = n.reserved;
      p['mtu'] = n.mtu > 0 ? n.mtu : 1280;
      p['persistent-keepalive'] = 25;
      return p;
    case Proto.tuic:
      p['type'] = 'tuic';
      p['uuid'] = n.uuid;
      p['password'] = n.password;
      p['congestion-controller'] = n.congestion.isEmpty ? 'bbr' : n.congestion;
      p['udp-relay-mode'] = n.udpRelayMode.isEmpty ? 'native' : n.udpRelayMode;
      p['alpn'] = n.alpn.isNotEmpty ? n.alpn : ['h3'];
      p['sni'] = n.sni.isNotEmpty ? n.sni : n.server;
      if (n.insecure) p['skip-cert-verify'] = true;
      return p;
    case Proto.shadowsocks:
      p['type'] = 'ss';
      p['cipher'] = n.method == 'plain' ? 'none' : n.method;
      p['password'] = n.password;
      if (n.plugin == 'obfs-local') {
        final o = _pluginOpts(n.pluginOpts);
        p['plugin'] = 'obfs';
        p['plugin-opts'] = {'mode': o['obfs'] ?? 'http', if (o['obfs-host'] != null) 'host': o['obfs-host']};
      } else if (n.plugin == 'v2ray-plugin') {
        final o = _pluginOpts(n.pluginOpts);
        p['plugin'] = 'v2ray-plugin';
        p['plugin-opts'] = {
          'mode': o['mode'] ?? 'websocket',
          if (o.containsKey('tls')) 'tls': true,
          if (o['host'] != null) 'host': o['host'],
          if (o['path'] != null) 'path': o['path'],
        };
      }
      return p;
    case Proto.hysteria2:
      p['type'] = 'hysteria2';
      p['password'] = n.password;
      if (n.ports.isNotEmpty) p['ports'] = n.ports;
      if (n.obfs == 'salamander') {
        p['obfs'] = 'salamander';
        p['obfs-password'] = n.obfsPassword;
      }
      p['sni'] = n.sni.isNotEmpty ? n.sni : n.server;
      if (n.insecure) p['skip-cert-verify'] = true;
      p['alpn'] = n.alpn.isNotEmpty ? n.alpn : ['h3'];
      return p;
    case Proto.vless:
      p['type'] = 'vless';
      p['uuid'] = n.uuid;
      if (n.flow.isNotEmpty) p['flow'] = n.flow;
      p['packet-encoding'] = 'xudp';
      break;
    case Proto.vmess:
      p['type'] = 'vmess';
      p['uuid'] = n.uuid;
      p['alterId'] = n.alterId;
      p['cipher'] = n.vmessSecurity;
      p['packet-encoding'] = 'xudp';
      break;
    case Proto.trojan:
      p['type'] = 'trojan';
      p['password'] = n.password;
      break;
  }
  final sniName = n.sni.isNotEmpty ? n.sni : (n.host.isNotEmpty ? n.host : '');
  if (n.proto == Proto.trojan) {
    if (sniName.isNotEmpty) p['sni'] = sniName;
  } else {
    p['tls'] = n.tls;
    if (n.tls && sniName.isNotEmpty) p['servername'] = sniName;
  }
  if (n.tls) {
    if (n.insecure && n.security != 'reality') p['skip-cert-verify'] = true;
    if (n.alpn.isNotEmpty) p['alpn'] = n.alpn;
    final fp = coreFingerprint(n);
    if (fp.isNotEmpty) p['client-fingerprint'] = fp;
    if (n.security == 'reality') {
      p['reality-opts'] = {
        'public-key': n.realityPublicKey,
        if (n.realityShortId.isNotEmpty) 'short-id': n.realityShortId,
      };
    }
  }
  switch (n.network) {
    case 'ws':
      p['network'] = 'ws';
      p['ws-opts'] = {
        'path': n.path.isEmpty ? '/' : n.path,
        if (n.host.isNotEmpty) 'headers': {'Host': n.host},
        if (n.earlyData > 0) 'max-early-data': n.earlyData,
        if (n.earlyData > 0) 'early-data-header-name': n.earlyDataHeader,
      };
      break;
    case 'httpupgrade':
      p['network'] = 'ws';
      p['ws-opts'] = {
        'path': n.path.isEmpty ? '/' : n.path,
        if (n.host.isNotEmpty) 'headers': {'Host': n.host},
        'v2ray-http-upgrade': true,
      };
      break;
    case 'grpc':
      p['network'] = 'grpc';
      p['grpc-opts'] = {'grpc-service-name': n.serviceName};
      break;
    case 'xhttp':
      p['network'] = 'xhttp';
      p['xhttp-opts'] = {
        'path': n.path.isEmpty ? '/' : n.path,
        if (n.host.isNotEmpty) 'host': n.host,
        if (n.xhttpMode.isNotEmpty) 'mode': n.xhttpMode,
      };
      break;
    case 'http':
      p['network'] = 'h2';
      p['h2-opts'] = {
        if (n.host.isNotEmpty) 'host': n.host.split(',').map((e) => e.trim()).toList(),
        'path': n.path.isEmpty ? '/' : n.path,
      };
      break;
    default:
      p['network'] = 'tcp';
  }
  return p;
}

Map<String, String> _pluginOpts(String s) {
  final m = <String, String>{};
  for (final kv in s.split(';')) {
    if (kv.isEmpty) continue;
    final i = kv.indexOf('=');
    if (i < 0) {
      m[kv] = '';
    } else {
      m[kv.substring(0, i)] = kv.substring(i + 1);
    }
  }
  return m;
}

///
/// [hosts]: server domains pre-resolved by the app over DoH; mihomo's `hosts` table is consulted
/// before its proxy-server nameservers, so a poisoned system DNS can not redirect the servers.
String buildMihomo(List<Node> nodes,
    {required String secret,
    String logLevel = 'warning',
    Map<String, List<String>> hosts = const {},
    List<String> prependRules = const []}) {
  final pre = {
    for (final e in hosts.entries)
      if (e.value.isNotEmpty) e.key.toLowerCase(): e.value.length == 1 ? e.value.first : e.value,
  };
  final proxies = <Map<String, dynamic>>[];
  final names = <String>[];
  for (var i = 0; i < nodes.length; i++) {
    final p = mihomoProxy(nodes[i], nodeTag(i));
    if (p != null) {
      proxies.add(p);
      names.add(nodeTag(i));
    }
  }
  final cfg = <String, dynamic>{
    'mixed-port': LocalPorts.mixed,
    'allow-lan': false,
    'bind-address': '127.0.0.1',
    'mode': 'rule',
    'log-level': logLevel,
    'ipv6': false,
    'unified-delay': true,
    'tcp-concurrent': true,
    'external-controller': '127.0.0.1:${LocalPorts.api}',
    'secret': secret,
    'geo-auto-update': false,
    'profile': {'store-selected': false, 'store-fake-ip': false},
    if (pre.isNotEmpty) 'hosts': pre,
    'dns': {
      'enable': true,
      'use-hosts': true,
      'use-system-hosts': false,
      'ipv6': false,
      'enhanced-mode': 'normal',
      'nameserver': ['tcp://1.1.1.1#proxy', 'tcp://8.8.8.8#proxy'],
      'proxy-server-nameserver': ['system'],
      'direct-nameserver': ['system'],
    },
    'proxies': [
      ...proxies,
      {'name': 'dns-out', 'type': 'dns'},
    ],
    'proxy-groups': [
      {
        'name': 'proxy',
        'type': 'select',
        'proxies': ['auto', ...names],
      },
      {
        'name': 'auto',
        'type': 'url-test',
        'proxies': names,
        'url': kTestUrl,
        'interval': 60,
        'tolerance': 80,
        'timeout': 5000,
        'lazy': false,
      },
    ],
    'rules': [
      ...prependRules,
      'DST-PORT,53,dns-out',
      'IP-CIDR,127.0.0.0/8,DIRECT,no-resolve',
      'IP-CIDR,10.0.0.0/8,DIRECT,no-resolve',
      'IP-CIDR,172.16.0.0/12,DIRECT,no-resolve',
      'IP-CIDR,192.168.0.0/16,DIRECT,no-resolve',
      'IP-CIDR,169.254.0.0/16,DIRECT,no-resolve',
      'MATCH,proxy',
    ],
  };
  return toYaml(cfg);
}

/// Minimal YAML emitter (block style). Every string scalar is emitted JSON-quoted, which is
/// valid YAML and immune to special characters in passwords / names.
String toYaml(Object? v, [int indent = 0]) {
  final b = StringBuffer();
  _yaml(b, v, indent);
  return b.toString();
}

String _scalar(Object? v) {
  if (v == null) return 'null';
  if (v is bool || v is num) return '$v';
  return jsonEncode(v.toString());
}

void _yaml(StringBuffer b, Object? v, int ind) {
  final pad = ' ' * ind;
  if (v is Map) {
    if (v.isEmpty) {
      b.writeln('$pad{}');
      return;
    }
    for (final e in v.entries) {
      final k = jsonEncode(e.key.toString());
      final val = e.value;
      if (val is Map && val.isNotEmpty) {
        b.writeln('$pad$k:');
        _yaml(b, val, ind + 2);
      } else if (val is List && val.isNotEmpty) {
        b.writeln('$pad$k:');
        _yaml(b, val, ind + 2);
      } else if (val is Map || val is List) {
        b.writeln('$pad$k: ${val is Map ? '{}' : '[]'}');
      } else {
        b.writeln('$pad$k: ${_scalar(val)}');
      }
    }
  } else if (v is List) {
    for (final item in v) {
      if (item is Map && item.isNotEmpty) {
        // first key on the dash line, rest indented
        final sub = StringBuffer();
        _yaml(sub, item, ind + 2);
        final s = sub.toString();
        b.write('$pad- ${s.substring(ind + 2)}');
      } else if (item is List && item.isNotEmpty) {
        b.writeln('$pad-');
        _yaml(b, item, ind + 2);
      } else {
        b.writeln('$pad- ${_scalar(item)}');
      }
    }
  } else {
    b.writeln('$pad${_scalar(v)}');
  }
}

/// [nodes] must already be filtered with [nodesForCore] so that tag nX == nodes[X].
String buildConfig(List<Node> nodes,
        {required String secret,
        Map<String, List<String>> hosts = const {},
        List<String> prependRules = const []}) =>
    buildMihomo(nodes, secret: secret, hosts: hosts, prependRules: prependRules);
