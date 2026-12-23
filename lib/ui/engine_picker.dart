// v2.0.0 engine picker: Mihomo (server lists), Aether or (v2.1.0) OpenVPN, and for Aether its families
// (WARP, gool, Psiphon, Tor) with their modes, as liquid-glass tiles with the glass engine icons. Follows the text
// direction (Row mirrors itself in RTL; the glyphs are not mirrored).
import 'package:material_ui/material_ui.dart';

import '../core/engines.dart';
import '../l10n/strings.dart';
import 'engine_icons.dart';
import 'glass.dart';

const Map<EngineFamily, EngineGlyph> kFamilyGlyphs = {
  EngineFamily.mihomo: EngineGlyph.mihomo,
  EngineFamily.warp: EngineGlyph.warp,
  EngineFamily.gool: EngineGlyph.gool,
  EngineFamily.psiphon: EngineGlyph.psiphon,
  EngineFamily.tor: EngineGlyph.tor,
  EngineFamily.openvpn: EngineGlyph.openvpn,
};

class EngineRow extends StatelessWidget {
  const EngineRow({
    super.key,
    required this.engines,
    required this.selected,
    required this.onSelect,
    this.lastAether,
    this.enabled = true,
    this.detail,
    this.myServers,
    this.onMyServers,
  });

  /// Count of the user's own servers ("My servers"); shows that tile next to the engines when set.
  final int? myServers;
  final VoidCallback? onMyServers;

  /// Replaces the hint under the card (OpenVPN: the server in use).
  final String? detail;

  /// Engines this build ships.
  final List<Engine> engines;
  final Engine selected;

  /// Aether mode chosen last (selected again when "Aether" is tapped).
  final Engine? lastAether;
  final bool enabled;
  final ValueChanged<Engine> onSelect;

  List<Engine> get _aether => [for (final e in engines) if (e.isAether) e];

  Engine? _firstOf(EngineFamily f) {
    for (final e in engines) {
      if (e.family == f) return e;
    }
    return null;
  }

  void _pick(Engine e) {
    if (enabled && e != selected) onSelect(e);
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final aether = _aether;
    final isAether = selected.isAether;
    final hasOvpn = engines.contains(Engine.openvpn);
    // three tiles on one row: a little tighter so the names fit a 360 dp phone
    final three = hasOvpn && _aether.isNotEmpty;
    final families = [
      for (final f in EngineFamily.values)
        if (f != EngineFamily.mihomo && aether.any((e) => e.family == f)) f
    ];
    final modes = isAether ? [for (final e in modesOf(selected.family)) if (engines.contains(e)) e] : <Engine>[];
    final accent = kGlyphTints[kFamilyGlyphs[selected.family]!]!;
    return Semantics(
      label: s.t('connEngine'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PremiumGlassCard(
                key: const Key('engine-card'),
                radius: 22,
                padding: const EdgeInsets.all(5),
                accent: accent,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _PickTile(
                            key: const Key('engine-mihomo'),
                            glyph: EngineGlyph.mihomo,
                            label: 'Mihomo',
                            horizontal: true,
                            compact: three,
                            selected: selected == Engine.mihomo,
                            onTap: () => _pick(Engine.mihomo),
                          ),
                        ),
                        if (aether.isNotEmpty) ...[
                          const SizedBox(width: 5),
                          Expanded(
                            child: _PickTile(
                              key: const Key('engine-aether'),
                              glyph: EngineGlyph.aether,
                              label: 'Aether',
                              horizontal: true,
                              compact: three,
                              selected: isAether,
                              onTap: () => _pick(
                                  lastAether != null && engines.contains(lastAether) ? lastAether! : aether.first),
                            ),
                          ),
                        ],
                        if (hasOvpn) ...[
                          const SizedBox(width: 5),
                          Expanded(
                            child: _PickTile(
                              key: const Key('engine-openvpn'),
                              glyph: EngineGlyph.openvpn,
                              label: 'OpenVPN',
                              horizontal: true,
                              compact: three,
                              selected: selected.isOpenVpn,
                              onTap: () => _pick(Engine.openvpn),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (myServers != null && onMyServers != null) ...[
                      const SizedBox(height: 5),
                      _MyServersTile(count: myServers!, onTap: onMyServers!),
                    ],
                    if (isAether) ...[
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          for (var i = 0; i < families.length; i++) ...[
                            if (i > 0) const SizedBox(width: 5),
                            Expanded(
                              child: _PickTile(
                                key: Key('family-${families[i].name}'),
                                glyph: kFamilyGlyphs[families[i]]!,
                                label: kFamilyLabels[families[i]]!,
                                selected: families[i] == selected.family,
                                onTap: () => _pick(_firstOf(families[i])!),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (modes.length > 1) ...[
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            for (var i = 0; i < modes.length; i++) ...[
                              if (i > 0) const SizedBox(width: 5),
                              Expanded(
                                child: _ModeChip(
                                  key: Key('mode-${modes[i].id}'),
                                  label: s.t(modes[i].modeKey),
                                  tint: accent,
                                  selected: modes[i] == selected,
                                  onTap: () => _pick(modes[i]),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                detail ?? s.t('engineHint_${selected.id}'),
                key: const Key('engine-hint'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: kInkFaint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Glass tile with a glass engine icon and its name; [horizontal] puts the name beside the icon.
class _PickTile extends StatelessWidget {
  const _PickTile({
    super.key,
    required this.glyph,
    required this.label,
    required this.selected,
    required this.onTap,
    this.horizontal = false,
    this.compact = false,
  });
  final EngineGlyph glyph;
  final String label;
  final bool selected;
  final bool horizontal;

  /// Three tiles in the row: smaller icon and gap so the name keeps its size on a 360 dp phone.
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tint = kGlyphTints[glyph]!;
    final text = SizedBox(
      width: horizontal ? null : double.infinity,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: horizontal ? (compact ? 13 : 13.5) : 12,
            height: 1.2,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? kInk : kInkSoft,
          ),
        ),
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: selected ? null : onTap,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 250),
          scale: selected ? 1.0 : 0.97,
          child: Stack(
            children: [
              Glass(
                radius: 17,
                blur: 10,
                shadow: selected,
                tint: selected ? tint : null,
                padding: horizontal
                    ? EdgeInsets.symmetric(horizontal: compact ? 5 : 8, vertical: 6)
                    : const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
                child: horizontal
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          GlassEngineIcon(glyph, size: compact ? 22 : 26, active: selected),
                          SizedBox(width: compact ? 5 : 8),
                          Flexible(child: text),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GlassEngineIcon(glyph, size: 30, active: selected),
                          const SizedBox(height: 4),
                          text,
                        ],
                      ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(17),
                      border: Border.all(
                        color: selected ? tint.withValues(alpha: 0.75) : Colors.transparent,
                        width: 1.4,
                      ),
                      boxShadow: selected
                          ? [BoxShadow(color: tint.withValues(alpha: 0.22), blurRadius: 14, spreadRadius: -2)]
                          : null,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small glass segment for a mode of the selected family.
class _ModeChip extends StatelessWidget {
  const _ModeChip({super.key, required this.label, required this.tint, required this.selected, required this.onTap});
  final String label;
  final Color tint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: selected ? null : onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            color: selected ? tint.withValues(alpha: 0.13) : whiteA(0.5),
            border: Border.all(
              color: selected ? tint.withValues(alpha: 0.7) : kInk.withValues(alpha: 0.07),
              width: selected ? 1.3 : 1,
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? Color.lerp(tint, kInk, 0.35) : kInkSoft,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// v2.2.1: "My servers" tile — the user's own servers, separate from the subscriptions. Sits in the
/// engine card next to the engine tiles and shows how many servers were added.
class _MyServersTile extends StatelessWidget {
  const _MyServersTile({required this.count, required this.onTap});
  final int count;
  final VoidCallback onTap;

  static const _tint = Color(0xFF6B5CE7);

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final label = s.t('myServers');
    return Semantics(
      button: true,
      label: '$label: ${s.digits('$count')}',
      child: GestureDetector(
        key: const Key('my-servers-tile'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Glass(
          radius: 17,
          blur: 10,
          tint: _tint,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.dns_rounded, size: 18, color: _tint),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kInk),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(9),
                  color: _tint.withValues(alpha: 0.16),
                ),
                child: Text(
                  s.digits('$count'),
                  key: const Key('my-servers-count'),
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _tint),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
