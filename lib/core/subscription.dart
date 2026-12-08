// Built-in (hidden) subscriptions - one per connection method. Every method's list is refreshed
// in the background each time the app is opened/resumed; the last good copy of each is cached for
// offline / slow starts. The URLs are never shown in the UI and are not stored as plain text in
// the source (light XOR obfuscation, decoded only when fetching).
import 'package:shared_preferences/shared_preferences.dart';

import 'links.dart';
import 'net.dart';

/// Connection methods (the four glass buttons under the Connect button).
/// 0 = "Direct" (the original built-in subscription), 1 = Method 2, 2 = Method 3, 3 = Method 4
/// (two public lists - hysteria2 + wireguard - merged into one method, each with a CDN mirror).
const int kMethodCount = 4;
const int kDefaultMethod = 0;
const String kPrefMethod = 'conn_method';

/// Upper bound of servers kept per method (big public lists are trimmed so that delay tests and
/// the url-test group stay light on the phone).
const int kMaxNodesPerMethod = 120;

const String _k = 'N30n-vpn#glass';
const List<List<int>> _enc = [
  [
    38,
    71,
    68,
    30,
    94,
    76,
    95,
    65,
    79,
    6,
    2,
    21,
    22,
    1,
    32,
    29,
    84,
    15,
    95,
    29,
    0,
    22,
    13,
    16,
    3,
    19,
    24,
    22,
    60,
    64,
    30,
    10,
    72,
    0,
    95,
    29,
    86,
    5,
  ],
  [
    38,
    71,
    68,
    30,
    94,
    76,
    95,
    65,
    64,
    3,
    2,
    79,
    30,
    22,
    45,
    91,
    81,
    0,
    68,
    21,
    22,
    5,
    72,
    15,
    7,
    79,
    0,
    27,
    33,
    67,
    10,
    86,
    25,
    66,
    67,
    65,
    80,
    72,
    93,
    83,
    56,
    39,
    20,
    116,
    123,
    92,
    26,
    64,
    10,
    40,
    69,
    17,
    7,
    57,
  ],
  [
    38,
    71,
    68,
    30,
    94,
    76,
    95,
    65,
    75,
    18,
    14,
    79,
    30,
    28,
    61,
    29,
    66,
    27,
    2,
    23,
    27,
    11,
    79,
    11,
    13,
    5,
    22,
    25,
    47,
    69,
    69,
    65,
    79,
    3,
    30,
    5,
    70,
    21,
    67,
    76,
    92,
    1,
    47,
    68,
    31,
    3,
    76,
    31,
    30,
    65,
    97,
    43,
    59,
    45,
    44,
    62,
    7,
    107,
    30,
    26,
    85,
    2,
  ],
];

const List<List<List<List<int>>>> _encMulti = [
  // method 3 ("روش چهارم"): two lists merged, each with a mirror
  [
    [
      [38, 71, 68, 30, 94, 76, 95, 65, 81, 6, 27, 79, 20, 26, 58, 91, 69, 12, 88, 5, 21, 28, 64, 8, 2, 21, 22, 29, 58, 29, 83, 1, 64, 89, 65, 94, 74, 18, 1, 78, 37, 3, 32, 112, 92, 15, 94, 30, 54, 15, 96, 8, 0, 13, 22, 16, 58, 92, 66, 65, 64, 23, 25, 0, 12, 20, 25, 3, 92, 18, 34, 95, 31, 6, 84, 5, 4, 11, 81, 14, 13, 83, 93, 7, 54, 71],
      [38, 71, 68, 30, 94, 76, 95, 65, 64, 3, 2, 79, 25, 0, 42, 86, 92, 7, 91, 4, 94, 0, 70, 19, 67, 6, 27, 92, 127, 3, 89, 27, 64, 89, 38, 30, 77, 36, 0, 0, 0, 27, 8, 82, 115, 1, 65, 26, 21, 13, 87, 8, 30, 33, 30, 18, 39, 93, 31, 29, 88, 20, 95, 15, 79, 11, 67, 9, 10, 0, 58, 86, 66, 7, 76, 68, 94, 26, 91, 19],
    ],
    [
      [38, 71, 68, 30, 94, 76, 95, 65, 81, 6, 27, 79, 20, 26, 58, 91, 69, 12, 88, 5, 21, 28, 64, 8, 2, 21, 22, 29, 58, 29, 83, 1, 64, 89, 65, 94, 74, 18, 1, 78, 37, 3, 32, 112, 92, 15, 94, 30, 54, 15, 96, 8, 0, 13, 22, 16, 58, 92, 66, 65, 64, 23, 25, 0, 12, 20, 25, 3, 92, 18, 34, 95, 31, 25, 68, 4, 21, 9, 86, 6, 30, 5, 93, 7, 54, 71],
      [38, 71, 68, 30, 94, 76, 95, 65, 64, 3, 2, 79, 25, 0, 42, 86, 92, 7, 91, 4, 94, 0, 70, 19, 67, 6, 27, 92, 127, 3, 89, 27, 64, 89, 38, 30, 77, 36, 0, 0, 0, 27, 8, 82, 115, 1, 65, 26, 21, 13, 87, 8, 30, 33, 30, 18, 39, 93, 31, 29, 88, 20, 95, 15, 79, 11, 67, 22, 26, 1, 43, 84, 69, 15, 95, 18, 94, 26, 91, 19],
    ],
  ],
];

String _reveal(List<int> b) =>
    String.fromCharCodes([for (var i = 0; i < b.length; i++) b[i] ^ _k.codeUnitAt(i % _k.length)]);

/// Subscription URL of a method (internal use only - never render it). For a merged method this
/// is the primary URL of its first list.
String methodUrl(int method) => methodSources(method).first.first;

/// Download sources of a method (internal use only - never render them): one entry per list that
/// is merged into the method, each with its mirror URLs in the order they are tried.
List<List<String>> methodSources(int method) {
  if (method < _enc.length) return [[_reveal(_enc[method])]];
  return [
    for (final src in _encMulti[method - _enc.length]) [for (final u in src) _reveal(u)],
  ];
}

/// Merges several subscription bodies (plain or base64) into one plain share-link list; repeated
/// lines are dropped (node-level duplicates are removed later by [parseSubscription]).
String mergeSubBodies(List<String> bodies) {
  final seen = <String>{};
  final out = <String>[];
  for (final b in bodies) {
    for (final raw in decodeSubBody(b).split(RegExp(r'[\r\n]+'))) {
      final line = raw.trim();
      if (line.isNotEmpty && seen.add(line)) out.add(line);
    }
  }
  return out.join('\n');
}

/// User-Agents for subscription downloads, tried in order. Panels pick the output format by
/// User-Agent (and some answer 403 to unknown clients); v2ray-style UAs get the plain/base64
/// share-link list that [parseSubscription] reads. Never a Clash UA (that returns YAML).
const List<String> kSubUserAgents = ['v2rayNG/1.10.5', 'v2rayN/7.10.0', 'Hiddify/2.5.7'];
const String kSubUserAgent = 'v2rayNG/1.10.5';

/// One download attempt of [SubscriptionStore.refresh] (exposed for tests).
typedef SubFetcher = Future<String> Function(String url,
    {required bool viaProxy, required Duration timeout, required String userAgent, String? connectIp});

Future<String> _defaultFetch(String url,
        {required bool viaProxy, required Duration timeout, required String userAgent, String? connectIp}) =>
    httpGet(url, viaProxy: viaProxy, timeout: timeout, headers: {'User-Agent': userAgent}, connectIp: connectIp);

class SubscriptionStore {
  SubscriptionStore([this.method = kDefaultMethod, String? url, SubFetcher? fetch, this.resolve = dohResolve])
      : _url = url,
        _srcs = null,
        _fetch = fetch ?? _defaultFetch;

  /// A store whose list is merged from several [sources] (each a list of mirror URLs; tests).
  SubscriptionStore.sources(this.method, List<List<String>> sources,
      {SubFetcher? fetch, this.resolve = dohResolve})
      : _url = null,
        _srcs = sources,
        _fetch = fetch ?? _defaultFetch;

  final int method;
  final String? _url; // tests
  final List<List<String>>? _srcs; // tests
  final SubFetcher _fetch;
  final Future<List<String>> Function(String host) resolve;

  String get url => _url ?? methodUrl(method);

  List<List<String>> get sources => _srcs ?? (_url != null ? [[_url]] : methodSources(method));

  // Method 0 keeps the pre-2.3 keys, so the cached list survives the update.
  String get _kBody => method == 0 ? 'sub_body' : 'sub_body_m$method';
  String get _kTime => method == 0 ? 'sub_time_ms' : 'sub_time_ms_m$method';

  List<Node> nodes = const [];
  DateTime? updatedAt;

  static List<Node> _parse(String body) {
    final List<Node> all;
    try {
      all = parseSubscription(body);
    } catch (_) {
      return const [];
    }
    return all.length > kMaxNodesPerMethod ? all.sublist(0, kMaxNodesPerMethod) : all;
  }

  Future<void> loadCached() async {
    final p = await SharedPreferences.getInstance();
    final body = p.getString(_kBody);
    if (body != null) {
      try {
        nodes = _parse(body);
      } catch (_) {
        nodes = const [];
      }
    }
    final t = p.getInt(_kTime);
    updatedAt = t == null ? null : DateTime.fromMillisecondsSinceEpoch(t);
  }

  /// Downloads the subscription. A method can merge several lists: each list is fetched (mirrors
  /// in order, lists in parallel), the bodies that parse are merged and de-duplicated; a list that
  /// fails is left out. Returns true when a non-empty list was fetched and cached; on failure the
  /// cached list stays.
  Future<bool> refresh({bool tunnelUp = false, Duration timeout = const Duration(seconds: 15)}) async {
    final srcs = sources;
    final got = await Future.wait([
      for (final mirrors in srcs)
        () async {
          for (final u in mirrors) {
            final b = await _download(u, tunnelUp: tunnelUp, timeout: timeout);
            if (b != null) return b;
          }
          return null;
        }(),
    ]);
    final bodies = got.whereType<String>().toList();
    if (bodies.isEmpty) return false;
    return _accept(srcs.length == 1 ? bodies.single : mergeSubBodies(bodies));
  }

  /// Downloads the subscription. When [tunnelUp] the request goes through the local proxy first
  /// (the app is excluded from its own VPN), otherwise direct first; the other path is the fallback.
  /// On each path: the first User-Agent; on an HTTP error / unusable body the other User-Agents;
  /// direct only: on a network error (DNS blocked/poisoned, connection reset) the host is resolved
  /// over DNS-over-HTTPS and fetched by IP (SNI unchanged).
  /// Returns the first body that parses to a non-empty list, else null.
  Future<String?> _download(String url, {required bool tunnelUp, required Duration timeout}) async {
    final u = Uri.parse(url);
    for (final viaProxy in tunnelUp ? [true, false] : [false]) {
      var networkError = false;
      for (var i = 0; i < kSubUserAgents.length; i++) {
        try {
          final body = await _fetch(url, viaProxy: viaProxy, timeout: timeout, userAgent: kSubUserAgents[i]);
          if (_parse(body).isNotEmpty) return body;
        } on HttpStatusException {
          // the server answered: another User-Agent may get the list
        } catch (_) {
          networkError = true;
          break; // the same path will fail again for every UA
        }
      }
      if (viaProxy || !networkError) continue;
      List<String> ips = const [];
      try {
        ips = await resolve(u.host);
      } catch (_) {}
      for (final ip in ips.take(2)) {
        for (final ua in kSubUserAgents.take(2)) {
          try {
            final body = await _fetch(url,
                viaProxy: false, timeout: const Duration(seconds: 10), userAgent: ua, connectIp: ip);
            if (_parse(body).isNotEmpty) return body;
          } on HttpStatusException {
            continue;
          } catch (_) {
            break;
          }
        }
      }
    }
    return null;
  }

  Future<bool> _accept(String body) async {
    final parsed = _parse(body);
    if (parsed.isEmpty) return false;
    nodes = parsed;
    updatedAt = DateTime.now();
    final p = await SharedPreferences.getInstance();
    await p.setString(_kBody, body);
    await p.setInt(_kTime, updatedAt!.millisecondsSinceEpoch);
    return true;
  }
}
