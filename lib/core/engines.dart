// Connection engines (v2.0.0): which core carries the traffic.
//
// Mihomo is always the front core (SOCKS/HTTP inbound for tun2socks, DNS, Clash API). Every other
// engine is a mode of Aether (CluvexStudio/Aether v2.5.0, AGPL-3.0, the author's prebuilt release with
// psiphon-tunnel-core and lyrebird). The native service first starts Aether with a local SOCKS5 exit
// ([kAuxPort]) and mihomo gets a "chain" config whose single proxy is that port. The command lines are
// built on the Kotlin side (Engines.kt) so the Quick Settings tile can start the same mode.
//
// v2.1.0: OpenVPN is a third, separate engine (not an Aether mode): libovpn.so connects to public
// VPN Gate servers (lib/core/openvpn.dart keeps the list) and serves the same local SOCKS5 exit.
import 'package:shared_preferences/shared_preferences.dart';

import 'configs.dart';
import 'links.dart';

/// Engine families shown as the top row of the picker (Aether's are grouped under it).
enum EngineFamily { mihomo, warp, gool, psiphon, tor, openvpn }

enum Engine {
  mihomo('mihomo', EngineFamily.mihomo),
  warpH3('warp_h3', EngineFamily.warp),
  warpH2('warp_h2', EngineFamily.warp),
  wireguard('wireguard', EngineFamily.warp),
  gool('gool', EngineFamily.gool),
  psiphonInside('psiphon_inside', EngineFamily.psiphon),
  psiphonReverse('psiphon_reverse', EngineFamily.psiphon),
  psiphonOnly('psiphon_only', EngineFamily.psiphon),
  torInside('tor_inside', EngineFamily.tor),
  torReverse('tor_reverse', EngineFamily.tor),
  torOnly('tor_only', EngineFamily.tor),
  openvpn('openvpn', EngineFamily.openvpn);

  const Engine(this.id, this.family);

  /// Id shared with the native side (Engines.kt) and stored in prefs.
  final String id;
  final EngineFamily family;
}

/// prefs key of the selected engine.
const String kPrefEngine = 'engine';

/// Local SOCKS5 port of the second core (Engines.AUX_PORT on the Kotlin side).
const int kAuxPort = 10818;

/// Display names of the families (product names, not translated).
const Map<EngineFamily, String> kFamilyLabels = {
  EngineFamily.mihomo: 'Mihomo',
  EngineFamily.warp: 'WARP',
  EngineFamily.gool: 'gool',
  EngineFamily.psiphon: 'Psiphon',
  EngineFamily.tor: 'Tor',
  EngineFamily.openvpn: 'OpenVPN',
};

/// Engine from a stored / native id. Ids of earlier 2.0.0 builds: aether -> WARP (HTTP/3),
/// tor -> Tor only; any unknown id -> Mihomo.
Engine engineFromName(String? name) => switch (name) {
      'aether' => Engine.warpH3,
      'tor' => Engine.torOnly,
      _ => Engine.values.firstWhere((e) => e.id == name || e.name == name, orElse: () => Engine.mihomo),
    };

/// Modes of one family, in picker order.
List<Engine> modesOf(EngineFamily f) => [for (final e in Engine.values) if (e.family == f) e];

extension EngineX on Engine {
  /// A mode of Aether (WARP, gool, Psiphon, Tor).
  bool get isAether => family != EngineFamily.mihomo && family != EngineFamily.openvpn;

  /// The OpenVPN engine (VPN Gate servers).
  bool get isOpenVpn => family == EngineFamily.openvpn;

  /// Short label of the mode inside its family ("HTTP/3", "Inside WARP", ...): a strings key.
  String get modeKey => 'mode_$id';

  /// Product label ("WARP", "Tor", ...).
  String get label => kFamilyLabels[family]!;

  /// True when this engine uses the subscription server lists (method row).
  bool get usesServerLists => this == Engine.mihomo;

  /// Uses Tor bridges (pluggable transports via lyrebird).
  bool get usesBridges => this == Engine.torReverse || this == Engine.torOnly;

  /// How long connect waits for the native service to bring the cores up.
  Duration get startTimeout => switch (family) {
        EngineFamily.mihomo => const Duration(seconds: 20),
        EngineFamily.tor => const Duration(seconds: 250),
        EngineFamily.psiphon => const Duration(seconds: 160),
        EngineFamily.openvpn => const Duration(seconds: 140),
        _ => const Duration(seconds: 100),
      };

  /// Delay-test timeout through the chain (Tor circuits are slow).
  int get delayTimeoutMs => switch (family) {
        EngineFamily.tor => 15000,
        EngineFamily.psiphon => 12000,
        EngineFamily.openvpn => 10000,
        _ => 8000,
      };

  /// Label shown as "via …" while connected.
  String get coreLabel => switch (family) {
        EngineFamily.mihomo => 'Mihomo',
        EngineFamily.openvpn => 'OpenVPN · Mihomo',
        _ => '$label · Aether · Mihomo',
      };
}

/// Connection overrides an `aether://` server brings (v2.2.1): a pinned peer, a scan mode and an
/// IP family. Empty values keep Aether's defaults.
class AetherPeer {
  const AetherPeer({this.peer = '', this.scan = '', this.ip = '', this.masqueSni = ''});

  /// host:port of the WARP edge → `--peer`.
  final String peer;

  /// turbo | balanced | thorough | verified | ironclad → `--scan`.
  final String scan;

  /// v4 | v6 | both → `--ip`.
  final String ip;

  /// `--masque-sni` used when the Aether settings leave it empty.
  final String masqueSni;

  /// Extra arguments of the native `start` call.
  Map<String, String> toArgs() => {'peer': peer, 'scan': scan, 'ip': ip};

  @override
  bool operator ==(Object other) =>
      other is AetherPeer && other.peer == peer && other.scan == scan && other.ip == ip && other.masqueSni == masqueSni;

  @override
  int get hashCode => Object.hash(peer, scan, ip, masqueSni);
}

/// The Aether mode an `aether://` server asks for: `wg` → WireGuard, `gool` → gool,
/// `masque` + `h2` → WARP HTTP/2, anything else → WARP HTTP/3.
Engine aetherEngineFor(Node n) => switch (n.aetherProtocol) {
      'wg' => Engine.wireguard,
      'gool' => Engine.gool,
      _ => n.aetherTransport == 'h2' ? Engine.warpH2 : Engine.warpH3,
    };

/// The native overrides of an `aether://` server; null for every other node.
AetherPeer? aetherPeerOf(Node n) {
  if (n.proto != Proto.aether) return null;
  final host = n.server.contains(':') && !n.server.startsWith('[') ? '[${n.server}]' : n.server;
  return AetherPeer(peer: '$host:${n.port}', scan: n.aetherScan, ip: n.aetherIp, masqueSni: n.sni);
}

/// User options of the Aether modes (Settings → Aether). Passed to the native side on connect; it
/// keeps them for the Quick Settings tile. Values follow Aether 2.5.0's flags.
class AetherOptions {
  const AetherOptions({
    this.nat64 = 'auto',
    this.handshakeVia = 'off',
    this.masqueSni = '',
    this.torBridges = 'auto',
    this.torBridgeLine = '',
  });

  /// gool's NAT64 (`--nat64`): auto | NL | GB | FI | US | off.
  final String nat64;

  /// `--handshake-via`: off or a region where Psiphon makes the HTTP/3 handshake (DE, NL, ...).
  final String handshakeVia;

  /// `--masque-sni`: empty = Aether's own list; one name or a comma list.
  final String masqueSni;

  /// Tor bridges (reverse / only modes): auto (plain first, then bridges) | now | off.
  final String torBridges;

  /// Optional bridge line of the user's own (obfs4 / webtunnel / snowflake).
  final String torBridgeLine;

  static const List<String> nat64Choices = ['auto', 'NL', 'GB', 'FI', 'US', 'off'];
  static const List<String> handshakeChoices = ['off', 'DE', 'NL', 'GB', 'FI', 'US'];
  static const List<String> bridgeChoices = ['auto', 'now', 'off'];

  AetherOptions copyWith({String? nat64, String? handshakeVia, String? masqueSni, String? torBridges, String? torBridgeLine}) =>
      AetherOptions(
        nat64: nat64 ?? this.nat64,
        handshakeVia: handshakeVia ?? this.handshakeVia,
        masqueSni: masqueSni ?? this.masqueSni,
        torBridges: torBridges ?? this.torBridges,
        torBridgeLine: torBridgeLine ?? this.torBridgeLine,
      );

  /// Normalised copy (unknown choices fall back to the defaults, SNI list cleaned).
  AetherOptions normalized() => AetherOptions(
        nat64: nat64Choices.contains(nat64) ? nat64 : 'auto',
        handshakeVia: handshakeChoices.contains(handshakeVia) ? handshakeVia : 'off',
        masqueSni: masqueSni
            .split(RegExp(r'[,\s]+'))
            .where((n) => RegExp(r'^[A-Za-z0-9.-]{1,253}$').hasMatch(n) && n.contains('.'))
            .join(','),
        torBridges: bridgeChoices.contains(torBridges) ? torBridges : 'auto',
        torBridgeLine: torBridgeLine.split('\n').first.trim(),
      );

  /// Arguments of the native `start` call.
  Map<String, String> toArgs() {
    final n = normalized();
    return {
      'nat64': n.nat64,
      'handshakeVia': n.handshakeVia,
      'masqueSni': n.masqueSni,
      'torBridges': n.torBridges,
      'torBridgeLine': n.torBridgeLine,
    };
  }

  static Future<AetherOptions> load() async {
    final p = await SharedPreferences.getInstance();
    return AetherOptions(
      nat64: p.getString('aether_nat64') ?? 'auto',
      handshakeVia: p.getString('aether_handshake_via') ?? 'off',
      masqueSni: p.getString('aether_masque_sni') ?? '',
      torBridges: p.getString('aether_tor_bridges') ?? 'auto',
      torBridgeLine: p.getString('aether_tor_bridge_line') ?? '',
    ).normalized();
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    final n = normalized();
    await p.setString('aether_nat64', n.nat64);
    await p.setString('aether_handshake_via', n.handshakeVia);
    await p.setString('aether_masque_sni', n.masqueSni);
    await p.setString('aether_tor_bridges', n.torBridges);
    await p.setString('aether_tor_bridge_line', n.torBridgeLine);
  }

  @override
  bool operator ==(Object other) =>
      other is AetherOptions &&
      other.nat64 == nat64 &&
      other.handshakeVia == handshakeVia &&
      other.masqueSni == masqueSni &&
      other.torBridges == torBridges &&
      other.torBridgeLine == torBridgeLine;

  @override
  int get hashCode => Object.hash(nat64, handshakeVia, masqueSni, torBridges, torBridgeLine);
}

/// Mihomo config for the Aether modes and the OpenVPN engine: one SOCKS5 proxy (Aether's exit on 127.0.0.1:[kAuxPort]) as
/// n0. DNS goes over DoH (port 443) through it, because Tor and Psiphon exits carry TCP only; UDP from apps is not relayed (QUIC falls back to TCP).
String buildChainConfig({required String secret, String logLevel = 'warning'}) {
  final cfg = <String, dynamic>{
    'mixed-port': kMixedPort,
    'allow-lan': false,
    'bind-address': '127.0.0.1',
    'mode': 'rule',
    'log-level': logLevel,
    'ipv6': false,
    'unified-delay': true,
    'tcp-concurrent': true,
    'external-controller': '127.0.0.1:$kApiPort',
    'secret': secret,
    'geo-auto-update': false,
    'profile': {'store-selected': false, 'store-fake-ip': false},
    'dns': {
      'enable': true,
      'use-hosts': true,
      'use-system-hosts': false,
      'ipv6': false,
      'enhanced-mode': 'normal',
      'nameserver': ['https://1.1.1.1/dns-query#proxy', 'https://8.8.8.8/dns-query#proxy'],
      'proxy-server-nameserver': ['system'],
      'direct-nameserver': ['system'],
    },
    'proxies': [
      {'name': nodeTag(0), 'type': 'socks5', 'server': '127.0.0.1', 'port': kAuxPort, 'udp': false},
      {'name': 'dns-out', 'type': 'dns'},
    ],
    'proxy-groups': [
      {
        'name': 'proxy',
        'type': 'select',
        'proxies': [nodeTag(0)],
      },
      {
        'name': 'auto',
        'type': 'select',
        'proxies': [nodeTag(0)],
      },
    ],
    'rules': [
      'DST-PORT,53,dns-out',
      'IP-CIDR,127.0.0.0/8,DIRECT,no-resolve',
      'IP-CIDR,10.0.0.0/8,DIRECT,no-resolve',
      'IP-CIDR,172.16.0.0/12,DIRECT,no-resolve',
      'IP-CIDR,192.168.0.0/16,DIRECT,no-resolve',
      'IP-CIDR,169.254.0.0/16,DIRECT,no-resolve',
      'MATCH,proxy',
    ],
  };
  return toYaml(cfg);
}
