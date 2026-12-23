// "Add servers" importers: turns whatever the user pastes / picks / scans into [Node]s.
// Supported: share links (plain or Base64 body), JSON (SIP008, v2rayN vmess), Clash YAML
// (`proxies:`), WireGuard .conf (one or more [Interface] blocks) and Aether identity files
// (aether.toml). Anything a core cannot build is skipped and counted in [ImportResult.skipped].
import 'dart:convert';

import 'package:yaml/yaml.dart';

import 'aether_uri.dart';
import 'links.dart';

/// Outcome of one import attempt.
class ImportResult {
  const ImportResult(this.nodes, {this.skipped = 0, this.error = '', this.errorArg = ''});
  final List<Node> nodes;
  final int skipped;

  /// Strings key (and its `{}` argument) of why an input that looked like a known format could
  /// not be used — e.g. an `aether://` link with an unsupported option. '' otherwise.
  final String error;
  final String errorArg;

  /// The same result with [nodes] replaced by [n] (keeps the counters and the error).
  ImportResult withNodes(List<Node> n) => ImportResult(n, skipped: skipped, error: error, errorArg: errorArg);
  bool get ok => nodes.isNotEmpty;
  int get total => nodes.length + skipped;
}

/// Where the text came from (only changes how strict the format detection is).
enum ImportSource { any, text, aether, wireguard }

/// Parses [raw] trying every supported format and applies the optional display [name]
/// (single server: exactly that name; several: `<name> · <old name>`).
ImportResult parseImport(String raw, {String? name, ImportSource source = ImportSource.any}) {
  final text = raw.replaceAll('\uFEFF', '').trim();
  if (text.isEmpty) return const ImportResult([]);
  ImportResult res;
  if (source == ImportSource.aether) {
    res = _detectAether(text);
  } else if (source == ImportSource.wireguard) {
    res = ImportResult(parseWireguardConf(text));
  } else {
    res = _detect(text);
    if (!res.ok && !text.contains('://')) {
      final decoded = _b64(text);
      if (decoded != null && decoded.trim() != text) res = _detect(decoded.trim());
    }
  }
  return res.withNodes(applyImportName(res.nodes, name));
}

/// A single optional name for the imported servers.
List<Node> applyImportName(List<Node> nodes, String? name) {
  final n = (name ?? '').trim();
  if (n.isEmpty || nodes.isEmpty) return nodes;
  if (nodes.length == 1) return [nodes.first.renamed(n)];
  final out = <Node>[];
  var i = 0;
  for (final x in nodes) {
    i++;
    out.add(x.renamed(x.name.isEmpty ? '$n $i' : '$n · ${x.name}'));
  }
  return out;
}

/// `aether://` links (one or more lines) or an aether.toml identity, for the Aether tab.
ImportResult _detectAether(String text) {
  final ae = parseAetherLinksAll(text);
  if (ae.nodes.isNotEmpty || ae.skipped > 0) {
    if (ae.nodes.isNotEmpty) return ImportResult(ae.nodes, skipped: ae.skipped);
    return ImportResult(const [], skipped: ae.skipped, error: ae.error, errorArg: ae.errorArg);
  }
  return parseAetherIdentity(text);
}

ImportResult _detect(String text) {
  final t = text.trim();
  if (t.isEmpty) return const ImportResult([]);
  // aether:// links first: a link this build cannot run keeps its own explanation instead of
  // ending up as a generic "no server found".
  final ae = parseAetherLinksAll(t);
  if (ae.nodes.isNotEmpty || ae.skipped > 0) {
    // A mixed text may hold `aether://` links next to ordinary share links / JSON / YAML: the
    // links are taken out and the rest is parsed by the usual formats, then both are combined.
    final rest = [
      for (final l in t.split('\n'))
        if (!isAetherUri(l)) l,
    ].join('\n').trim();
    ImportResult? other;
    if (rest.isNotEmpty && rest != t) {
      final o = _detectNonAether(rest);
      if (o.nodes.isNotEmpty || o.skipped > 0) other = o;
    }
    final nodes = [...ae.nodes, ...?other?.nodes];
    final skipped = ae.skipped + (other?.skipped ?? 0);
    // A rejected aether:// link keeps its own explanation (even when a valid link came before it,
    // so nothing is dropped silently).
    final hasAeError = ae.error.isNotEmpty;
    return ImportResult(
      nodes,
      skipped: skipped,
      error: hasAeError ? ae.error : (other?.error ?? ''),
      errorArg: hasAeError ? ae.errorArg : (other?.errorArg ?? ''),
    );
  }
  return _detectNonAether(t);
}

/// Formats other than `aether://` links: JSON, Clash YAML, WireGuard .conf, share links, Aether
/// identity (aether.toml).
ImportResult _detectNonAether(String t) {
  // JSON: SIP008 / v2rayN vmess
  if (t.startsWith('{') || t.startsWith('[')) {
    final r = parseJsonImport(t);
    if (r.total > 0) return r;
  }
  // Clash YAML
  if (_clashRe.hasMatch(t)) {
    final r = parseClashYamlDetailed(t);
    if (r.total > 0) return r;
  }
  // WireGuard .conf blocks and share links (plain or base64)
  final subs = parseSubscription(t);
  if (subs.isNotEmpty) return ImportResult(subs);
  // Aether identity
  if (t.contains('wg_private_key')) {
    final r = parseAetherIdentity(t);
    if (r.ok) return r;
  }
  return const ImportResult([]);
}

final RegExp _clashRe = RegExp(r'^\s*proxies\s*:', multiLine: true);

String? _b64(String s) {
  try {
    var t = s.trim().replaceAll('-', '+').replaceAll('_', '/').replaceAll(RegExp(r'\s'), '');
    t = t.replaceAll('=', '');
    while (t.length % 4 != 0) {
      t += '=';
    }
    return utf8.decode(base64.decode(t), allowMalformed: true);
  } catch (_) {
    return null;
  }
}

String _str(Object? v) => v == null ? '' : '$v';
int _int(Object? v) => v is int ? v : int.tryParse(_str(v).trim()) ?? 0;
bool _bool(Object? v) => v == true || v == 'true' || v == 1 || v == '1';
String _lower(Object? v) => _str(v).trim().toLowerCase();

Map<String, dynamic> _map(Object? v) {
  if (v is! Map) return const {};
  return {for (final e in v.entries) '${e.key}': e.value};
}

List<String> _strList(Object? v) {
  if (v == null) return const [];
  if (v is List) return [for (final e in v) if (_str(e).trim().isNotEmpty) _str(e).trim()];
  final s = _str(v).trim();
  if (s.isEmpty) return const [];
  return [for (final e in s.split(',')) if (e.trim().isNotEmpty) e.trim()];
}

/// First value of a header map, matched case-insensitively (Clash uses `Host`, others `host`).
String _header(Map<String, dynamic> m, String name) {
  for (final e in m.entries) {
    if (e.key.toLowerCase() == name) {
      final v = e.value;
      return v is List ? (v.isEmpty ? '' : _str(v.first)) : _str(v);
    }
  }
  return '';
}

ImportResult _dedup(List<Node> nodes, int skipped) {
  final out = <Node>[];
  final seen = <String>{};
  for (final n in nodes) {
    if (seen.add(n.key)) out.add(n);
  }
  return ImportResult(out, skipped: skipped);
}

ImportResult _withRules(List<Node?> candidates, int skipped) {
  final out = <Node>[];
  var bad = skipped;
  for (final n in candidates) {
    if (n == null || !isValidNode(n)) {
      bad++;
    } else {
      out.add(n);
    }
  }
  return _dedup(out, bad);
}

// ───────────────────────────── JSON ─────────────────────────────

/// JSON inputs: SIP008 (`servers` list with shadowsocks servers), a v2rayN vmess object or a list
/// of them (`add` / `port` / `id` fields).
ImportResult parseJsonImport(String text) {
  Object? data;
  try {
    data = jsonDecode(text.trim());
  } catch (_) {
    return const ImportResult([]);
  }
  final out = <Node?>[];
  var skipped = 0;
  if (data is Map) {
    final m = _map(data);
    final servers = m['servers'];
    if (servers is List) {
      for (final e in servers) {
        out.add(e is Map ? _sip008(_map(e)) : null);
      }
      return _withRules(out, skipped);
    }
    if (m.containsKey('add') && m.containsKey('port')) {
      return _withRules([_vmessJson(m)], 0);
    }
    // Outbound lists of Xray/sing-box configs are full client configs, not server lists.
    return const ImportResult([]);
  }
  if (data is List) {
    for (final e in data) {
      if (e is! Map) {
        skipped++;
        continue;
      }
      final m = _map(e);
      out.add(m['servers'] is List ? null : (m.containsKey('add') ? _vmessJson(m) : _sip008(m)));
    }
    return _withRules(out, skipped);
  }
  return const ImportResult([]);
}

Node? _sip008(Map m) {
  final method = _lower(m['method']).replaceAll('chacha20-poly1305', 'chacha20-ietf-poly1305');
  final password = _str(m['password']);
  if (password.isEmpty || !isShadowsocksMethod(method)) return null;
  final plugin = _ssPlugin(_str(m['plugin']), _str(m['plugin_opts'] ?? m['pluginOpts']));
  if (plugin == null) return null;
  return Node(
    proto: Proto.shadowsocks,
    server: _str(m['server']).trim(),
    port: _int(m['server_port'] ?? m['port']),
    name: _str(m['remarks'] ?? m['name']).trim(),
    method: method,
    password: password,
    plugin: plugin.plugin,
    pluginOpts: plugin.opts,
  );
}

/// v2rayN "share" JSON: `{v, ps, add, port, id, aid, scy, net, type, host, path, tls, sni, alpn, fp}`.
Node? _vmessJson(Map m) {
  final uuid = _str(m['id']).trim();
  final netRaw = _lower(m['net']).isEmpty ? 'tcp' : _lower(m['net']);
  final net = _normNet(netRaw);
  if (uuid.isEmpty || net.isEmpty) return null;
  final tlsRaw = _lower(m['tls']);
  final security = (tlsRaw == 'tls' || tlsRaw == 'true' || tlsRaw == '1')
      ? 'tls'
      : (tlsRaw == 'reality' ? 'reality' : 'none');
  final insecure = _bool(m['allowInsecure']) || _bool(m['skip-cert-verify']);
  return Node(
    proto: Proto.vmess,
    server: _str(m['add']).trim(),
    port: _int(m['port']),
    name: _str(m['ps']).trim(),
    uuid: uuid,
    alterId: _int(m['aid']),
    vmessSecurity: _vmessCipher(_str(m['scy'])),
    network: net,
    path: net == 'grpc' ? '' : _str(m['path']),
    host: net == 'grpc' ? '' : _str(m['host']),
    serviceName: net == 'grpc' ? _str(m['path']) : '',
    security: security,
    sni: _str(m['sni']).trim(),
    alpn: _strList(m['alpn']),
    fingerprint: _str(m['fp']).trim(),
    insecure: insecure,
    realityPublicKey: _str(m['pbk'] ?? m['publicKey']),
    realityShortId: _str(m['sid']),
  );
}

String _vmessCipher(String s) {
  final v = s.trim().toLowerCase();
  const ok = {'auto', 'aes-128-gcm', 'chacha20-poly1305', 'none', 'zero'};
  if (ok.contains(v)) return v;
  return 'auto';
}

/// Normalises a transport name; '' means the app cannot build it (kcp, quic, ...).
String _normNet(String n) {
  switch (n) {
    case '':
    case 'tcp':
      return 'tcp';
    case 'ws':
    case 'websocket':
      return 'ws';
    case 'grpc':
      return 'grpc';
    case 'h2':
    case 'http':
      return 'http';
    case 'xhttp':
    case 'splithttp':
      return 'xhttp';
    case 'httpupgrade':
      return 'httpupgrade';
  }
  return '';
}

/// shadowsocks plugin name/options as the link parser hands them to the config builder.
/// Null = plugin the app cannot build.
({String plugin, String opts})? _ssPlugin(String plugin, String opts) {
  final p = plugin.trim().toLowerCase();
  final o = opts.trim();
  if (p.isEmpty || p == 'none') return (plugin: '', opts: '');
  if (p == 'obfs' || p == 'obfs-local' || p == 'simple-obfs') {
    if (o.contains('=')) return (plugin: 'obfs-local', opts: o);
    return (plugin: 'obfs-local', opts: o.isEmpty ? '' : 'obfs=$o');
  }
  if (p == 'v2ray-plugin' || p == 'v2ray') return (plugin: 'v2ray-plugin', opts: o);
  return null;
}

// ─────────────────────────── Clash YAML ───────────────────────────

/// `proxies:` of a Clash / Mihomo config. Unsupported types and entries are counted in `skipped`.
ImportResult parseClashYamlDetailed(String text) {
  Object? doc;
  try {
    doc = loadYaml(text);
  } catch (_) {
    return const ImportResult([]);
  }
  if (doc is! Map) return const ImportResult([]);
  final proxies = doc['proxies'];
  if (proxies is! List) return const ImportResult([]);
  final out = <Node?>[];
  var skipped = 0;
  for (final p in proxies) {
    if (p is! Map) {
      skipped++;
      out.add(null);
      continue;
    }
    out.add(_clashProxy(_map(p)));
  }
  return _withRules(out, skipped);
}

/// Nodes of a Clash YAML `proxies:` list.
List<Node> parseClashYaml(String text) => parseClashYamlDetailed(text).nodes;

Node? _clashProxy(Map<String, dynamic> p) {
  final type = _lower(p['type']);
  final server = _str(p['server']).trim();
  final port = _int(p['port']);
  final name = _str(p['name']).trim();
  switch (type) {
    case 'ss':
      return _clashSs(p, name, server, port);
    case 'vmess':
      return _clashVmess(p, name, server, port);
    case 'vless':
      return _clashVless(p, name, server, port);
    case 'trojan':
      return _clashTrojan(p, name, server, port);
    case 'hysteria2':
    case 'hy2':
      return _clashHy2(p, name, server, port);
    case 'tuic':
      return _clashTuic(p, name, server, port);
    case 'wireguard':
      return _clashWireguard(p, name, server, port);
  }
  return null;
}

Node? _clashSs(Map<String, dynamic> p, String name, String server, int port) {
  var method = _lower(p['cipher']);
  if (method == 'plain') method = 'none';
  final password = _str(p['password']);
  if (password.isEmpty || !isShadowsocksMethod(method)) return null;
  var plugin = '';
  var opts = '';
  final plug = _lower(p['plugin']);
  if (plug.isNotEmpty) {
    final o = _map(p['plugin-opts'] ?? p['plugin_opts']);
    if (plug == 'obfs') {
      plugin = 'obfs-local';
      final mode = _lower(o['mode']).isEmpty ? 'http' : _lower(o['mode']);
      opts = 'obfs=$mode';
      final h = _str(o['host']).trim();
      if (h.isNotEmpty) opts = '$opts;obfs-host=$h';
    } else if (plug == 'v2ray-plugin') {
      plugin = 'v2ray-plugin';
      final mode = _lower(o['mode']).isEmpty ? 'websocket' : _lower(o['mode']);
      final parts = <String>['mode=$mode'];
      if (_bool(o['tls'])) parts.add('tls');
      final h = _str(o['host']).trim();
      if (h.isNotEmpty) parts.add('host=$h');
      final path = _str(o['path']).trim();
      if (path.isNotEmpty) parts.add('path=$path');
      opts = parts.join(';');
    } else {
      return null; // shadow-tls / restls / gost: not supported by the config builder
    }
  }
  return Node(
    proto: Proto.shadowsocks,
    server: server,
    port: port,
    name: name,
    method: method,
    password: password,
    plugin: plugin,
    pluginOpts: opts,
  );
}

/// Transport fields shared by Clash vmess / vless / trojan entries.
({String network, String path, String host, String serviceName}) _clashTransport(Map<String, dynamic> p) {
  final net = _clashNet(p);
  final ws = _map(p['ws-opts']);
  final grpc = _map(p['grpc-opts']);
  final h2 = _map(p['h2-opts']);
  final http = _map(p['http-opts']);
  var host = '', path = '', service = '';
  switch (net) {
    case 'ws':
    case 'httpupgrade':
      path = _str(ws['path']).trim();
      host = _header(_map(ws['headers']), 'host');
    case 'grpc':
      service = _str(grpc['grpc-service-name']).trim();
    case 'http':
      final h2p = _str(h2['path']).trim();
      final httpPath = http['path'];
      path = h2p.isNotEmpty ? h2p : (httpPath is List ? _firstOf(httpPath) : _str(httpPath).trim());
      final hosts = _strList(h2['host']);
      host = hosts.isNotEmpty ? hosts.join(',') : _header(_map(http['headers']), 'host');
    case 'xhttp':
      final x = _map(p['xhttp-opts']);
      path = _str(x['path']).trim();
      host = _str(x['host']).trim();
  }
  return (network: net, path: path, host: host, serviceName: service);
}

String _firstOf(Object? v) => _strList(v).isEmpty ? '' : _strList(v).first;

String _clashNet(Map<String, dynamic> p) {
  final raw = _lower(p['network']).isEmpty ? 'tcp' : _lower(p['network']);
  return _normNet(raw);
}

({String security, String sni, String fp, bool insecure, String pbk, String sid, List<String> alpn}) _clashTls(
    Map<String, dynamic> p,
    {bool defaultTls = false}) {
  final ro = _map(p['reality-opts']);
  final pbk = _str(ro['public-key']).trim();
  final hasReality = pbk.isNotEmpty;
  final tlsOn = defaultTls || _bool(p['tls']) || hasReality;
  final security = hasReality ? 'reality' : (tlsOn ? 'tls' : 'none');
  return (
    security: security,
    sni: _str(p['servername'] ?? p['sni']).trim(),
    fp: _str(p['client-fingerprint']).trim(),
    insecure: _bool(p['skip-cert-verify']),
    pbk: pbk,
    sid: _str(ro['short-id']).trim(),
    alpn: _strList(p['alpn']),
  );
}

Node? _clashVmess(Map<String, dynamic> p, String name, String server, int port) {
  final uuid = _str(p['uuid']).trim();
  if (uuid.isEmpty) return null;
  final tr = _clashTransport(p);
  if (tr.network.isEmpty) return null;
  final t = _clashTls(p);
  final ws = _map(p['ws-opts']);
  var alterId = _int(p['alterId']);
  if (alterId < 0) alterId = 0;
  return Node(
    proto: Proto.vmess,
    server: server,
    port: port,
    name: name,
    uuid: uuid,
    alterId: alterId,
    vmessSecurity: _vmessCipher(_lower(p['cipher'])),
    network: tr.network,
    path: tr.path,
    host: tr.host,
    serviceName: tr.serviceName,
    security: t.security,
    sni: t.sni,
    alpn: t.alpn,
    fingerprint: t.fp,
    insecure: t.insecure,
    earlyData: _int(ws['max-early-data']),
    earlyDataHeader: _str(ws['early-data-header-name']),
  );
}

Node? _clashVless(Map<String, dynamic> p, String name, String server, int port) {
  final uuid = _str(p['uuid']).trim();
  if (uuid.isEmpty) return null;
  final tr = _clashTransport(p);
  if (tr.network.isEmpty) return null;
  final t = _clashTls(p);
  return Node(
    proto: Proto.vless,
    server: server,
    port: port,
    name: name,
    uuid: uuid,
    flow: _str(p['flow']).trim(),
    network: tr.network,
    path: tr.path,
    host: tr.host,
    serviceName: tr.serviceName,
    security: t.security,
    sni: t.sni,
    alpn: t.alpn,
    fingerprint: t.fp,
    insecure: t.insecure,
    realityPublicKey: t.pbk,
    realityShortId: t.sid,
    xhttpMode: _lower(_map(p['xhttp-opts'])['mode']),
  );
}

Node? _clashTrojan(Map<String, dynamic> p, String name, String server, int port) {
  final password = _str(p['password']);
  if (password.isEmpty) return null;
  final tr = _clashTransport(p);
  if (tr.network.isEmpty) return null;
  final t = _clashTls(p, defaultTls: true);
  return Node(
    proto: Proto.trojan,
    server: server,
    port: port,
    name: name,
    password: password,
    network: tr.network,
    path: tr.path,
    host: tr.host,
    serviceName: tr.serviceName,
    security: t.security,
    sni: t.sni,
    alpn: t.alpn,
    fingerprint: t.fp,
    insecure: t.insecure,
    realityPublicKey: t.pbk,
    realityShortId: t.sid,
  );
}

Node? _clashHy2(Map<String, dynamic> p, String name, String server, int port) {
  final obfs = _lower(p['obfs']);
  return Node(
    proto: Proto.hysteria2,
    server: server,
    port: port,
    name: name,
    password: _str(p['password']),
    sni: _str(p['sni']).trim(),
    alpn: _strList(p['alpn']),
    insecure: _bool(p['skip-cert-verify']),
    obfs: obfs == 'salamander' ? 'salamander' : '',
    obfsPassword: _str(p['obfs-password']),
    ports: _str(p['ports'] ?? p['mport']).trim(),
  );
}

Node? _clashTuic(Map<String, dynamic> p, String name, String server, int port) {
  final uuid = _str(p['uuid']).trim();
  if (uuid.isEmpty) return null;
  return Node(
    proto: Proto.tuic,
    server: server,
    port: port,
    name: name,
    uuid: uuid,
    password: _str(p['password']),
    sni: _str(p['sni']).trim(),
    alpn: _strList(p['alpn']),
    insecure: _bool(p['skip-cert-verify']),
    congestion: _lower(p['congestion-controller']),
    udpRelayMode: _lower(p['udp-relay-mode']),
  );
}

Node? _clashWireguard(Map<String, dynamic> p, String name, String server, int port) {
  var priv = _str(p['private-key']).trim();
  var pub = _str(p['public-key']).trim();
  var psk = _str(p['pre-shared-key']).trim();
  var srv = server;
  var prt = port;
  final peers = p['peers'];
  if (peers is List && peers.isNotEmpty && peers.first is Map) {
    final m = _map(peers.first);
    if (pub.isEmpty) pub = _str(m['public-key']).trim();
    if (psk.isEmpty) psk = _str(m['pre-shared-key']).trim();
    if (srv.isEmpty) srv = _str(m['server']).trim();
    if (prt == 0) prt = _int(m['port']);
  }
  final addrs = <String>[];
  final ip = _str(p['ip']).trim();
  final ipv6 = _str(p['ipv6']).trim();
  if (ip.isNotEmpty) addrs.addAll(normalizeWgAddresses(ip));
  if (ipv6.isNotEmpty) addrs.addAll(normalizeWgAddresses(ipv6));
  final resRaw = p['reserved'];
  final res = resRaw is List
      ? parseReserved(resRaw.map((e) => _str(e)).join(','))
      : parseReserved(_str(resRaw));
  return makeWireguardNode(
    name: name,
    host: srv,
    port: prt,
    privateKey: priv,
    publicKey: pub,
    psk: psk,
    addresses: addrs,
    reserved: res,
    mtu: _int(p['mtu']),
  );
}

// ─────────────────────────── Aether identity ───────────────────────────

/// Aether keeps its registration in a small TOML file (`aether.toml`). The WireGuard identity
/// inside it becomes one WireGuard node (WARP gateway); MASQUE-only files without a WG key are
/// rejected.
ImportResult parseAetherIdentity(String text) {
  final t = _tomlTop(text);
  final priv = (t['wg_private_key'] ?? '').trim();
  final pub = (t['wg_peer_public_key'] ?? '').trim();
  if (!isWireguardKey(priv) || !isWireguardKey(pub)) return const ImportResult([]);
  final reserved = parseReserved((t['client_id'] ?? t['reserved'] ?? '').trim());
  final addrs = <String>[];
  final v4 = (t['ipv4'] ?? '').trim();
  final v6 = (t['ipv6'] ?? '').trim();
  if (v4.isNotEmpty) addrs.addAll(normalizeWgAddresses(v4));
  if (v6.isNotEmpty) addrs.addAll(normalizeWgAddresses(v6));
  // Default Cloudflare WARP endpoint when the identity does not pin one.
  var host = '162.159.192.1';
  var port = 2408;
  final ep = _splitHostPort((t['assigned_endpoint'] ?? '').trim());
  if (ep != null) {
    host = ep.$1;
    port = ep.$2;
  }
  final n = makeWireguardNode(
    name: 'Aether (WARP)',
    host: host,
    port: port,
    privateKey: priv,
    publicKey: pub,
    reserved: reserved,
    addresses: addrs,
    mtu: 1280,
  );
  return n == null ? const ImportResult([]) : ImportResult([n]);
}

(String, int)? _splitHostPort(String s) {
  if (s.isEmpty) return null;
  var host = s;
  var portStr = '';
  if (s.startsWith('[')) {
    final e = s.indexOf(']');
    if (e < 0) return null;
    host = s.substring(1, e);
    if (e + 1 < s.length && s[e + 1] == ':') portStr = s.substring(e + 2);
  } else if (':'.allMatches(s).length == 1) {
    final i = s.lastIndexOf(':');
    host = s.substring(0, i);
    portStr = s.substring(i + 1);
  }
  final port = portStr.isEmpty ? 2408 : int.tryParse(portStr);
  if (port == null || port < 1 || port > 65535 || host.isEmpty) return null;
  return (host, port);
}

/// Top-level `key = value` pairs of a TOML document (sections, comments and multi-line strings
/// are skipped). Enough for Aether's flat identity file.
Map<String, String> _tomlTop(String text) {
  final out = <String, String>{};
  var section = '';
  String? multiEnd;
  for (final raw in text.split(RegExp(r'\r?\n'))) {
    final line = raw.trim();
    if (multiEnd != null) {
      if (line.contains(multiEnd)) multiEnd = null;
      continue;
    }
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('[')) {
      section = line;
      continue;
    }
    final eq = line.indexOf('=');
    if (eq < 0) continue;
    final key = line.substring(0, eq).trim().toLowerCase();
    final val = line.substring(eq + 1).trim();
    if (val.startsWith('"""') || val.startsWith("'''")) {
      final end = val.substring(0, 3);
      final rest = val.substring(3);
      if (!rest.contains(end)) multiEnd = end;
      if (section.isEmpty) out[key] = rest.contains(end) ? rest.substring(0, rest.indexOf(end)) : '';
      continue;
    }
    if (section.isNotEmpty) continue;
    out[key] = _tomlValue(val);
  }
  return out;
}

String _tomlValue(String v) {
  // strip a trailing comment that is outside quotes
  var quote = '';
  var cut = v.length;
  for (var i = 0; i < v.length; i++) {
    final c = v[i];
    if (quote.isNotEmpty) {
      if (c == '\\' && quote == '"') {
        i++;
      } else if (c == quote) {
        quote = '';
      }
    } else if (c == '"' || c == "'") {
      quote = c;
    } else if (c == '#') {
      cut = i;
      break;
    }
  }
  final s = v.substring(0, cut).trim();
  if (s.startsWith('"') && s.endsWith('"') && s.length >= 2) {
    try {
      return (jsonDecode(s) as String).trim();
    } catch (_) {
      return s.substring(1, s.length - 1);
    }
  }
  if (s.startsWith("'") && s.endsWith("'") && s.length >= 2) return s.substring(1, s.length - 1);
  return s;
}

// ─────────────────────────── Manual server ───────────────────────────

/// Raw fields of the "Add manually" form (all text, parsed/validated by [manualToNode]).
class ManualServer {
  const ManualServer({
    required this.proto,
    required this.server,
    required this.port,
    this.name = '',
    this.uuid = '',
    this.password = '',
    this.method = '',
    this.flow = '',
    this.alterId = '',
    this.vmessSecurity = 'auto',
    this.network = 'tcp',
    this.path = '',
    this.host = '',
    this.serviceName = '',
    this.security = 'none',
    this.sni = '',
    this.alpn = '',
    this.fingerprint = '',
    this.insecure = false,
    this.realityPublicKey = '',
    this.realityShortId = '',
    this.obfs = '',
    this.obfsPassword = '',
    this.ports = '',
    this.plugin = '',
    this.pluginOpts = '',
    this.privateKey = '',
    this.peerPublicKey = '',
    this.preSharedKey = '',
    this.addresses = '',
    this.reserved = '',
    this.mtu = '',
    this.congestion = '',
    this.udpRelayMode = '',
    this.xhttpMode = '',
  });

  final Proto proto;
  final String server;
  final String port;
  final String name;
  final String uuid;
  final String password;
  final String method;
  final String flow;
  final String alterId;
  final String vmessSecurity;
  final String network;
  final String path;
  final String host;
  final String serviceName;
  final String security;
  final String sni;
  final String alpn;
  final String fingerprint;
  final bool insecure;
  final String realityPublicKey;
  final String realityShortId;
  final String obfs;
  final String obfsPassword;
  final String ports;
  final String plugin;
  final String pluginOpts;
  final String privateKey;
  final String peerPublicKey;
  final String preSharedKey;
  final String addresses;
  final String reserved;
  final String mtu;
  final String congestion;
  final String udpRelayMode;
  final String xhttpMode;
}

/// Validates the manual form and builds a [Node]; null = something required is wrong.
Node? manualToNode(ManualServer m) {
  final server = m.server.trim();
  final port = int.tryParse(m.port.trim()) ?? 0;
  if (server.isEmpty || server.contains(' ') || port < 1 || port > 65535) return null;
  final proto = m.proto;
  final name = m.name.trim().isEmpty ? '${proto.name} · $server' : m.name.trim();
  final netRaw = m.network.trim().isEmpty ? 'tcp' : m.network.trim().toLowerCase();
  final routed = proto == Proto.vless || proto == Proto.vmess || proto == Proto.trojan;
  final net = routed ? _normNet(netRaw) : 'tcp';
  if (net.isEmpty) return null;
  final security = (proto == Proto.trojan) ? (m.security == 'reality' ? 'reality' : 'tls') : m.security;
  final alpn = [for (final a in m.alpn.split(',')) if (a.trim().isNotEmpty) a.trim()];
  final tls = security == 'tls' || security == 'reality';
  final reality = security == 'reality';
  if (reality && (m.realityPublicKey.trim().isEmpty || m.realityShortId.length > 16)) return null;
  Node? n;
  switch (proto) {
    case Proto.vless:
      if (m.uuid.trim().isEmpty) return null;
      n = Node(
        proto: Proto.vless,
        server: server,
        port: port,
        name: name,
        uuid: m.uuid.trim(),
        flow: m.flow.trim(),
        network: net,
        path: net == 'grpc' ? '' : m.path.trim(),
        host: net == 'grpc' ? '' : m.host.trim(),
        serviceName: net == 'grpc' ? m.serviceName.trim() : '',
        security: tls ? security : 'none',
        sni: m.sni.trim(),
        alpn: alpn,
        fingerprint: m.fingerprint.trim(),
        insecure: m.insecure,
        realityPublicKey: reality ? m.realityPublicKey.trim() : '',
        realityShortId: reality ? m.realityShortId.trim() : '',
        xhttpMode: net == 'xhttp' ? m.xhttpMode.trim() : '',
      );
    case Proto.vmess:
      if (m.uuid.trim().isEmpty) return null;
      n = Node(
        proto: Proto.vmess,
        server: server,
        port: port,
        name: name,
        uuid: m.uuid.trim(),
        alterId: int.tryParse(m.alterId.trim()) ?? 0,
        vmessSecurity: _vmessCipher(m.vmessSecurity),
        network: net,
        path: net == 'grpc' ? '' : m.path.trim(),
        host: net == 'grpc' ? '' : m.host.trim(),
        serviceName: net == 'grpc' ? m.serviceName.trim() : '',
        security: security == 'tls' ? 'tls' : 'none',
        sni: m.sni.trim(),
        alpn: alpn,
        fingerprint: m.fingerprint.trim(),
        insecure: m.insecure,
      );
    case Proto.trojan:
      if (m.password.isEmpty) return null;
      n = Node(
        proto: Proto.trojan,
        server: server,
        port: port,
        name: name,
        password: m.password,
        network: net,
        path: net == 'grpc' ? '' : m.path.trim(),
        host: net == 'grpc' ? '' : m.host.trim(),
        serviceName: net == 'grpc' ? m.serviceName.trim() : '',
        security: security,
        sni: m.sni.trim(),
        alpn: alpn,
        fingerprint: m.fingerprint.trim(),
        insecure: m.insecure,
        realityPublicKey: reality ? m.realityPublicKey.trim() : '',
        realityShortId: reality ? m.realityShortId.trim() : '',
      );
    case Proto.shadowsocks:
      var method = m.method.trim().toLowerCase();
      if (method == 'chacha20-poly1305') method = 'chacha20-ietf-poly1305';
      if (!isShadowsocksMethod(method) || m.password.isEmpty) return null;
      final plugin = _ssPlugin(m.plugin, m.pluginOpts);
      if (plugin == null) return null;
      n = Node(
        proto: Proto.shadowsocks,
        server: server,
        port: port,
        name: name,
        method: method,
        password: m.password,
        plugin: plugin.plugin,
        pluginOpts: plugin.opts,
      );
    case Proto.hysteria2:
      final obfs = m.obfs.trim().toLowerCase();
      if (obfs.isNotEmpty && obfs != 'salamander') return null;
      if (obfs == 'salamander' && m.obfsPassword.isEmpty) return null;
      n = Node(
        proto: Proto.hysteria2,
        server: server,
        port: port,
        name: name,
        password: m.password,
        sni: m.sni.trim(),
        alpn: alpn,
        insecure: m.insecure,
        obfs: obfs == 'salamander' ? 'salamander' : '',
        obfsPassword: obfs == 'salamander' ? m.obfsPassword : '',
        ports: m.ports.trim(),
      );
    case Proto.tuic:
      if (m.uuid.trim().isEmpty || m.password.isEmpty) return null;
      final cong = m.congestion.trim().toLowerCase();
      final udp = m.udpRelayMode.trim().toLowerCase();
      n = Node(
        proto: Proto.tuic,
        server: server,
        port: port,
        name: name,
        uuid: m.uuid.trim(),
        password: m.password,
        sni: m.sni.trim(),
        alpn: alpn,
        insecure: m.insecure,
        congestion: const {'bbr', 'cubic', 'new_reno'}.contains(cong) ? cong : '',
        udpRelayMode: const {'native', 'quic'}.contains(udp) ? udp : '',
      );
    case Proto.wireguard:
      n = makeWireguardNode(
        name: name,
        host: server,
        port: port,
        privateKey: m.privateKey.trim(),
        publicKey: m.peerPublicKey.trim(),
        psk: m.preSharedKey.trim(),
        addresses: normalizeWgAddresses(m.addresses),
        reserved: parseReserved(m.reserved),
        mtu: int.tryParse(m.mtu.trim()) ?? 0,
      );
    // `aether://` links never reach the manual form (v2.2.1): they have their own parser
    // (aether_uri.dart) and are not mihomo proxies.
    case Proto.aether:
      return null;
  }
  return n != null && isValidNode(n) ? n : null;
}
