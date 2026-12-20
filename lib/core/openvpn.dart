// OpenVPN engine (v2.1.0): public VPN Gate servers, kept up to date in the background.
//
// Server sources, tried in order (the first that yields usable configs wins; the last good list is
// cached and used when every source fails):
//  1. GeorgeXie2333/vpngate-list-mirror (MIT): `pool/servers.json`, a session-verified pool that
//     the project re-probes every 30 minutes; one config per server under `pool/configs/<sha>.json`
//     (sha-256 checked). GitHub raw first, then the jsDelivr CDNs. `data/servers.json` (latest
//     VPN Gate snapshot with inline configs) is the fallback inside this source.
//  2. 0x1381/ovpn-pipeline: `json/servers.json` + `configs/<name>.ovpn` (reachability-tested).
//  3. The official VPN Gate API (CSV, `OpenVPN_ConfigData_Base64` column), last resort.
//
// Configs are data: [sanitizeOvpn] keeps an allow-list of client directives and drops anything
// that could run a program or touch files/routes (up/down/script-security/plugin/...). The native
// engine (cores/ovpn, libovpn.so) sanitises again before use.
import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;
import 'package:shared_preferences/shared_preferences.dart';

import 'net.dart';

/// How often the server list is refreshed while the app is open (and on connect when older).
const Duration kOvpnRefreshEvery = Duration(minutes: 30);

/// Candidates handed to the engine per connect (it tries 4 at a time, keeps the others as spares).
const int kOvpnCandidates = 16;

/// Servers kept (with configs) in the cache.
const int kOvpnKeep = 40;

/// VPN Gate's shared login (servers that ask for auth-user-pass accept vpn / vpn).
const String kVpnGateUser = 'vpn';
const String kVpnGatePass = 'vpn';

const String _poolRepo = 'GeorgeXie2333/vpngate-list-mirror';
const String _pipeRepo = '0x1381/ovpn-pipeline';

/// Bases of the GeorgeXie2333 mirror (raw GitHub, then the jsDelivr CDNs).
const List<String> kPoolBases = [
  'https://raw.githubusercontent.com/$_poolRepo/main',
  'https://cdn.jsdelivr.net/gh/$_poolRepo@latest',
  'https://fastly.jsdelivr.net/gh/$_poolRepo@latest',
  'https://gcore.jsdelivr.net/gh/$_poolRepo@latest',
  'https://testingcf.jsdelivr.net/gh/$_poolRepo@latest',
  'https://quantil.jsdelivr.net/gh/$_poolRepo@latest',
];

/// Bases of 0x1381/ovpn-pipeline.
const List<String> kPipelineBases = [
  'https://raw.githubusercontent.com/$_pipeRepo/main',
  'https://cdn.jsdelivr.net/gh/$_pipeRepo@main',
  'https://fastly.jsdelivr.net/gh/$_pipeRepo@main',
];

/// Official VPN Gate API (CSV).
const List<String> kVpnGateApi = ['http://www.vpngate.net/api/iphone/', 'https://www.vpngate.net/api/iphone/'];

/// One OpenVPN server.
class OvpnServer {
  const OvpnServer({
    required this.id,
    required this.country,
    required this.host,
    required this.port,
    required this.proto,
    this.pingMs,
    this.speedBps,
    this.score,
    this.verified = false,
    this.config,
    this.configRef,
    this.configSha,
    this.source = '',
  });

  /// Stable id (`<ip>-<proto>-<port>`), shared with the engine's "active=" log line.
  final String id;

  /// ISO country code (upper case), '' when unknown.
  final String country;
  final String host;
  final int port;

  /// tcp | udp
  final String proto;
  final int? pingMs;
  final int? speedBps;
  final double? score;

  /// The source checked that a real VPN session works (GeorgeXie2333 pool "verified").
  final bool verified;

  /// Sanitised config text (null until fetched).
  final String? config;

  /// Where the config is fetched from (path below the source base), when not inline.
  final String? configRef;

  /// Expected sha-256 (hex) of the original config text, when the source publishes it.
  final String? configSha;
  final String source;

  String get label => '${country.isEmpty ? '??' : country} $host $proto/$port';

  OvpnServer copyWith({String? config}) => OvpnServer(
        id: id,
        country: country,
        host: host,
        port: port,
        proto: proto,
        pingMs: pingMs,
        speedBps: speedBps,
        score: score,
        verified: verified,
        config: config ?? this.config,
        configRef: configRef,
        configSha: configSha,
        source: source,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'cc': country,
        'host': host,
        'port': port,
        'proto': proto,
        if (pingMs != null) 'ping': pingMs,
        if (speedBps != null) 'speed': speedBps,
        if (score != null) 'score': score,
        'verified': verified,
        if (config != null) 'config': config,
        'source': source,
      };

  static OvpnServer? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], host = j['host'], port = j['port'], proto = j['proto'];
    if (id is! String || host is! String || port is! int || proto is! String) return null;
    return OvpnServer(
      id: id,
      country: j['cc'] is String ? j['cc'] as String : '',
      host: host,
      port: port,
      proto: proto,
      pingMs: j['ping'] is int ? j['ping'] as int : null,
      speedBps: j['speed'] is int ? j['speed'] as int : null,
      score: j['score'] is num ? (j['score'] as num).toDouble() : null,
      verified: j['verified'] == true,
      config: j['config'] is String ? j['config'] as String : null,
      source: j['source'] is String ? j['source'] as String : '',
    );
  }
}

String ovpnId(String host, String proto, int port) => '$host-$proto-$port';

/// Result of [sanitizeOvpn].
class OvpnConfig {
  const OvpnConfig(this.text, {required this.host, required this.port, required this.proto, required this.cipher, this.dropped = const []});
  final String text;
  final String host;
  final int port;
  final String proto;
  final String cipher;

  /// Directives removed because they could run code or touch the device (reported, never used).
  final List<String> dropped;
}

const List<String> kOvpnCiphers = ['AES-128-CBC', 'AES-192-CBC', 'AES-256-CBC', 'AES-128-GCM', 'AES-192-GCM', 'AES-256-GCM'];
const List<String> _auths = ['SHA1', 'SHA256', 'SHA512'];

const Set<String> _allowed = {
  'client', 'dev', 'proto', 'remote', 'cipher', 'data-ciphers', 'data-ciphers-fallback', 'ncp-ciphers', 'auth',
  'resolv-retry', 'nobind', 'persist-key', 'persist-tun', 'verb', 'auth-user-pass', 'comp-lzo', 'compress',
  'tls-version-max', 'remote-cert-tls', 'tls-client', 'key-direction', 'float', 'auth-nocache',
  'mute-replay-warnings',
};

/// Directives that could run programs, read/write files or change the device's network; always
/// removed (also everything else that is not in the allow-list).
const Set<String> kOvpnDangerous = {
  'up', 'down', 'script-security', 'plugin', 'route-up', 'route-pre-down', 'ipchange', 'learn-address',
  'tls-verify', 'auth-user-pass-verify', 'client-connect', 'client-disconnect', 'management', 'log',
  'log-append', 'status', 'writepid', 'cd', 'chroot', 'config', 'daemon', 'setenv', 'setenv-safe', 'iproute',
  'ifconfig', 'route', 'dhcp-option', 'redirect-gateway', 'http-proxy', 'socks-proxy', 'tmp-dir', 'user',
  'group', 'down-pre', 'up-delay', 'up-restart', 'dev-node', 'lladdr', 'pull-filter', 'askpass', 'crl-verify',
  'capath', 'extra-certs', 'tls-export-cert',
};

const Set<String> _inlineKept = {'ca', 'cert', 'key'};
const Set<String> _inlineRejected = {'tls-auth', 'tls-crypt', 'tls-crypt-v2', 'pkcs12'};

final RegExp _hostRe = RegExp(r'^[A-Za-z0-9.-]{1,253}$');
final RegExp _ipv4Re = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$');

bool _validHost(String h) {
  final m = _ipv4Re.firstMatch(h);
  if (m != null) return [for (var i = 1; i <= 4; i++) int.parse(m.group(i)!)].every((v) => v <= 255);
  return _hostRe.hasMatch(h) && h.contains('.') && !h.contains('..') && !h.contains(':');
}

/// Cleans an OpenVPN client config (same rules as cores/ovpn/sanitize.go). Returns null when the
/// config is not usable by the engine (no remote, tap, tls-auth / tls-crypt, real compression ...).
/// The cipher falls back to the first supported data-cipher, then data-ciphers-fallback, then
/// AES-128-CBC (VPN Gate's).
OvpnConfig? sanitizeOvpn(String raw) {
  String? proto, host, cipher, dataCiphers, fallback, auth;
  int? port;
  final blocks = <String>[];
  final extra = <String>[];
  final dropped = <String>[];
  String? inBlock;
  final buf = <String>[];
  for (final l in raw.replaceAll('\r', '').split('\n')) {
    final line = l.trim();
    if (inBlock != null) {
      if (line.toLowerCase() == '</$inBlock>') {
        if (_inlineKept.contains(inBlock)) blocks.add('<$inBlock>\n${buf.join('\n')}\n</$inBlock>');
        inBlock = null;
        buf.clear();
      } else if (line.isNotEmpty && _inlineKept.contains(inBlock)) {
        buf.add(line);
      }
      continue;
    }
    if (line.isEmpty || line.startsWith('#') || line.startsWith(';')) continue;
    if (line.startsWith('<') && line.endsWith('>') && !line.startsWith('</')) {
      final tag = line.substring(1, line.length - 1).toLowerCase();
      if (_inlineRejected.contains(tag)) return null;
      inBlock = tag;
      continue;
    }
    final f = line.split(RegExp(r'\s+'));
    final key = f.first.replaceFirst(RegExp('^--'), '').toLowerCase();
    final args = f.sublist(1);
    if (!_allowed.contains(key)) {
      if (kOvpnDangerous.contains(key)) dropped.add(key);
      continue;
    }
    switch (key) {
      case 'dev':
        if (args.isEmpty || !args.first.toLowerCase().startsWith('tun')) return null;
      case 'proto':
        if (args.isEmpty) return null;
        final p = _proto(args.first);
        if (p == null) return null;
        proto = p;
      case 'remote':
        if (host != null || args.isEmpty) continue;
        host = args[0];
        port = 1194;
        if (args.length >= 2) {
          final p = int.tryParse(args[1]);
          if (p == null || p < 1 || p > 65535) return null;
          port = p;
        }
        if (args.length >= 3) proto = _proto(args[2]) ?? proto;
      case 'cipher':
        if (args.isNotEmpty) cipher = args.first.toUpperCase();
      case 'data-ciphers' || 'ncp-ciphers':
        if (args.isNotEmpty) dataCiphers = args.first.toUpperCase();
      case 'data-ciphers-fallback':
        if (args.isNotEmpty) fallback = args.first.toUpperCase();
      case 'auth':
        if (args.isNotEmpty) {
          final a = args.first.toUpperCase() == 'SHA' ? 'SHA1' : args.first.toUpperCase();
          if (!_auths.contains(a)) return null;
          auth = a;
        }
      case 'comp-lzo':
        if (args.isNotEmpty && args.first.toLowerCase() == 'no') extra.add('comp-lzo no');
      case 'compress':
        if (args.isEmpty || args.first.toLowerCase() == 'stub') {
          extra.add(args.isEmpty ? 'compress' : 'compress stub');
        } else {
          return null;
        }
    }
  }
  if (inBlock != null || host == null || port == null || !_validHost(host)) return null;
  if (blocks.length < 3) return null; // ca + cert + key (VPN Gate always ships all three)
  proto ??= 'udp';
  final String chosen;
  if (cipher != null && kOvpnCiphers.contains(cipher)) {
    chosen = cipher;
  } else {
    final dc = (dataCiphers ?? '').split(':').where(kOvpnCiphers.contains).firstOrNull;
    chosen = dc ?? (fallback != null && kOvpnCiphers.contains(fallback) ? fallback : 'AES-128-CBC');
  }
  final text = [
    'client',
    'dev tun',
    'proto $proto',
    'remote $host $port',
    'cipher $chosen',
    'data-ciphers $chosen:AES-128-CBC',
    'auth ${auth ?? 'SHA1'}',
    'nobind',
    ...extra,
    ...blocks,
  ].join('\n');
  return OvpnConfig('$text\n', host: host, port: port, proto: proto, cipher: chosen, dropped: dropped);
}

String? _proto(String p) => switch (p.toLowerCase()) {
      'tcp' || 'tcp-client' || 'tcp4' || 'tcp4-client' => 'tcp',
      'udp' || 'udp4' => 'udp',
      _ => null,
    };

String _sha256Hex(String s) => crypto.sha256.convert(utf8.encode(s)).toString();

String _cc(Object? v) {
  final s = v is String ? v.trim().toUpperCase() : '';
  return RegExp(r'^[A-Z]{2}$').hasMatch(s) ? s : '';
}

int? _int(Object? v) => v is int ? v : (v is num ? v.round() : (v is String ? int.tryParse(v) : null));
double? _dbl(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);

/// Decodes a base64 config into text (null when not base64 / not text).
String? _b64(Object? v) {
  if (v is! String || v.isEmpty) return null;
  try {
    return utf8.decode(base64.decode(base64.normalize(v.replaceAll(RegExp(r'\s'), ''))), allowMalformed: true);
  } catch (_) {
    return null;
  }
}

/// GeorgeXie2333 `pool/servers.json`: servers with their probe results; configs are fetched
/// separately ([OvpnServer.configRef]). Only servers whose last VPN probe passed (verified), or
/// that were not probed yet and are still in VPN Gate's latest list, are kept.
List<OvpnServer> parsePoolServers(String body) {
  final j = jsonDecode(body);
  final list = j is Map ? j['servers'] : null;
  if (list is! List) return const [];
  final out = <OvpnServer>[];
  for (final s in list) {
    if (s is! Map) continue;
    final ip = s['ip'];
    if (ip is! String || !_validHost(ip)) continue;
    final probe = s['vpn_probe'] is Map ? s['vpn_probe'] as Map : const {};
    final status = probe['status'];
    final verified = status == 'verified';
    if (!verified && !(status == 'unknown' && s['present_in_latest_source'] == true)) continue;
    final targets = s['probe_targets'];
    final t0 = targets is List && targets.isNotEmpty && targets.first is Map ? targets.first as Map : const {};
    final port = _int(t0['port']);
    final proto = _proto('${probe['protocol'] ?? ''}') ?? (s['probe_reason'] == 'udp' ? 'udp' : 'tcp');
    final cfg = s['config'] is Map ? s['config'] as Map : const {};
    final path = cfg['path'];
    final sha = s['openvpn_config_sha256'];
    if (port == null || path is! String || !RegExp(r'^pool/configs/[0-9a-f]{64}\.json$').hasMatch(path)) continue;
    out.add(OvpnServer(
      id: ovpnId(ip, proto, port),
      country: _cc(s['country_code']),
      host: ip,
      port: port,
      proto: proto,
      pingMs: _int(probe['connect_ms']) ?? _int(s['ping_ms']),
      speedBps: _int(s['speed_bps']),
      score: _dbl(s['score']),
      verified: verified,
      configRef: path,
      configSha: sha is String ? sha : null,
      source: 'pool',
    ));
  }
  return out;
}

/// sha-256 of `pool/servers.json` from GeorgeXie2333 `pool/latest.json`, null when absent.
String? parsePoolLatestSha(String body) {
  final j = jsonDecode(body);
  final f = j is Map && j['files'] is Map ? (j['files'] as Map)['pool/servers.json'] : null;
  final sha = f is Map ? f['sha256'] : null;
  return sha is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(sha) ? sha : null;
}

/// GeorgeXie2333 `pool/configs/<sha>.json` → config text (sha-256 checked when [sha] is given).
String? parsePoolConfig(String body, {String? sha}) {
  final j = jsonDecode(body);
  if (j is! Map) return null;
  final text = _b64(j['openvpn_config_base64']);
  if (text == null) return null;
  if (sha != null && _sha256Hex(text) != sha) return null;
  return text;
}

/// Builds a server from a raw config (proto / host / port read from it). Null when unusable.
OvpnServer? serverFromConfig(String raw,
    {required String country, required String source, int? pingMs, int? speedBps, double? score, bool verified = false}) {
  final c = sanitizeOvpn(raw);
  if (c == null) return null;
  return OvpnServer(
    id: ovpnId(c.host, c.proto, c.port),
    country: country,
    host: c.host,
    port: c.port,
    proto: c.proto,
    pingMs: pingMs,
    speedBps: speedBps,
    score: score,
    verified: verified,
    config: c.text,
    source: source,
  );
}

/// GeorgeXie2333 `data/servers.json` (VPN Gate snapshot, configs inline).
List<OvpnServer> parseDataServers(String body) {
  final j = jsonDecode(body);
  final list = j is Map ? j['servers'] : null;
  if (list is! List) return const [];
  return [
    for (final s in list)
      if (s is Map)
        if (_b64(s['openvpn_config_base64']) case final text?)
          ?serverFromConfig(text,
              country: _cc(s['country_code']),
              source: 'data',
              pingMs: _int(s['ping_ms']),
              speedBps: _int(s['speed_bps']),
              score: _dbl(s['score'])),
  ];
}

/// 0x1381/ovpn-pipeline `json/servers.json`: index; configs at `configs/<name>`.
List<OvpnServer> parsePipelineServers(String body) {
  final j = jsonDecode(body);
  final list = j is Map ? j['servers'] : null;
  if (list is! List) return const [];
  final out = <OvpnServer>[];
  for (final s in list) {
    if (s is! Map) continue;
    final ip = s['ip'], name = s['name'];
    final port = _int(s['port']);
    final proto = _proto('${s['proto'] ?? ''}');
    if (ip is! String || !_validHost(ip) || port == null || proto == null) continue;
    if (name is! String || !RegExp(r'^[A-Za-z0-9_.-]{1,80}\.ovpn$').hasMatch(name)) continue;
    final speed = _dbl(s['speedMbps']);
    out.add(OvpnServer(
      id: ovpnId(ip, proto, port),
      country: _cc(s['countryCC']),
      host: ip,
      port: port,
      proto: proto,
      pingMs: _int(s['ping']),
      speedBps: speed == null ? null : (speed * 1e6).round(),
      score: _dbl(s['score']),
      verified: true, // the pipeline lists only servers its probe reached
      configRef: 'configs/$name',
      source: 'pipeline',
    ));
  }
  return out;
}

/// Official VPN Gate CSV (`*vpn_servers`, header `#HostName,IP,Score,Ping,Speed,CountryLong,
/// CountryShort,...,OpenVPN_ConfigData_Base64`).
List<OvpnServer> parseVpnGateCsv(String body) {
  final lines = body.replaceAll('\r', '').split('\n');
  int? iCc, iPing, iSpeed, iScore, iCfg;
  final out = <OvpnServer>[];
  for (final line in lines) {
    if (line.startsWith('#')) {
      final h = line.substring(1).split(',');
      iCc = h.indexOf('CountryShort');
      iPing = h.indexOf('Ping');
      iSpeed = h.indexOf('Speed');
      iScore = h.indexOf('Score');
      iCfg = h.indexOf('OpenVPN_ConfigData_Base64');
      continue;
    }
    if (iCfg == null || iCfg < 0 || line.isEmpty || line.startsWith('*')) continue;
    final f = line.split(',');
    if (f.length <= iCfg) continue;
    final text = _b64(f[iCfg]);
    if (text == null) continue;
    String? at(int? i) => i != null && i >= 0 && i < f.length ? f[i] : null;
    final srv = serverFromConfig(text,
        country: _cc(at(iCc)),
        source: 'vpngate',
        pingMs: int.tryParse(at(iPing) ?? ''),
        speedBps: int.tryParse(at(iSpeed) ?? ''),
        score: double.tryParse(at(iScore) ?? ''));
    if (srv != null) out.add(srv);
  }
  return out;
}

/// Connect order: TCP 443 first (looks like HTTPS and passes most filters), then other TCP, then
/// UDP; inside each group verified servers first, then lower ping, then higher score. Duplicate
/// endpoints are dropped.
List<OvpnServer> rankOvpn(Iterable<OvpnServer> servers) {
  int group(OvpnServer s) => s.proto == 'tcp' ? (s.port == 443 ? 0 : 1) : 2;
  final seen = <String>{};
  final l = [for (final s in servers) if (seen.add(s.id)) s];
  l.sort((a, b) {
    final g = group(a).compareTo(group(b));
    if (g != 0) return g;
    if (a.verified != b.verified) return a.verified ? -1 : 1;
    final pa = a.pingMs ?? 9999, pb = b.pingMs ?? 9999;
    if (pa != pb) return pa.compareTo(pb);
    return (b.score ?? 0).compareTo(a.score ?? 0);
  });
  return l;
}

/// Picks [max] servers in rank order, at most [perHost24] per /24 network (so one provider's
/// outage or block does not take every candidate with it).
List<OvpnServer> pickOvpnCandidates(List<OvpnServer> ranked, {int max = kOvpnCandidates, int perHost24 = 3}) {
  final per = <String, int>{};
  final out = <OvpnServer>[];
  final rest = <OvpnServer>[];
  for (final s in ranked) {
    if (s.config == null) continue;
    final net = s.host.contains('.') ? s.host.substring(0, s.host.lastIndexOf('.')) : s.host;
    if ((per[net] ?? 0) >= perHost24) {
      rest.add(s);
      continue;
    }
    per[net] = (per[net] ?? 0) + 1;
    out.add(s);
    if (out.length >= max) return out;
  }
  for (final s in rest) {
    if (out.length >= max) break;
    out.add(s);
  }
  return out;
}

/// JSON the engine reads (`--candidates`).
String candidatesJson(List<OvpnServer> servers) => jsonEncode([
      for (final s in servers)
        if (s.config != null)
          {'id': s.id, 'label': s.label, 'config': s.config, 'user': kVpnGateUser, 'pass': kVpnGatePass},
    ]);

/// One HTTP GET (tests replace it).
typedef OvpnFetcher = Future<String> Function(String url, {required Duration timeout});

Future<String> _defaultFetch(String url, {required Duration timeout}) => httpGet(url, timeout: timeout);

/// The OpenVPN server list: cached, refreshed every [kOvpnRefreshEvery], with source fallback.
class OpenVpnStore {
  OpenVpnStore({OvpnFetcher? fetch, this.keep = kOvpnKeep}) : _fetch = fetch ?? _defaultFetch;

  final OvpnFetcher _fetch;
  final int keep;

  static const String _kList = 'ovpn_servers_v1';
  static const String _kTime = 'ovpn_time_ms';
  static const String _kSource = 'ovpn_source';
  static const String _kPoolSha = 'ovpn_pool_sha';

  List<OvpnServer> servers = const [];
  DateTime? updatedAt;

  /// Source of the current list (pool | data | pipeline | vpngate), '' before the first refresh.
  String source = '';
  Future<bool>? _inflight;

  /// True while a refresh runs.
  bool get refreshing => _inflight != null;

  bool get stale => updatedAt == null || DateTime.now().difference(updatedAt!) >= kOvpnRefreshEvery;

  Future<void> loadCached() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kList);
    if (raw != null) {
      try {
        final j = jsonDecode(raw);
        if (j is List) servers = [for (final e in j) ?OvpnServer.fromJson(e)];
      } catch (_) {
        servers = const [];
      }
    }
    final t = p.getInt(_kTime);
    updatedAt = t == null ? null : DateTime.fromMillisecondsSinceEpoch(t);
    source = p.getString(_kSource) ?? '';
  }

  /// Refreshes the list (one at a time). True when a new list was stored; on failure the cached
  /// list stays.
  Future<bool> refresh({Duration timeout = const Duration(seconds: 20)}) {
    return _inflight ??= _refresh(timeout).whenComplete(() => _inflight = null);
  }

  Future<bool> _refresh(Duration timeout) async {
    final tries = <(String, Future<List<OvpnServer>> Function())>[
      ('pool', () => _fromPool(timeout)),
      ('data', () => _fromPoolData(timeout)),
      ('pipeline', () => _fromPipeline(timeout)),
      ('vpngate', () => _fromVpnGate(timeout)),
    ];
    for (final (name, f) in tries) {
      List<OvpnServer> got;
      try {
        got = await f();
      } catch (_) {
        continue;
      }
      if (got.isNotEmpty) {
        await _accept(got, name);
        return true;
      }
    }
    return false;
  }

  Future<String?> _first(List<String> urls, Duration timeout) async {
    for (final u in urls) {
      try {
        final b = await _fetch(u, timeout: timeout);
        if (b.isNotEmpty) return b;
      } catch (_) {}
    }
    return null;
  }

  /// Fetches configs of the best [keep] servers of [ranked] from [bases] (6 at a time).
  Future<List<OvpnServer>> _withConfigs(List<OvpnServer> ranked, List<String> bases, Duration timeout,
      String? Function(String body, OvpnServer s) decode) async {
    final want = ranked.take(keep * 2).toList(); // some configs fail to download / sanitise
    final out = List<OvpnServer?>.filled(want.length, null);
    var next = 0;
    Future<void> worker() async {
      while (next < want.length) {
        final i = next++;
        final s = want[i];
        final body = await _first([for (final b in bases) '$b/${s.configRef}'], timeout);
        if (body == null) continue;
        String? text;
        try {
          text = decode(body, s);
        } catch (_) {
          text = null;
        }
        final c = text == null ? null : sanitizeOvpn(text);
        // the config must point at the same endpoint the index lists
        if (c == null || c.host != s.host || c.port != s.port || c.proto != s.proto) continue;
        out[i] = s.copyWith(config: c.text);
        if (out.whereType<OvpnServer>().length >= keep) next = want.length;
      }
    }

    await Future.wait([for (var w = 0; w < 6; w++) worker()]);
    return out.whereType<OvpnServer>().take(keep).toList();
  }

  Future<List<OvpnServer>> _fromPool(Duration timeout) async {
    final p = await SharedPreferences.getInstance();
    for (var i = 0; i < kPoolBases.length; i++) {
      // latest.json (tiny) says whether pool/servers.json (about 1 MB compressed) changed
      String? sha;
      try {
        sha = parsePoolLatestSha(await _fetch('${kPoolBases[i]}/pool/latest.json', timeout: timeout));
      } catch (_) {}
      if (sha != null && sha == p.getString(_kPoolSha) && source == 'pool' && servers.length >= 8) {
        return servers;
      }
      String? body;
      try {
        body = await _fetch('${kPoolBases[i]}/pool/servers.json', timeout: timeout * 2);
      } catch (_) {
        continue;
      }
      final ranked = rankOvpn(parsePoolServers(body));
      if (ranked.isEmpty) continue;
      // configs from the same base first, the other mirrors after it
      final bases = [kPoolBases[i], for (var k = 0; k < kPoolBases.length; k++) if (k != i) kPoolBases[k]];
      final got = await _withConfigs(ranked, bases, timeout, (b, s) => parsePoolConfig(b, sha: s.configSha));
      if (got.isNotEmpty && sha != null) await p.setString(_kPoolSha, sha);
      return got;
    }
    return const [];
  }

  Future<List<OvpnServer>> _fromPoolData(Duration timeout) async {
    final body = await _first([for (final b in kPoolBases) '$b/data/servers.json'], timeout * 2);
    return body == null ? const [] : rankOvpn(parseDataServers(body)).take(keep).toList();
  }

  Future<List<OvpnServer>> _fromPipeline(Duration timeout) async {
    for (var i = 0; i < kPipelineBases.length; i++) {
      String? body;
      try {
        body = await _fetch('${kPipelineBases[i]}/json/servers.json', timeout: timeout);
      } catch (_) {
        continue;
      }
      final ranked = rankOvpn(parsePipelineServers(body));
      if (ranked.isEmpty) continue;
      final bases = [kPipelineBases[i], for (var k = 0; k < kPipelineBases.length; k++) if (k != i) kPipelineBases[k]];
      return _withConfigs(ranked, bases, timeout, (b, _) => b);
    }
    return const [];
  }

  Future<List<OvpnServer>> _fromVpnGate(Duration timeout) async {
    final body = await _first(kVpnGateApi, timeout * 2);
    return body == null ? const [] : rankOvpn(parseVpnGateCsv(body)).take(keep).toList();
  }

  Future<void> _accept(List<OvpnServer> got, String from) async {
    servers = rankOvpn(got);
    updatedAt = DateTime.now();
    source = from;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kList, jsonEncode([for (final s in servers) s.toJson()]));
    await p.setInt(_kTime, updatedAt!.millisecondsSinceEpoch);
    await p.setString(_kSource, from);
  }

  /// Server by engine id (for the "connected to" line), null when unknown.
  OvpnServer? byId(String? id) {
    if (id == null) return null;
    for (final s in servers) {
      if (s.id == id) return s;
    }
    return null;
  }
}
