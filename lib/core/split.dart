// Per-app split tunneling (v2.0.0). The choice lives in the native prefs (the VPN service reads it
// when it creates the TUN, also when started by the Quick Settings tile), see SplitTunnel.kt.
import 'package:flutter/services.dart';

enum SplitMode {
  /// every app uses the VPN
  off,

  /// only the selected apps use the VPN
  include,

  /// the selected apps bypass the VPN
  exclude,
}

SplitMode splitModeFromName(String? n) =>
    SplitMode.values.firstWhere((m) => m.name == n, orElse: () => SplitMode.off);

final RegExp _pkgRe = RegExp(r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$');

bool isPackageName(String s) => _pkgRe.hasMatch(s);

/// Immutable split-tunnel choice.
class SplitConfig {
  SplitConfig({this.mode = SplitMode.off, Iterable<String> apps = const []})
      : apps = Set.unmodifiable({for (final a in apps) if (isPackageName(a.trim())) a.trim()});

  final SplitMode mode;
  final Set<String> apps;

  static final SplitConfig none = SplitConfig();

  /// Include mode with nothing selected routes nothing, so the service treats it as off.
  SplitMode get effectiveMode => mode == SplitMode.include && apps.isEmpty ? SplitMode.off : mode;

  bool get active => effectiveMode != SplitMode.off;

  SplitConfig withMode(SplitMode m) => SplitConfig(mode: m, apps: apps);

  SplitConfig toggle(String pkg) {
    final next = Set<String>.of(apps);
    if (!next.remove(pkg)) next.add(pkg);
    return SplitConfig(mode: mode, apps: next);
  }

  SplitConfig clear() => SplitConfig(mode: mode);

  /// Does [pkg] go through the VPN with this config? (Neon VPN itself never does.)
  bool routesThroughVpn(String pkg, {String own = 'com.neonvpn.neonvpn'}) {
    if (pkg == own) return false;
    return switch (effectiveMode) {
      SplitMode.off => true,
      SplitMode.include => apps.contains(pkg),
      SplitMode.exclude => !apps.contains(pkg),
    };
  }

  Map<String, Object> toMap() => {'mode': mode.name, 'apps': (apps.toList()..sort())};

  factory SplitConfig.fromMap(Map<dynamic, dynamic>? m) {
    if (m == null) return SplitConfig.none;
    final apps = m['apps'];
    return SplitConfig(
      mode: splitModeFromName(m['mode'] as String?),
      apps: apps is List ? apps.whereType<String>() : const [],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SplitConfig && other.mode == mode && other.apps.length == apps.length && other.apps.containsAll(apps);

  @override
  int get hashCode => Object.hash(mode, Object.hashAllUnordered(apps));
}

/// One installed (launchable) app.
class AppEntry {
  const AppEntry({required this.package, required this.label, this.system = false});
  final String package;
  final String label;
  final bool system;

  factory AppEntry.fromMap(Map<dynamic, dynamic> m) => AppEntry(
        package: (m['package'] as String?) ?? '',
        label: (m['label'] as String?) ?? (m['package'] as String? ?? ''),
        system: m['system'] == true,
      );
}

/// Search + order for the picker: selected apps first, then user apps, then system apps, each by
/// label (case-insensitive). [query] matches the label or the package name.
List<AppEntry> filterApps(List<AppEntry> apps, String query, Set<String> selected, {bool showSystem = true}) {
  final q = query.trim().toLowerCase();
  final out = [
    for (final a in apps)
      if ((showSystem || !a.system || selected.contains(a.package)) &&
          (q.isEmpty || a.label.toLowerCase().contains(q) || a.package.toLowerCase().contains(q)))
        a,
  ];
  int group(AppEntry a) => selected.contains(a.package) ? 0 : (a.system ? 2 : 1);
  out.sort((a, b) {
    final g = group(a).compareTo(group(b));
    return g != 0 ? g : a.label.toLowerCase().compareTo(b.label.toLowerCase());
  });
  return out;
}

/// Method-channel access to the native split settings and the app list.
class SplitStore {
  SplitStore([MethodChannel? ch]) : _ch = ch ?? const MethodChannel('neonvpn/vpn');
  final MethodChannel _ch;

  Future<SplitConfig> load() async {
    try {
      return SplitConfig.fromMap(await _ch.invokeMapMethod<String, dynamic>('getSplit'));
    } catch (_) {
      return SplitConfig.none;
    }
  }

  Future<void> save(SplitConfig c) async {
    try {
      await _ch.invokeMethod('setSplit', c.toMap());
    } catch (_) {}
  }

  Future<List<AppEntry>> apps() async {
    try {
      final l = await _ch.invokeListMethod<dynamic>('listApps') ?? const [];
      return [for (final m in l) if (m is Map) AppEntry.fromMap(m)];
    } catch (_) {
      return const [];
    }
  }

  Future<Uint8List?> icon(String pkg) async {
    try {
      return await _ch.invokeMethod<Uint8List>('appIcon', {'package': pkg});
    } catch (_) {
      return null;
    }
  }
}
