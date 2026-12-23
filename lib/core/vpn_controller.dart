// Connection state machine: subscription -> config -> core -> delay tests -> tunnel -> exit IP.
import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/strings.dart';
import 'about.dart';
import 'configs.dart';
import 'engines.dart';
import 'links.dart';
import 'my_servers.dart';
import 'net.dart';
import 'openvpn.dart';
import 'ping.dart';
import 'reconnect.dart';
import 'split.dart';
import 'subscription.dart';

export 'about.dart' show kMihomoVersion, kCoreLabel;
export 'engines.dart' show Engine, EngineX, EngineFamily, AetherOptions, AetherPeer, modesOf;
export 'openvpn.dart' show OpenVpnStore, OvpnServer;
export 'split.dart' show SplitConfig, SplitMode, SplitStore, AppEntry;

enum VpnPhase { disconnected, connecting, connected, disconnecting }

/// How often the ping chip is re-measured while connected.
const Duration kPingInterval = Duration(seconds: 10);

/// prefs keys (v2.0-2.3 stored the chosen core; 'singbox' may still be saved there)
const String kPrefCore = 'core';
const String kPrefCoreMigrated = 'core_default_v21';

/// Old saved core choices ('singbox' or anything else) are rewritten to 'mihomo' - the only core.
/// Never throws: a broken prefs value just gets overwritten.
Future<void> migrateCorePref(SharedPreferences p) async {
  try {
    if (p.get(kPrefCore) != 'mihomo') await p.setString(kPrefCore, 'mihomo');
    if (p.getBool(kPrefCoreMigrated) != true) await p.setBool(kPrefCoreMigrated, true);
  } catch (_) {}
}

/// Live traffic of the current session.
class TrafficStats {
  const TrafficStats({this.up = 0, this.down = 0, this.upSpeed = 0, this.downSpeed = 0});
  final int up, down; // bytes since connect
  final double upSpeed, downSpeed; // bytes/s
  static const zero = TrafficStats();
}

/// Turns cumulative counters into session totals + smoothed speeds.
class TrafficMeter {
  int? _baseUp, _baseDown, _lastUp, _lastDown;
  DateTime? _lastAt;
  double _su = 0, _sd = 0;
  TrafficStats value = TrafficStats.zero;

  void reset() {
    _baseUp = _baseDown = _lastUp = _lastDown = null;
    _lastAt = null;
    _su = _sd = 0;
    value = TrafficStats.zero;
  }

  TrafficStats add(int up, int down, DateTime at) {
    // counters went backwards (core restarted): start a new baseline
    if (_lastUp != null && (up < _lastUp! || down < _lastDown!)) reset();
    _baseUp ??= up;
    _baseDown ??= down;
    if (_lastAt != null) {
      final dt = at.difference(_lastAt!).inMicroseconds / 1e6;
      if (dt > 0) {
        final u = (up - _lastUp!) / dt, d = (down - _lastDown!) / dt;
        const k = 0.6; // light smoothing
        _su = _su * (1 - k) + u * k;
        _sd = _sd * (1 - k) + d * k;
      }
    }
    _lastUp = up;
    _lastDown = down;
    _lastAt = at;
    value = TrafficStats(
        up: up - _baseUp!, down: down - _baseDown!, upSpeed: _su < 1 ? 0 : _su, downSpeed: _sd < 1 ? 0 : _sd);
    return value;
  }
}

/// A delay-test round stops waiting [kEarlyGrace] after this many servers passed.
const int kEarlyGood = 6;
const Duration kEarlyGrace = Duration(milliseconds: 700);

/// Sorts delay-test results fastest first, dropping failures.
List<String> rankByDelay(Map<String, int?> delays) {
  final ok = delays.entries.where((e) => e.value != null && e.value! > 0).toList()
    ..sort((a, b) => a.value!.compareTo(b.value!));
  return [for (final e in ok) e.key];
}

/// Result of a native picker / scanner round ("Add servers").
class PickOutcome {
  const PickOutcome({this.cancelled = true, this.text = '', this.name = '', this.denied = false, this.failed = false});
  final bool cancelled;
  final String text;
  final String name;
  final bool denied; // camera permission refused
  final bool failed; // picked / scanned but unusable (unreadable file, no QR in the image, ...)
}

class VpnController extends ChangeNotifier {
  VpnController({MethodChannel? channel, List<SubscriptionStore>? stores, SplitStore? split, OpenVpnStore? openvpn})
      : _ch = channel ?? const MethodChannel('neonvpn/vpn'),
        subs = stores ?? [for (var m = 0; m < kMethodCount; m++) SubscriptionStore(m)],
        splitStore = split ?? SplitStore(channel),
        ovpn = openvpn ?? OpenVpnStore();

  /// Servers the user added ("Add servers"); they connect through the mihomo engine.
  final MyServerStore my = MyServerStore();

  /// Last measured delay per server (keyed by [Node.key]); shared by every list in the UI.
  final PingBook pings = PingBook();

  /// Order of the server lists in the UI ("Ping (low → high)" by default), remembered in prefs.
  ServerSort serverSort = ServerSort.ping;

  /// True while [testPings] is delay-testing the current servers through the core.
  bool pingTesting = false;

  /// Completed / total tests of the running [testPings] round.
  int pingDone = 0;
  int pingTotal = 0;

  Future<void> setServerSort(ServerSort sort) async {
    if (sort == serverSort) return;
    serverSort = sort;
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('server_sort', sort.name);
    } catch (_) {}
  }

  /// VPN Gate servers of the OpenVPN engine (v2.1.0), refreshed every [kOvpnRefreshEvery].
  final OpenVpnStore ovpn;
  Timer? _ovpnTimer;

  /// Server the OpenVPN engine is using (from the native status), null when unknown.
  OvpnServer? ovpnActive;

  /// Download speed (bytes/s) the OpenVPN engine measured for [ovpnActive] in its background
  /// speed check, null until measured.
  int? ovpnSpeed;

  /// Per-app split tunneling settings (native prefs).
  final SplitStore splitStore;
  SplitConfig split = SplitConfig.none;

  /// Saves the split-tunnel choice; it applies when the tunnel is (re)created.
  Future<void> setSplit(SplitConfig c) async {
    split = c;
    notifyListeners();
    await splitStore.save(c);
  }

  final MethodChannel _ch;

  /// Options of the Aether modes (Settings → Aether), remembered in prefs.
  AetherOptions aether = const AetherOptions();

  /// Saves the Aether options; while an Aether mode is connected it reconnects to apply them.
  Future<void> setAetherOptions(AetherOptions o) async {
    final n = o.normalized();
    if (n == aether) return;
    aether = n;
    notifyListeners();
    await n.save();
    if (engine.isAether && phase == VpnPhase.connected) {
      await disconnect();
      await connect();
    }
  }

  /// Selected connection engine (v2.0.0), remembered in prefs.
  Engine engine = Engine.mihomo;

  /// Aether mode used last (the picker returns to it when "Aether" is tapped).
  Engine? lastAether;

  /// Engines this build ships (the native side reports which core binaries are present).
  List<Engine> engines = Engine.values;

  /// Follows the native state while connected (smart reconnect).
  final LinkWatcher _link = LinkWatcher();

  /// True while the service restarts the cores after a network change.
  bool get reconnecting => _link.reconnecting;

  /// "Mihomo", "Aether · Mihomo", ... for the status line and the log.
  String get coreLabel => engine.coreLabel;

  /// One hidden subscription per connection method (index = method).
  final List<SubscriptionStore> subs;

  /// Selected connection method (0 = Direct, 1 = Method 2, 2 = Method 3), remembered in prefs.
  int method = kDefaultMethod;

  /// Subscription of the selected method.
  SubscriptionStore get sub => subs[method];

  /// Latency (ms) of the server in use, measured through the core while connected; null = failed
  /// / not measured yet (the UI shows "—").
  int? ping;

  /// Connect candidates per attempt (see [pickCandidates]).
  int maxCandidates = kMaxCandidates;
  final Random _rng = Random();

  /// DoH resolver for server names (tests replace it; null = [dohResolve]).
  @visibleForTesting
  Future<List<String>> Function(String host)? hostResolver;

  /// Clash API port (tests point it at a fake server).
  @visibleForTesting
  int apiPort = kApiPort;
  Duration pingInterval = kPingInterval;
  Timer? _pingTimer;
  bool _pingBusy = false;

  /// Servers of the current session (selected method, buildable for mihomo); tag nX ==
  /// _session[X].
  List<Node> _session = const [];

  VpnPhase phase = VpnPhase.disconnected;
  Msg detail = Msg.none; // small line under the status ("Finding the fastest server…", errors)
  String detailArg = '';
  IpInfo? ip;
  bool refreshing = false;
  TrafficStats traffic = TrafficStats.zero;
  final TrafficMeter _meter = TrafficMeter();
  Timer? _trafficTimer;
  bool _trafficBusy = false;
  bool _useNativeTraffic = false;

  ClashApi? _api;
  Timer? _poll;
  Timer? _watchdog;
  int _watchFails = 0;
  Future<bool>? _refreshing;
  final Map<int, Future<bool>> _inflight = {};
  DateTime? _lastRefreshAttempt;
  bool _busy = false;

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    await migrateCorePref(p);
    final m = p.getInt(kPrefMethod) ?? kDefaultMethod;
    method = (m >= 0 && m < subs.length) ? m : kDefaultMethod;
    engines = await _engines();
    split = await splitStore.load();
    aether = await AetherOptions.load();
    engine = engineFromName(p.getString(kPrefEngine));
    final la = p.getString('last_aether');
    lastAether = la == null ? null : engineFromName(la);
    if (lastAether == Engine.mihomo) lastAether = null;
    if (!engines.contains(engine)) engine = Engine.mihomo;
    final ss = p.getString('server_sort');
    serverSort = ss == ServerSort.name.name ? ServerSort.name : ServerSort.ping;
    await Future.wait([for (final s in subs) s.loadCached(), ovpn.loadCached(), my.load(), pings.load()]);
    // A VPN session may still be running from before the UI was closed.
    final st = await _status();
    final secret = p.getString('api_secret');
    if ((st['state'] == 'connected' || st['state'] == 'reconnecting') && secret != null) {
      final running = st['engine'];
      if (running is String) engine = engineFromName(running);
      _api = ClashApi(secret, port: apiPort);
      phase = VpnPhase.connected;
      _startPolling();
      _startWatchdog();
      _startTraffic();
      _startPing();
      unawaited(_refreshIp());
    }
    notifyListeners();
    unawaited(refreshSubscription());
    // OpenVPN list: every 30 minutes while the app is open (and on connect when older).
    _ovpnTimer?.cancel();
    _ovpnTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      if (ovpn.stale) unawaited(refreshOpenVpn());
    });
  }

  /// Refreshes the OpenVPN server list (sources with fallback; the cached list stays on failure).
  Future<bool> refreshOpenVpn() async {
    final f = ovpn.refresh();
    notifyListeners();
    final ok = await f.catchError((_) => false);
    notifyListeners();
    return ok;
  }

  /// Called on every app open / resume: refreshes ALL methods' subscriptions in parallel in the
  /// background (each with its own timeout, cached copy kept on failure). The returned future
  /// completes with the result of the *selected* method's refresh, so connect only waits for that.
  Future<bool> refreshSubscription({bool force = false}) {
    final last = _lastRefreshAttempt;
    if (!force && _refreshing != null) return _refreshing!;
    if (!force && last != null && DateTime.now().difference(last) < const Duration(seconds: 45)) {
      return Future.value(false);
    }
    _lastRefreshAttempt = DateTime.now();
    refreshing = true;
    notifyListeners();
    final tunnelUp = phase == VpnPhase.connected;
    for (var m = 0; m < subs.length; m++) {
      if (_inflight[m] != null && !force) continue;
      final mm = m;
      _inflight[mm] = subs[mm].refresh(tunnelUp: tunnelUp).catchError((_) => false).whenComplete(() {
        _inflight.remove(mm);
        notifyListeners();
      });
    }
    if (ovpn.stale) unawaited(refreshOpenVpn());
    final all = Future.wait(_inflight.values.toList()).whenComplete(() {
      refreshing = false;
      _refreshing = null;
      notifyListeners();
    });
    unawaited(all.catchError((_) => <bool>[]));
    final f = _inflight[method] ?? Future.value(false);
    _refreshing = f.whenComplete(() => _refreshing = null);
    return _refreshing!;
  }

  /// Selects a connection method (remembered). While connected, reconnects with the new method.
  Future<void> setMethod(int m) async {
    if (m == method || m < 0 || m >= subs.length) return;
    if (phase == VpnPhase.connecting || phase == VpnPhase.disconnecting) return;
    method = m;
    final p = await SharedPreferences.getInstance();
    await p.setInt(kPrefMethod, m);
    notifyListeners();
    if (phase == VpnPhase.connected) {
      await disconnect();
      await connect();
    }
  }

  /// Selects a connection engine (remembered). While connected, reconnects with the new engine.
  Future<void> setEngine(Engine e) async {
    if (e == engine || !engines.contains(e)) return;
    if (phase == VpnPhase.connecting || phase == VpnPhase.disconnecting) return;
    await _applyEngine(e);
    if (phase == VpnPhase.connected) {
      await disconnect();
      await connect();
    }
  }

  /// Stores [e] as the selected engine (and the last Aether mode) and tells the UI.
  Future<void> _applyEngine(Engine e) async {
    engine = e;
    final p = await SharedPreferences.getInstance();
    await p.setString(kPrefEngine, e.id);
    if (e.isAether) {
      lastAether = e;
      await p.setString('last_aether', e.id);
    }
    notifyListeners();
  }

  /// The `aether://` server the Aether engine connects to: the fastest measured one, else the
  /// first added. Null when "My servers" has none.
  Node? aetherProfile() {
    final list = [for (final s in my.items) if (s.node.proto == Proto.aether) s];
    if (list.isEmpty) return null;
    return sortByPing(list, node: (s) => s.node, pings: pings).first.node;
  }

  /// Points the engine at the added `aether://` servers: the mode their link asks for (MASQUE
  /// HTTP/2 or HTTP/3, WireGuard, gool). Called right after "Add servers" imports one; returns
  /// true when an Aether profile is in use now. A running connection is left alone.
  Future<bool> useAetherServers() async {
    if (phase == VpnPhase.connecting || phase == VpnPhase.disconnecting) return false;
    final prof = aetherProfile();
    if (prof == null) return false;
    final want = aetherEngineFor(prof);
    if (!engines.contains(want)) return false;
    if (engine != want) await _applyEngine(want);
    return true;
  }

  Future<List<Engine>> _engines() async {
    try {
      final l = await _ch.invokeListMethod<dynamic>('engines');
      if (l == null || l.isEmpty) return Engine.values;
      final out = [for (final e in Engine.values) if (l.contains(e.id)) e];
      return out.contains(Engine.mihomo) ? out : [Engine.mihomo, ...out];
    } catch (_) {
      return Engine.values;
    }
  }

  Future<void> toggle() async {
    if (phase == VpnPhase.disconnected) {
      await connect();
    } else if (phase == VpnPhase.connected || phase == VpnPhase.connecting) {
      await disconnect();
    }
  }

  Future<Map<String, dynamic>> _status() async {
    try {
      final m = await _ch.invokeMapMethod<String, dynamic>('status');
      return m ?? {};
    } catch (_) {
      return {};
    }
  }

  void _set(VpnPhase p, [Msg d = Msg.none, String arg = '']) {
    phase = p;
    detail = d;
    detailArg = arg;
    notifyListeners();
  }

  void _detail(Msg d, [String arg = '']) {
    detail = d;
    detailArg = arg;
    notifyListeners();
  }

  /// Test/preview hook: put the controller into a given UI state without touching the platform.
  @visibleForTesting
  void debugSetState({VpnPhase? phase, IpInfo? ip, TrafficStats? traffic, int? ping, bool clearPing = false}) {
    if (clearPing) this.ping = null;
    if (ping != null) this.ping = ping;
    if (phase != null) this.phase = phase;
    if (ip != null) this.ip = ip;
    if (traffic != null) this.traffic = traffic;
    notifyListeners();
  }

  String _title = 'Neon VPN';

  /// Notification texts follow the UI language.
  Future<void> applyLanguage(S s) async {
    _title = s.t('appName');
    try {
      await _ch.invokeMethod('setTexts', {
        'title': _title,
        'connecting': s.t('connecting'),
        'connected': s.t('connected'),
        'disconnect': s.t('disconnect'),
        'disconnected': s.t('disconnected'),
        'reconnecting': s.t('reconnecting'),
        'waitingNetwork': s.t('waitingNetwork'),
      });
    } catch (_) {}
  }

  /// Downloads the content behind a URL typed in the "Add servers" URL tab (http/https only).
  /// While connected the core's local proxy is tried first (helps blocked hosts), then direct.
  /// Returns null when the address is invalid or nothing could be fetched.
  Future<String?> fetchServerText(String url) async {
    final u = Uri.tryParse(url.trim());
    if (u == null || !(u.scheme == 'http' || u.scheme == 'https') || u.host.isEmpty) return null;
    const timeout = Duration(seconds: 15);
    if (phase == VpnPhase.connected) {
      try {
        return await httpGet(u.toString(), viaProxy: true, timeout: timeout);
      } catch (_) {}
    }
    try {
      return await httpGet(u.toString(), timeout: timeout);
    } catch (_) {
      return null;
    }
  }

  /// "Add servers" → File tab / WireGuard .conf: the native document picker + text reader.
  Future<PickOutcome> pickImportFile() async {
    try {
      final m = await _ch.invokeMapMethod<String, dynamic>('pickFile', {'mime': '*/*'});
      if (m == null) return const PickOutcome();
      final text = m['text'];
      return PickOutcome(
        cancelled: false,
        text: text is String ? text : '',
        name: '${m['name'] ?? ''}',
        failed: text is! String,
      );
    } catch (_) {
      return const PickOutcome(cancelled: false, failed: true);
    }
  }

  /// "Add servers" → QR from image: pick an image and decode the QR inside it (native ZXing).
  Future<PickOutcome> pickQrImage() async {
    try {
      final m = await _ch.invokeMapMethod<String, dynamic>('pickImageQr');
      if (m == null) return const PickOutcome();
      final text = m['text'];
      return PickOutcome(
        cancelled: false,
        text: text is String ? text : '',
        failed: text is! String || text.isEmpty,
      );
    } catch (_) {
      return const PickOutcome(cancelled: false, failed: true);
    }
  }

  /// "Add servers" → Scan QR code: the native camera scanner.
  Future<PickOutcome> scanQrCode() async {
    try {
      final m = await _ch.invokeMapMethod<String, dynamic>('scanQr');
      if (m == null) return const PickOutcome();
      if (m['cancelled'] == true) {
        return PickOutcome(denied: m['denied'] == true, failed: m['error'] != null);
      }
      final text = m['text'];
      return PickOutcome(
        cancelled: false,
        text: text is String ? text : '',
        failed: text is! String || text.isEmpty,
      );
    } catch (_) {
      return const PickOutcome(cancelled: false, failed: true);
    }
  }

  /// Recent core / tun2socks output from the native service (for the "copy log" button).
  Future<String> nativeLog() async {
    try {
      return await _ch.invokeMethod<String>('log') ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Opens an https link externally (browser / Telegram app) via an Android VIEW intent.
  Future<bool> openUrl(String url) async {
    if (!url.startsWith('https://')) return false;
    try {
      return await _ch.invokeMethod<bool>('openUrl', {'url': url}) ?? false;
    } catch (_) {
      return false;
    }
  }

  bool get _cancelled => phase != VpnPhase.connecting;

  Future<void> connect() async {
    if (_busy) return;
    _busy = true;
    ip = null;
    _set(VpnPhase.connecting, Msg.preparing);
    try {
      await _connect();
    } catch (e) {
      if (!_cancelled) await _abort(Msg.failed, '$e');
    } finally {
      _busy = false;
    }
  }

  Future<void> _connect() async {
    try {
      await _ch.invokeMethod('requestNotifications');
    } catch (_) {}
    final granted = await _ch.invokeMethod<bool>('prepareVpn') ?? false;
    if (!granted) {
      _set(VpnPhase.disconnected, Msg.permissionRequired);
      return;
    }
    if (_cancelled) return;
    if (engine.isOpenVpn) {
      await _connectOpenVpn();
      return;
    }
    if (engine != Engine.mihomo) {
      await _connectChain();
      return;
    }

    // Use the freshest server list of the selected method: wait briefly for its in-flight / first
    // refresh (the other methods keep refreshing in the background).
    final inflight = _inflight[method];
    final noSub = sub.nodes.isEmpty;
    if (noSub || (inflight != null && my.items.isEmpty)) {
      _detail(Msg.updatingServers);
      final f = inflight ?? sub.refresh();
      await f.timeout(Duration(seconds: noSub && my.items.isEmpty ? 40 : 6), onTimeout: () => false);
    }
    // My servers first (fastest measured first), then a de-duplicated, protocol-mixed sample of the
    // big public lists - never hundreds of servers at once.
    final nodes = _connectCandidates();
    _session = nodes;
    if (nodes.isEmpty) {
      _set(VpnPhase.disconnected, Msg.noServers);
      return;
    }
    if (_cancelled) return;

    final secret = _randomSecret();
    final p = await SharedPreferences.getInstance();
    await p.setString('api_secret', secret);
    _api = ClashApi(secret, port: apiPort);
    // Server names resolved over DoH (by IP), so a poisoned phone DNS can't break every server.
    final hosts = await preResolve(serverDomains(nodes), resolve: hostResolver);
    if (_cancelled) return;
    await _ch.invokeMethod('writeConfig',
        {'core': 'mihomo', 'config': buildConfig(nodes, secret: secret, hosts: hosts)});
    _detail(Msg.startingCore, kCoreLabel);
    await _ch.invokeMethod('start', {'core': 'mihomo', 'engine': Engine.mihomo.id});

    if (!await _waitNative({'core'}, const Duration(seconds: 20))) return;
    if (!await _waitApi()) {
      await _abort(Msg.apiNoResponse, kCoreLabel);
      return;
    }
    if (_cancelled) return;

    // Delay-test every server through the core, fastest first.
    _detail(Msg.findingFastest);
    final tags = [for (var i = 0; i < nodes.length; i++) nodeTag(i)];
    var (ranking, delays) = await _testAll(tags, 4000);
    if (ranking.isEmpty && !_cancelled) (ranking, delays) = await _testAll(tags, 8000);
    unawaited(_rememberPings(nodes, delays));
    if (_cancelled) return;
    if (ranking.isEmpty) {
      await _abort(Msg.noServerReachable);
      return;
    }
    // "auto" (url-test) follows the fastest live server and fails over on its own; if it is not
    // on the best measured server, pin the best one explicitly.
    await _api!.select('proxy', 'auto');
    final autoNow = await _api!.now('auto');
    var inUse = autoNow;
    if (autoNow == null || !ranking.contains(autoNow)) {
      await _api!.select('proxy', ranking.first);
      inUse = ranking.first;
    }

    _detail(Msg.securing);
    await _ch.invokeMethod('establish', {'title': _title});
    if (!await _waitNative({'connected', 'reconnecting'}, const Duration(seconds: 12))) return;
    if (_cancelled) return;

    // Verify through the tunnel; fall back to the next fastest servers when it does not pass.
    var info = await lookupExitIp();
    for (var i = 0; info == null && i < ranking.length && i < 4 && !_cancelled; i++) {
      _detail(Msg.tryingAnother);
      await _api!.select('proxy', ranking[i]);
      inUse = ranking[i];
      info = await lookupExitIp();
    }
    if (_cancelled) return;
    ip = info;
    ping = inUse == null ? null : delays[inUse];
    _set(VpnPhase.connected);
    _startPolling();
    _startWatchdog();
    _startTraffic();
    _startPing();
  }

  /// Servers one connect attempt starts with: the user's own servers (buildable for mihomo, fastest
  /// measured first) and then as many subscription candidates as the [maxCandidates] budget leaves.
  List<Node> _connectCandidates() {
    final mine = sortByPing(my.items, node: (s) => s.node, pings: pings);
    final picked = pickCandidates(nodesForCore([for (final s in mine) s.node]), max: maxCandidates, rng: null);
    if (picked.length >= maxCandidates) return picked.sublist(0, maxCandidates);
    final seen = {for (final n in picked) n.key};
    final rest = pickCandidates(sub.nodes, max: maxCandidates, rng: _rng)
        .where((n) => !seen.contains(n.key))
        .take(maxCandidates - picked.length);
    return [...picked, ...rest];
  }

  /// Remembers the delay of every server whose test completed in this round.
  Future<void> _rememberPings(List<Node> nodes, Map<String, int?> delays) async {
    final byKey = <String, int?>{};
    for (var i = 0; i < nodes.length; i++) {
      final t = nodeTag(i);
      if (delays.containsKey(t)) byKey[nodes[i].key] = delays[t];
    }
    await pings.putAll(byKey);
  }

  /// "Test ping": measures every server of "My servers" — no VPN connection needed (v2.2.1).
  ///
  /// Plain TCP connects run in parallel straight from Dart ([probeNodes]); the round-trip is the
  /// latency. Servers a TCP connect cannot judge (WireGuard, Hysteria2, TUIC: UDP only) stay
  /// untested instead of being marked failed. While connected to mihomo, servers the running
  /// session carries are still measured through the core (real end-to-end delay). Returns how
  /// many servers were tested.
  Future<int> testPings({int timeoutMs = kPingTimeoutMs}) async {
    if (pingTesting) return 0;
    final nodes = [for (final s in my.items) s.node];
    if (nodes.isEmpty) return 0;
    final api = phase == VpnPhase.connected ? _api : null;
    final tags = <String, String>{};
    if (api != null) {
      for (var i = 0; i < _session.length; i++) {
        tags[_session[i].key] = nodeTag(i);
      }
    }
    final viaCore = [for (final n in nodes) if (api != null && tags.containsKey(n.key)) n];
    final viaTcp = [
      for (final n in nodes)
        if (!(api != null && tags.containsKey(n.key)) && tcpProbeable(n.proto)) n
    ];
    final total = viaCore.length + viaTcp.length;
    if (total == 0) return 0;
    final results = <String, int?>{};
    pingTesting = true;
    pingDone = 0;
    pingTotal = total;
    notifyListeners();
    try {
      final core = <Future<void>>[];
      if (api != null) {
        for (final n in viaCore) {
          core.add(api.delay(tags[n.key]!, timeoutMs: timeoutMs).catchError((_) => null).then((d) {
            results[n.key] = d;
            if (pingTesting && pingDone < pingTotal) {
              pingDone++;
              notifyListeners();
            }
          }));
        }
      }
      final probed = viaTcp.isEmpty
          ? const <String, int?>{}
          : await probeNodes(
              viaTcp,
              timeoutMs: timeoutMs,
              resolve: hostResolver,
              onProgress: (done, _) {
                final d = viaCore.length + done;
                if (pingTesting && d > pingDone) {
                  pingDone = d > total ? total : d;
                  notifyListeners();
                }
              },
            );
      await Future.wait(core);
      results.addAll(probed);
      await pings.putAll(results);
      return results.length;
    } finally {
      pingTesting = false;
      notifyListeners();
    }
  }

  /// "My servers" whose measured ping failed or is at/above [maxMs] (default [kWeakPingMs]).
  /// Only servers with a measurement are listed: untested ones and UDP-only protocols that were
  /// never measured are left alone.
  List<MyServer> weakServers({int maxMs = kWeakPingMs}) {
    final out = <MyServer>[];
    for (final s in my.items) {
      final k = s.node.key;
      if (!pings.has(k)) continue;
      if (isWeakPing(pings.ms(k), maxMs: maxMs)) out.add(s);
    }
    return out;
  }

  /// Removes every server [weakServers] lists and returns how many were removed.
  Future<int> removeWeakServers({int maxMs = kWeakPingMs}) async {
    final weak = weakServers(maxMs: maxMs);
    if (weak.isEmpty) return 0;
    final n = await my.removeMany([for (final s in weak) s.id]);
    await pings.forget([for (final s in weak) s.node.key]);
    return n;
  }

  /// OpenVPN engine: a fresh-enough VPN Gate list, the best [kOvpnCandidates] servers handed to the
  /// engine (it tests them 4 at a time, keeps the fastest working one and the rest as spares), then
  /// the same chain as the Aether modes.
  Future<void> _connectOpenVpn() async {
    if (ovpn.servers.isEmpty || ovpn.stale) {
      _detail(Msg.updatingServers);
      await refreshOpenVpn().timeout(Duration(seconds: ovpn.servers.isEmpty ? 60 : 8), onTimeout: () => false);
      if (_cancelled) return;
    }
    final picks = pickOvpnCandidates(ovpn.servers);
    if (picks.isEmpty) {
      _set(VpnPhase.disconnected, Msg.noServers);
      return;
    }
    await _ch.invokeMethod('writeOpenVpnCandidates', {'json': candidatesJson(picks)});
    if (_cancelled) return;
    await _connectChain(starting: Msg.findingFastest);
  }

  /// Aether modes (WARP, gool, Psiphon, Tor) and OpenVPN: the native service starts the second core,
  /// then mihomo with a chain config whose single proxy (n0) is its SOCKS5 exit.
  Future<void> _connectChain({Msg? starting}) async {
    var e = engine;
    // An added `aether://` server brings its own profile: its peer / scan / IP family, and the
    // mode the link asks for (MASQUE h2 or h3, WireGuard, gool).
    final prof = e.isAether ? aetherProfile() : null;
    final peer = prof == null ? const AetherPeer() : aetherPeerOf(prof)!;
    if (prof != null) {
      final want = aetherEngineFor(prof);
      if (want != e && engines.contains(want)) {
        e = want;
        await _applyEngine(e);
      }
    }
    _session = const [];
    final secret = _randomSecret();
    final p = await SharedPreferences.getInstance();
    await p.setString('api_secret', secret);
    _api = ClashApi(secret, port: apiPort);
    await _ch.invokeMethod('writeConfig', {'core': 'mihomo', 'config': buildChainConfig(secret: secret)});
    _detail(starting ?? (e.family == EngineFamily.tor ? Msg.startingTor : Msg.startingCore), e.label);
    await _ch.invokeMethod('start', {
      'core': 'mihomo',
      'engine': e.id,
      ...aether.toArgs(),
      ...peer.toArgs(),
      if (peer.masqueSni.isNotEmpty && aether.masqueSni.isEmpty) 'masqueSni': peer.masqueSni,
    });
    if (!await _waitNative({'core'}, e.startTimeout)) return;
    if (!await _waitApi()) {
      await _abort(Msg.apiNoResponse, kCoreLabel);
      return;
    }
    if (_cancelled) return;
    _detail(Msg.securing);
    int? d;
    for (var i = 0; i < 3 && d == null && !_cancelled; i++) {
      d = await _api!.delay(nodeTag(0), timeoutMs: e.delayTimeoutMs);
    }
    if (_cancelled) return;
    if (d == null) {
      await _abort(Msg.noServerReachable);
      return;
    }
    await _ch.invokeMethod('establish', {'title': _title});
    if (!await _waitNative({'connected', 'reconnecting'}, const Duration(seconds: 12))) return;
    if (_cancelled) return;
    ip = await lookupExitIp();
    if (_cancelled) return;
    ping = d;
    _set(VpnPhase.connected);
    _startPolling();
    _startWatchdog();
    _startTraffic();
    _startPing();
  }

  /// Delay-tests [tags] in parallel. Returns when all answered/timed out, or - so a big list
  /// doesn't keep Connect waiting for its slowest servers - [kEarlyGrace] after [kEarlyGood]
  /// servers have passed (the ones still pending count as failed for this round).
  Future<(List<String>, Map<String, int?>)> _testAll(List<String> tags, int timeoutMs) async {
    final m = <String, int?>{}; // only tags whose test completed (pending ones stay unknown)
    final done = Completer<void>();
    var left = tags.length, good = 0;
    Timer? grace;
    void finish() {
      if (!done.isCompleted) done.complete();
    }

    if (tags.isEmpty) finish();
    for (final t in tags) {
      unawaited(_api!.delay(t, timeoutMs: timeoutMs).catchError((_) => null).then((d) {
        if (done.isCompleted) return;
        m[t] = d;
        if (d != null && d > 0 && ++good == kEarlyGood) grace = Timer(kEarlyGrace, finish);
        if (--left == 0) finish();
      }));
    }
    await done.future;
    grace?.cancel();
    final snap = Map<String, int?>.of(m);
    return (rankByDelay(snap), snap);
  }

  /// Connection ping chip: latency of the server in use, every [kPingInterval] while connected.
  void _startPing() {
    _pingTimer?.cancel();
    Future<void> tick() async {
      if (phase != VpnPhase.connected || _api == null || _pingBusy) return;
      _pingBusy = true;
      try {
        final cur = await _api!.activeNode();
        final d = cur == null ? null : await _api!.delay(cur, timeoutMs: 5000);
        if (phase == VpnPhase.connected && d != ping) {
          ping = d;
          notifyListeners();
        }
      } finally {
        _pingBusy = false;
      }
    }

    _pingTimer = Timer.periodic(pingInterval, (_) => tick());
    if (ping == null) unawaited(tick());
  }

  Future<bool> _waitApi() async {
    for (var i = 0; i < 40 && !_cancelled; i++) {
      if (await _api!.ready()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return false;
  }

  /// Waits for the native service to reach one of [states]; aborts on error/idle.
  Future<bool> _waitNative(Set<String> states, Duration max) async {
    final end = DateTime.now().add(max);
    while (DateTime.now().isBefore(end)) {
      if (_cancelled) return false;
      final st = await _status();
      final s = st['state'] as String? ?? '';
      if (states.contains(s)) return true;
      if (s == 'error' || s == 'idle') {
        final err = (st['error'] as String?) ?? '';
        if (err.isEmpty) {
          await _abort(Msg.stopped);
        } else {
          await _abort(Msg.raw, err);
        }
        return false;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    await _abort(Msg.timedOut);
    return false;
  }

  Future<void> _abort(Msg msg, [String arg = '']) async {
    try {
      await _ch.invokeMethod('stop');
    } catch (_) {}
    _stopTimers();
    ip = null;
    _set(VpnPhase.disconnected, msg, arg);
  }

  Future<void> disconnect() async {
    _stopTimers();
    _set(VpnPhase.disconnecting);
    try {
      await _ch.invokeMethod('stop');
    } catch (_) {}
    for (var i = 0; i < 25; i++) {
      final s = (await _status())['state'];
      if (s == null || s == 'idle' || s == 'error') break;
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    ip = null;
    _set(VpnPhase.disconnected);
  }

  void _startPolling() {
    _poll?.cancel();
    _link.reset();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (phase != VpnPhase.connected) return;
      final st = await _status();
      if (phase != VpnPhase.connected) return;
      final r = st['reconnects'];
      if (engine.isOpenVpn) {
        final a = ovpn.byId(st['auxActive'] as String?);
        final sp = st['auxSpeed'] is int && (st['auxSpeed'] as int) > 0 ? st['auxSpeed'] as int : null;
        if (a != null && a.id != ovpnActive?.id) {
          // the engine moved to another server (faster one, or failover): new exit IP and ping
          final moved = ovpnActive != null;
          ovpnActive = a;
          ovpnSpeed = sp;
          if (moved) {
            ping = null;
            unawaited(_refreshIp());
          }
          notifyListeners();
        } else if (sp != ovpnSpeed) {
          ovpnSpeed = sp;
          notifyListeners();
        }
      }
      switch (_link.onStatus(st['state'] as String?, reconnects: r is int ? r : null)) {
        case LinkEvent.dropped:
          _stopTimers();
          ip = null;
          final err = (st['error'] as String?) ?? '';
          _set(VpnPhase.disconnected, err.isEmpty ? Msg.none : Msg.raw, err);
        case LinkEvent.reconnecting:
          ping = null;
          _detail(Msg.reconnecting);
        case LinkEvent.reconnected:
          _detail(Msg.none);
          // after a network change the core starts over on "auto" (url-test)
          unawaited(_refreshIp());
        case LinkEvent.none:
          break;
      }
    });
  }

  /// While the app is open: if the server in use stops answering twice in a row, re-test and
  /// move to the fastest live one.
  void _startWatchdog() {
    _watchdog?.cancel();
    _watchFails = 0;
    _watchdog = Timer.periodic(const Duration(seconds: 30), (_) async {
      if (phase != VpnPhase.connected || _api == null || _link.reconnecting) return;
      if (engine.isOpenVpn) {
        await _watchOpenVpn();
        return;
      }
      // single-proxy chains (Aether modes) have nothing to fail over to
      if (engine != Engine.mihomo) return;
      final cur = await _api!.activeNode();
      if (cur == null) return;
      final d = await _api!.delay(cur, timeoutMs: 6000);
      if (d != null) {
        _watchFails = 0;
        return;
      }
      if (++_watchFails < 2) return;
      _watchFails = 0;
      final n = _session.isNotEmpty ? _session.length : min(maxCandidates, nodesForCore(sub.nodes).length);
      final tags = [for (var i = 0; i < n; i++) nodeTag(i)];
      final (ranking, delays) = await _testAll(tags, 6000);
      if (ranking.isNotEmpty && phase == VpnPhase.connected) {
        await _api!.select('proxy', ranking.first);
        ping = delays[ranking.first];
        notifyListeners();
        await _refreshIp();
      }
    });
  }

  /// OpenVPN: the engine switches to a spare server by itself when its tunnel stalls. If the exit
  /// still does not answer three checks in a row (90 s), every spare failed too: reconnect with a
  /// fresh list.
  Future<void> _watchOpenVpn() async {
    final d = await _api!.delay(nodeTag(0), timeoutMs: engine.delayTimeoutMs);
    if (d != null) {
      _watchFails = 0;
      if (ping == null) {
        ping = d;
        notifyListeners();
      }
      return;
    }
    if (++_watchFails < 3 || phase != VpnPhase.connected) return;
    _watchFails = 0;
    await disconnect();
    unawaited(refreshOpenVpn());
    await connect();
  }

  Future<void> _refreshIp() async {
    final info = await lookupExitIp();
    if (info != null && phase == VpnPhase.connected) {
      ip = info;
      notifyListeners();
    }
  }

  /// Live up/down counters, once a second while connected. Source: the core's Clash API
  /// (`/connections` totals); if that is unavailable, the native
  /// TrafficStats counters of the app uid (the core processes run under it).
  void _startTraffic() {
    _trafficTimer?.cancel();
    _meter.reset();
    traffic = TrafficStats.zero;
    _useNativeTraffic = false;
    var apiFails = 0;
    _trafficTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (phase != VpnPhase.connected || _trafficBusy) return;
      _trafficBusy = true;
      try {
        (int, int)? t;
        if (!_useNativeTraffic && _api != null) {
          t = await _api!.totals();
          if (t == null && ++apiFails >= 3) {
            _useNativeTraffic = true;
            _meter.reset();
          }
          if (t != null) apiFails = 0;
        }
        if (_useNativeTraffic) t = await _nativeTraffic();
        if (t != null && phase == VpnPhase.connected) {
          traffic = _meter.add(t.$1, t.$2, DateTime.now());
          notifyListeners();
        }
      } finally {
        _trafficBusy = false;
      }
    });
  }

  Future<(int, int)?> _nativeTraffic() async {
    try {
      final m = await _ch.invokeMapMethod<String, dynamic>('uidTraffic');
      final tx = m?['tx'], rx = m?['rx'];
      if (tx is int && rx is int && tx >= 0 && rx >= 0) return (tx, rx);
    } catch (_) {}
    return null;
  }

  void _stopTimers() {
    ovpnActive = null;
    ovpnSpeed = null;
    _poll?.cancel();
    _watchdog?.cancel();
    _trafficTimer?.cancel();
    _pingTimer?.cancel();
    _pingTimer = null;
    ping = null;
    _poll = null;
    _watchdog = null;
    _trafficTimer = null;
    traffic = TrafficStats.zero;
    _meter.reset();
  }

  static String _randomSecret() {
    final r = Random.secure();
    return List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  @override
  void dispose() {
    _stopTimers();
    _ovpnTimer?.cancel();
    super.dispose();
  }
}
