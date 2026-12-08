// dart run tool/gen_configs.dart <sub-file> <outdir> [--candidates]
//   writes mihomo.yaml (all buildable nodes, or with --candidates the connect sample from
//   pickCandidates) for `mihomo -t`, and prints per-protocol counts to stderr.
import 'dart:io';
import 'package:neonvpn/core/links.dart';
import 'package:neonvpn/core/configs.dart';

void main(List<String> args) {
  final cand = args.contains('--candidates');
  final a = args.where((x) => x != '--candidates').toList();
  final nodes = parseSubscription(File(a[0]).readAsStringSync());
  for (final n in nodes) {
    stdout.writeln(n);
  }
  Directory(a[1]).createSync(recursive: true);
  final mh = cand ? pickCandidates(nodes) : nodesForCore(nodes);
  Map<String, int> by(List<Node> l) {
    final m = <String, int>{};
    for (final n in l) {
      m[n.proto.name] = (m[n.proto.name] ?? 0) + 1;
    }
    return m;
  }

  stderr.writeln('parsed ${nodes.length} ${by(nodes)}');
  stderr.writeln('mihomo ${nodesForCore(nodes).length} candidates ${pickCandidates(nodes).length} ${by(pickCandidates(nodes))}');
  File('${a[1]}/mihomo.yaml').writeAsStringSync(buildMihomo(mh, secret: 'testsecret',
      hosts: {for (final d in serverDomains(mh).take(3)) d: ['203.0.113.7']}));
}
