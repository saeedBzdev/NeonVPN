// Split tunneling page (v2.0.0): mode (all apps / only selected / bypass selected) and an app
// picker with search. Every change is saved at once (native prefs); it applies on the next connect.
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/split.dart';
import '../l10n/strings.dart';
import 'glass.dart';

class SplitTunnelPage extends StatefulWidget {
  const SplitTunnelPage({
    super.key,
    required this.initial,
    required this.store,
    required this.onSaved,
    this.animate = true,
  });
  final SplitConfig initial;
  final SplitStore store;
  final Future<void> Function(SplitConfig) onSaved;

  /// false in tests / screenshots (no animated background).
  final bool animate;

  @override
  State<SplitTunnelPage> createState() => _SplitTunnelPageState();
}

class _SplitTunnelPageState extends State<SplitTunnelPage> {
  late SplitConfig _cfg = widget.initial;
  List<AppEntry>? _apps;
  String _query = '';
  bool _showSystem = false;
  final Map<String, Future<Uint8List?>> _icons = {};
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.store.apps().then((a) {
      if (mounted) setState(() => _apps = a);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _update(SplitConfig c) {
    setState(() => _cfg = c);
    widget.onSaved(c);
  }

  Future<Uint8List?> _icon(String pkg) => _icons.putIfAbsent(pkg, () => widget.store.icon(pkg));

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final apps = _apps;
    final list = apps == null ? const <AppEntry>[] : filterApps(apps, _query, _cfg.apps, showSystem: _showSystem);
    final picking = _cfg.mode != SplitMode.off;
    return Scaffold(
      key: const Key('split-page'),
      backgroundColor: kPageTop,
      body: Stack(
        children: [
          Positioned.fill(
            child: AuroraBackground(accent: kViolet, animate: widget.animate),
          ),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(6, 6, 16, 0),
                  child: Row(
                    children: [
                      IconButton(
                        key: const Key('split-back'),
                        icon: const BackButtonIcon(),
                        color: kInk,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      Expanded(
                        child: Text(
                          s.t('splitTunnel'),
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: kInk),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Glass(
                    radius: 22,
                    padding: const EdgeInsets.all(6),
                    child: Row(
                      children: [
                        for (final m in SplitMode.values) ...[
                          if (m != SplitMode.off) const SizedBox(width: 6),
                          Expanded(
                            child: _ModeChip(mode: m, selected: _cfg.mode == m, onTap: () => _update(_cfg.withMode(m))),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 10, 22, 4),
                  child: Text(
                    s.t(switch (_cfg.mode) {
                      SplitMode.off => 'splitDescOff',
                      SplitMode.include => 'splitDescInclude',
                      SplitMode.exclude => 'splitDescExclude',
                    }),
                    key: const Key('split-desc'),
                    style: const TextStyle(fontSize: 13, color: kInkSoft, height: 1.4),
                  ),
                ),
                if (picking) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                    child: Glass(
                      radius: 18,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: TextField(
                        key: const Key('split-search'),
                        controller: _search,
                        onChanged: (v) => setState(() => _query = v),
                        style: const TextStyle(fontSize: 14, color: kInk, fontFamily: 'Vazirmatn'),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          icon: const Icon(Icons.search_rounded, color: kInkFaint, size: 20),
                          hintText: s.t('searchApps'),
                          hintStyle: const TextStyle(color: kInkFaint, fontSize: 14),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 12, 0),
                    child: Row(
                      children: [
                        Text(
                          s.t('selectedCount', _cfg.apps.length),
                          key: const Key('split-count'),
                          style: const TextStyle(fontSize: 12.5, color: kInkSoft, fontWeight: FontWeight.w500),
                        ),
                        if (_cfg.apps.isNotEmpty)
                          TextButton(
                            key: const Key('split-clear'),
                            onPressed: () => _update(_cfg.clear()),
                            child: Text(s.t('clearSelection')),
                          ),
                        // the label takes all the room the count / clear leave (was halved by a Spacer)
                        Expanded(
                          child: Text(
                            s.t('showSystem'),
                            maxLines: 1,
                            textAlign: TextAlign.end,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5, color: kInkSoft),
                          ),
                        ),
                        Switch(
                          key: const Key('split-system'),
                          value: _showSystem,
                          onChanged: (v) => setState(() => _showSystem = v),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: apps == null
                        ? Center(
                            child: Text(s.t('loadingApps'), style: const TextStyle(color: kInkSoft)),
                          )
                        : list.isEmpty
                        ? Center(
                            child: Text(s.t('noApps'), style: const TextStyle(color: kInkSoft)),
                          )
                        // soft fade at the bottom edge instead of a hard cut above the hint line
                        : ShaderMask(
                            blendMode: BlendMode.dstIn,
                            shaderCallback: (r) => const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
                              stops: [0, 0.9, 1],
                            ).createShader(r),
                            child: ListView.builder(
                              key: const Key('split-list'),
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                              itemCount: list.length,
                              itemBuilder: (context, i) {
                                final a = list[i];
                                final on = _cfg.apps.contains(a.package);
                                return _AppTile(
                                  key: Key('app-${a.package}'),
                                  app: a,
                                  selected: on,
                                  icon: _icon(a.package),
                                  onTap: () => _update(_cfg.toggle(a.package)),
                                );
                              },
                            ),
                          ),
                  ),
                ] else
                  const Spacer(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 6, 22, 10),
                  child: Text(
                    s.t('splitApplyHint'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11.5, color: kInkFaint),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({required this.mode, required this.selected, required this.onTap});
  final SplitMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    const accent = kViolet;
    final label = s.t(switch (mode) {
      SplitMode.off => 'splitOff',
      SplitMode.include => 'splitInclude',
      SplitMode.exclude => 'splitExclude',
    });
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        key: Key('split-mode-${mode.name}'),
        onTap: selected ? null : onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: selected ? accent.withValues(alpha: 0.14) : Colors.white.withValues(alpha: 0.5),
            border: Border.all(
              color: selected ? accent.withValues(alpha: 0.8) : kInk.withValues(alpha: 0.06),
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Text(
            label,
            maxLines: 2,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.25,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? kInk : kInkSoft,
            ),
          ),
        ),
      ),
    );
  }
}

class _AppTile extends StatelessWidget {
  const _AppTile({super.key, required this.app, required this.selected, required this.icon, required this.onTap});
  final AppEntry app;
  final bool selected;
  final Future<Uint8List?> icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: selected ? kViolet.withValues(alpha: 0.10) : Colors.white.withValues(alpha: 0.6),
            border: Border.all(color: selected ? kViolet.withValues(alpha: 0.45) : kInk.withValues(alpha: 0.06)),
          ),
          child: Row(
            children: [
              FutureBuilder<Uint8List?>(
                future: icon,
                builder: (context, snap) {
                  final b = snap.data;
                  if (b != null && b.isNotEmpty) {
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(b, width: 38, height: 38, gaplessPlayback: true),
                    );
                  }
                  return _LetterIcon(label: app.label);
                },
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      app.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: kInk),
                    ),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        app.package,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5, color: kInkFaint),
                      ),
                    ),
                  ],
                ),
              ),
              Checkbox(value: selected, activeColor: kViolet, onChanged: (_) => onTap()),
            ],
          ),
        ),
      ),
    );
  }
}

class _LetterIcon extends StatelessWidget {
  const _LetterIcon({required this.label});
  final String label;

  static const _colors = [
    Color(0xFF7B6CF6),
    Color(0xFF00A57F),
    Color(0xFF2F8CF0),
    Color(0xFFE27A1F),
    Color(0xFFE0505A),
  ];

  @override
  Widget build(BuildContext context) {
    final c = _colors[label.isEmpty ? 0 : label.codeUnitAt(0) % _colors.length];
    return Container(
      width: 38,
      height: 38,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: LinearGradient(
          colors: [c.withValues(alpha: 0.75), c],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Text(
        label.isEmpty ? '?' : label.characters.first.toUpperCase(),
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 17),
      ),
    );
  }
}
