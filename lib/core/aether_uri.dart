// `aether://` share links (v2.2.1): a whole Aether connection profile in one URI, e.g.
//
//   aether://162.159.198.37:443?protocol=masque&scan=balanced&ip=v4&transport=h2#A
//
// host:port  the WARP / Cloudflare edge the link pins  → `--peer <host>:<port>` (skips scanning)
// protocol   masque (default) | wg | gool               → which Aether mode to run
// scan       turbo | balanced | thorough | verified | ironclad   → `--scan <mode>`
// ip         v4 | v6 | both                             → `--ip <choice>`
// transport  h2 | h3 (MASQUE only)                      → HTTP/2 or HTTP/3 mode of MASQUE
// sni        optional MASQUE SNI name                   → `--masque-sni` when the user set none
// #fragment  display name
//
// The link is stored as a [Node] with [Proto.aether]; it is not a mihomo proxy: when the Aether
// engine connects, the best such server supplies the peer / scan / IP options (see
// AetherPeer in engines.dart) and picks the matching engine mode (h2 → WARP HTTP/2, h3 → HTTP/3,
// wg → WireGuard, gool → gool).
import 'links.dart';

/// Protocols an `aether://` link may ask for (the Aether binary also has `mim`; this app has no
/// mode for it, so it is rejected with a clear message).
const List<String> kAetherUriProtocols = ['masque', 'wg', 'gool'];
const List<String> kAetherUriScans = ['turbo', 'balanced', 'thorough', 'verified', 'ironclad'];
const List<String> kAetherUriIps = ['v4', 'v6', 'both'];
const List<String> kAetherUriTransports = ['h2', 'h3'];

/// Outcome of reading an `aether://` link: a [node], or an error key + argument for the UI.
class AetherUriResult {
  const AetherUriResult.ok(Node this.node) : error = '', errorArg = '';
  const AetherUriResult.error(this.error, [this.errorArg = '']) : node = null;

  final Node? node;

  /// Strings key of the problem (`errAetherPeer`, `errAetherProtocol`, `errAetherOption`).
  final String error;

  /// Value that goes into the error text (`{}`).
  final String errorArg;

  bool get ok => node != null;
}

/// True for text that starts with the `aether://` scheme.
bool isAetherUri(String text) => text.trim().toLowerCase().startsWith('aether://');

/// Parses one `aether://host:port?...` link. Returns null when [text] is not an `aether://` link.
AetherUriResult? parseAetherUri(String text) {
  final t = text.trim();
  if (!isAetherUri(t)) return null;
  final uri = Uri.tryParse(t);
  if (uri == null || uri.host.isEmpty || !uri.hasPort) return const AetherUriResult.error('errAetherPeer');
  final port = uri.port;
  if (port < 1 || port > 65535) return const AetherUriResult.error('errAetherPeer');
  final q = uri.queryParameters;
  const known = {'protocol', 'scan', 'ip', 'transport', 'sni'};
  for (final k in q.keys) {
    if (!known.contains(k)) return AetherUriResult.error('errAetherOption', k);
  }
  final protocol = (q['protocol'] ?? 'masque').trim().toLowerCase();
  if (!kAetherUriProtocols.contains(protocol)) return AetherUriResult.error('errAetherProtocol', protocol);
  final scan = (q['scan'] ?? '').trim().toLowerCase();
  if (scan.isNotEmpty && !kAetherUriScans.contains(scan)) return AetherUriResult.error('errAetherOption', 'scan=$scan');
  final ip = (q['ip'] ?? '').trim().toLowerCase();
  if (ip.isNotEmpty && !kAetherUriIps.contains(ip)) return AetherUriResult.error('errAetherOption', 'ip=$ip');
  final transport = (q['transport'] ?? '').trim().toLowerCase();
  if (transport.isNotEmpty && !kAetherUriTransports.contains(transport)) {
    return AetherUriResult.error('errAetherOption', 'transport=$transport');
  }
  if (transport.isNotEmpty && protocol != 'masque') {
    return AetherUriResult.error('errAetherOption', 'transport=$transport');
  }
  final sni = (q['sni'] ?? '').trim();
  if (sni.isNotEmpty && !RegExp(r'^[A-Za-z0-9.-]{1,253}$').hasMatch(sni)) {
    return AetherUriResult.error('errAetherOption', 'sni=$sni');
  }
  var name = uri.fragment.trim();
  try {
    name = Uri.decodeComponent(name).trim();
  } catch (_) {}
  final host = uri.host;
  final node = Node(
    proto: Proto.aether,
    server: host,
    port: port,
    name: name.isEmpty ? 'Aether' : name,
    sni: sni,
    aetherProtocol: protocol,
    aetherScan: scan,
    aetherIp: ip,
    aetherTransport: transport,
  );
  if (!isValidNode(node)) return const AetherUriResult.error('errAetherPeer');
  return AetherUriResult.ok(node);
}

/// All `aether://` links of a multi-line input: valid ones become nodes, rejected lines are
/// counted in [skipped], and the first problem is kept as [error] (+ [errorArg]).
({List<Node> nodes, int skipped, String error, String errorArg}) parseAetherLinksAll(String text) {
  final lines = [
    for (final l in text.split(RegExp(r'[\r\n]+')))
      if (isAetherUri(l)) l.trim(),
  ];
  final nodes = <Node>[];
  var skipped = 0;
  var error = '';
  var arg = '';
  for (final l in lines) {
    final r = parseAetherUri(l);
    if (r == null) continue;
    if (r.node != null) {
      nodes.add(r.node!);
    } else {
      skipped++;
      if (error.isEmpty) {
        error = r.error;
        arg = r.errorArg;
      }
    }
  }
  return (nodes: nodes, skipped: skipped, error: error, errorArg: arg);
}
