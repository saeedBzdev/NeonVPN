// Licence of Neon VPN and the third-party components it ships (v2.0.0). Kept in sync with
// LICENSE and THIRD_PARTY_NOTICES.md at the repository root.

const String kAppLicense = 'GNU AGPL-3.0';
const String kSourceUrl = 'https://github.com/saeedBzdev/NeonVPN';
const String kAgplUrl = 'https://www.gnu.org/licenses/agpl-3.0.html';

class ThirdParty {
  const ThirdParty(this.name, this.license, this.url, this.role, [this.texts = const []]);
  final String name, license, url, role;

  /// Licence / notice texts shipped in the APK (assets/licenses/), shown in the licence sheet.
  final List<String> texts;
}

const String kLicenceDir = 'assets/licenses';

const List<ThirdParty> kThirdParty = [
  ThirdParty('Mihomo', 'GPL-3.0', 'https://github.com/MetaCubeX/mihomo', 'front proxy core (libmihomo.so)',
      ['$kLicenceDir/GPL-3.0.txt']),
  ThirdParty('Aether', 'AGPL-3.0', 'https://github.com/CluvexStudio/Aether',
      'WARP / gool / Psiphon / Tor engine, v2.5.0 official build (libaether.so)',
      ['$kLicenceDir/aether-LICENSE.txt', '$kLicenceDir/aether-THIRD-PARTY-NOTICES.txt']),
  ThirdParty('psiphon-tunnel-core', 'GPL-3.0', 'https://github.com/Psiphon-Labs/psiphon-tunnel-core',
      'Psiphon, from the Aether 2.5.0 release (libpsiphon.so)',
      ['$kLicenceDir/GPL-3.0.txt', '$kLicenceDir/psiphon-tunnel-core-THIRD-PARTY-NOTICES.txt']),
  ThirdParty('lyrebird', 'BSD-3-Clause / GPL-3.0', 'https://gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/lyrebird',
      'Tor bridges obfs4 / webtunnel / snowflake, from the Aether 2.5.0 release (liblyrebird.so)',
      ['$kLicenceDir/lyrebird-LICENSE.txt', '$kLicenceDir/GPL-3.0.txt', '$kLicenceDir/lyrebird-THIRD-PARTY-NOTICES.txt']),
  ThirdParty('tun2socks (badvpn)', 'BSD-3-Clause', 'https://github.com/ambrop72/badvpn', 'TUN to SOCKS (libtun2socks.so)'),
  ThirdParty('Flutter', 'BSD-3-Clause', 'https://github.com/flutter/flutter', 'UI framework'),
  ThirdParty('Vazirmatn', 'OFL-1.1', 'https://github.com/rastikerdar/vazirmatn', 'font'),
];
