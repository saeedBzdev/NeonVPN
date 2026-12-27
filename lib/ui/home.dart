import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/about.dart';
import '../core/format.dart';
import '../core/net.dart';
import '../core/subscription.dart';
import '../core/vpn_controller.dart';
import '../l10n/strings.dart';
import 'glass.dart';
import 'globe.dart';
import 'aether_settings.dart';
import 'engine_icons.dart';
import 'engine_picker.dart';
import 'licence.dart';
import 'maker.dart';
import 'split_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.vpn, required this.lang});
  final VpnController vpn;
  final LangController lang;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  VpnController get vpn => widget.vpn;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // "every time the app is opened": refresh the hidden subscription on resume as well.
    if (state == AppLifecycleState.resumed) vpn.refreshSubscription();
  }

  String _statusText(S s, VpnPhase p) => switch (p) {
    VpnPhase.disconnected => s.t('disconnected'),
    VpnPhase.connecting => s.t('connecting'),
    VpnPhase.connected => s.t('connected'),
    VpnPhase.disconnecting => s.t('disconnecting'),
  };

  String _detailText(S s) {
    final p = vpn.phase;
    if (p == VpnPhase.disconnected && vpn.detail == Msg.none) return s.t('tapToConnect');
    if (p == VpnPhase.connected) {
      if (vpn.reconnecting || vpn.detail == Msg.reconnecting) return s.msg(Msg.reconnecting);
      return s.t('via', vpn.coreLabel);
    }
    return s.msg(vpn.detail, vpn.detailArg);
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return ListenableBuilder(
      listenable: vpn,
      builder: (context, _) {
        final p = vpn.phase;
        final accent = phaseColor(p);
        final ink = phaseInk(p);
        final size = MediaQuery.sizeOf(context);
        final globe = math.min(size.width * 0.6, size.height * (size.height < 700 ? 0.22 : 0.27)).clamp(140.0, 300.0);
        final connected = p == VpnPhase.connected;
        return Scaffold(
          backgroundColor: kPageTop,
          body: Stack(
            children: [
              Positioned.fill(child: AuroraBackground(accent: accent)),
              SafeArea(
                // Fills the screen (spacers spread the content); on very short screens / large
                // text it scrolls instead of overflowing.
                child: LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight),
                      child: IntrinsicHeight(
                        child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 12, 0),
                      child: Row(
                        children: [
                          Glass(
                            radius: 18,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            tint: accent,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 600),
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: ink,
                                    boxShadow: [BoxShadow(color: accent, blurRadius: 8)],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  s.t('appName'),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 16,
                                    letterSpacing: 0.2,
                                    color: kInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          _GlassIconButton(
                            key: const Key('settings'),
                            icon: Icons.tune_rounded,
                            onTap: () => _openSettings(context),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(flex: 2),
                    GlobeButton(
                      phase: p,
                      size: globe,
                      onTap: vpn.toggle,
                      label: connected ? s.t('disconnect') : s.t('connect'),
                    ),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 450),
                      transitionBuilder: (c, a) => FadeTransition(
                        opacity: a,
                        child: SlideTransition(
                          position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(a),
                          child: c,
                        ),
                      ),
                      child: Text(
                        _statusText(s, p),
                        key: ValueKey('${p.name}|${s.lang.name}'),
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w700,
                          color: connected ? ink : kInk,
                          shadows: [Shadow(color: accent.withValues(alpha: 0.35), blurRadius: 16)],
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    SizedBox(
                      height: 24,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        child: Row(
                          key: ValueKey('${p.name}|${vpn.detail}|${vpn.detailArg}|${s.lang.name}'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                _detailText(s),
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: kInkSoft, fontSize: 13.5),
                              ),
                            ),
                            if (connected) ...[const SizedBox(width: 8), PingChip(ping: vpn.ping, accent: accent)],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // v2.0.0: connection engine (Mihomo, or Aether: WARP / gool / Psiphon / Tor)
                    EngineRow(
                      engines: vpn.engines,
                      selected: vpn.engine,
                      lastAether: vpn.lastAether,
                      detail: vpn.engine.isOpenVpn && connected && vpn.ovpnActive != null
                          ? s.t('ovpnActive', vpn.ovpnActive!.label) +
                              (vpn.ovpnSpeed != null ? ' · ${s.t('ovpnSpeed', formatSpeed(vpn.ovpnSpeed!))}' : '')
                          : null,
                      enabled: p == VpnPhase.disconnected || p == VpnPhase.connected,
                      onSelect: vpn.setEngine,
                    ),
                    // four server lists of the Mihomo engine, side by side in one glass card
                    // (no AnimatedSize here: the page is measured with IntrinsicHeight)
                    if (vpn.engine.usesServerLists)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: MethodRow(
                          selected: vpn.method,
                          enabled: p == VpnPhase.disconnected || p == VpnPhase.connected,
                          onSelect: vpn.setMethod,
                        ),
                      ),
                    const SizedBox(height: 12),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 500),
                      switchInCurve: Curves.easeOutBack,
                      transitionBuilder: (c, a) => FadeTransition(
                        opacity: a,
                        child: ScaleTransition(scale: a, child: c),
                      ),
                      child: connected
                          ? Column(
                              key: const ValueKey('live'),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _TrafficRow(traffic: vpn.traffic),
                                const SizedBox(height: 12),
                                _IpCard(info: vpn.ip, accent: accent),
                              ],
                            )
                          : const SizedBox(key: ValueKey('idle'), height: 162),
                    ),
                    const Spacer(flex: 3),
                    // maker credit: small glass box under the server/IP card, tap → Telegram
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12, top: 8),
                      child: MakerBox(onOpen: vpn.openUrl),
                    ),
                  ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _openSettings(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0xFF1B1E4B).withValues(alpha: 0.18),
      isScrollControlled: true,
      builder: (sheet) => SettingsSheet(
        vpn: vpn,
        lang: widget.lang,
        onAbout: () {
          Navigator.of(sheet).pop();
          _openAbout(context);
        },
      ),
    );
  }

  void _openAbout(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0xFF1B1E4B).withValues(alpha: 0.18),
      isScrollControlled: true,
      builder: (_) => AboutSheet(onOpen: vpn.openUrl),
    );
  }
}

/// Two small glass cards: upload and download, current speed + session total.
class _TrafficRow extends StatelessWidget {
  const _TrafficRow({required this.traffic});
  final TrafficStats traffic;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Row(
          children: [
            Expanded(
              child: _TrafficCard(
                key: const Key('traffic-up'),
                icon: Icons.arrow_upward_rounded,
                colors: const [Color(0xFFA08CFF), Color(0xFF6A55F0)],
                label: s.t('upload'),
                speed: s.digits(formatSpeed(traffic.upSpeed)),
                total: s.digits(formatBytes(traffic.up)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _TrafficCard(
                key: const Key('traffic-down'),
                icon: Icons.arrow_downward_rounded,
                colors: const [Color(0xFF45E8C0), Color(0xFF00A985)],
                label: s.t('download'),
                speed: s.digits(formatSpeed(traffic.downSpeed)),
                total: s.digits(formatBytes(traffic.down)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrafficCard extends StatelessWidget {
  const _TrafficCard({
    super.key,
    required this.icon,
    required this.colors,
    required this.label,
    required this.speed,
    required this.total,
  });
  final IconData icon;
  final List<Color> colors;
  final String label, speed, total;

  @override
  Widget build(BuildContext context) {
    return Glass(
      radius: 20,
      tint: colors.last,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
              boxShadow: [
                BoxShadow(color: colors.last.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 3)),
              ],
            ),
            child: Icon(icon, size: 19, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: const TextStyle(fontSize: 11.5, color: kInkSoft, height: 1.2)),
                // numbers + units always read left-to-right
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    speed,
                    maxLines: 1,
                    overflow: TextOverflow.fade,
                    softWrap: false,
                    style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: kInk, height: 1.3),
                  ),
                ),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    total,
                    maxLines: 1,
                    softWrap: false,
                    style: const TextStyle(fontSize: 11, color: kInkFaint, height: 1.2),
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

class _IpCard extends StatelessWidget {
  const _IpCard({required this.info, required this.accent});
  final IpInfo? info;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final info = this.info;
    return Glass(
      radius: 22,
      tint: accent,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(info?.flag ?? '🌐', style: const TextStyle(fontSize: 30)),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (info == null)
                Text(
                  s.t('checkingIp'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: kInk),
                )
              else
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    maskIp(info.ip),
                    key: const Key('ip-text'),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: 0.3, color: kInk),
                  ),
                ),
              if (info != null && (info.country.isNotEmpty || info.countryCode.isNotEmpty))
                Text(
                  info.country.isNotEmpty ? info.country : info.countryCode,
                  style: const TextStyle(fontSize: 12.5, color: kInkSoft),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GlassIconButton extends StatelessWidget {
  const _GlassIconButton({super.key, required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Glass(
        radius: 22,
        padding: const EdgeInsets.all(10),
        child: Icon(icon, size: 22, color: kInk),
      ),
    );
  }
}

class SettingsSheet extends StatelessWidget {
  const SettingsSheet({super.key, required this.vpn, required this.lang, this.onAbout});
  final VpnController vpn;
  final LangController lang;
  final VoidCallback? onAbout;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([vpn, lang]),
      builder: (context, _) {
        final s = Strings.of(context);
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: SafeArea(
            top: false,
            child: Glass(
              radius: 28,
              blur: 30,
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: kInk.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _SectionTitle(s.t('language')),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _Choice(
                            key: const Key('lang-fa'),
                            label: 'فارسی',
                            selected: lang.value == AppLang.fa,
                            onTap: () => _setLang(AppLang.fa),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _Choice(
                            key: const Key('lang-en'),
                            label: 'English',
                            selected: lang.value == AppLang.en,
                            onTap: () => _setLang(AppLang.en),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _SettingsRow(
                      key: const Key('split-tunnel'),
                      icon: Icons.call_split_rounded,
                      title: s.t('splitTunnel'),
                      value: _splitSummary(s),
                      onTap: () => _openSplit(context),
                    ),
                    if (vpn.engines.any((e) => e.isAether)) ...[
                      const SizedBox(height: 8),
                      _SettingsRow(
                        key: const Key('aether-settings'),
                        leading: const GlassEngineIcon(EngineGlyph.aether, size: 22),
                        icon: Icons.tune_rounded,
                        title: s.t('aetherSettings'),
                        onTap: () => showAetherSettings(context, vpn.aether, vpn.setAetherOptions),
                      ),
                    ],
                    const SizedBox(height: 8),
                    _SectionTitle(s.t('securitySection')),
                    const SizedBox(height: 8),
                    _TextSwitchRow(
                      key: const Key('iran-direct'),
                      icon: Icons.route_rounded,
                      title: s.t('iranDirect'),
                      desc: s.t('iranDirectDesc'),
                      value: vpn.iranDirect,
                      onChanged: vpn.setIranDirect,
                    ),
                    const SizedBox(height: 8),
                    _TextSwitchRow(
                      key: const Key('auto-boot'),
                      icon: Icons.restart_alt_rounded,
                      title: s.t('autoConnectBoot'),
                      desc: s.t('autoConnectBootDesc'),
                      value: vpn.autoBoot,
                      onChanged: (v) => vpn.setAutoConnect(boot: v),
                    ),
                    const SizedBox(height: 8),
                    _TextSwitchRow(
                      key: const Key('auto-wifi'),
                      icon: Icons.wifi_rounded,
                      title: s.t('autoConnectWifi'),
                      desc: s.t('autoConnectWifiDesc'),
                      value: vpn.autoWifi,
                      onChanged: (v) => vpn.setAutoConnect(unsafeWifi: v),
                    ),
                    const SizedBox(height: 8),
                    _SettingsRow(
                      key: const Key('kill-switch'),
                      icon: Icons.shield_outlined,
                      title: s.t('killSwitch'),
                      onTap: vpn.openVpnSettings,
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                      child: Text(s.t('killSwitchDesc'), style: const TextStyle(fontSize: 11.5, color: kInkFaint, height: 1.4)),
                    ),
                    const SizedBox(height: 8),
                    Text(s.t('tileHint'), style: const TextStyle(fontSize: 11.5, color: kInkFaint, height: 1.4)),
                    const SizedBox(height: 14),
                    if (vpn.engine.usesServerLists)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${s.t('servers', vpn.sub.nodes.length)}\n${s.t('updated').replaceAll('{}', s.ago(vpn.sub.updatedAt))}',
                            style: const TextStyle(fontSize: 12.5, height: 1.6, color: kInkSoft),
                          ),
                        ),
                        TextButton(
                          key: const Key('update-servers'),
                          onPressed: vpn.refreshing ? null : () => vpn.refreshSubscription(force: true),
                          child: vpn.refreshing
                              ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                              : Text(s.t('update')),
                        ),
                      ],
                    ),
                    if (vpn.engine.isOpenVpn)
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${s.t('ovpnServers', vpn.ovpn.servers.length)}\n${s.t('updated').replaceAll('{}', s.ago(vpn.ovpn.updatedAt))}',
                              key: const Key('ovpn-servers'),
                              style: const TextStyle(fontSize: 12.5, height: 1.6, color: kInkSoft),
                            ),
                          ),
                          TextButton(
                            key: const Key('update-ovpn'),
                            onPressed: vpn.ovpn.refreshing ? null : vpn.refreshOpenVpn,
                            child: vpn.ovpn.refreshing
                                ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                : Text(s.t('update')),
                          ),
                        ],
                      ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${s.t('version').replaceAll('{}', kAppVersion)} · $kCoreLabel v$kMihomoVersion'
                            '${vpn.engine == Engine.mihomo ? '' : ' · ${vpn.engine.label}'}',
                            key: const Key('core-version'),
                            style: const TextStyle(fontSize: 11.5, color: kInkFaint),
                          ),
                        ),
                        TextButton.icon(
                          key: const Key('copy-log'),
                          style: TextButton.styleFrom(
                            foregroundColor: kInkSoft,
                            textStyle: const TextStyle(fontSize: 12, fontFamily: 'Vazirmatn'),
                          ),
                          icon: const Icon(Icons.content_copy_rounded, size: 15),
                          label: Text(s.t('copyLog')),
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.maybeOf(context);
                            final log = await vpn.nativeLog();
                            await Clipboard.setData(
                              ClipboardData(
                                text:
                                    'Neon VPN $kAppVersion · $kCoreLabel $kMihomoVersion · Aether $kAetherVersion · ${vpn.engine.id}\n'
                                    '${vpn.detail.name} ${vpn.detailArg}\n$log',
                              ),
                            );
                            messenger?.showSnackBar(SnackBar(content: Text(s.t('logCopied'))));
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _SettingsRow(
                      key: const Key('licence'),
                      icon: Icons.gavel_rounded,
                      title: s.t('licence'),
                      value: 'AGPL-3.0',
                      onTap: () => showLicenceSheet(context, vpn.openUrl),
                    ),
                    const SizedBox(height: 8),
                    GestureDetector(
                      key: const Key('about'),
                      behavior: HitTestBehavior.opaque,
                      onTap: onAbout,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          color: Colors.white.withValues(alpha: 0.55),
                          border: Border.all(color: kInk.withValues(alpha: 0.08)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline_rounded, size: 19, color: kViolet),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                s.t('about'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: kInk),
                              ),
                            ),
                            const TelegramGlassIcon(size: 18),
                            const SizedBox(width: 6),
                            Text(kMakerId, style: const TextStyle(fontSize: 12, color: kInkSoft)),
                            const SizedBox(width: 4),
                            Icon(
                              s.fa ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
                              size: 20,
                              color: kInkFaint,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _setLang(AppLang l) async {
    await lang.set(l);
    await vpn.applyLanguage(S(l));
  }

  String _splitSummary(S s) {
    final c = vpn.split;
    return switch (c.effectiveMode) {
      SplitMode.off => s.t('splitSummaryOff'),
      SplitMode.include => s.t('splitSummaryInclude', c.apps.length),
      SplitMode.exclude => s.t('splitSummaryExclude', c.apps.length),
    };
  }

  void _openSplit(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SplitTunnelPage(
        initial: vpn.split,
        store: vpn.splitStore,
        onSaved: vpn.setSplit,
      ),
    ));
  }
}

/// A settings row with an on/off switch: icon, title and one-line description under it.
class _TextSwitchRow extends StatelessWidget {
  const _TextSwitchRow({
    super.key,
    required this.icon,
    required this.title,
    required this.desc,
    required this.value,
    required this.onChanged,
  });
  final IconData icon;
  final String title;
  final String desc;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: Colors.white.withValues(alpha: 0.55),
          border: Border.all(color: kInk.withValues(alpha: 0.08)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 19, color: kViolet),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: kInk)),
                  const SizedBox(height: 2),
                  Text(desc,
                      style: const TextStyle(fontSize: 11.5, color: kInkFaint, height: 1.3)),
                ],
              ),
            ),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// A tappable settings row: icon, title, optional value, chevron (mirrored in RTL).
class _SettingsRow extends StatelessWidget {
  const _SettingsRow({super.key, required this.icon, required this.title, this.value, required this.onTap, this.leading});
  final IconData icon;
  final Widget? leading;
  final String title;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: Colors.white.withValues(alpha: 0.55),
          border: Border.all(color: kInk.withValues(alpha: 0.08)),
        ),
        child: Row(
          children: [
            leading ?? Icon(icon, size: 19, color: kViolet),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: kInk),
              ),
            ),
            if (value != null)
              Text(value!, style: const TextStyle(fontSize: 12, color: kInkSoft)),
            const SizedBox(width: 4),
            Icon(s.fa ? Icons.chevron_left_rounded : Icons.chevron_right_rounded, size: 20, color: kInkFaint),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: kInk),
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF00A57F);
    return GestureDetector(
      onTap: !selected ? onTap : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: selected ? const Color(0xFF2EF2C2).withValues(alpha: 0.16) : Colors.white.withValues(alpha: 0.55),
          border: Border.all(
            color: selected ? accent.withValues(alpha: 0.75) : kInk.withValues(alpha: 0.08),
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              size: 18,
              color: selected ? accent : kInkFaint,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: kInk),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Ping 85 ms" chip next to the status line while connected ("Ping —" when the last measurement
/// failed or none was made yet).
class PingChip extends StatelessWidget {
  const PingChip({super.key, required this.ping, required this.accent});
  final int? ping;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final p = ping;
    final value = p == null ? '—' : s.t('pingMs', p);
    final color = p == null
        ? kInkFaint
        : p < 300
        ? const Color(0xFF00A57F)
        : p < 700
        ? const Color(0xFFE09A1A)
        : const Color(0xFFE0505A);
    return Container(
      key: const Key('ping-chip'),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.85),
            Color.lerp(Colors.white, accent, 0.10)!.withValues(alpha: 0.7),
          ],
        ),
        border: Border.all(color: Colors.white, width: 1.1),
        boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.18), blurRadius: 10, offset: const Offset(0, 2))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              boxShadow: [BoxShadow(color: color, blurRadius: 5)],
            ),
          ),
          const SizedBox(width: 5),
          Text(
            s.t('ping').replaceAll('{}', ''),
            style: const TextStyle(fontSize: 12, color: kInkSoft, fontWeight: FontWeight.w500, height: 1.3),
          ),
          // follows the ambient direction, so "۸۵ میلی‌ثانیه" reads correctly in Persian
          Text(
            value,
            key: const Key('ping-value'),
            style: const TextStyle(fontSize: 12, color: kInk, fontWeight: FontWeight.w700, height: 1.3),
          ),
        ],
      ),
    );
  }
}

/// Four liquid-glass buttons (Direct / Method 2 / Method 3 / Method 4) grouped in one premium glass
/// card. The servers behind them are hidden subscriptions; only the method name is ever shown.
/// The row follows the text direction (RTL in Persian: Direct is the right-most button).
class MethodRow extends StatelessWidget {
  const MethodRow({super.key, required this.selected, required this.onSelect, this.enabled = true});
  final int selected;
  final bool enabled;
  final ValueChanged<int> onSelect;

  static const _icons = [Icons.bolt_rounded, Icons.alt_route_rounded, Icons.hub_rounded, Icons.speed_rounded];
  static const _tints = [Color(0xFF00A57F), kViolet, Color(0xFF2F8CF0), Color(0xFFE27A1F)];

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return Semantics(
      label: s.t('connMethod'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: PremiumGlassCard(
            key: const Key('method-card'),
            radius: 22,
            padding: const EdgeInsets.all(5),
            accent: _tints[selected.clamp(0, kMethodCount - 1)],
            child: Row(
            children: [
              for (var m = 0; m < kMethodCount; m++) ...[
                if (m > 0) const SizedBox(width: 5),
                Expanded(
                  child: _MethodButton(
                    key: Key('method-$m'),
                    label: s.t('method${m + 1}'),
                    icon: _icons[m],
                    tint: _tints[m],
                    selected: m == selected,
                    onTap: enabled && m != selected ? () => onSelect(m) : null,
                  ),
                ),
              ],
            ],
          ),
          ),
        ),
      ),
    );
  }
}

class _MethodButton extends StatelessWidget {
  const _MethodButton({
    super.key,
    required this.label,
    required this.icon,
    required this.tint,
    required this.selected,
    this.onTap,
  });
  final String label;
  final IconData icon;
  final Color tint;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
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
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 17, color: selected ? tint : kInkFaint),
                    const SizedBox(height: 3),
                    SizedBox(
                      width: double.infinity,
                      // shrink instead of cutting the name on narrow phones
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          maxLines: 1,
                          softWrap: false,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.2,
                            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                            color: selected ? kInk : kInkSoft,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // selection rim (glass edge lit in the method's colour)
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
