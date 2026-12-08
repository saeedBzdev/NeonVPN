// sing-box (JSON) and mihomo (YAML) config generators.
//
// Both configs expose the same local surface, so the Android side does not care which core runs:
//   * mixed (SOCKS5 + HTTP) inbound on 127.0.0.1:[kMixedPort]  -> tun2socks + in-app IP lookup
//   * Clash API on 127.0.0.1:[kApiPort] with a per-session secret -> delay tests / node switching
//   * outbounds/proxies tagged "n0".."nN", a url-test group "auto" over all of them and a
//     selector "proxy" = [auto, n0..nN] that everything is routed through (default: auto).
//   * DNS from the phone (UDP/TCP :53 into the tunnel) is answered by the core over TCP DNS
//     through the proxy (A records only), private ranges go direct.
import 'dart:convert';

import 'links.dart';

const int kMixedPort = 10808;
const int kApiPort = 19090;
const String kTestUrl = 'https://www.gstatic.com/generate_204';

enum CoreKind { singbox, mihomo }

String nodeTag(int i) => 'n$i';

/// Whether [core] has a native outbound for this node. sing-box has no xhttp transport, so
/// VLESS-xhttp links are only used with mihomo. Everything else (SS incl. 2022, VLESS
/// Reality/vision/ws/grpc/httpupgrade/h2, VMess, Trojan, Hysteria2, TUIC v5, WireGuard/WARP)
/// works on both: sing-box as outbounds (WireGuard as an endpoint), mihomo as proxies.
bool coreSupports(CoreKind core, Node n) {
  if (core == CoreKind.singbox && n.network == 'xhttp') return false;
  return true;
}

const Set<String> _knownFingerprints = {
  'chrome', 'firefox', 'edge', 'safari', '360', 'qq', 'ios', 'android', 'random', 'randomized',
};

/// uTLS fingerprint for [core]: unknown values from panels (e.g. `fp=unsafe`, which makes
/// sing-box reject the WHOLE config: "unknown uTLS fingerprint") are dropped; Reality always
/// needs one, so it falls back to chrome. '' = no uTLS.
String coreFingerprint(CoreKind core, Node n) {
  var fp = n.fingerprint.trim().toLowerCase();
  if (!_knownFingerprints.contains(fp)) fp = '';
  if (fp.isEmpty && n.security == 'reality') fp = 'chrome';
  if (fp == 'random' || fp == 'randomized') fp = core == CoreKind.singbox ? 'randomized' : 'random';
  return fp;
}

/// The nodes of a server list that the given core can run (order kept).
/// Nodes whose outbound/proxy cannot be built for that core are dropped here (never inside the
/// config), so one odd entry can not break the whole config or shift the n<i> tags.
List<Node> nodesForCore(CoreKind core, List<Node> nodes) =>
    [for (final n in nodes) if (coreSupports(core, n) && _buildable(core, n)) n];

bool _buildable(CoreKind core, Node n) {
  try {
    if (core == CoreKind.mihomo) return mihomoProxy(n, 'x') != null;
    if (n.proto == Proto.wireguard) return singboxWireguardEndpoint(n, 'x').isNotEmpty;
    return singboxOutbound(n, 'x') != null;
  } catch (_) {
    return false;
  }
}

/// sing-box >= 1.11: WireGuard is an *endpoint* (the legacy wireguard outbound was removed). An
/// endpoint tag can be used in selector/urltest groups and the Clash API exactly like an outbound.
Map<String, dynamic> singboxWireguardEndpoint(Node n, String tag) => {
  'type': 'wireguard',
  'tag': tag,
  'address': n.localAddresses,
  'private_key': n.privateKey,
  'mtu': n.mtu > 0 ? n.mtu : 1280,
  'peers': [
    {
      'address': n.server,
      'port': n.port,
      'public_key': n.peerPublicKey,
      if (n.preSharedKey.isNotEmpty) 'pre_shared_key': n.preSharedKey,
      'allowed_ips': ['0.0.0.0/0', '::/0'],
      if (n.reserved.length == 3) 'reserved': n.reserved,
      'persistent_keepalive_interval': 25,
    },
  ],
};

// ------------------------------------------------------------------ sing-box

Map<String, dynamic>? singboxOutbound(Node n, String tag) {
  if (!coreSupports(CoreKind.singbox, n)) return null;
  final o = <String, dynamic>{'tag': tag, 'server': n.server, 'server_port': n.port};
  switch (n.proto) {
    case Proto.wireguard:
      return null; // endpoint, see singboxWireguardEndpoint
    case Proto.tuic:
      o['type'] = 'tuic';
      o['uuid'] = n.uuid;
      if (n.password.isNotEmpty) o['password'] = n.password;
      o['congestion_control'] = n.congestion.isEmpty ? 'bbr' : n.congestion;
      o['udp_relay_mode'] = n.udpRelayMode.isEmpty ? 'native' : n.udpRelayMode;
      o['tls'] = {
        'enabled': true,
        'server_name': n.sni.isNotEmpty ? n.sni : n.server,
        if (n.insecure) 'insecure': true,
        'alpn': n.alpn.isNotEmpty ? n.alpn : ['h3'],
      };
      return o;
    case Proto.shadowsocks:
      o['type'] = 'shadowsocks';
      o['method'] = n.method == 'plain' ? 'none' : n.method;
      o['password'] = n.password;
      if (n.plugin.isNotEmpty) {
        o['plugin'] = n.plugin;
        if (n.pluginOpts.isNotEmpty) o['plugin_opts'] = n.pluginOpts;
      }
      return o;
    case Proto.hysteria2:
      o['type'] = 'hysteria2';
      if (n.password.isNotEmpty) o['password'] = n.password;
      if (n.ports.isNotEmpty) {
        o['server_ports'] = n.ports
            .split(',')
            .map((p) => p.trim())
            .where((p) => p.isNotEmpty)
            .map((p) => p.contains('-') ? p.replaceAll('-', ':') : '$p:$p')
            .toList();
      }
      if (n.obfs == 'salamander') {
        o['obfs'] = {'type': 'salamander', 'password': n.obfsPassword};
      }
      o['tls'] = {
        'enabled': true,
        'server_name': n.sni.isNotEmpty ? n.sni : n.server,
        if (n.insecure) 'insecure': true,
        'alpn': n.alpn.isNotEmpty ? n.alpn : ['h3'],
      };
      return o;
    case Proto.vless:
      o['type'] = 'vless';
      o['uuid'] = n.uuid;
      if (n.flow.isNotEmpty) o['flow'] = n.flow;
      o['packet_encoding'] = 'xudp';
      break;
    case Proto.vmess:
      o['type'] = 'vmess';
      o['uuid'] = n.uuid;
      o['security'] = n.vmessSecurity;
      o['alter_id'] = n.alterId;
      o['packet_encoding'] = 'xudp';
      break;
    case Proto.trojan:
      o['type'] = 'trojan';
      o['password'] = n.password;
      break;
  }
  if (n.tls) {
    final t = <String, dynamic>{
      'enabled': true,
      'server_name': n.sni.isNotEmpty ? n.sni : (n.host.isNotEmpty ? n.host : n.server),
    };
    if (n.insecure && n.security != 'reality') t['insecure'] = true;
    if (n.alpn.isNotEmpty) t['alpn'] = n.alpn;
    final fp = coreFingerprint(CoreKind.singbox, n);
    if (fp.isNotEmpty) t['utls'] = {'enabled': true, 'fingerprint': fp};
    if (n.security == 'reality') {
      t['reality'] = {
        'enabled': true,
        'public_key': n.realityPublicKey,
        if (n.realityShortId.isNotEmpty) 'short_id': n.realityShortId,
      };
    }
    o['tls'] = t;
  }
  switch (n.network) {
    case 'ws':
      o['transport'] = {
        'type': 'ws',
        'path': n.path.isEmpty ? '/' : n.path,
        if (n.host.isNotEmpty) 'headers': {'Host': n.host},
        if (n.earlyData > 0) 'max_early_data': n.earlyData,
        if (n.earlyData > 0) 'early_data_header_name': n.earlyDataHeader,
      };
      break;
    case 'grpc':
      o['transport'] = {'type': 'grpc', 'service_name': n.serviceName};
      break;
    case 'http':
      o['transport'] = {
        'type': 'http',
        if (n.host.isNotEmpty) 'host': n.host.split(',').map((e) => e.trim()).toList(),
        if (n.path.isNotEmpty) 'path': n.path,
      };
      break;
    case 'httpupgrade':
      o['transport'] = {
        'type': 'httpupgrade',
        if (n.host.isNotEmpty) 'host': n.host,
        'path': n.path.isEmpty ? '/' : n.path,
      };
      break;
  }
  return o;
}

/// DNS server used for "local" lookups (proxy server hostnames, direct traffic) when the caller
/// does not pass the phone's own resolvers.
const String kFallbackLocalDns = '8.8.8.8';

/// Picks the resolver for sing-box's direct lookups: the first usable IPv4 system resolver, else the
/// first IPv6 one (zone-less), else [kFallbackLocalDns].
String pickLocalDns(List<String> systemDns) {
  final clean = [for (final d in systemDns) d.trim()]
      .where((d) => d.isNotEmpty && !d.contains('%') && !d.startsWith('127.') && d != '::1')
      .toList();
  final v4 = clean.where((d) => RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(d));
  if (v4.isNotEmpty) return v4.first;
  final v6 = clean.where((d) => d.contains(':') && !d.toLowerCase().startsWith('fe80'));
  return v6.isNotEmpty ? v6.first : kFallbackLocalDns;
}

/// sing-box JSON.
///
/// NOTE (v2.1.0): sing-box's `"type": "local"` DNS server is NOT usable when the core runs as a
/// plain executable on Android: without the SFA platform interface it reads /etc/resolv.conf,
/// which does not exist on Android, and falls back to 127.0.0.1:53 / [::1]:53 -> every lookup of
/// a proxy-server hostname (and of domains routed direct) fails with "connection refused".
/// mihomo's `system` resolver goes through bionic's getaddrinfo instead, which is why mihomo
/// worked on the phone. So the "local" tag is a plain UDP server: the phone's own resolver
/// (passed in from Android as [systemDns]) or [kFallbackLocalDns]. The core process belongs to
/// the app, which is excluded from the VPN, so these queries never loop into the tunnel.
String buildSingbox(List<Node> nodes,
    {required String secret, String logLevel = 'warn', List<String> systemDns = const []}) {
  final outs = <Map<String, dynamic>>[];
  final endpoints = <Map<String, dynamic>>[];
  final tags = <String>[];
  for (var i = 0; i < nodes.length; i++) {
    if (nodes[i].proto == Proto.wireguard) {
      endpoints.add(singboxWireguardEndpoint(nodes[i], nodeTag(i)));
      tags.add(nodeTag(i));
      continue;
    }
    final o = singboxOutbound(nodes[i], nodeTag(i));
    if (o != null) {
      outs.add(o);
      tags.add(nodeTag(i));
    }
  }
  final cfg = {
    'log': {'level': logLevel, 'timestamp': true},
    'dns': {
      'servers': [
        {'type': 'tcp', 'tag': 'remote', 'server': '1.1.1.1', 'detour': 'proxy'},
        {'type': 'udp', 'tag': 'local', 'server': pickLocalDns(systemDns)},
      ],
      'final': 'remote',
      'strategy': 'ipv4_only',
    },
    if (endpoints.isNotEmpty) 'endpoints': endpoints,
    'inbounds': [
      {'type': 'mixed', 'tag': 'mixed-in', 'listen': '127.0.0.1', 'listen_port': kMixedPort},
    ],
    'outbounds': [
      {
        'type': 'selector',
        'tag': 'proxy',
        'outbounds': ['auto', ...tags],
        'default': 'auto',
        'interrupt_exist_connections': true,
      },
      {
        'type': 'urltest',
        'tag': 'auto',
        'outbounds': tags,
        'url': kTestUrl,
        'interval': '1m',
        'tolerance': 80,
        'idle_timeout': '30m',
        'interrupt_exist_connections': true,
      },
      ...outs,
      {'type': 'direct', 'tag': 'direct'},
    ],
    'route': {
      'rules': [
        {'action': 'sniff'},
        {'protocol': 'dns', 'action': 'hijack-dns'},
        {'port': 53, 'action': 'hijack-dns'},
        {'ip_is_private': true, 'outbound': 'direct'},
      ],
      'final': 'proxy',
      'default_domain_resolver': 'local',
    },
    'experimental': {
      'clash_api': {'external_controller': '127.0.0.1:$kApiPort', 'secret': secret},
    },
  };
  return const JsonEncoder.withIndent('  ').convert(cfg);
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
    final fp = coreFingerprint(CoreKind.mihomo, n);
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

String buildMihomo(List<Node> nodes, {required String secret, String logLevel = 'warning'}) {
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
    'mixed-port': kMixedPort,
    'allow-lan': false,
    'bind-address': '127.0.0.1',
    'mode': 'rule',
    'log-level': logLevel,
    'ipv6': false,
    'unified-delay': true,
    'tcp-concurrent': true,
    'external-controller': '127.0.0.1:$kApiPort',
    'secret': secret,
    'geo-auto-update': false,
    'profile': {'store-selected': false, 'store-fake-ip': false},
    'dns': {
      'enable': true,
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
String buildConfig(CoreKind core, List<Node> nodes, {required String secret, List<String> systemDns = const []}) =>
    core == CoreKind.singbox
        ? buildSingbox(nodes, secret: secret, systemDns: systemDns)
        : buildMihomo(nodes, secret: secret);
