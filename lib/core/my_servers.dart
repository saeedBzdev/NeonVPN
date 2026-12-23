// User-added servers ("Add servers") and the last measured latency per server.
// Both live in SharedPreferences (JSON) so they survive app restarts and updates.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'links.dart';

/// One server the user added by hand (link, text, file, QR or the manual form).
class MyServer {
  const MyServer({required this.id, required this.node, required this.addedAt});

  final String id;
  final Node node;
  final int addedAt; // millis since epoch

  Map<String, dynamic> toJson() => {'id': id, 'node': node.toJson(), 'addedAt': addedAt};

  static MyServer? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final node = Node.fromJson(raw['node']);
    if (id is! String || id.isEmpty || node == null) return null;
    final at = raw['addedAt'];
    return MyServer(id: id, node: node, addedAt: at is int ? at : 0);
  }
}

/// How the server lists are ordered in the UI.
enum ServerSort { ping, name }

/// Orders [servers] for display/connect: with [ServerSort.ping] the fastest measured server
/// comes first; servers that were never tested or failed their test stay at the end (in their
/// original order). [ServerSort.name] is a plain A→Z by display name.
List<T> sortByPing<T>(List<T> items, {required Node Function(T) node, required PingBook pings, ServerSort sort = ServerSort.ping}) {
  final indexed = [for (var i = 0; i < items.length; i++) (i, items[i])];
  int cmp((int, T) a, (int, T) b) {
    if (sort == ServerSort.name) {
      final r = node(a.$2).name.toLowerCase().compareTo(node(b.$2).name.toLowerCase());
      return r != 0 ? r : a.$1.compareTo(b.$1);
    }
    final pa = pings.ms(node(a.$2).key);
    final pb = pings.ms(node(b.$2).key);
    final oka = pa != null && pa > 0;
    final okb = pb != null && pb > 0;
    if (oka && okb) {
      final r = pa.compareTo(pb);
      return r != 0 ? r : a.$1.compareTo(b.$1);
    }
    if (oka != okb) return oka ? -1 : 1;
    return a.$1.compareTo(b.$1);
  }

  indexed.sort(cmp);
  return [for (final e in indexed) e.$2];
}

/// Last measured delay (ms) per server, keyed by [Node.key]. A `null` value means "tested and
/// failed"; a missing key means "never tested".
class PingBook extends ChangeNotifier {
  static const kPref = 'server_pings_v1';
  static const int _maxEntries = 4000;

  final Map<String, int?> _ms = {};
  final Map<String, int> _at = {};

  int? ms(String key) => _ms[key];
  bool has(String key) => _ms.containsKey(key);
  int? at(String key) => _at[key];
  int get length => _ms.length;

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(kPref);
      if (raw == null) return;
      final data = jsonDecode(raw);
      if (data is! Map) return;
      _ms.clear();
      _at.clear();
      data.forEach((k, v) {
        if (v is List && v.length == 2) {
          _ms['$k'] = v[0] is int ? v[0] as int : null;
          _at['$k'] = v[1] is int ? v[1] as int : 0;
        }
      });
    } catch (_) {}
  }

  /// Stores the outcome of one test round (`null` = failed) and saves.
  Future<void> putAll(Map<String, int?> results, {DateTime? now}) async {
    if (results.isEmpty) return;
    final ts = (now ?? DateTime.now()).millisecondsSinceEpoch;
    results.forEach((k, v) {
      _ms[k] = v;
      _at[k] = ts;
    });
    _prune();
    notifyListeners();
    await _save();
  }

  void _prune() {
    if (_ms.length <= _maxEntries) return;
    final keys = _at.keys.toList()..sort((a, b) => (_at[b] ?? 0).compareTo(_at[a] ?? 0));
    for (final k in keys.skip(_maxEntries)) {
      _ms.remove(k);
      _at.remove(k);
    }
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
          kPref, jsonEncode({for (final e in _ms.entries) e.key: [e.value, _at[e.key] ?? 0]}));
    } catch (_) {}
  }

  /// Drops measurements of servers that are no longer in any list (after an explicit removal).
  Future<void> forget(Iterable<String> keys) async {
    var changed = false;
    for (final k in keys) {
      if (_ms.containsKey(k)) changed = true;
      _ms.remove(k);
      _at.remove(k);
    }
    if (!changed) return;
    notifyListeners();
    await _save();
  }
}

/// The "My servers" list: servers the user added, in the order they were added.
class MyServerStore extends ChangeNotifier {
  static const kPref = 'my_servers_v1';

  final List<MyServer> items = [];
  int _seq = 0;

  List<Node> get nodes => [for (final s in items) s.node];

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final raw = p.getString(kPref);
      if (raw == null) return;
      final data = jsonDecode(raw);
      if (data is! List) return;
      items
        ..clear()
        ..addAll([for (final e in data) if (MyServer.fromJson(e) != null) MyServer.fromJson(e)!]);
    } catch (_) {
      // A corrupted list must never block startup; it is simply treated as empty.
    }
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(kPref, jsonEncode([for (final s in items) s.toJson()]));
    } catch (_) {}
  }

  /// Adds the nodes whose [Node.key] is not stored yet. Returns how many were added.
  Future<int> add(List<Node> nodes) async {
    final have = {for (final s in items) s.node.key};
    final now = DateTime.now().millisecondsSinceEpoch;
    var added = 0;
    for (final n in nodes) {
      if (!isValidNode(n) || !have.add(n.key)) continue;
      _seq++;
      final id = '${now.toRadixString(36)}-${_seq.toRadixString(36)}';
      items.add(MyServer(id: id, node: n, addedAt: now));
      added++;
    }
    if (added > 0) {
      notifyListeners();
      await _save();
    }
    return added;
  }

  Future<bool> remove(String id) async {
    final i = items.indexWhere((s) => s.id == id);
    if (i < 0) return false;
    items.removeAt(i);
    notifyListeners();
    await _save();
    return true;
  }

  /// Removes every server whose id is in [ids] and returns how many were removed (v2.2.1:
  /// "Remove weak/broken servers").
  Future<int> removeMany(Iterable<String> ids) async {
    final drop = ids.toSet();
    if (drop.isEmpty) return 0;
    final before = items.length;
    items.removeWhere((s) => drop.contains(s.id));
    final removed = before - items.length;
    if (removed == 0) return 0;
    notifyListeners();
    await _save();
    return removed;
  }

  Future<void> clear() async {
    if (items.isEmpty) return;
    items.clear();
    notifyListeners();
    await _save();
  }
}
