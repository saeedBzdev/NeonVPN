// Built-in (hidden) subscriptions - one per connection method. Every method's list is refreshed
// in the background each time the app is opened/resumed; the last good copy of each is cached for
// offline / slow starts. The URLs are never shown in the UI and are not stored as plain text in
// the source (light XOR obfuscation, decoded only when fetching).
import 'package:shared_preferences/shared_preferences.dart';

import 'links.dart';
import 'net.dart';

/// Connection methods (the three glass buttons under the Connect button).
/// 0 = "Direct" (the original built-in subscription), 1 = Method 2, 2 = Method 3.
const int kMethodCount = 3;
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

String _reveal(List<int> b) =>
    String.fromCharCodes([for (var i = 0; i < b.length; i++) b[i] ^ _k.codeUnitAt(i % _k.length)]);

/// Subscription URL of a method (internal use only - never render it).
String methodUrl(int method) => _reveal(_enc[method]);

/// User-Agent for subscription downloads. Panels pick the output format by User-Agent; a
/// v2rayNG-style UA gets the plain/base64 share-link list that [parseSubscription] reads.
const String kSubUserAgent = 'v2rayNG/1.10.5';

class SubscriptionStore {
  SubscriptionStore([this.method = kDefaultMethod, String? url]) : _url = url;

  final int method;
  final String? _url; // tests

  String get url => _url ?? methodUrl(method);

  // Method 0 keeps the pre-2.3 keys, so the cached list survives the update.
  String get _kBody => method == 0 ? 'sub_body' : 'sub_body_m$method';
  String get _kTime => method == 0 ? 'sub_time_ms' : 'sub_time_ms_m$method';

  List<Node> nodes = const [];
  DateTime? updatedAt;

  static List<Node> _parse(String body) {
    final all = parseSubscription(body);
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

  /// Downloads the subscription. When [tunnelUp] the request goes through the local proxy first
  /// (the app is excluded from its own VPN), otherwise direct first; the other path is the fallback.
  /// Returns true when a non-empty list was fetched and cached; on failure the cached list stays.
  Future<bool> refresh({bool tunnelUp = false, Duration timeout = const Duration(seconds: 15)}) async {
    for (final viaProxy in tunnelUp ? [true, false] : [false]) {
      try {
        final body = await httpGet(
          url,
          viaProxy: viaProxy,
          timeout: timeout,
          headers: const {'User-Agent': kSubUserAgent},
        );
        final parsed = _parse(body);
        if (parsed.isEmpty) continue;
        nodes = parsed;
        updatedAt = DateTime.now();
        final p = await SharedPreferences.getInstance();
        await p.setString(_kBody, body);
        await p.setInt(_kTime, updatedAt!.millisecondsSinceEpoch);
        return true;
      } catch (_) {}
    }
    return false;
  }
}
