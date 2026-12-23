// "Add servers" (v2.2.0): URL / Text / File / Aether tabs, Add manually, QR scan / QR from image,
// WireGuard .conf import, optional name. Every input is parsed by lib/core/importers.dart and the
// servers go to "My servers" (VpnController.my).
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/importers.dart';
import '../core/links.dart';
import '../core/vpn_controller.dart';
import '../l10n/strings.dart';
import 'glass.dart';

/// Opens the "Add servers" sheet and shows a snackbar with the outcome.
Future<void> showAddServersSheet(BuildContext context, VpnController vpn) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final msg = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0xFF1B1E4B).withValues(alpha: 0.18),
    isScrollControlled: true,
    builder: (_) => AddServersSheet(vpn: vpn),
  );
  if (msg != null && msg.isNotEmpty) messenger?.showSnackBar(SnackBar(content: Text(msg)));
}

const _tabKeys = ['tabUrl', 'tabText', 'tabFile', 'tabAether'];

class AddServersSheet extends StatefulWidget {
  const AddServersSheet({super.key, required this.vpn, this.initialTab = 0});
  final VpnController vpn;
  final int initialTab;

  @override
  State<AddServersSheet> createState() => _AddServersSheetState();
}

class _AddServersSheetState extends State<AddServersSheet> {
  late int _tab = widget.initialTab.clamp(0, 3);
  final _url = TextEditingController();
  final _text = TextEditingController();
  final _aether = TextEditingController();
  final _name = TextEditingController();
  String _fileName = '';
  String _fileText = '';
  String _aetherName = '';
  bool _busy = false;
  String _status = '';
  String _error = '';

  S get s => Strings.of(context);

  @override
  void dispose() {
    _url.dispose();
    _text.dispose();
    _aether.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _paste(TextEditingController c) async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = d?.text?.trim() ?? '';
    if (!mounted) return;
    if (t.isEmpty) {
      setState(() => _error = s.t('clipboardEmpty'));
    } else {
      setState(() {
        c.text = t;
        _error = '';
      });
    }
  }

  /// Adds the parsed nodes and closes the sheet with the outcome message.
  Future<void> _commit(List<Node> nodes, {int skipped = 0}) async {
    final added = await widget.vpn.my.add(nodes);
    // aether:// servers bring their own Aether profile: point the engine at them right away.
    final hasAether = nodes.any((n) => n.proto == Proto.aether);
    if (hasAether) await widget.vpn.useAetherServers();
    if (!mounted) return;
    var base = added > 0 ? s.t('importedCount', added) : s.t('importedDup');
    if (hasAether) base = '$base · ${s.t('aetherAdded')}';
    final msg = skipped > 0 ? '$base · ${s.t('importedSkipped', skipped)}' : base;
    Navigator.of(context).pop(msg);
  }

  Future<void> _run(String status, Future<void> Function() body) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = status;
      _error = '';
    });
    try {
      await body();
    } catch (_) {
      if (mounted) setState(() => _error = s.t('errNoServers'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() => _run(s.t('importing'), () async {
        final name = _name.text;
        String raw;
        ImportSource source = ImportSource.any;
        switch (_tab) {
          case 0:
            final u = _url.text.trim();
            if (u.isEmpty) return _fail('errNothing');
            final uri = Uri.tryParse(u);
            final http = uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;
            if (!http) {
              // A share link pasted into the URL tab (aether://, vless://, ss://, …) is imported
              // as it is; anything else must be an http(s) address.
              if (u.contains('://') && !u.contains(RegExp(r'\s'))) {
                raw = u;
              } else {
                return _fail('errUrl');
              }
            } else {
              setState(() => _status = s.t('fetching'));
              final body = await widget.vpn.fetchServerText(u);
              if (body == null || body.trim().isEmpty) return _fail('errFetch');
              raw = body;
            }
          case 1:
            raw = _text.text;
            if (raw.trim().isEmpty) return _fail('errNothing');
          case 2:
            raw = _fileText;
            if (raw.trim().isEmpty) return _fail('errNothing');
          default:
            raw = _aether.text;
            if (raw.trim().isEmpty && _fileText.isNotEmpty) raw = _fileText;
            if (raw.trim().isEmpty) return _fail('errNothing');
            source = ImportSource.aether;
        }
        final r = parseImport(raw, name: name, source: source);
        if (r.nodes.isEmpty) return _fail(r.error.isEmpty ? 'errNoServers' : r.error, r.errorArg);
        await _commit(r.nodes, skipped: r.skipped);
      });

  void _fail(String key, [String arg = '']) {
    if (mounted) setState(() => _error = arg.isEmpty ? s.t(key) : s.t(key, arg));
  }

  Future<void> _pickFile({required bool aether, required bool wireguard}) => _run(s.t('importing'), () async {
        final p = await widget.vpn.pickImportFile();
        if (p.cancelled) return;
        if (p.failed) return _fail('fileReadError');
        if (aether) {
          setState(() {
            _aether.text = p.text;
            _aetherName = p.name;
          });
          return;
        }
        if (wireguard) {
          final r = parseImport(p.text, name: _name.text, source: ImportSource.wireguard);
          if (r.nodes.isEmpty) return _fail('errNoServers');
          return _commit(r.nodes, skipped: r.skipped);
        }
        setState(() {
          _fileText = p.text;
          _fileName = p.name;
        });
      });

  Future<void> _addRaw(String raw, String name) async {
    final r = parseImport(raw, name: name);
    if (r.nodes.isEmpty) return _fail(r.error.isEmpty ? 'errNoServers' : r.error, r.errorArg);
    await _commit(r.nodes, skipped: r.skipped);
  }

  Future<void> _scan() => _run(s.t('importing'), () async {
        final p = await widget.vpn.scanQrCode();
        if (p.cancelled) {
          if (p.denied) _fail('errQrDenied');
          return;
        }
        if (p.failed) return _fail('errQrNotFound');
        await _addRaw(p.text, _name.text);
      });

  Future<void> _qrImage() => _run(s.t('importing'), () async {
        final p = await widget.vpn.pickQrImage();
        if (p.cancelled) return;
        if (p.failed) return _fail('errQrNotFound');
        await _addRaw(p.text, _name.text);
      });

  Future<void> _manual() async {
    final msg = await showAddManualSheet(context, widget.vpn);
    if (msg != null && mounted) Navigator.of(context).pop(msg);
  }

  Widget _field(TextEditingController c, String hint, {Key? key, int maxLines = 1, bool ltr = true}) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: whiteA(0.6),
          border: Border.all(color: kInk.withValues(alpha: 0.08)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Directionality(
          textDirection: ltr ? TextDirection.ltr : Directionality.of(context),
          child: TextField(
            key: key,
            controller: c,
            maxLines: maxLines,
            minLines: maxLines > 1 ? maxLines : null,
            autocorrect: false,
            style: TextStyle(fontSize: 13, color: kInk),
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: hint,
              hintStyle: TextStyle(fontSize: 12.5, color: kInkFaint),
            ),
          ),
        ),
      );

  Widget _action(Key key, IconData icon, String label, VoidCallback? onTap) => GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: _busy ? null : onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: whiteA(0.6),
            border: Border.all(color: kInk.withValues(alpha: 0.08)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: kViolet),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kInk)),
            ],
          ),
        ),
      );

  Widget _tabChip(int i) {
    final on = i == _tab;
    return GestureDetector(
      key: Key('addtab-$i'),
      onTap: _busy ? null : () => setState(() {
        _tab = i;
        _error = '';
      }),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: on ? kViolet.withValues(alpha: 0.13) : whiteA(0.55),
          border: Border.all(
            color: on ? kViolet.withValues(alpha: 0.7) : kInk.withValues(alpha: 0.08),
            width: on ? 1.3 : 1,
          ),
        ),
        child: Text(
          s.t(_tabKeys[i]),
          style: TextStyle(fontSize: 13, fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: on ? kInk : kInkSoft),
        ),
      ),
    );
  }

  Widget _pasteBtn(TextEditingController c, Key key) => TextButton.icon(
        key: key,
        style: TextButton.styleFrom(
          foregroundColor: kViolet,
          textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, fontFamily: 'Vazirmatn'),
        ),
        icon: const Icon(Icons.content_paste_rounded, size: 15),
        label: Text(s.t('pasteClipboard')),
        onPressed: _busy ? null : () => _paste(c),
      );

  Widget _tabBody() {
    switch (_tab) {
      case 0:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _field(_url, s.t('urlHint'), key: const Key('add-url-field')),
            const SizedBox(height: 4),
            Text(s.t('urlHelper'), style: TextStyle(fontSize: 11.5, color: kInkFaint, height: 1.4)),
            _pasteBtn(_url, const Key('add-url-paste')),
          ],
        );
      case 1:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _field(_text, s.t('textHint'), key: const Key('add-text-field'), maxLines: 5),
            _pasteBtn(_text, const Key('add-text-paste')),
          ],
        );
      case 2:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.t('fileDesc'), style: TextStyle(fontSize: 12, color: kInkSoft)),
            const SizedBox(height: 8),
            _action(const Key('add-pick-file'), Icons.insert_drive_file_rounded, s.t('filePick'),
                () => _pickFile(aether: false, wireguard: false)),
            if (_fileName.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(s.t('filePicked', _fileName), style: TextStyle(fontSize: 12, color: kInk), maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
          ],
        );
      default:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.t('aetherDesc'), style: TextStyle(fontSize: 12, color: kInkSoft, height: 1.4)),
            const SizedBox(height: 8),
            _action(const Key('add-aether-file'), Icons.insert_drive_file_rounded, s.t('aetherPick'),
                () => _pickFile(aether: true, wireguard: false)),
            if (_aetherName.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(s.t('filePicked', _aetherName), style: TextStyle(fontSize: 12, color: kInk), maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
            const SizedBox(height: 8),
            _field(_aether, s.t('aetherHint'), key: const Key('add-aether-field'), maxLines: 4),
            _pasteBtn(_aether, const Key('add-aether-paste')),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + media.viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: media.size.height * 0.9),
          child: Glass(
            radius: 28,
            blur: 30,
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
            child: SingleChildScrollView(
              child: Column(
                key: const Key('add-servers-sheet'),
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
                  const SizedBox(height: 12),
                  Text(s.t('addServersTitle'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: kInk)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 6, runSpacing: 6, children: [for (var i = 0; i < 4; i++) _tabChip(i)]),
                  const SizedBox(height: 10),
                  _tabBody(),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _action(const Key('add-manually'), Icons.keyboard_rounded, s.t('addManually'), _manual),
                      _action(const Key('add-scan-qr'), Icons.qr_code_scanner_rounded, s.t('scanQr'), _scan),
                      _action(const Key('add-qr-image'), Icons.image_rounded, s.t('qrFromImage'), _qrImage),
                      _action(const Key('add-wg-conf'), Icons.description_rounded, s.t('importWgConf'),
                          () => _pickFile(aether: false, wireguard: true)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _field(_name, s.t('nameOptional'), key: const Key('add-name-field')),
                  const SizedBox(height: 10),
                  Text(s.t('importFormatsDesc'), style: TextStyle(fontSize: 11.5, color: kInkFaint, height: 1.5)),
                  if (_error.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(_error, key: const Key('add-error'), style: const TextStyle(fontSize: 12.5, color: Color(0xFFD32F2F), fontWeight: FontWeight.w600)),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton(
                      key: const Key('add-import-btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: kViolet,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: _busy ? null : _import,
                      child: _busy
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                                const SizedBox(width: 8),
                                Text(_status, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                              ],
                            )
                          : Text(s.t('importServers'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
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

// ───────────────────────────── Add manually ─────────────────────────────

/// Opens the full manual configuration form; returns the outcome message (or null).
Future<String?> showAddManualSheet(BuildContext context, VpnController vpn) => showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0xFF1B1E4B).withValues(alpha: 0.18),
      isScrollControlled: true,
      builder: (_) => AddManualSheet(vpn: vpn),
    );

class AddManualSheet extends StatefulWidget {
  const AddManualSheet({super.key, required this.vpn});
  final VpnController vpn;

  @override
  State<AddManualSheet> createState() => _AddManualSheetState();
}

class _AddManualSheetState extends State<AddManualSheet> {
  Proto _proto = Proto.vless;
  String _security = 'none';
  bool _insecure = false;
  bool _busy = false;
  String _error = '';
  final Map<String, TextEditingController> _c = {};

  S get s => Strings.of(context);

  TextEditingController _ctl(String k) => _c.putIfAbsent(k, TextEditingController.new);
  String _v(String k) => (_c[k]?.text ?? '').trim();

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> get _securityChoices => switch (_proto) {
        Proto.vless => const ['none', 'tls', 'reality'],
        Proto.vmess => const ['none', 'tls'],
        Proto.trojan => const ['tls', 'reality'],
        _ => const [],
      };

  void _setProto(Proto p) {
    setState(() {
      _proto = p;
      _security = p == Proto.trojan ? 'tls' : (p == Proto.vless ? 'none' : (p == Proto.vmess ? 'none' : ''));
      _error = '';
    });
  }

  Widget _field(String key, String label, {String hint = '', Key? fkey}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kInkSoft)),
            const SizedBox(height: 4),
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: whiteA(0.6),
                border: Border.all(color: kInk.withValues(alpha: 0.08)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: TextField(
                  key: fkey ?? Key('manual-$key'),
                  controller: _ctl(key),
                  maxLines: 1,
                  autocorrect: false,
                  style: TextStyle(fontSize: 13, color: kInk),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintText: hint,
                    hintStyle: TextStyle(fontSize: 12, color: kInkFaint),
                  ),
                ),
              ),
            ),
          ],
        ),
      );

  Widget _toggle(String key, String label, bool v, ValueChanged<bool> on) => InkWell(
        key: Key('manual-$key'),
        onTap: () => setState(() => on(!v)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Icon(v ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 20, color: kViolet),
              const SizedBox(width: 8),
              Expanded(child: Text(label, style: TextStyle(fontSize: 12.5, color: kInk))),
            ],
          ),
        ),
      );

  Widget _chips(String prefix, List<String> choices, String value, ValueChanged<String> on) => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final c in choices)
            GestureDetector(
              key: Key('$prefix-$c'),
              onTap: () => setState(() => on(c)),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: c == value ? kViolet.withValues(alpha: 0.13) : whiteA(0.55),
                  border: Border.all(
                    color: c == value ? kViolet.withValues(alpha: 0.7) : kInk.withValues(alpha: 0.08),
                    width: c == value ? 1.3 : 1,
                  ),
                ),
                child: Text(c,
                    style: TextStyle(fontSize: 12.5, fontWeight: c == value ? FontWeight.w700 : FontWeight.w500, color: c == value ? kInk : kInkSoft)),
              ),
            ),
        ],
      );

  List<Widget> _fields() {
    final f = <Widget>[_field('server', s.t('address')), _field('port', s.t('port'), hint: '443')];
    switch (_proto) {
      case Proto.vless:
        f.addAll([
          _field('uuid', s.t('uuid')),
          _field('flow', s.t('flow'), hint: 'xtls-rprx-vision'),
          _field('network', s.t('transport'), hint: 'tcp'),
          _field('sni', 'SNI'),
          _field('path', s.t('path')),
          _field('host', s.t('host')),
          _field('serviceName', s.t('serviceName')),
          _field('xhttpMode', s.t('xhttpMode')),
          _field('alpn', s.t('alpn'), hint: 'h2, http/1.1'),
          _field('fingerprint', s.t('fingerprint'), hint: 'chrome'),
          if (_security == 'reality') ...[
            _field('realityPublicKey', s.t('realityPublicKey')),
            _field('realityShortId', s.t('realityShortId')),
          ],
        ]);
      case Proto.vmess:
        f.addAll([
          _field('uuid', s.t('uuid')),
          _field('alterId', s.t('alterId'), hint: '0'),
          _field('vmessSecurity', s.t('method'), hint: 'auto'),
          _field('network', s.t('transport'), hint: 'tcp'),
          _field('sni', 'SNI'),
          _field('path', s.t('path')),
          _field('host', s.t('host')),
          _field('serviceName', s.t('serviceName')),
          _field('alpn', s.t('alpn'), hint: 'h2, http/1.1'),
          _field('fingerprint', s.t('fingerprint'), hint: 'chrome'),
        ]);
      case Proto.trojan:
        f.addAll([
          _field('password', s.t('password')),
          _field('network', s.t('transport'), hint: 'tcp'),
          _field('sni', 'SNI'),
          _field('path', s.t('path')),
          _field('host', s.t('host')),
          _field('serviceName', s.t('serviceName')),
          _field('alpn', s.t('alpn'), hint: 'h2, http/1.1'),
          _field('fingerprint', s.t('fingerprint'), hint: 'chrome'),
          if (_security == 'reality') ...[
            _field('realityPublicKey', s.t('realityPublicKey')),
            _field('realityShortId', s.t('realityShortId')),
          ],
        ]);
      case Proto.shadowsocks:
        f.addAll([
          _field('method', s.t('method'), hint: 'aes-256-gcm'),
          _field('password', s.t('password')),
          _field('plugin', s.t('plugin'), hint: 'obfs-local'),
          _field('pluginOpts', s.t('pluginOpts')),
        ]);
      case Proto.hysteria2:
        f.addAll([
          _field('password', s.t('password')),
          _field('sni', 'SNI'),
          _field('alpn', s.t('alpn')),
          _field('obfs', s.t('obfs'), hint: 'salamander'),
          _field('obfsPassword', s.t('obfsPassword')),
          _field('ports', s.t('ports'), hint: '20000-50000'),
        ]);
      case Proto.tuic:
        f.addAll([
          _field('uuid', s.t('uuid')),
          _field('password', s.t('password')),
          _field('sni', 'SNI'),
          _field('alpn', s.t('alpn')),
          _field('congestion', s.t('congestion'), hint: 'bbr'),
          _field('udpRelayMode', s.t('udpRelay'), hint: 'native'),
        ]);
      case Proto.wireguard:
        f.addAll([
          _field('privateKey', s.t('privateKey')),
          _field('peerPublicKey', s.t('peerPublicKey')),
          _field('preSharedKey', s.t('preSharedKey')),
          _field('addresses', s.t('addresses'), hint: '172.16.0.2/32'),
          _field('reserved', s.t('reserved')),
          _field('mtu', s.t('mtu'), hint: '1280'),
        ]);
      case Proto.aether:
        // not offered in the manual form (aether:// links are imported from the URL tab)
        break;
    }
    if (_proto == Proto.vless || _proto == Proto.vmess || _proto == Proto.trojan) {
      f.add(_toggle('insecure', s.t('skipVerify'), _insecure, (v) => _insecure = v));
    } else if (_proto == Proto.hysteria2 || _proto == Proto.tuic) {
      f.add(_toggle('insecure', s.t('skipVerify'), _insecure, (v) => _insecure = v));
    }
    return f;
  }

  Future<void> _save() async {
    if (_busy) return;
    final m = ManualServer(
      proto: _proto,
      name: _v('name'),
      server: _v('server'),
      port: _v('port'),
      uuid: _v('uuid'),
      password: _ctl('password').text,
      method: _v('method'),
      flow: _v('flow'),
      alterId: _v('alterId'),
      vmessSecurity: _v('vmessSecurity').isEmpty ? 'auto' : _v('vmessSecurity'),
      network: _v('network').isEmpty ? 'tcp' : _v('network'),
      path: _v('path'),
      host: _v('host'),
      serviceName: _v('serviceName'),
      security: _security.isEmpty ? 'none' : _security,
      sni: _v('sni'),
      alpn: _v('alpn'),
      fingerprint: _v('fingerprint'),
      insecure: _insecure,
      realityPublicKey: _v('realityPublicKey'),
      realityShortId: _v('realityShortId'),
      obfs: _v('obfs'),
      obfsPassword: _v('obfsPassword'),
      ports: _v('ports'),
      plugin: _v('plugin'),
      pluginOpts: _v('pluginOpts'),
      privateKey: _v('privateKey'),
      peerPublicKey: _v('peerPublicKey'),
      preSharedKey: _v('preSharedKey'),
      addresses: _v('addresses'),
      reserved: _v('reserved'),
      mtu: _v('mtu'),
      congestion: _v('congestion'),
      udpRelayMode: _v('udpRelayMode'),
      xhttpMode: _v('xhttpMode'),
    );
    final node = manualToNode(m);
    if (node == null) {
      setState(() => _error = s.t('manualErr'));
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    final added = await widget.vpn.my.add([node]);
    if (!mounted) return;
    Navigator.of(context).pop(added > 0 ? s.t('addedOne') : s.t('importedDup'));
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final sec = _securityChoices;
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + media.viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: media.size.height * 0.9),
          child: Glass(
            radius: 28,
            blur: 30,
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
            child: SingleChildScrollView(
              child: Column(
                key: const Key('manual-sheet'),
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
                  SizedBox(height: 12),
                  Text(s.t('addManually'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: kInk)),
                  const SizedBox(height: 10),
                  Text(s.t('protocol'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kInkSoft)),
                  const SizedBox(height: 6),
                  _chips('proto', [for (final p in Proto.values) if (p != Proto.aether) p.name], _proto.name, (v) {
                    _setProto(Proto.values.firstWhere((p) => p.name == v));
                  }),
                  const SizedBox(height: 10),
                  _field('name', s.t('nameOptional')),
                  ..._fields(),
                  if (sec.isNotEmpty) ...[
                    Text(s.t('security'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kInkSoft)),
                    const SizedBox(height: 6),
                    _chips('sec', sec, _security, (v) => _security = v),
                    const SizedBox(height: 8),
                  ],
                  if (_error.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(_error, key: const Key('manual-error'), style: const TextStyle(fontSize: 12.5, color: Color(0xFFD32F2F), fontWeight: FontWeight.w600)),
                    ),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton(
                      key: const Key('manual-save'),
                      style: FilledButton.styleFrom(
                        backgroundColor: kViolet,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: _busy ? null : _save,
                      child: Text(s.t('addServers'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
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
