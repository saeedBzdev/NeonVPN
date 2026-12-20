// v2.0.0: liquid-glass engine icons for the engine picker. Each is a frosted, translucent glass disc
// (tinted body, soft inner highlight, rim light, coloured glow) with an original vector glyph drawn
// on top: no logo assets and no copies of trademarked marks.
//
//  * mihomo  - hub: a hexagon of links around a centre node
//  * aether  - ether / wave orb: a glowing orb between two flowing waves
//  * warp    - speed curve / tunnel swirl
//  * gool    - tunnel inside a tunnel: two nested rings with a path through them
//  * psiphon - relay hops: three nodes on a curved path ending in an arrow
//  * tor     - layered onion rings
//  * openvpn - padlock on a tunnel ring (an original mark, not OpenVPN's logo)
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

enum EngineGlyph { mihomo, aether, warp, gool, psiphon, tor, openvpn }

/// Neon tints of the glyphs (picked to read on the white glass theme and on dark surfaces).
const Map<EngineGlyph, Color> kGlyphTints = {
  EngineGlyph.mihomo: Color(0xFF00A57F),
  EngineGlyph.aether: Color(0xFF2F8CF0),
  EngineGlyph.warp: Color(0xFFF2832B),
  EngineGlyph.gool: Color(0xFF13A7C9),
  EngineGlyph.psiphon: Color(0xFF3E5BEA),
  EngineGlyph.tor: Color(0xFF7B5CE0),
  EngineGlyph.openvpn: Color(0xFFD9467A),
};

class GlassEngineIcon extends StatelessWidget {
  const GlassEngineIcon(this.glyph, {super.key, this.size = 28, this.active = true});
  final EngineGlyph glyph;
  final double size;

  /// Inactive icons are drawn paler (less tint, no glow) so the selected one stands out.
  final bool active;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: GlassEnginePainter(glyph, active: active)),
      );
}

class GlassEnginePainter extends CustomPainter {
  const GlassEnginePainter(this.glyph, {this.active = true});
  final EngineGlyph glyph;
  final bool active;

  @override
  void paint(Canvas canvas, Size sz) {
    final d = sz.shortestSide;
    final c = Offset(sz.width / 2, sz.height / 2);
    final r = d / 2;
    final rect = Rect.fromCircle(center: c, radius: r);
    final base = kGlyphTints[glyph]!;
    final tint = active ? base : Color.lerp(base, const Color(0xFF9A9EB8), 0.55)!;
    final light = Color.lerp(tint, Colors.white, 0.55)!;
    final deep = Color.lerp(tint, Colors.black, 0.18)!;

    // neon glow under the glass
    if (active) {
      canvas.drawCircle(
        c.translate(0, r * 0.14),
        r * 0.9,
        Paint()
          ..color = tint.withValues(alpha: 0.32)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.28),
      );
    }
    // frosted translucent body
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.45),
          radius: 1.05,
          colors: [
            light.withValues(alpha: active ? 0.80 : 0.55),
            tint.withValues(alpha: active ? 0.78 : 0.45),
            deep.withValues(alpha: active ? 0.90 : 0.55),
          ],
          stops: const [0, 0.58, 1],
        ).createShader(rect),
    );
    // frost: a faint white veil, stronger at the top
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white.withValues(alpha: 0.22), Colors.white.withValues(alpha: 0.0)],
        ).createShader(rect),
    );
    // light passing through the bottom of the disc
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.15, 1.15),
          radius: 0.8,
          colors: [Colors.white.withValues(alpha: 0.38), Colors.white.withValues(alpha: 0)],
        ).createShader(rect),
    );

    // glyph: soft tinted shadow, then white strokes / fills
    canvas.save();
    canvas.clipPath(Path()..addOval(rect.deflate(d * 0.04)));
    final glyphPaths = _glyph(rect, d);
    final shadow = Paint()
      ..color = deep.withValues(alpha: 0.45)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, d * 0.025);
    for (final g in glyphPaths) {
      canvas.drawPath(g.path.shift(Offset(0, d * 0.025)), g.fill ? shadow : (Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = g.width * d
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = deep.withValues(alpha: 0.40)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, d * 0.02)));
    }
    for (final g in glyphPaths) {
      final p = Paint()..color = Colors.white.withValues(alpha: g.alpha * (active ? 0.98 : 0.9));
      if (!g.fill) {
        p
          ..style = PaintingStyle.stroke
          ..strokeWidth = g.width * d
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
      }
      canvas.drawPath(g.path, p);
    }
    canvas.restore();

    // specular highlight (top-left)
    final hl = Rect.fromLTWH(rect.left + d * 0.15, rect.top + d * 0.06, d * 0.58, d * 0.30);
    canvas.drawOval(
      hl,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white.withValues(alpha: 0.62), Colors.white.withValues(alpha: 0)],
        ).createShader(hl),
    );
    // inner shadow ring for depth
    canvas.drawCircle(
      c,
      r - d * 0.055,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = d * 0.03
        ..color = deep.withValues(alpha: 0.18),
    );
    // rim light
    canvas.drawCircle(
      c,
      r - d * 0.02,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = d * 0.042
        ..shader = SweepGradient(colors: [
          Colors.white.withValues(alpha: 0.95),
          Colors.white.withValues(alpha: 0.25),
          Colors.white.withValues(alpha: 0.75),
          Colors.white.withValues(alpha: 0.25),
          Colors.white.withValues(alpha: 0.95),
        ]).createShader(rect),
    );
  }

  List<_G> _glyph(Rect rect, double d) {
    Offset p(double x, double y) => Offset(rect.left + x * d, rect.top + y * d);
    switch (glyph) {
      case EngineGlyph.mihomo:
        final hex = Path();
        for (var i = 0; i < 6; i++) {
          final a = -math.pi / 2 + i * math.pi / 3;
          final o = p(0.5 + 0.24 * math.cos(a), 0.5 + 0.24 * math.sin(a));
          i == 0 ? hex.moveTo(o.dx, o.dy) : hex.lineTo(o.dx, o.dy);
        }
        hex.close();
        final spokes = Path();
        final nodes = Path()..addOval(Rect.fromCircle(center: p(0.5, 0.5), radius: d * 0.075));
        for (var i = 0; i < 3; i++) {
          final a = -math.pi / 2 + i * 2 * math.pi / 3;
          final o = p(0.5 + 0.24 * math.cos(a), 0.5 + 0.24 * math.sin(a));
          spokes
            ..moveTo(p(0.5, 0.5).dx, p(0.5, 0.5).dy)
            ..lineTo(o.dx, o.dy);
          nodes.addOval(Rect.fromCircle(center: o, radius: d * 0.055));
        }
        return [_G(hex, width: 0.055, alpha: 0.85), _G(spokes, width: 0.05), _G(nodes, fill: true)];
      case EngineGlyph.aether:
        Path wave(double y, double amp, double phase) {
          final w = Path();
          for (var i = 0; i <= 40; i++) {
            final x = 0.14 + i / 40 * 0.72;
            final yy = y + amp * math.sin((x - 0.14) / 0.72 * 2 * math.pi + phase);
            final o = p(x, yy);
            i == 0 ? w.moveTo(o.dx, o.dy) : w.lineTo(o.dx, o.dy);
          }
          return w;
        }
        // two flowing ether waves above and below a glowing orb (the orb is drawn last, over them)
        final orb = Path()..addOval(Rect.fromCircle(center: p(0.5, 0.5), radius: d * 0.105));
        final halo = Path()..addOval(Rect.fromCircle(center: p(0.5, 0.5), radius: d * 0.175));
        return [
          _G(wave(0.33, 0.055, 0.4), width: 0.045, alpha: 0.75),
          _G(wave(0.67, 0.055, 0.4 + math.pi), width: 0.045, alpha: 0.75),
          _G(halo, width: 0.035, alpha: 0.6),
          _G(orb, fill: true),
        ];
      case EngineGlyph.warp:
        // Archimedean swirl into a tunnel + two speed streaks
        final s = Path();
        const turns = 2.1;
        for (var i = 0; i <= 80; i++) {
          final t = i / 80;
          final a = t * turns * 2 * math.pi + math.pi * 0.15;
          final rr = 0.035 + t * 0.255;
          final o = p(0.5 + rr * math.cos(a), 0.5 + rr * math.sin(a));
          i == 0 ? s.moveTo(o.dx, o.dy) : s.lineTo(o.dx, o.dy);
        }
        final streaks = Path()
          ..moveTo(p(0.16, 0.30).dx, p(0.16, 0.30).dy)
          ..quadraticBezierTo(p(0.24, 0.20).dx, p(0.36, 0.17).dy, p(0.36, 0.17).dx, p(0.36, 0.17).dy)
          ..moveTo(p(0.64, 0.83).dx, p(0.64, 0.83).dy)
          ..quadraticBezierTo(p(0.76, 0.80).dx, p(0.84, 0.70).dy, p(0.84, 0.70).dx, p(0.84, 0.70).dy);
        return [_G(s, width: 0.058), _G(streaks, width: 0.04, alpha: 0.65)];
      case EngineGlyph.gool:
        final outer = Path()..addOval(Rect.fromCircle(center: p(0.5, 0.5), radius: d * 0.26));
        final inner = Path()..addOval(Rect.fromCircle(center: p(0.5, 0.5), radius: d * 0.14));
        final path = Path()
          ..moveTo(p(0.2, 0.5).dx, p(0.2, 0.5).dy)
          ..lineTo(p(0.74, 0.5).dx, p(0.74, 0.5).dy)
          ..moveTo(p(0.64, 0.41).dx, p(0.64, 0.41).dy)
          ..lineTo(p(0.75, 0.5).dx, p(0.75, 0.5).dy)
          ..lineTo(p(0.64, 0.59).dx, p(0.64, 0.59).dy);
        return [_G(outer, width: 0.05, alpha: 0.75), _G(inner, width: 0.05), _G(path, width: 0.055)];
      case EngineGlyph.psiphon:
        final route = Path()
          ..moveTo(p(0.24, 0.70).dx, p(0.24, 0.70).dy)
          ..cubicTo(p(0.36, 0.40).dx, p(0.36, 0.40).dy, p(0.56, 0.70).dx, p(0.56, 0.70).dy, p(0.70, 0.36).dx,
              p(0.70, 0.36).dy);
        final head = Path()
          ..moveTo(p(0.60, 0.33).dx, p(0.60, 0.33).dy)
          ..lineTo(p(0.71, 0.33).dx, p(0.71, 0.33).dy)
          ..lineTo(p(0.74, 0.44).dx, p(0.74, 0.44).dy);
        final hops = Path()
          ..addOval(Rect.fromCircle(center: p(0.24, 0.70), radius: d * 0.07))
          ..addOval(Rect.fromCircle(center: p(0.46, 0.56), radius: d * 0.055));
        return [_G(route, width: 0.055), _G(head, width: 0.055), _G(hops, fill: true)];
      case EngineGlyph.tor:
        // onion: teardrop outline with layered rings inside and a small sprout
        Path layer(double w, double h, double cy) {
          final top = p(0.5, cy - h);
          final bottom = p(0.5, cy + h * 0.62);
          return Path()
            ..moveTo(top.dx, top.dy)
            ..cubicTo(p(0.5 + w * 0.35, cy - h * 0.55).dx, p(0.5 + w * 0.35, cy - h * 0.55).dy, p(0.5 + w, cy - h * 0.05).dx,
                p(0.5 + w, cy - h * 0.05).dy, p(0.5 + w * 0.82, cy + h * 0.32).dx, p(0.5 + w * 0.82, cy + h * 0.32).dy)
            ..quadraticBezierTo(p(0.5 + w * 0.55, cy + h * 0.62).dx, bottom.dy, bottom.dx, bottom.dy)
            ..quadraticBezierTo(p(0.5 - w * 0.55, cy + h * 0.62).dx, bottom.dy, p(0.5 - w * 0.82, cy + h * 0.32).dx,
                p(0.5 - w * 0.82, cy + h * 0.32).dy)
            ..cubicTo(p(0.5 - w, cy - h * 0.05).dx, p(0.5 - w, cy - h * 0.05).dy, p(0.5 - w * 0.35, cy - h * 0.55).dx,
                p(0.5 - w * 0.35, cy - h * 0.55).dy, top.dx, top.dy);
        }
        final sprout = Path()
          ..moveTo(p(0.5, 0.25).dx, p(0.5, 0.25).dy)
          ..quadraticBezierTo(p(0.53, 0.17).dx, p(0.53, 0.17).dy, p(0.61, 0.15).dx, p(0.61, 0.15).dy);
        final core = Path()..addOval(Rect.fromCircle(center: p(0.5, 0.62), radius: d * 0.045));
        return [
          _G(layer(0.27, 0.36, 0.60), width: 0.05),
          _G(layer(0.17, 0.25, 0.62), width: 0.042, alpha: 0.8),
          _G(layer(0.085, 0.13, 0.63), width: 0.036, alpha: 0.65),
          _G(sprout, width: 0.045),
          _G(core, fill: true),
        ];
      case EngineGlyph.openvpn:
        // a padlock inside an open tunnel ring
        final ring = Path()
          ..addArc(Rect.fromCircle(center: p(0.5, 0.5), radius: d * 0.30), math.pi * 0.62, math.pi * 1.76);
        final shackle = Path()
          ..moveTo(p(0.40, 0.50).dx, p(0.40, 0.50).dy)
          ..lineTo(p(0.40, 0.41).dx, p(0.40, 0.41).dy)
          ..arcToPoint(p(0.60, 0.41), radius: Radius.circular(d * 0.10))
          ..lineTo(p(0.60, 0.50).dx, p(0.60, 0.50).dy);
        final body = Path()
          ..addRRect(RRect.fromRectAndRadius(
              Rect.fromLTRB(p(0.33, 0.48).dx, p(0.33, 0.48).dy, p(0.67, 0.72).dx, p(0.67, 0.72).dy),
              Radius.circular(d * 0.05)));
        return [
          _G(ring, width: 0.045, alpha: 0.7),
          _G(shackle, width: 0.055),
          _G(body, fill: true),
        ];
    }
  }

  @override
  bool shouldRepaint(covariant GlassEnginePainter old) => old.glyph != glyph || old.active != active;
}

class _G {
  const _G(this.path, {this.width = 0.05, this.fill = false, this.alpha = 1});
  final Path path;
  final double width;
  final bool fill;
  final double alpha;
}
