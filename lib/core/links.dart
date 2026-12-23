// Share-link parser: ss (SIP002 / legacy / SS-2022), hysteria2/hy2, vless, vmess, trojan,
// tuic (v5), wireguard:// / wg:// / warp:// (links that carry keys) and WireGuard/WARP .conf blocks.
// Produces protocol-neutral [Node]s that the mihomo config generator consumes.
import 'dart:convert';
import 'dart:io';

enum Proto { shadowsocks, hysteria2, vless, vmess, trojan, tuic, wireguard, aether }

class Node {
  Node({
    required this.proto,
    required this.server,
    required this.port,
    this.name = '',
    this.uuid = '',
    this.password = '',
    this.method = '',
    this.flow = '',
    this.alterId = 0,
    this.vmessSecurity = 'auto',
    this.network = 'tcp',
    this.path = '',
    this.host = '',
    this.serviceName = '',
    this.security = 'none',
    this.sni = '',
    this.alpn = const [],
    this.fingerprint = '',
    this.insecure = false,
    this.realityPublicKey = '',
    this.realityShortId = '',
    this.obfs = '',
    this.obfsPassword = '',
    this.ports = '',
    this.plugin = '',
    this.pluginOpts = '',
    this.earlyData = 0,
    this.earlyDataHeader = '',
    this.xhttpMode = '',
    this.privateKey = '',
    this.peerPublicKey = '',
    this.preSharedKey = '',
    this.localAddresses = const [],
    this.reserved = const [],
    this.mtu = 0,
    this.congestion = '',
    this.udpRelayMode = '',
    this.aetherProtocol = 'masque',
    this.aetherScan = '',
    this.aetherIp = '',
    this.aetherTransport = '',
  });

  final Proto proto;
  final String server;
  final int port;
  final String name;
  final String uuid;
  final String password;
  final String method; // shadowsocks cipher
  final String flow;
  final int alterId;
  final String vmessSecurity;
  final String network; // tcp | ws | grpc | http | httpupgrade
  final String path;
  final String host;
  final String serviceName;
  final String security; // none | tls | reality
  final String sni;
  final List<String> alpn;
  final String fingerprint;
  final bool insecure;
  final String realityPublicKey;
  final String realityShortId;
  final String obfs; // hysteria2: salamander
  final String obfsPassword;
  final String ports; // hysteria2 port hopping, "20000-30000,40000"
  final String plugin; // shadowsocks plugin
  final String pluginOpts;
  final int earlyData; // ws ?ed=
  final String earlyDataHeader;
  final String xhttpMode; // vless xhttp: auto | packet-up | stream-up | stream-one
  // wireguard / WARP
  final String privateKey;
  final String peerPublicKey;
  final String preSharedKey;
  final List<String> localAddresses; // "172.16.0.2/32", "2606:4700:…/128"
  final List<int> reserved; // WARP client id bytes
  final int mtu;
  // tuic
  final String congestion; // bbr | cubic | new_reno
  final String udpRelayMode; // native | quic
  // aether:// link (v2.2.1): a complete Aether connection profile for the Aether engine, not a
  // mihomo proxy. server:port is the WARP peer, the rest are the link's query options.
  final String aetherProtocol; // masque | wg | gool
  final String aetherScan; // turbo | balanced | thorough | verified | ironclad ('' = Aether's default)
  final String aetherIp; // v4 | v6 | both ('' = default)
  final String aetherTransport; // h2 | h3 ('' = h3 for MASQUE)

  bool get tls => security == 'tls' || security == 'reality';

  /// Stable identity used to de-duplicate a subscription.
  String get key =>
      '${proto.name}|${server.toLowerCase()}|$port|$uuid|$password|$method|$network|$path|$security|$privateKey|'
      '${sni.toLowerCase()}|${host.toLowerCase()}'
      '${proto == Proto.aether ? '|$aetherProtocol|$aetherScan|$aetherIp|$aetherTransport' : ''}';

  /// A copy of this node with another display name.
  Node renamed(String n) {
    final j = toJson()..['name'] = n;
    return Node.fromJson(j)!;
  }

  Map<String, dynamic> toJson() => {
        'proto': proto.name,
        'server': server,
        'port': port,
        'name': name,
        'uuid': uuid,
        'password': password,
        'method': method,
        'flow': flow,
        'alterId': alterId,
        'vmessSecurity': vmessSecurity,
        'network': network,
        'path': path,
        'host': host,
        'serviceName': serviceName,
        'security': security,
        'sni': sni,
        'alpn': alpn,
        'fingerprint': fingerprint,
        'insecure': insecure,
        'realityPublicKey': realityPublicKey,
        'realityShortId': realityShortId,
        'obfs': obfs,
        'obfsPassword': obfsPassword,
        'ports': ports,
        'plugin': plugin,
        'pluginOpts': pluginOpts,
        'earlyData': earlyData,
        'earlyDataHeader': earlyDataHeader,
        'xhttpMode': xhttpMode,
        'privateKey': privateKey,
        'peerPublicKey': peerPublicKey,
        'preSharedKey': preSharedKey,
        'localAddresses': localAddresses,
        'reserved': reserved,
        'mtu': mtu,
        'congestion': congestion,
        'udpRelayMode': udpRelayMode,
        'aetherProtocol': aetherProtocol,
        'aetherScan': aetherScan,
        'aetherIp': aetherIp,
        'aetherTransport': aetherTransport,
      };

  /// Reads back what [toJson] wrote (imported servers are kept in prefs this way).
  /// Returns null for anything that is not a complete, usable server.
  static Node? fromJson(Object? raw) {
    if (raw is! Map) return null;
    Proto? proto;
    for (final p in Proto.values) {
      if (p.name == raw['proto']) proto = p;
    }
    if (proto == null) return null;
    String str(Object? v) => v == null ? '' : '$v';
    int num_(Object? v) => v is int ? v : int.tryParse(str(v)) ?? 0;
    List<String> strs(Object? v) => v is List ? [for (final e in v) '$e'] : const [];
    List<int> ints(Object? v) => v is List ? [for (final e in v) if (e is num) e.toInt()] : const [];
    try {
      final n = Node(
        proto: proto,
        server: str(raw['server']).trim(),
        port: num_(raw['port']),
        name: str(raw['name']),
        uuid: str(raw['uuid']),
        password: str(raw['password']),
        method: str(raw['method']),
        flow: str(raw['flow']),
        alterId: num_(raw['alterId']),
        vmessSecurity: str(raw['vmessSecurity']).isEmpty ? 'auto' : str(raw['vmessSecurity']),
        network: str(raw['network']).isEmpty ? 'tcp' : str(raw['network']),
        path: str(raw['path']),
        host: str(raw['host']),
        serviceName: str(raw['serviceName']),
        security: str(raw['security']).isEmpty ? 'none' : str(raw['security']),
        sni: str(raw['sni']),
        alpn: strs(raw['alpn']),
        fingerprint: str(raw['fingerprint']),
        insecure: raw['insecure'] == true,
        realityPublicKey: str(raw['realityPublicKey']),
        realityShortId: str(raw['realityShortId']),
        obfs: str(raw['obfs']),
        obfsPassword: str(raw['obfsPassword']),
        ports: str(raw['ports']),
        plugin: str(raw['plugin']),
        pluginOpts: str(raw['pluginOpts']),
        earlyData: num_(raw['earlyData']),
        earlyDataHeader: str(raw['earlyDataHeader']),
        xhttpMode: str(raw['xhttpMode']),
        privateKey: str(raw['privateKey']),
        peerPublicKey: str(raw['peerPublicKey']),
        preSharedKey: str(raw['preSharedKey']),
        localAddresses: strs(raw['localAddresses']),
        reserved: ints(raw['reserved']),
        mtu: num_(raw['mtu']),
        congestion: str(raw['congestion']),
        udpRelayMode: str(raw['udpRelayMode']),
        aetherProtocol: str(raw['aetherProtocol']).isEmpty ? 'masque' : str(raw['aetherProtocol']),
        aetherScan: str(raw['aetherScan']),
        aetherIp: str(raw['aetherIp']),
        aetherTransport: str(raw['aetherTransport']),
      );
      return _valid(n) ? n : null;
    } catch (_) {
      return null;
    }
  }

  @override
  String toString() => '${proto.name}://$server:$port ($name)';
}

/// True when [n] is complete enough for a core (the parsers apply the same check).
bool isValidNode(Node n) => _valid(n);

/// Shadowsocks ciphers the app knows how to build a config for.
bool isShadowsocksMethod(String m) => _ssMethods.contains(m.trim().toLowerCase());

/// WireGuard base64 keys are 32 bytes.
bool isWireguardKey(String k) => _isWgKey(k);

/// Parses a WireGuard `reserved` value: "1,2,3" or the base64 3-byte WARP client id.
List<int> parseReserved(String? v) => _reserved(v);

/// WireGuard nodes built from fields that do not come from a share link (manual form, Aether).
Node? makeWireguardNode({
  required String name,
  required String host,
  required int port,
  required String privateKey,
  required String publicKey,
  String psk = '',
  List<String> addresses = const [],
  List<int> reserved = const [],
  int mtu = 0,
}) =>
    _wgNode(
      name: name,
      host: host,
      port: port,
      privateKey: privateKey,
      publicKey: publicKey,
      psk: psk,
      addresses: addresses,
      reserved: reserved,
      mtu: mtu,
    );

/// Address list normaliser for WireGuard ("172.16.0.2" → "172.16.0.2/32").
List<String> normalizeWgAddresses(String? v) => _wgAddresses(v);


const _ssMethods = {
  'aes-128-gcm',
  'aes-192-gcm',
  'aes-256-gcm',
  'chacha20-ietf-poly1305',
  'xchacha20-ietf-poly1305',
  '2022-blake3-aes-128-gcm',
  '2022-blake3-aes-256-gcm',
  '2022-blake3-chacha20-poly1305',
  'aes-128-ctr',
  'aes-192-ctr',
  'aes-256-ctr',
  'aes-128-cfb',
  'aes-192-cfb',
  'aes-256-cfb',
  'chacha20-ietf',
  'xchacha20',
  'rc4-md5',
  'none',
  'plain',
};

String _b64decode(String s) {
  var t = s.trim().replaceAll('-', '+').replaceAll('_', '/').replaceAll(RegExp(r'\s'), '');
  t = t.replaceAll('=', '');
  while (t.length % 4 != 0) {
    t += '=';
  }
  return utf8.decode(base64.decode(t), allowMalformed: true);
}

String? _tryB64(String s) {
  try {
    return _b64decode(s);
  } catch (_) {
    return null;
  }
}

String _dec(String s) {
  try {
    return Uri.decodeComponent(s);
  } catch (_) {
    return s;
  }
}

/// A subscription body as plain text (base64 bodies decoded).
String decodeSubBody(String body) {
  final text = body.trim();
  if (!text.contains('://')) {
    final d = _tryB64(text);
    if (d != null && d.contains('://')) return d;
  }
  return text;
}

/// Splits a subscription body (plain list or base64 of a list) into nodes. Unknown or broken
/// lines are skipped; duplicates removed.
List<Node> parseSubscription(String body) {
  var text = body.trim();
  if (!text.contains('://')) {
    final d = _tryB64(text);
    if (d != null && d.contains('://')) text = d;
  }
  final out = <Node>[];
  final seen = <String>{};
  if (text.contains('[Interface]')) {
    try {
      for (final n in parseWireguardConf(text)) {
        if (seen.add(n.key)) out.add(n);
      }
    } catch (_) {}
  }
  for (final raw in text.split(RegExp(r'[\r\n]+'))) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final n = parseLink(line);
    if (n != null && seen.add(n.key)) out.add(n);
  }
  return out;
}

Node? parseLink(String link) {
  try {
    final n = _parseLink(link);
    return n != null && _valid(n) ? n : null;
  } catch (_) {
    return null;
  }
}

/// Entries a core would reject (and that would fail the whole config) are skipped here.
bool _valid(Node n) {
  if (n.server.isEmpty || n.port < 1 || n.port > 65535) return false;
  if (isLocalAddress(n.server)) return false;
  if (n.proto == Proto.aether && !const {'masque', 'wg', 'gool'}.contains(n.aetherProtocol)) return false;
  if ((n.proto == Proto.vmess || n.proto == Proto.vless || n.proto == Proto.tuic) && n.uuid.isEmpty) return false;
  return true;
}

/// Loopback / unspecified / private / link-local server addresses (e.g. "SNI spoofing" entries
/// pointing at 127.0.0.1 that need a local helper app) can never work from the phone.
bool isLocalAddress(String host) {
  var h = host.trim().toLowerCase();
  if (h.startsWith('[') && h.endsWith(']')) h = h.substring(1, h.length - 1);
  if (h == 'localhost' || h.endsWith('.localhost')) return true;
  final a = InternetAddress.tryParse(h);
  if (a == null) return false;
  if (a.isLoopback || a.isLinkLocal) return true;
  final b = a.rawAddress;
  if (a.type == InternetAddressType.IPv4) {
    return b[0] == 0 || b[0] == 10 || (b[0] == 172 && b[1] >= 16 && b[1] < 32) || (b[0] == 192 && b[1] == 168) ||
        (b[0] == 100 && b[1] >= 64 && b[1] < 128);
  }
  if (b.every((x) => x == 0)) return true; // ::
  return (b[0] & 0xfe) == 0xfc; // fc00::/7
}

Node? _parseLink(String link) {
  try {
    final l = link.trim();
    final scheme = l.split('://').first.toLowerCase();
    switch (scheme) {
      case 'ss':
        return _parseSs(l);
      case 'hysteria2':
      case 'hy2':
        return _parseHy2(l);
      case 'vless':
        return _parseVlessTrojan(l, Proto.vless);
      case 'trojan':
        return _parseVlessTrojan(l, Proto.trojan);
      case 'vmess':
        return _parseVmess(l);
      case 'tuic':
        return _parseTuic(l);
      case 'wireguard':
      case 'wg':
      case 'warp':
        return _parseWireguard(l);
    }
  } catch (_) {}
  return null;
}

({String host, int port}) _hostPort(String hp) {
  var s = hp.trim();
  if (s.startsWith('[')) {
    final e = s.indexOf(']');
    final host = s.substring(1, e);
    final port = int.parse(s.substring(e + 2));
    return (host: host, port: port);
  }
  final i = s.lastIndexOf(':');
  return (host: s.substring(0, i), port: int.parse(s.substring(i + 1)));
}

String _fragment(String l) {
  final i = l.indexOf('#');
  return i < 0 ? '' : _dec(l.substring(i + 1)).trim();
}

String _stripFragment(String l) {
  final i = l.indexOf('#');
  return i < 0 ? l : l.substring(0, i);
}

Map<String, String> _query(String l) {
  final noFrag = _stripFragment(l);
  final i = noFrag.indexOf('?');
  if (i < 0) return {};
  final m = <String, String>{};
  for (final kv in noFrag.substring(i + 1).split('&')) {
    if (kv.isEmpty) continue;
    final j = kv.indexOf('=');
    final k = j < 0 ? kv : kv.substring(0, j);
    final v = j < 0 ? '' : kv.substring(j + 1);
    m[_dec(k).toLowerCase()] = _dec(v.replaceAll('+', '%20'));
  }
  return m;
}

bool _truthy(String? v) => v != null && (v == '1' || v.toLowerCase() == 'true');

List<String> _alpn(String? v) => (v ?? '').split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

Node? _parseSs(String l) {
  final name = _fragment(l);
  var body = _stripFragment(l).substring(5);
  String query = '';
  final qi = body.indexOf('?');
  if (qi >= 0) {
    query = body.substring(qi);
    body = body.substring(0, qi);
  }
  if (body.endsWith('/')) body = body.substring(0, body.length - 1);
  String userinfo, hostport;
  if (body.contains('@')) {
    final at = body.lastIndexOf('@');
    userinfo = body.substring(0, at);
    hostport = body.substring(at + 1);
  } else {
    // legacy: base64(method:password@host:port)
    final d = _b64decode(body);
    final at = d.lastIndexOf('@');
    userinfo = d.substring(0, at);
    hostport = d.substring(at + 1);
  }
  String method, password;
  final plain = _dec(userinfo);
  if (plain.contains(':') && _ssMethods.contains(plain.split(':').first.toLowerCase())) {
    // SIP002 plain (SS-2022 links often use this form, password url-encoded)
    final c = plain.indexOf(':');
    method = plain.substring(0, c);
    password = plain.substring(c + 1);
  } else {
    final d = _b64decode(userinfo);
    final c = d.indexOf(':');
    if (c < 0) return null;
    method = d.substring(0, c);
    password = d.substring(c + 1);
  }
  method = method.toLowerCase();
  if (method == 'chacha20-poly1305') method = 'chacha20-ietf-poly1305';
  if (!_ssMethods.contains(method)) return null;
  final hp = _hostPort(hostport);
  final q = _query('x$query');
  var plugin = '', opts = '';
  final p = q['plugin'];
  if (p != null && p.isNotEmpty) {
    final parts = p.split(';');
    plugin = parts.first;
    opts = parts.skip(1).join(';');
    if (plugin == 'simple-obfs') plugin = 'obfs-local';
    if (plugin != 'obfs-local' && plugin != 'v2ray-plugin') return null; // unsupported by both cores
  }
  return Node(
    proto: Proto.shadowsocks,
    server: hp.host,
    port: hp.port,
    name: name,
    method: method,
    password: password,
    plugin: plugin,
    pluginOpts: opts,
  );
}

Node? _parseHy2(String l) {
  final name = _fragment(l);
  final q = _query(l);
  var body = _stripFragment(l);
  body = body.substring(body.indexOf('://') + 3);
  final qi = body.indexOf('?');
  if (qi >= 0) body = body.substring(0, qi);
  if (body.endsWith('/')) body = body.substring(0, body.length - 1);
  final at = body.lastIndexOf('@');
  final auth = at < 0 ? '' : _dec(body.substring(0, at));
  var hostport = at < 0 ? body : body.substring(at + 1);
  // "host:443,20000-30000" multi-port form
  var ports = q['mport'] ?? '';
  String host;
  int port;
  if (hostport.startsWith('[')) {
    final hp = _hostPort(hostport.split(',').first);
    host = hp.host;
    port = hp.port;
  } else {
    final c = hostport.lastIndexOf(':');
    if (c < 0) {
      host = hostport;
      port = 443;
    } else {
      host = hostport.substring(0, c);
      final portSpec = hostport.substring(c + 1);
      final first = portSpec.split(',').first;
      if (portSpec.contains(',') || first.contains('-')) {
        if (ports.isEmpty) ports = portSpec;
        port = int.parse(first.split('-').first);
      } else {
        port = int.parse(first);
      }
    }
  }
  final sni = q['sni'] ?? q['peer'] ?? '';
  var insecure = _truthy(q['insecure']) || _truthy(q['allowinsecure']);
  // Links without SNI that point at a bare IP are (in practice) self-signed deployments;
  // certificate verification against an IP would always fail, so skip it there.
  if (sni.isEmpty && _isIp(host) && (q['pinsha256'] ?? '').isEmpty) insecure = true;
  return Node(
    proto: Proto.hysteria2,
    server: host,
    port: port,
    name: name,
    password: auth,
    sni: sni,
    insecure: insecure,
    alpn: _alpn(q['alpn']),
    obfs: (q['obfs'] ?? '').toLowerCase() == 'salamander' ? 'salamander' : '',
    obfsPassword: q['obfs-password'] ?? q['obfs_password'] ?? '',
    ports: ports,
  );
}

bool _isIp(String h) => RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(h) || h.contains(':');

Node? _parseVlessTrojan(String l, Proto proto) {
  final name = _fragment(l);
  final q = _query(l);
  var body = _stripFragment(l);
  body = body.substring(body.indexOf('://') + 3);
  final qi = body.indexOf('?');
  if (qi >= 0) body = body.substring(0, qi);
  if (body.endsWith('/')) body = body.substring(0, body.length - 1);
  final at = body.lastIndexOf('@');
  if (at < 0) return null;
  final user = _dec(body.substring(0, at));
  final hp = _hostPort(body.substring(at + 1));
  var network = (q['type'] ?? 'tcp').toLowerCase();
  if (network == 'raw') network = 'tcp';
  if (network == 'h2') network = 'http';
  if (network == 'splithttp') network = 'xhttp';
  // xhttp: VLESS only (mihomo `network: xhttp`)
  if (network == 'xhttp' && proto != Proto.vless) return null;
  if (!const {'tcp', 'ws', 'grpc', 'http', 'httpupgrade', 'xhttp'}.contains(network)) return null; // kcp/quic
  if (network == 'tcp' && (q['headertype'] ?? 'none') == 'http') return null;
  var security = (q['security'] ?? (proto == Proto.trojan ? 'tls' : 'none')).toLowerCase();
  if (security == 'xtls') security = 'tls';
  if (!const {'none', 'tls', 'reality'}.contains(security)) return null;
  if (proto == Proto.vless && (q['encryption'] ?? 'none') != 'none' && q['encryption']!.isNotEmpty) {
    return null; // VLESS post-quantum "encryption" is Xray-only
  }
  var path = q['path'] ?? '';
  var ed = 0;
  var edHeader = '';
  if (network == 'ws') {
    final m = RegExp(r'[?&]ed=(\d+)').firstMatch(path);
    if (m != null) {
      ed = int.parse(m.group(1)!);
      edHeader = 'Sec-WebSocket-Protocol';
      path = path.replaceFirst(RegExp(r'[?&]ed=\d+'), '');
    } else if (q['ed'] != null) {
      ed = int.tryParse(q['ed']!) ?? 0;
      if (ed > 0) edHeader = 'Sec-WebSocket-Protocol';
    }
  }
  var flow = q['flow'] ?? '';
  if (flow == 'xtls-rprx-vision-udp443') flow = 'xtls-rprx-vision';
  if (flow.isNotEmpty && flow != 'xtls-rprx-vision') flow = '';
  if (network != 'tcp') flow = '';
  return Node(
    proto: proto,
    server: hp.host,
    port: hp.port,
    name: name,
    uuid: proto == Proto.vless ? user : '',
    password: proto == Proto.trojan ? user : '',
    flow: proto == Proto.vless ? flow : '',
    network: network,
    path: path,
    host: q['host'] ?? '',
    serviceName: q['servicename'] ?? q['service_name'] ?? '',
    security: security,
    sni: q['sni'] ?? q['peer'] ?? '',
    alpn: _alpn(q['alpn']),
    fingerprint: q['fp'] ?? '',
    insecure: _truthy(q['allowinsecure']) || _truthy(q['insecure']),
    realityPublicKey: q['pbk'] ?? '',
    realityShortId: q['sid'] ?? '',
    earlyData: ed,
    earlyDataHeader: edHeader,
    xhttpMode: network == 'xhttp' ? (q['mode'] ?? '') : '',
  );
}

Node? _parseVmess(String l) {
  final raw = l.substring(8).split('#').first;
  final j = jsonDecode(_b64decode(raw)) as Map<String, dynamic>;
  String s(String k) => (j[k] ?? '').toString().trim();
  var network = s('net').toLowerCase();
  if (network.isEmpty || network == 'raw') network = 'tcp';
  if (network == 'h2') network = 'http';
  if (!const {'tcp', 'ws', 'grpc', 'http', 'httpupgrade'}.contains(network)) return null;
  if (network == 'tcp' && s('type') == 'http') return null;
  final tlsVal = s('tls').toLowerCase();
  final security = tlsVal == 'tls' ? 'tls' : (tlsVal == 'reality' ? 'reality' : 'none');
  var path = s('path');
  var ed = 0;
  var edHeader = '';
  if (network == 'ws') {
    final m = RegExp(r'[?&]ed=(\d+)').firstMatch(path);
    if (m != null) {
      ed = int.parse(m.group(1)!);
      edHeader = 'Sec-WebSocket-Protocol';
      path = path.replaceFirst(RegExp(r'[?&]ed=\d+'), '');
    }
  }
  var scy = s('scy').toLowerCase();
  if (scy.isEmpty) scy = 'auto';
  return Node(
    proto: Proto.vmess,
    server: s('add'),
    port: int.parse(s('port')),
    name: s('ps'),
    uuid: s('id'),
    alterId: int.tryParse(s('aid')) ?? 0,
    vmessSecurity: scy,
    network: network,
    path: path,
    host: s('host'),
    serviceName: network == 'grpc' ? path : '',
    security: security,
    sni: s('sni'),
    alpn: _alpn(s('alpn')),
    fingerprint: s('fp'),
    insecure: _truthy(s('allowInsecure')) || _truthy(s('insecure')),
    realityPublicKey: s('pbk'),
    realityShortId: s('sid'),
    earlyData: ed,
    earlyDataHeader: edHeader,
  );
}

// ------------------------------------------------------------------ tuic (v5)

Node? _parseTuic(String l) {
  final name = _fragment(l);
  final q = _query(l);
  var body = _stripFragment(l);
  body = body.substring(body.indexOf('://') + 3);
  final qi = body.indexOf('?');
  if (qi >= 0) body = body.substring(0, qi);
  if (body.endsWith('/')) body = body.substring(0, body.length - 1);
  final at = body.lastIndexOf('@');
  if (at < 0) return null;
  final auth = body.substring(0, at);
  final c = auth.indexOf(':');
  if (c < 0) return null; // TUIC v4 (token only) is not supported by the cores' tuic v5 path
  final uuid = _dec(auth.substring(0, c));
  final pass = _dec(auth.substring(c + 1));
  if (uuid.isEmpty) return null;
  final hp = _hostPort(body.substring(at + 1));
  var cc = (q['congestion_control'] ?? q['congestion'] ?? q['cc'] ?? 'bbr').toLowerCase();
  if (cc == 'newreno') cc = 'new_reno';
  if (!const {'bbr', 'cubic', 'new_reno'}.contains(cc)) cc = 'bbr';
  var relay = (q['udp_relay_mode'] ?? q['udp-relay-mode'] ?? 'native').toLowerCase();
  if (relay != 'quic') relay = 'native';
  final sni = q['sni'] ?? q['peer'] ?? '';
  var insecure = _truthy(q['allow_insecure']) || _truthy(q['allowinsecure']) || _truthy(q['insecure']);
  if (sni.isEmpty && _isIp(hp.host)) insecure = true;
  return Node(
    proto: Proto.tuic,
    server: hp.host,
    port: hp.port,
    name: name,
    uuid: uuid,
    password: pass,
    sni: sni,
    insecure: insecure,
    alpn: _alpn(q['alpn']),
    congestion: cc,
    udpRelayMode: relay,
    security: 'tls',
  );
}

// ------------------------------------------------------------------ wireguard / WARP

List<int> _reserved(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return const [];
  if (RegExp(r'^\d{1,3}(\s*,\s*\d{1,3}){2}$').hasMatch(s)) {
    final r = s.split(',').map((e) => int.parse(e.trim())).toList();
    return r.every((b) => b <= 255) ? r : const [];
  }
  try {
    // WARP "client_id" form: base64 of the 3 reserved bytes
    var t = s.replaceAll('-', '+').replaceAll('_', '/');
    while (t.length % 4 != 0) {
      t += '=';
    }
    final b = base64.decode(t);
    return b.length == 3 ? b.toList() : const [];
  } catch (_) {
    return const [];
  }
}

bool _isWgKey(String k) {
  try {
    return base64.decode(k.trim()).length == 32;
  } catch (_) {
    return false;
  }
}

List<String> _wgAddresses(String? v) {
  final out = <String>[];
  for (var a in (v ?? '').split(',')) {
    a = a.trim();
    if (a.isEmpty) continue;
    if (!a.contains('/')) a = a.contains(':') ? '$a/128' : '$a/32';
    out.add(a);
  }
  return out;
}

Node? _wgNode({
  required String name,
  required String host,
  required int port,
  required String privateKey,
  required String publicKey,
  String psk = '',
  List<String> addresses = const [],
  List<int> reserved = const [],
  int mtu = 0,
}) {
  if (!_isWgKey(privateKey) || !_isWgKey(publicKey)) return null;
  if (host.isEmpty || port <= 0 || port > 65535) return null;
  final addrs = addresses.isEmpty ? const ['172.16.0.2/32'] : addresses; // WARP default v4 address
  return Node(
    proto: Proto.wireguard,
    server: host,
    port: port,
    name: name,
    privateKey: privateKey.trim(),
    peerPublicKey: publicKey.trim(),
    preSharedKey: _isWgKey(psk) ? psk.trim() : '',
    localAddresses: addrs,
    reserved: reserved,
    mtu: mtu > 0 ? mtu : 1280,
  );
}

/// `wireguard://PRIVATE_KEY@host:port?publickey=…&address=…&reserved=1,2,3&mtu=1280#name`
/// (v2rayN / Hiddify form; wg:// and warp:// links with the same layout are accepted too).
Node? _parseWireguard(String l) {
  final name = _fragment(l);
  final q = _query(l);
  var body = _stripFragment(l);
  body = body.substring(body.indexOf('://') + 3);
  final qi = body.indexOf('?');
  if (qi >= 0) body = body.substring(0, qi);
  if (body.endsWith('/')) body = body.substring(0, body.length - 1);
  final at = body.lastIndexOf('@');
  if (at < 0) return null; // e.g. warp://auto needs an online WARP registration - not supported
  final priv = _dec(body.substring(0, at));
  final hp = _hostPort(body.substring(at + 1));
  return _wgNode(
    name: name,
    host: hp.host,
    port: hp.port,
    privateKey: priv.isNotEmpty ? priv : (q['privatekey'] ?? q['secretkey'] ?? ''),
    publicKey: q['publickey'] ?? q['peer_public_key'] ?? q['pbk'] ?? '',
    psk: q['presharedkey'] ?? q['psk'] ?? '',
    addresses: _wgAddresses(q['address'] ?? q['ip'] ?? q['local_address']),
    reserved: _reserved(q['reserved']),
    mtu: int.tryParse(q['mtu'] ?? '') ?? 0,
  );
}

/// WireGuard / WARP config files ([Interface] + [Peer] blocks) pasted into a subscription.
List<Node> parseWireguardConf(String text) {
  final out = <Node>[];
  final blocks = text.split(RegExp(r'^\s*\[Interface\]\s*$', multiLine: true)).skip(1);
  var i = 0;
  for (final b in blocks) {
    i++;
    try {
      final iface = <String, String>{}, peer = <String, String>{};
      var cur = iface;
      for (final raw in b.split(RegExp(r'[\r\n]+'))) {
        final line = raw.trim();
        if (line.isEmpty || line.startsWith('#') || line.startsWith(';')) continue;
        if (line.toLowerCase() == '[peer]') {
          if (peer.isNotEmpty) break; // first peer only
          cur = peer;
          continue;
        }
        if (line.contains('://')) break; // the next share link starts
        final e = line.indexOf('=');
        if (e < 0) continue;
        cur[line.substring(0, e).trim().toLowerCase()] = line.substring(e + 1).trim();
      }
      final ep = peer['endpoint'];
      if (ep == null) continue;
      final hp = _hostPort(ep);
      final n = _wgNode(
        name: 'WireGuard $i',
        host: hp.host,
        port: hp.port,
        privateKey: iface['privatekey'] ?? '',
        publicKey: peer['publickey'] ?? '',
        psk: peer['presharedkey'] ?? '',
        addresses: _wgAddresses(iface['address']),
        reserved: _reserved(peer['reserved'] ?? iface['reserved']),
        mtu: int.tryParse(iface['mtu'] ?? '') ?? 0,
      );
      if (n != null) out.add(n);
    } catch (_) {}
  }
  return out;
}
