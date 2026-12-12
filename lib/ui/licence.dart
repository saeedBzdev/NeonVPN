// Licence sheet (v2.0.0): Neon VPN's AGPL-3.0 notice, the source link and the third-party
// components with their licences (Settings -> Licence, About -> Licence).
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import '../core/about.dart';
import '../core/notices.dart';
import '../l10n/strings.dart';
import 'glass.dart';
import 'maker.dart' show UrlOpener;

Future<void> showLicenceSheet(BuildContext context, UrlOpener onOpen) => showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0xFF1B1E4B).withValues(alpha: 0.18),
      isScrollControlled: true,
      builder: (_) => LicenceSheet(onOpen: onOpen),
    );

class LicenceSheet extends StatelessWidget {
  const LicenceSheet({super.key, required this.onOpen});
  final UrlOpener onOpen;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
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
                key: const Key('licence-sheet'),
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
                  Text('${s.t('licence')} · $kAppLicense',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: kInk)),
                  const SizedBox(height: 8),
                  Text(s.t('licenceDesc'), style: const TextStyle(fontSize: 13, color: kInkSoft, height: 1.5)),
                  _Link(url: kSourceUrl, onOpen: onOpen),
                  _Link(url: kAgplUrl, onOpen: onOpen),
                  _TextLink(label: 'LICENSE (AGPL-3.0)', asset: '$kLicenceDir/AGPL-3.0.txt'),
                  Text('Neon VPN v$kAppVersion · © $kMakerId',
                      textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 11.5, color: kInkFaint)),
                  const SizedBox(height: 14),
                  Text(s.t('thirdParty'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: kInk)),
                  const SizedBox(height: 6),
                  for (final t in kThirdParty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onOpen(t.url),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(t.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: kInk)),
                                    Text('${t.role} · ${t.url.replaceFirst('https://', '')}',
                                        style: const TextStyle(fontSize: 11.5, color: kInkSoft)),
                                    for (final a in t.texts)
                                      _TextLink(label: a.split('/').last, asset: a, small: true),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: kViolet.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(t.license,
                                    style: const TextStyle(fontSize: 11, color: kViolet, fontWeight: FontWeight.w700)),
                              ),
                            ],
                          ),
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

class _Link extends StatelessWidget {
  const _Link({required this.url, required this.onOpen});
  final String url;
  final UrlOpener onOpen;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => onOpen(url),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text(
            url.replaceFirst('https://', ''),
            textDirection: TextDirection.ltr,
            style: const TextStyle(fontSize: 13, color: kViolet, fontWeight: FontWeight.w700, decoration: TextDecoration.underline),
          ),
        ),
      );
}

/// Opens a bundled licence / notice text (assets/licenses/) in a full-screen reader.
class _TextLink extends StatelessWidget {
  const _TextLink({required this.label, required this.asset, this.small = false});
  final String label;
  final String asset;
  final bool small;

  @override
  Widget build(BuildContext context) => GestureDetector(
        key: Key('licence-text-$label'),
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => LicenceTextPage(title: label, asset: asset),
        )),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: small ? 1 : 3),
          child: Text(
            '▸ $label',
            textDirection: TextDirection.ltr,
            style: TextStyle(fontSize: small ? 11.5 : 13, color: kViolet, fontWeight: FontWeight.w600),
          ),
        ),
      );
}

class LicenceTextPage extends StatelessWidget {
  const LicenceTextPage({super.key, required this.title, required this.asset});
  final String title;
  final String asset;

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(
          color: kPageTop,
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
                  child: Row(children: [
                    GestureDetector(
                      key: const Key('licence-text-back'),
                      onTap: () => Navigator.of(context).maybePop(),
                      child: const Padding(
                        padding: EdgeInsets.all(12),
                        child: Icon(Icons.arrow_back_rounded, size: 22, color: kInk),
                      ),
                    ),
                    Expanded(
                      child: Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: kInk)),
                    ),
                  ]),
                ),
                Expanded(
                  child: FutureBuilder<String>(
                    future: rootBundle.loadString(asset),
                    builder: (context, snap) {
                      final lines = (snap.data ?? '').split('\n');
                      return ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        itemCount: lines.length,
                        itemBuilder: (_, i) => Text(lines[i],
                            style: const TextStyle(fontSize: 11, height: 1.35, color: kInkSoft, fontFamily: 'monospace')),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
