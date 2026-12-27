// Small HTTP helpers: direct or through the core's local mixed inbound (the app itself is
// excluded from the VPN, so anything that must go through the tunnel uses the local proxy).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'configs.dart';
import 'links.dart';

const String kUserAgent = 'NeonVPN/2.3 (Android)';

/// GET [url] and return the body. [connectIp] (direct only) connects to that address instead of
/// resolving the host - TLS still uses the real host name for SNI and certificate checks. Used as
/// a fallback when the phone's DNS for the host is blocked or poisoned.
Future<String> httpGet(String url,
    {bool viaProxy = false,
    Duration timeout = const Duration(seconds: 10),
    Map<String, String>? headers,
    String? connectIp}) async {
  final c = HttpClient()
    ..connectionTimeout = timeout
    ..userAgent = kUserAgent
    ..findProxy = (_) => viaProxy ? 'PROXY 127.0.0.1:${LocalPorts.mixed}' : 'DIRECT';
  if (connectIp != null && !viaProxy) {
    c.connectionFactory = (uri, proxyHost, proxyPort) async {
      final task = await Socket.startConnect(connectIp, uri.port);
      if (uri.scheme != 'https') return task;
      return ConnectionTask.fromSocket<Socket>(
          task.socket.then((s) => SecureSocket.secure(s, host: uri.host)), task.cancel);
    };
  }
  try {
    final req = await c.getUrl(Uri.parse(url)).timeout(timeout);
    headers?.forEach(req.headers.set);
    final res = await req.close().timeout(timeout);
    final body = await res.transform(utf8.decoder).join().timeout(timeout);
    if (res.statusCode >= 400) throw HttpStatusException(res.statusCode);
    return body;
  } finally {
    c.close(force: true);
  }
}

Future<List<int>> httpGetBytes(String url,
    {bool viaProxy = false, Duration timeout = const Duration(seconds: 10)}) async {
  final c = HttpClient()
    ..connectionTimeout = timeout
    ..userAgent = kUserAgent
    ..findProxy = (_) => viaProxy ? 'PROXY 127.0.0.1:${LocalPorts.mixed}' : 'DIRECT';
  try {
    final req = await c.getUrl(Uri.parse(url)).timeout(timeout);
    final res = await req.close().timeout(timeout);
    final bb = BytesBuilder();
    await for (final chunk in res) {
      bb.add(chunk);
    }
    final body = bb.takeBytes();
    if (res.statusCode >= 400) throw HttpStatusException(res.statusCode);
    return body;
  } finally {
    c.close(force: true);
  }
}

/// An HTTP error status (the server answered - so a network fallback will not help, but another
/// User-Agent may).
class HttpStatusException extends HttpException {
  HttpStatusException(this.status) : super('HTTP $status');
  final int status;
}

/// IPv4 addresses of [host] from DNS-over-HTTPS resolvers reached by IP (no system DNS needed).
Future<List<String>> dohResolve(String host, {Duration timeout = const Duration(seconds: 5)}) async {
  if (InternetAddress.tryParse(host) != null) return [host];
  const resolvers = [
    'https://1.1.1.1/dns-query',
    'https://8.8.8.8/resolve',
    'https://1.0.0.1/dns-query',
  ];
  for (final r in resolvers) {
    try {
      final body = await httpGet('$r?name=${Uri.encodeQueryComponent(host)}&type=A',
          timeout: timeout, headers: const {'Accept': 'application/dns-json'});
      final ips = parseDohAnswer(body);
      if (ips.isNotEmpty) return ips;
    } catch (_) {}
  }
  return const [];
}

/// A records (type 1) of a JSON DoH answer.
List<String> parseDohAnswer(String body) {
  final j = jsonDecode(body);
  final ans = j is Map ? j['Answer'] : null;
  if (ans is! List) return const [];
  final out = <String>[];
  for (final a in ans) {
    if (a is Map && a['type'] == 1 && a['data'] is String) {
      final d = a['data'] as String;
      if (InternetAddress.tryParse(d) != null) out.add(d);
    }
  }
  return out;
}

class IpInfo {
  const IpInfo(this.ip, this.countryCode, this.country);
  final String ip;
  final String countryCode;
  final String country;

  String get flag => flagEmoji(countryCode);
}

/// Regional-indicator flag for an ISO 3166-1 alpha-2 code ('' if unknown).
String flagEmoji(String cc) {
  final c = cc.trim().toUpperCase();
  if (c.length != 2 || !RegExp(r'^[A-Z]{2}$').hasMatch(c)) return '🌐';
  return String.fromCharCodes(c.codeUnits.map((u) => 0x1F1E6 + u - 65));
}

/// Public exit IP + country, looked up through the tunnel (local proxy), with fallbacks.
Future<IpInfo?> lookupExitIp({bool viaProxy = true}) async {
  final providers = <(String, IpInfo? Function(Map<String, dynamic>))>[
    ('https://api.ip.sb/geoip', (j) => IpInfo('${j['ip']}', '${j['country_code'] ?? ''}', '${j['country'] ?? ''}')),
    ('https://ipwho.is/', (j) => j['success'] == false ? null : IpInfo('${j['ip']}', '${j['country_code'] ?? ''}', '${j['country'] ?? ''}')),
    ('https://ipinfo.io/json', (j) => IpInfo('${j['ip']}', '${j['country'] ?? ''}', '')),
    ('https://free.freeipapi.com/api/json', (j) => IpInfo('${j['ipAddress']}', '${j['countryCode'] ?? ''}', '${j['countryName'] ?? ''}')),
  ];
  for (final (url, parse) in providers) {
    try {
      final body = await httpGet(url, viaProxy: viaProxy, timeout: const Duration(seconds: 7));
      final info = parse(jsonDecode(body) as Map<String, dynamic>);
      if (info != null && info.ip.isNotEmpty && info.ip != 'null') return info;
    } catch (_) {}
  }
  return null;
}

/// Clash-compatible REST API exposed by mihomo (external-controller).
class ClashApi {
  ClashApi(this.secret, {int? port}) : port = port ?? LocalPorts.api;
  final String secret;
  final int port;

  Future<(int, String)> _req(String method, String path, {Object? body, Duration? timeout}) async {
    final c = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = const Duration(seconds: 3);
    try {
      final req = await c.openUrl(method, Uri.parse('http://127.0.0.1:$port$path'));
      req.headers.set('Authorization', 'Bearer $secret');
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final res = await req.close().timeout(timeout ?? const Duration(seconds: 5));
      final text = await res.transform(utf8.decoder).join();
      return (res.statusCode, text);
    } finally {
      c.close(force: true);
    }
  }

  Future<bool> ready() async {
    try {
      final (code, _) = await _req('GET', '/version', timeout: const Duration(seconds: 2));
      return code == 200;
    } catch (_) {
      return false;
    }
  }

  /// Real delay (ms) of one outbound to [kTestUrl], or null when it failed.
  Future<int?> delay(String name, {int timeoutMs = 5000}) async {
    try {
      final (code, text) = await _req('GET',
          '/proxies/${Uri.encodeComponent(name)}/delay?timeout=$timeoutMs&url=${Uri.encodeComponent(kTestUrl)}',
          timeout: Duration(milliseconds: timeoutMs + 3000));
      if (code != 200) return null;
      final d = (jsonDecode(text) as Map<String, dynamic>)['delay'];
      return d is int && d > 0 ? d : null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> select(String group, String name) async {
    try {
      final (code, _) = await _req('PUT', '/proxies/${Uri.encodeComponent(group)}', body: {'name': name});
      return code == 204 || code == 200;
    } catch (_) {
      return false;
    }
  }

  Future<String?> now(String group) async {
    try {
      final (code, text) = await _req('GET', '/proxies/${Uri.encodeComponent(group)}');
      if (code != 200) return null;
      return (jsonDecode(text) as Map<String, dynamic>)['now'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Session byte counters (upload, download) from `/connections`. Mihomo reports
  /// `uploadTotal` / `downloadTotal` there (cumulative since the core started).
  /// Parsed with a regex so a long connection list is not fully decoded every second.
  Future<(int, int)?> totals() async {
    try {
      final (code, text) = await _req('GET', '/connections', timeout: const Duration(seconds: 2));
      if (code != 200) return null;
      return parseTrafficTotals(text);
    } catch (_) {
      return null;
    }
  }

  /// Resolves the selector chain proxy -> auto -> nX to the node actually in use.
  Future<String?> activeNode() async {
    var cur = await now('proxy');
    if (cur == 'auto') cur = await now('auto');
    return cur;
  }
}

/// Extracts (uploadTotal, downloadTotal) from a Clash `/connections` body.
(int, int)? parseTrafficTotals(String body) {
  final up = RegExp(r'"uploadTotal"\s*:\s*(\d+)').firstMatch(body);
  final down = RegExp(r'"downloadTotal"\s*:\s*(\d+)').firstMatch(body);
  if (up == null || down == null) return null;
  return (int.parse(up.group(1)!), int.parse(down.group(1)!));
}

/// Pre-resolves server [domains] over DoH (all in parallel, bounded by [overall]) so the core
/// does not depend on the phone's DNS for them (it can be poisoned with private answers such as
/// 10.10.34.x). Answers in local / private ranges are dropped; domains without a usable answer
/// are left out (the core then resolves them itself, as before).
Future<Map<String, List<String>>> preResolve(Iterable<String> domains,
    {Future<List<String>> Function(String host)? resolve,
    Duration overall = const Duration(seconds: 4)}) async {
  final r = resolve ?? (String h) => dohResolve(h, timeout: const Duration(seconds: 3));
  final out = <String, List<String>>{};
  final list = domains.toSet().toList();
  await Future.wait([
    for (final d in list)
      () async {
        try {
          final ips = (await r(d)).where((ip) => !isLocalAddress(ip)).take(4).toList();
          if (ips.isNotEmpty) out[d] = ips;
        } catch (_) {}
      }(),
  ]).timeout(overall, onTimeout: () => const []);
  return Map.of(out);
}
