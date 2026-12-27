// Iran direct routing (v2.2.0): optional mihomo rules that send Iranian traffic DIRECT (bypassing
// the tunnel) when the user enables the Settings toggle. Fail-open by design:
//   * rule files (geoip.metadb / geosite.dat in the core's work dir) are downloaded on first enable
//     and refreshed every 7 days on app open; if a download fails, nothing happens - the previous
//     state is kept.
//   * [directRules] only emits a GEOIP/GEOSITE rule when its data file is already on disk, so the
//     core never needs a runtime download; without any file the config is exactly as before.
import 'dart:io';

import 'package:flutter/services.dart';

import 'net.dart';

const String kPrefIranDirect = 'iran_direct';

const MethodChannel _ch = MethodChannel('neonvpn/vpn');

/// Raw geo data from MetaCubeX/meta-rules-dat (branch `meta`), the format mihomo reads
/// (geoip.metadb for GEOIP, v2fly-format geosite.dat for GEOSITE, `category-ir` present).
const String kGeoIpUrl = 'https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/geoip.metadb';
const String kGeoSiteUrl = 'https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/geosite/geosite.dat';
const Duration kGeoRefreshAfter = Duration(days: 7);

/// Directory the core runs in (`-d` = the config's parent, filesDir/mihomo on Android).
Directory _coreDir(String filesDirPath) => Directory('$filesDirPath/mihomo');

File _geoIpFile(String filesDirPath) => File('${_coreDir(filesDirPath).path}/geoip.metadb');
File _geoSiteFile(String filesDirPath) => File('${_coreDir(filesDirPath).path}/geosite.dat');

/// Resolves the app files dir over the platform channel (empty on the host VM / tests).
Future<String> appFilesDir() async {
  try {
    return await _ch.invokeMethod<String>('filesDir') ?? '';
  } catch (_) {
    return '';
  }
}

/// mihomo rules that route Iranian traffic DIRECT, prepended before the app's own rules.
/// GEOSITE/GEOIP are only included when the corresponding data file exists locally.
List<String> directRules(String filesDirPath) {
  if (filesDirPath.isEmpty) return const [];
  return [
    'DOMAIN-SUFFIX,ir,DIRECT',
    if (_geoSiteFile(filesDirPath).existsSync()) 'GEOSITE,category-ir,DIRECT',
    if (_geoIpFile(filesDirPath).existsSync()) 'GEOIP,IR,DIRECT,no-resolve',
  ];
}

/// True when both rule files are present (UI hint: the toggle is fully active).
bool rulesPresent(String filesDirPath) =>
    filesDirPath.isNotEmpty && _geoIpFile(filesDirPath).existsSync() && _geoSiteFile(filesDirPath).existsSync();

/// Downloads / refreshes the rule files. Never throws; returns true when both files are present
/// afterwards. [viaProxy] sends the fetch through the tunnel (GitHub raw can be unreachable in IR).
Future<bool> ensureRules(String filesDirPath, {bool force = false, bool viaProxy = false}) async {
  if (filesDirPath.isEmpty) return false;
  var ok = true;
  for (final (url, file) in [(kGeoIpUrl, _geoIpFile(filesDirPath)), (kGeoSiteUrl, _geoSiteFile(filesDirPath))]) {
    if (!force && _fresh(file)) continue;
    ok = ok && await _download(url, file, viaProxy: viaProxy);
  }
  return ok && rulesPresent(filesDirPath);
}

bool _fresh(File f) {
  try {
    if (!f.existsSync() || f.lengthSync() < 1024) return false;
    final age = DateTime.now().difference(f.lastModifiedSync());
    return age < kGeoRefreshAfter;
  } catch (_) {
    return false;
  }
}

Future<bool> _download(String url, File file, {required bool viaProxy}) async {
  try {
    final bytes = await httpGetBytes(url, viaProxy: viaProxy, timeout: const Duration(seconds: 25));
    if (bytes.length < 1024) return false;
    await file.parent.create(recursive: true);
    // Atomic: tmp + rename, so a partial download can never be picked up as a rule file.
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    if (tmp.lengthSync() < 1024) {
      tmp.deleteSync();
      return false;
    }
    if (tmp.existsSync()) tmp.renameSync(file.path);
    return true;
  } catch (_) {
    return false;
  }
}
