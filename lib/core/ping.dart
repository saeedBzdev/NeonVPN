// Latency probes that work without a VPN connection (v2.2.1).
//
// "Test ping" used to need a connected session: it asked the Clash API for its delay. "My
// servers" are now probed straight from Dart: a plain TCP connect to the server, and the
// handshake round-trip is taken as the latency. Host names are resolved with DoH once per round
// (lib/core/net.dart) so a blocked system DNS does not hide a working server. Protocols that only
// speak UDP (WireGuard, Hysteria2, TUIC) can not be judged by a TCP connect, so they are reported
// as untestable instead of failed.
import 'dart:async';
import 'dart:io';

import 'links.dart';
import 'net.dart';

/// A measured ping at or above this value counts as "weak" ("Remove weak/broken servers").
const int kWeakPingMs = 900;

/// TCP probes running at the same time.
const int kPingConcurrency = 32;

/// Per-probe connect timeout while disconnected.
const int kPingTimeoutMs = 3000;

/// False for protocols that only carry traffic over UDP: a TCP connect says nothing about them.
bool tcpProbeable(Proto p) => switch (p) {
      Proto.hysteria2 || Proto.tuic || Proto.wireguard => false,
      _ => true,
    };

/// True when a measured ping counts as weak or broken: failed (null / <= 0) or at/above [maxMs].
bool isWeakPing(int? ms, {int maxMs = kWeakPingMs}) => ms == null || ms <= 0 || ms >= maxMs;

/// Round-trip time in ms of one TCP connect to [host]:[port], or null when it did not connect
/// within [timeoutMs]. [address] skips the lookup; otherwise a host name is resolved with
/// [resolve] (default [dohResolve]) and resolving time is not counted.
Future<int?> tcpProbe(
  String host,
  int port, {
  int timeoutMs = kPingTimeoutMs,
  String? address,
  Future<List<String>> Function(String host)? resolve,
}) async {
  if (port < 1 || port > 65535) return null;
  var target = address;
  if (target == null) {
    if (InternetAddress.tryParse(host) != null) {
      target = host;
    } else {
      List<String> ips;
      try {
        ips = await (resolve ?? _doh)(host.toLowerCase());
      } catch (_) {
        ips = const [];
      }
      if (ips.isEmpty) return null;
      target = ips.first;
    }
  }
  final sw = Stopwatch()..start();
  try {
    final s = await Socket.connect(target, port, timeout: Duration(milliseconds: timeoutMs));
    sw.stop();
    s.destroy();
    final ms = sw.elapsedMilliseconds;
    return ms < 1 ? 1 : ms;
  } catch (_) {
    return null;
  }
}

Future<List<String>> _doh(String host) =>
    dohResolve(host, timeout: const Duration(milliseconds: kPingTimeoutMs));

/// Probes every node of [nodes] that [tcpProbeable] accepts, [concurrency] at a time, and maps
/// each node's key to its latency in ms (null = failed). Skipped (UDP-only) nodes are absent.
/// [onProgress] is called as probes finish. [resolve] replaces DoH (tests).
Future<Map<String, int?>> probeNodes(
  List<Node> nodes, {
  int timeoutMs = kPingTimeoutMs,
  int concurrency = kPingConcurrency,
  Future<List<String>> Function(String host)? resolve,
  void Function(int done, int total)? onProgress,
}) async {
  final todo = [for (final n in nodes) if (tcpProbeable(n.proto)) n];
  final out = <String, int?>{};
  if (todo.isEmpty) return out;
  final r = resolve ?? _doh;
  final cache = <String, Future<List<String>>>{};
  Future<List<String>> cached(String h) => cache.putIfAbsent(h, () async {
        try {
          return await r(h);
        } catch (_) {
          return const <String>[];
        }
      });
  var next = 0;
  var done = 0;
  Future<void> worker() async {
    while (true) {
      final i = next++;
      if (i >= todo.length) return;
      final n = todo[i];
      String? address;
      if (InternetAddress.tryParse(n.server) == null) {
        final ips = await cached(n.server.toLowerCase());
        if (ips.isEmpty) {
          out[n.key] = null;
          done++;
          onProgress?.call(done, todo.length);
          continue;
        }
        address = ips.first;
      }
      out[n.key] = await tcpProbe(n.server, n.port, timeoutMs: timeoutMs, address: address);
      done++;
      onProgress?.call(done, todo.length);
    }
  }

  final workers = todo.length < concurrency ? todo.length : concurrency;
  await Future.wait([for (var i = 0; i < workers; i++) worker()]);
  return out;
}
