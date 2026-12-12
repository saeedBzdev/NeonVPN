// Aether settings (v2.0.0, Aether 2.5.0 options): gool's NAT64 exit (--nat64), the HTTP/3 handshake
// through Psiphon (--handshake-via), the MASQUE server names (--masque-sni) and Tor bridges
// (auto / always / never, optional own bridge line; transports run through lyrebird).
import 'package:material_ui/material_ui.dart';

import '../core/engines.dart';
import '../l10n/strings.dart';
import 'glass.dart';

Future<void> showAetherSettings(BuildContext context, AetherOptions initial, ValueChanged<AetherOptions> onSave) =>
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0xFF1B1E4B).withValues(alpha: 0.18),
      isScrollControlled: true,
      builder: (_) => AetherSettingsSheet(initial: initial, onSave: onSave),
    );

class AetherSettingsSheet extends StatefulWidget {
  const AetherSettingsSheet({super.key, required this.initial, required this.onSave});
  final AetherOptions initial;
  final ValueChanged<AetherOptions> onSave;

  @override
  State<AetherSettingsSheet> createState() => _AetherSettingsSheetState();
}

class _AetherSettingsSheetState extends State<AetherSettingsSheet> {
  late AetherOptions _o = widget.initial;
  late final TextEditingController _sni = TextEditingController(text: widget.initial.masqueSni);
  late final TextEditingController _bridge = TextEditingController(text: widget.initial.torBridgeLine);

  @override
  void dispose() {
    _sni.dispose();
    _bridge.dispose();
    super.dispose();
  }

  String _label(S s, String prefix, String v) => switch (v) {
        'auto' || 'off' || 'now' => s.t('${prefix}_$v'),
        _ => v,
      };

  Widget _chips(S s, String keyPrefix, String prefix, List<String> choices, String value, ValueChanged<String> on) =>
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final c in choices)
            GestureDetector(
              key: Key('$keyPrefix-$c'),
              onTap: () => setState(() => on(c)),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: c == value ? kViolet.withValues(alpha: 0.13) : Colors.white.withValues(alpha: 0.55),
                  border: Border.all(
                    color: c == value ? kViolet.withValues(alpha: 0.7) : kInk.withValues(alpha: 0.08),
                    width: c == value ? 1.3 : 1,
                  ),
                ),
                child: Text(
                  _label(s, prefix, c),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: c == value ? FontWeight.w700 : FontWeight.w500,
                    color: c == value ? kInk : kInkSoft,
                  ),
                ),
              ),
            ),
        ],
      );

  Widget _field(TextEditingController c, String hint, Key key) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: Colors.white.withValues(alpha: 0.6),
          border: Border.all(color: kInk.withValues(alpha: 0.08)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: TextField(
            key: key,
            controller: c,
            maxLines: 1,
            autocorrect: false,
            style: const TextStyle(fontSize: 13, color: kInk),
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: hint,
              hintStyle: const TextStyle(fontSize: 12.5, color: kInkFaint),
            ),
          ),
        ),
      );

  Text _title(String t) => Text(t, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: kInk));

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
          child: Glass(
            radius: 28,
            blur: 30,
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
            child: SingleChildScrollView(
              child: Column(
                key: const Key('aether-sheet'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(color: kInk.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(s.t('aetherSettings'),
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: kInk)),
                  const SizedBox(height: 4),
                  Text(s.t('aetherSettingsDesc'), style: const TextStyle(fontSize: 12, color: kInkSoft)),
                  const SizedBox(height: 14),
                  _title(s.t('nat64')),
                  const SizedBox(height: 6),
                  _chips(s, 'nat64', 'nat64', AetherOptions.nat64Choices, _o.nat64, (v) => _o = _o.copyWith(nat64: v)),
                  const SizedBox(height: 14),
                  _title(s.t('handshakeVia')),
                  const SizedBox(height: 6),
                  _chips(s, 'hsv', 'handshake', AetherOptions.handshakeChoices, _o.handshakeVia,
                      (v) => _o = _o.copyWith(handshakeVia: v)),
                  const SizedBox(height: 14),
                  _title(s.t('masqueSni')),
                  const SizedBox(height: 6),
                  _field(_sni, s.t('masqueSniHint'), const Key('aether-sni')),
                  const SizedBox(height: 14),
                  _title(s.t('torBridges')),
                  const SizedBox(height: 2),
                  Text(s.t('torBridgesDesc'), style: const TextStyle(fontSize: 11.5, color: kInkFaint)),
                  const SizedBox(height: 6),
                  _chips(s, 'bridges', 'bridges', AetherOptions.bridgeChoices, _o.torBridges,
                      (v) => _o = _o.copyWith(torBridges: v)),
                  const SizedBox(height: 8),
                  _field(_bridge, s.t('torBridgeLine'), const Key('aether-bridge')),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: GestureDetector(
                      key: const Key('aether-save'),
                      onTap: () {
                        widget.onSave(_o.copyWith(masqueSni: _sni.text, torBridgeLine: _bridge.text).normalized());
                        Navigator.of(context).maybePop();
                      },
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          color: kViolet.withValues(alpha: 0.14),
                          border: Border.all(color: kViolet.withValues(alpha: 0.6), width: 1.3),
                        ),
                        child: Text(s.t('save'),
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: kInk)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
