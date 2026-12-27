// Built-in (hidden) subscriptions - one per connection method. Every method's list is refreshed
// in the background each time the app is opened/resumed; the last good copy of each is cached for
// offline / slow starts. The URLs are never shown in the UI and are not stored as plain text in
// the source (light XOR obfuscation, decoded only when fetching).
import 'package:shared_preferences/shared_preferences.dart';

import 'secure_store.dart';

import 'links.dart';
import 'net.dart';

/// Connection methods (the four glass buttons under the Connect button).
/// 0 = "Direct" (the original built-in subscription), 1 = Method 2 (a big public mixed list:
/// vless/vmess/ss/hy2/trojan), 2 = Method 3, 3 = Method 4 (a public tested vless list). The two
/// public lists come from GitHub raw first, the jsDelivr CDN mirror second.
const int kMethodCount = 4;
const int kDefaultMethod = 0;
const String kPrefMethod = 'conn_method';

/// Upper bound of servers kept (parsed) per method. Connect never tests all of them: it picks at
/// most [kMaxCandidates] per core with [pickCandidates].
const int kMaxNodesPerMethod = 600;

const String _k = 'N30n-vpn#glass';
const List<List<List<List<int>>>> _encSources = [
  // method 0 (Direct): lists merged into the method, each with its mirrors in order
  [
    [
      [38,  71,  68,  30,  94,  76,  95,  65,  79,  6,  2,  21,  22,  1,  32,  29,  84,  15,  95,  29,  0,  22,  13,  16,  3,  19,  24,  22,  60,  64,  30,  10,  72,  0,  95,  29,  86,  5],
    ],
  ],
  // method 1 (Method 2): lists merged into the method, each with its mirrors in order
  [
    [
      [38,  71,  68,  30,  94,  76,  95,  65,  81,  6,  27,  79,  20,  26,  58,  91,  69,  12,  88,  5,  21,  28,  64,  8,  2,  21,  22,  29,  58,  29,  83,  1,  64,  89,  68,  0,  19,  9,  21,  12,  28,  6,  125,  28,  93,  27,  65,  2,  25,  67,  83,  21,  3,  25,  10,  94,  45,  92,  94,  8,  68,  17,  93,  8,  70,  19,  15,  9,  22,  1,  97,  65,  85,  8,  94,  89,  24,  11,  66,  3,  31,  78,  30,  18,  39,  93,  31,  13,  66,  24,  22,  7,  68,  20,  67,  17,  1,  28,  54,  74,  111,  13,  66,  24,  22,  7,  68,  20,  66,  21,  11,  7],
      [38,  71,  68,  30,  94,  76,  95,  65,  64,  3,  2,  79,  25,  0,  42,  86,  92,  7,  91,  4,  94,  0,  70,  19,  67,  6,  27,  92,  122,  93,  0,  0,  84,  27,  31,  27,  16,  72,  1,  20,  31,  7,  39,  30,  64,  28,  66,  14,  9,  67,  64,  8,  2,  7,  26,  20,  99,  85,  85,  26,  78,  30,  21,  28,  99,  10,  13,  8,  29,  92,  45,  92,  94,  8,  68,  17,  3,  65,  83,  21,  3,  25,  10,  44,  45,  92,  94,  8,  68,  17,  3,  64,  87,  31,  24],
    ],
  ],
  // method 2 (Method 3): lists merged into the method, each with its mirrors in order
  [
    [
      [38,  71,  68,  30,  94,  76,  95,  65,  75,  18,  14,  79,  30,  28,  61,  29,  66,  27,  2,  23,  27,  11,  79,  11,  13,  5,  22,  25,  47,  69,  69,  65,  79,  3,  30,  5,  70,  21,  67,  76,  92,  1,  47,  68,  31,  3,  76,  31,  30,  65,  97,  43,  59,  45,  44,  62,  7,  107,  30,  26,  85,  2],
    ],
  ],
  // method 3 (Method 4): lists merged into the method, each with its mirrors in order
  [
    [
      [38,  71,  68,  30,  94,  76,  95,  65,  81,  6,  27,  79,  20,  26,  58,  91,  69,  12,  88,  5,  21,  28,  64,  8,  2,  21,  22,  29,  58,  29,  83,  1,  64,  89,  0,  15,  87,  19,  9,  19,  29,  26,  38,  82,  31,  40,  95,  19,  21,  67,  96,  8,  2,  7,  26,  20,  61,  28,  66,  11,  75,  5,  95,  6,  70,  6,  8,  18,  92,  30,  47,  90,  94,  65,  78,  25,  30,  8,  74,  0,  31,  79,  7,  11,  58],
      [38,  71,  68,  30,  94,  76,  95,  65,  64,  3,  2,  79,  25,  0,  42,  86,  92,  7,  91,  4,  94,  0,  70,  19,  67,  6,  27,  92,  62,  82,  68,  26,  72,  4,  30,  7,  75,  6,  67,  39,  1,  22,  43,  30,  115,  1,  67,  16,  25,  9,  80,  39,  1,  0,  26,  29,  97,  80,  95,  0,  75,  31,  23,  29,  13,  19,  20,  21],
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
  return [
    for (final src in _encSources[method]) [for (final u in src) _reveal(u)],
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

  // Method 0 keeps the pre-2.3 keys, so the cached list survives the update. Methods whose lists
  // were replaced (2.3.1 code 9: Method 2 and Method 4) use new keys, so a cached copy of the old
  // lists is never used again (the old keys are removed on load).
  static const Set<int> _replacedLists = {1, 3};
  String get _suffix => _replacedLists.contains(method) ? '_l2' : '';
  String get _kBody => method == 0 ? 'sub_body' : 'sub_body_m$method$_suffix';
  String get _kTime => method == 0 ? 'sub_time_ms' : 'sub_time_ms_m$method$_suffix';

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
    if (_suffix.isNotEmpty) {
      await p.remove('sub_body_m$method');
      await p.remove('sub_time_ms_m$method');
    }
    final body = await SecureStore.read(_kBody);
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
    // The subscription body can embed user/password pairs: keep it out of
    // plaintext SharedPreferences (SecureStore migrates + deletes the old key).
    await SecureStore.write(_kBody, body);
    await p.setInt(_kTime, updatedAt!.millisecondsSinceEpoch);
    return true;
  }
}
