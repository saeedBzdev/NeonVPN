// Servers sheet (v2.2.0): the servers the user added ("My servers") and the subscription servers,
// with the last measured ping, a ping test that can be repeated, a ping → high / A→Z sort and
// the entry point to "Add servers".
import 'package:material_ui/material_ui.dart';

import '../core/links.dart';
import '../core/my_servers.dart';
import '../core/vpn_controller.dart';
import '../l10n/strings.dart';
import 'add_servers.dart';
import 'glass.dart';

Future<void> showServersSheet(BuildContext context, VpnController vpn) => showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0xFF1B1E4B).withValues(alpha: 0.18),
      isScrollControlled: true,
      builder: (_) => ServersSheet(vpn: vpn),
    );

class ServersSheet extends StatelessWidget {
  const ServersSheet({super.key, required this.vpn});
  final VpnController vpn;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final media = MediaQuery.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: SafeArea(
        top: false,
        child: Glass(
          radius: 28,
          blur: 30,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: SizedBox(
            height: media.size.height * 0.78,
            child: ListenableBuilder(
              listenable: Listenable.merge([vpn, vpn.my, vpn.pings]),
              builder: (context, _) {
                final mine = sortByPing(vpn.my.items, node: (m) => m.node, pings: vpn.pings, sort: vpn.serverSort);
                final sub = sortByPing(vpn.sub.nodes, node: (n) => n, pings: vpn.pings, sort: vpn.serverSort);
                return Column(
                  key: const Key('servers-sheet'),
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
                    Row(
                      children: [
                        Expanded(
                          child: Text(s.t('serversTitle'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: kInk)),
                        ),
                        FilledButton.icon(
                          key: const Key('open-add-servers'),
                          style: FilledButton.styleFrom(
                            backgroundColor: kViolet,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            minimumSize: const Size(0, 36),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, fontFamily: 'Vazirmatn'),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label: Text(s.t('addServers')),
                          onPressed: () => showAddServersSheet(context, vpn),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _chip(
                          key: const Key('sort-ping'),
                          label: s.t('sortPing'),
                          icon: Icons.network_ping_rounded,
                          on: vpn.serverSort == ServerSort.ping,
                          onTap: () => vpn.setServerSort(ServerSort.ping),
                        ),
                        _chip(
                          key: const Key('sort-name'),
                          label: s.t('sortName'),
                          icon: Icons.sort_by_alpha_rounded,
                          on: vpn.serverSort == ServerSort.name,
                          onTap: () => vpn.setServerSort(ServerSort.name),
                        ),
                        _chip(
                          key: const Key('test-ping'),
                          label: s.t('testPing'),
                          icon: Icons.speed_rounded,
                          on: false,
                          busy: vpn.pingTesting,
                          onTap: vpn.pingTesting || vpn.phase != VpnPhase.connected
                              ? null
                              : () async {
                                  final messenger = ScaffoldMessenger.maybeOf(context);
                                  final n = await vpn.testPings();
                                  if (n == 0) messenger?.showSnackBar(SnackBar(content: Text(s.t('pingNeedsConnection'))));
                                },
                        ),
                      ],
                    ),
                    if (vpn.pingTesting)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.t('testingPing', vpn.pingDone).replaceAll('{}', s.digits('${vpn.pingTotal}')),
                              key: const Key('ping-progress'),
                              style: const TextStyle(fontSize: 12, color: kInkSoft),
                            ),
                            const SizedBox(height: 4),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                value: vpn.pingTotal == 0 ? null : vpn.pingDone / vpn.pingTotal,
                                minHeight: 5,
                                backgroundColor: kInk.withValues(alpha: 0.06),
                                color: kViolet,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (vpn.phase != VpnPhase.connected && !vpn.pingTesting)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(s.t('pingNeedsConnection'), style: const TextStyle(fontSize: 11.5, color: kInkFaint)),
                      ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView(
                        padding: EdgeInsets.zero,
                        children: [
                          _header(
                            s.t('myServers'),
                            '${s.t('myServersCount', vpn.my.items.length)}'
                            '${vpn.my.items.isEmpty ? '' : ' · ${s.t('myServersHint')}'}',
                            trailing: vpn.my.items.isEmpty
                                ? null
                                : IconButton(
                                    key: const Key('clear-mine'),
                                    tooltip: s.t('clearMine'),
                                    icon: const Icon(Icons.delete_sweep_rounded, size: 19, color: kInkSoft),
                                    onPressed: () async {
                                      final ok = await showDialog<bool>(
                                        context: context,
                                        builder: (d) => AlertDialog(
                                          backgroundColor: Colors.white,
                                          title: Text(s.t('clearMine'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: kInk)),
                                          content: Text(s.t('clearMineQ'), style: const TextStyle(fontSize: 13.5, color: kInkSoft)),
                                          actions: [
                                            TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text(s.t('cancel'))),
                                            TextButton(
                                              key: const Key('clear-mine-yes'),
                                              onPressed: () => Navigator.of(d).pop(true),
                                              child: Text(s.t('remove'), style: const TextStyle(color: Color(0xFFD32F2F))),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (ok == true) await vpn.my.clear();
                                    },
                                  ),
                          ),
                          if (vpn.my.items.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              child: Center(
                                child: Text(s.t('myServersEmpty'), key: const Key('my-empty'), style: const TextStyle(fontSize: 12.5, color: kInkFaint)),
                              ),
                            )
                          else
                            for (final m in mine)
                              _ServerRow(
                                key: Key('mine-${m.id}'),
                                node: m.node,
                                ping: vpn.pings.ms(m.node.key),
                                tested: vpn.pings.has(m.node.key),
                                onDelete: () => vpn.my.remove(m.id),
                              ),
                          const SizedBox(height: 10),
                          _header(s.t('servers'), s.t('serversSub', sub.length)),
                          if (sub.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              child: Center(
                                child: Text(s.t('myServersEmpty'), style: const TextStyle(fontSize: 12.5, color: kInkFaint)),
                              ),
                            )
                          else
                            for (var i = 0; i < sub.length; i++)
                              _ServerRow(
                                key: Key('sub-$i'),
                                node: sub[i],
                                ping: vpn.pings.ms(sub[i].key),
                                tested: vpn.pings.has(sub[i].key),
                              ),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(String title, String sub, {Widget? trailing}) => Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: kInk)),
                  const SizedBox(height: 2),
                  Text(sub, style: const TextStyle(fontSize: 11, color: kInkFaint, height: 1.4)),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      );

  Widget _chip({required Key key, required String label, required IconData icon, required bool on, VoidCallback? onTap, bool busy = false}) {
    final active = on || busy;
    return GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? 0.45 : 1,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: active ? kViolet.withValues(alpha: 0.13) : Colors.white.withValues(alpha: 0.55),
            border: Border.all(
              color: active ? kViolet.withValues(alpha: 0.7) : kInk.withValues(alpha: 0.08),
              width: active ? 1.3 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                const SizedBox.square(dimension: 13, child: CircularProgressIndicator(strokeWidth: 2, color: kViolet))
              else
                Icon(icon, size: 14, color: active ? kViolet : kInkSoft),
              const SizedBox(width: 5),
              Text(label,
                  style: TextStyle(fontSize: 12, fontWeight: active ? FontWeight.w700 : FontWeight.w500, color: active ? kInk : kInkSoft)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServerRow extends StatelessWidget {
  const _ServerRow({super.key, required this.node, required this.ping, required this.tested, this.onDelete});
  final Node node;
  final int? ping;
  final bool tested;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final title = node.name.isNotEmpty ? node.name : '${node.server}:${node.port}';
    final Color color;
    final String label;
    if (!tested) {
      color = kInkFaint;
      label = s.t('notTested');
    } else if (ping == null || ping! <= 0) {
      color = const Color(0xFFD32F2F);
      label = s.t('pingFailed');
    } else {
      color = ping! < 300 ? const Color(0xFF00A57F) : (ping! < 900 ? const Color(0xFFE0A100) : const Color(0xFFD32F2F));
      label = s.t('pingChipTested', ping);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: Colors.white.withValues(alpha: 0.55),
          border: Border.all(color: kInk.withValues(alpha: 0.07)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kInk)),
                  const SizedBox(height: 2),
                  Text(
                    '${node.proto.name} · ${node.server}:${node.port}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontSize: 11, color: kInkFaint),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                color: color.withValues(alpha: 0.12),
              ),
              child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
            ),
            if (onDelete != null)
              IconButton(
                key: const Key('server-delete'),
                visualDensity: VisualDensity.compact,
                tooltip: s.t('removeServer'),
                icon: const Icon(Icons.close_rounded, size: 17, color: kInkSoft),
                onPressed: onDelete,
              ),
          ],
        ),
      ),
    );
  }
}
