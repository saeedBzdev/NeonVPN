// Pure display helpers: IP masking and byte/speed formatting.

const String kMaskDot = '•••';

/// Hides the middle of an IP for display.
///   IPv4 185.12.34.56          -> 185.•••.•••.56
///   IPv6 2a01:4f8:c0c:1234::1  -> 2a01:•••:1        (first and last group only)
///   IPv4-mapped ::ffff:1.2.3.4 -> 1.•••.•••.4
/// Anything that is not an IP is returned unchanged.
String maskIp(String ip) {
  final s = ip.trim();
  final v4 = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$').firstMatch(s);
  if (v4 != null) return '${v4.group(1)}.$kMaskDot.$kMaskDot.${v4.group(4)}';
  if (s.contains(':')) {
    var addr = s;
    final pct = addr.indexOf('%'); // zone id
    if (pct >= 0) addr = addr.substring(0, pct);
    final mapped = RegExp(r'^::ffff:(\d{1,3}(?:\.\d{1,3}){3})$', caseSensitive: false).firstMatch(addr);
    if (mapped != null) return maskIp(mapped.group(1)!);
    if (!RegExp(r'^[0-9a-fA-F:]+$').hasMatch(addr) || addr.split('::').length > 2) return s;
    final groups = addr.split(':');
    final first = groups.first.isEmpty ? '0' : groups.first;
    final last = groups.last.isEmpty ? '0' : groups.last;
    return '$first:$kMaskDot:$last';
  }
  return s;
}

/// 0 B, 512 B, 1.2 KB, 34 MB, 1.05 GB (binary units, short labels).
String formatBytes(num bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var v = bytes.toDouble();
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  final String n;
  if (i == 0) {
    n = v.round().toString();
  } else if (v < 10) {
    n = v.toStringAsFixed(v < 1 ? 2 : 1);
  } else {
    n = v.round().toString();
  }
  return '$n ${units[i]}';
}

String formatSpeed(num bytesPerSecond) => '${formatBytes(bytesPerSecond)}/s';
