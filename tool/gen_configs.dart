// dart run tool/gen_configs.dart <sub-file> <outdir> [systemDns,...]  -- writes singbox.json + mihomo.yaml
import 'dart:io';
import 'package:neonvpn/core/links.dart';
import 'package:neonvpn/core/configs.dart';

void main(List<String> a) {
  final nodes = parseSubscription(File(a[0]).readAsStringSync());
  for (final n in nodes) {
    stdout.writeln(n);
  }
  Directory(a[1]).createSync(recursive: true);
  // optional 3rd arg: comma-separated "system" DNS servers for sing-box's direct resolver
  final sysDns = a.length > 2 ? a[2].split(',') : const <String>[];
  File('${a[1]}/singbox.json').writeAsStringSync(buildSingbox(nodesForCore(CoreKind.singbox, nodes), secret: 'testsecret', systemDns: sysDns));
  File('${a[1]}/mihomo.yaml').writeAsStringSync(buildMihomo(nodesForCore(CoreKind.mihomo, nodes), secret: 'testsecret'));
}
