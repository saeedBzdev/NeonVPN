// Glass globe connect button: slowly rotating 3D-looking wireframe + dotted continents inside a
// frosted glass sphere. Spins faster and pulses while connecting; colour, glow and ripples animate
// on every state change.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

import '../core/vpn_controller.dart';

Color phaseColor(VpnPhase p) => switch (p) {
      VpnPhase.disconnected => const Color(0xFF8A7CFF), // violet
      VpnPhase.connecting => const Color(0xFFFFB547), // amber
      VpnPhase.connected => const Color(0xFF2EF2C2), // neon mint
      VpnPhase.disconnecting => const Color(0xFFFF6B8B), // pink
    };

/// Darker variant of [phaseColor] for text/icons on the white theme.
Color phaseInk(VpnPhase p) => switch (p) {
      VpnPhase.disconnected => const Color(0xFF5B4BDB),
      VpnPhase.connecting => const Color(0xFFC77700),
      VpnPhase.connected => const Color(0xFF00A57F),
      VpnPhase.disconnecting => const Color(0xFFD93F65),
    };

class GlobeButton extends StatefulWidget {
  const GlobeButton({super.key, required this.phase, required this.onTap, this.size = 280, this.label = ''});
  final VpnPhase phase;
  final VoidCallback onTap;
  final double size;
  final String label; // semantics

  @override
  State<GlobeButton> createState() => _GlobeButtonState();
}

class _GlobeButtonState extends State<GlobeButton> with TickerProviderStateMixin {
  late final Ticker _ticker;
  late final AnimationController _ripple;
  late final AnimationController _colorCtl;
  Color _from = phaseColor(VpnPhase.disconnected);
  Color _to = phaseColor(VpnPhase.disconnected);
  double _rot = 0, _speed = 0.18, _glow = 0.0, _t = 0;
  Duration _last = Duration.zero;
  bool _pressed = false;

  double _targetSpeed(VpnPhase p) => switch (p) {
        VpnPhase.disconnected => 0.18,
        VpnPhase.connecting => 2.6,
        VpnPhase.connected => 0.45,
        VpnPhase.disconnecting => 1.4,
      };

  double _targetGlow(VpnPhase p) => switch (p) {
        VpnPhase.disconnected => 0.15,
        VpnPhase.connecting => 0.7,
        VpnPhase.connected => 1.0,
        VpnPhase.disconnecting => 0.4,
      };

  @override
  void initState() {
    super.initState();
    _from = _to = phaseColor(widget.phase);
    _speed = _targetSpeed(widget.phase);
    _glow = _targetGlow(widget.phase);
    _ripple = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
    _colorCtl = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..value = 1;
    _ticker = createTicker(_tick)..start();
  }

  void _tick(Duration now) {
    final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = now;
    _t += dt;
    final k = 1 - math.exp(-dt * 2.2); // smooth easing toward targets
    _speed += (_targetSpeed(widget.phase) - _speed) * k;
    _glow += (_targetGlow(widget.phase) - _glow) * k;
    _rot = (_rot + _speed * dt) % (2 * math.pi);
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant GlobeButton old) {
    super.didUpdateWidget(old);
    if (old.phase != widget.phase) {
      _from = Color.lerp(_from, _to, Curves.easeInOut.transform(_colorCtl.value))!;
      _to = phaseColor(widget.phase);
      _colorCtl.forward(from: 0);
      if (widget.phase == VpnPhase.connected || widget.phase == VpnPhase.disconnected) {
        _ripple.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _ripple.dispose();
    _colorCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Color.lerp(_from, _to, Curves.easeInOut.transform(_colorCtl.value))!;
    final pulse = widget.phase == VpnPhase.connecting ? (0.5 + 0.5 * math.sin(_t * 5)) : 0.0;
    final breathe = 0.5 + 0.5 * math.sin(_t * 1.3);
    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        key: const Key('globe'),
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed ? 0.94 : 1.0 + pulse * 0.025,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          child: SizedBox.square(
            dimension: widget.size * 1.35,
            child: CustomPaint(
              painter: GlobePainter(
                rotation: _rot,
                color: color,
                glow: _glow,
                pulse: pulse,
                breathe: breathe,
                ripple: _ripple.value,
                rippleOut: widget.phase != VpnPhase.disconnected,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Dot {
  const _Dot(this.lat, this.lon);
  final double lat, lon;
}

/// Very rough continents as (lat, lon, radius°) blobs - enough to read as "Earth" when dotted.
const _blobs = <List<double>>[
  [48, -102, 22], [60, -120, 14], [35, -90, 14], [64, -150, 9], [18, -98, 8], // N. America
  [72, -42, 9], // Greenland
  [-8, -62, 15], [-25, -60, 11], [-40, -68, 7], // S. America
  [50, 12, 11], [60, 25, 9], [42, 0, 6], // Europe
  [10, 18, 17], [-12, 25, 13], [25, 15, 12], [5, 38, 8], // Africa
  [55, 80, 22], [45, 105, 18], [62, 130, 15], [32, 50, 10], // Asia
  [22, 78, 9], [12, 104, 7], [-2, 115, 6], [36, 138, 4], // S/SE Asia, Japan
  [-25, 134, 13], // Australia
];

final List<_Dot> _land = () {
  final pts = <_Dot>[];
  const step = 4.2;
  for (var lat = -64.0; lat <= 80; lat += step) {
    final lonStep = step / math.max(0.25, math.cos(lat * math.pi / 180));
    for (var lon = -180.0; lon < 180; lon += lonStep) {
      for (final b in _blobs) {
        final dLat = lat - b[0];
        var dLon = (lon - b[1]).abs();
        if (dLon > 180) dLon = 360 - dLon;
        dLon *= math.cos(lat * math.pi / 180);
        final jitter = 0.85 + 0.3 * math.sin(lat * 0.9 + lon * 0.37);
        if (dLat * dLat + dLon * dLon < b[2] * b[2] * jitter) {
          pts.add(_Dot(lat * math.pi / 180, lon * math.pi / 180));
          break;
        }
      }
    }
  }
  return pts;
}();

class GlobePainter extends CustomPainter {
  GlobePainter({
    required this.rotation,
    required this.color,
    required this.glow,
    required this.pulse,
    required this.breathe,
    required this.ripple,
    required this.rippleOut,
    this.build = 1.0,
  });

  /// 0..1 assembly progress (splash): wireframe, continents and halo appear progressively.
  final double build;
  final double rotation, glow, pulse, breathe, ripple;
  final Color color;
  final bool rippleOut;
  static const _tilt = 0.38; // axial tilt toward the viewer

  // sphere point -> (x, y, z) in view space, unit radius
  (double, double, double) _project(double lat, double lon) {
    final cl = math.cos(lat);
    final x = cl * math.sin(lon + rotation);
    final y0 = math.sin(lat);
    final z0 = cl * math.cos(lon + rotation);
    final y = y0 * math.cos(_tilt) - z0 * math.sin(_tilt);
    final z = y0 * math.sin(_tilt) + z0 * math.cos(_tilt);
    return (x, -y, z);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 1.35 / 2;
    final b = build.clamp(0.0, 1.0);

    // Soft contact shadow on the white page.
    final sh = Rect.fromCenter(center: c + Offset(0, r * 1.13), width: r * 1.45, height: r * 0.2);
    canvas.drawOval(
        sh,
        Paint()
          ..color = const Color(0xFF1B1E4B).withValues(alpha: 0.13 * b)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.08));

    // Outer glow / halo (coloured light around the glass, readable on white).
    final halo = Paint()
      ..color = color.withValues(alpha: (0.22 + 0.30 * glow + 0.15 * pulse) * b)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * (0.20 + 0.08 * breathe));
    canvas.drawCircle(c, r * (1.0 + 0.04 * pulse) * (0.7 + 0.3 * b), halo);

    // Ripples on connect / disconnect.
    if (ripple > 0 && ripple < 1) {
      for (var i = 0; i < 3; i++) {
        final t = ((ripple - i * 0.14) / 0.72).clamp(0.0, 1.0);
        if (t <= 0 || t >= 1) continue;
        final rr = rippleOut ? r * (1.0 + 0.32 * Curves.easeOut.transform(t)) : r * (1.32 - 0.32 * t);
        canvas.drawCircle(
            c,
            rr,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.2 * (1 - t) + 0.5
              ..color = color.withValues(alpha: 0.55 * (1 - t)));
      }
    }

    // Connecting: orbiting arc.
    if (pulse > 0) {
      final sweep = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3
        ..shader = SweepGradient(
          colors: [color.withValues(alpha: 0), color.withValues(alpha: 0.9)],
          transform: GradientRotation(rotation * 2.2),
        ).createShader(Rect.fromCircle(center: c, radius: r * 1.12));
      canvas.drawArc(Rect.fromCircle(center: c, radius: r * 1.12), rotation * 2.2, math.pi * 1.2, false, sweep);
    }

    // Glass body.
    final body = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.35, -0.4),
            radius: 1.05,
            colors: [
              Color.lerp(color, Colors.white, 0.35)!.withValues(alpha: 0.42 + 0.12 * glow),
              Color.lerp(color, const Color(0xFF2B2170), 0.74)!.withValues(alpha: 0.88),
              const Color(0xFF231A63).withValues(alpha: 0.93),
              const Color(0xFF130D3A).withValues(alpha: 0.97),
            ],
            stops: const [0.0, 0.38, 0.8, 1.0],
          ).createShader(body));

    canvas.save();
    canvas.clipPath(Path()..addOval(body));

    // Wireframe: back side faint (seen through the glass), front side brighter.
    final front = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = color.withValues(alpha: 0.35 + 0.2 * glow);
    final back = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..color = color.withValues(alpha: 0.10);
    void polyline(List<(double, double, double)> pts) {
      for (var i = 1; i < pts.length; i++) {
        final a = pts[i - 1], b = pts[i];
        final p = (a.$3 + b.$3) > 0 ? front : back;
        canvas.drawLine(c + Offset(a.$1 * r, a.$2 * r), c + Offset(b.$1 * r, b.$2 * r), p);
      }
    }

    final meridians = (12 * b).ceil();
    for (var m = 0; m < meridians; m++) {
      final lon = m * math.pi / 6;
      polyline([for (var k = 0; k <= 36; k++) _project(-math.pi / 2 + k * math.pi / 36, lon)]);
    }
    for (var l = -2; l <= 2; l++) {
      if (b < 1 && (l + 2) / 5 > b) continue;
      final lat = l * math.pi / 7;
      polyline([for (var k = 0; k <= 48; k++) _project(lat, k * 2 * math.pi / 48)]);
    }

    // Dotted continents with depth shading.
    final dotPaint = Paint();
    final dr = r * 0.014;
    for (var i = 0; i < _land.length; i++) {
      if (b < 1 && (i * 0.61803398875) % 1.0 > b) continue;
      final d = _land[i];
      final (x, y, z) = _project(d.lat, d.lon);
      if (z < -0.2) {
        dotPaint.color = color.withValues(alpha: 0.07);
        canvas.drawCircle(c + Offset(x * r, y * r), dr * 0.8, dotPaint);
      } else if (z >= 0) {
        final a = (0.25 + 0.75 * z) * (0.55 + 0.45 * glow);
        dotPaint.color = Color.lerp(color, Colors.white, 0.35 * z)!.withValues(alpha: a.clamp(0.0, 1.0));
        canvas.drawCircle(c + Offset(x * r, y * r), dr * (0.75 + 0.5 * z), dotPaint);
      }
    }

    // Inner bottom reflection.
    canvas.drawOval(
        Rect.fromCenter(center: c + Offset(0, r * 0.62), width: r * 1.3, height: r * 0.55),
        Paint()
          ..shader = RadialGradient(colors: [
            color.withValues(alpha: 0.28 * (0.5 + glow)),
            color.withValues(alpha: 0),
          ]).createShader(Rect.fromCenter(center: c + Offset(0, r * 0.62), width: r * 1.3, height: r * 0.55)));
    canvas.restore();

    // Specular highlight (glass reflection) top-left.
    final hl = Rect.fromCenter(center: c + Offset(-r * 0.32, -r * 0.48), width: r * 0.95, height: r * 0.5);
    canvas.save();
    canvas.translate(hl.center.dx, hl.center.dy);
    canvas.rotate(-0.45);
    canvas.translate(-hl.center.dx, -hl.center.dy);
    canvas.drawOval(
        hl,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white.withValues(alpha: 0.42), Colors.white.withValues(alpha: 0.0)],
          ).createShader(hl));
    canvas.restore();
    canvas.drawCircle(c + Offset(r * 0.48, r * 0.42), r * 0.05,
        Paint()..color = Colors.white.withValues(alpha: 0.18)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));

    // Glass rim with light sweep.
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..shader = SweepGradient(
            colors: [
              Colors.white.withValues(alpha: 0.65),
              color.withValues(alpha: 0.25),
              Colors.white.withValues(alpha: 0.06),
              color.withValues(alpha: 0.4),
              Colors.white.withValues(alpha: 0.65),
            ],
            transform: const GradientRotation(-2.2),
          ).createShader(body));
  }

  @override
  bool shouldRepaint(covariant GlobePainter o) => true;
}
