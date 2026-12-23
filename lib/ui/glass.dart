// Light liquid-glass building blocks: frosted white glass (blur + translucent gradient + bright
// edge + soft shadow + reflection) over a white background with faint drifting pastel colour.
import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Light or dark theme (v2.2.1). The palette getters below read [isDark] synchronously, so the
/// app rebuilds its tree through this notifier ([NeonTheme.instance]) whenever it flips.
bool _dark = false;
bool get isDark => _dark;

/// Theme switch, persisted under prefs key `neon_dark`.
class NeonTheme extends ValueNotifier<bool> {
  NeonTheme._() : super(false);
  static final NeonTheme instance = NeonTheme._();
  static const prefsKey = 'neon_dark';

  /// True when a dark preference is saved (does not change the palette; used at startup).
  Future<bool> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final d = p.getBool(prefsKey) ?? false;
      _dark = d;
      value = d;
      return d;
    } catch (_) {
      return false;
    }
  }

  Future<void> set(bool dark) async {
    if (dark == value) return;
    _dark = dark;
    value = dark;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(prefsKey, dark);
    } catch (_) {}
  }

  Future<void> toggle() => set(!value);

  /// Test / preview hook: switches the palette without touching prefs.
  @visibleForTesting
  void debugSet(bool dark) {
    _dark = dark;
    value = dark;
  }
}

/// Text colours (light theme values; dark theme when [isDark]).
Color get kInk => _dark ? const Color(0xFFECEEFF) : const Color(0xFF1A1D3A);
Color get kInkSoft => _dark ? const Color(0xFFB0B6D8) : const Color(0xFF5F6485);
Color get kInkFaint => _dark ? const Color(0xFF7F86AC) : const Color(0xFF9A9EB8);
Color get kPageTop => _dark ? const Color(0xFF0B0F22) : const Color(0xFFFFFFFF);
Color get kPageBottom => _dark ? const Color(0xFF070A18) : const Color(0xFFF1F3FA);

/// Brand violet (a little brighter on the dark page).
Color get kViolet => _dark ? const Color(0xFF9D91FF) : const Color(0xFF7B6CF6);

/// Dialog / sheet paper.
Color get kSheet => _dark ? const Color(0xFF1A1F3D) : const Color(0xFFFFFFFF);

/// Translucent highlight: white on the light theme, a faint white haze over the dark glass.
Color whiteA(double a) => Colors.white.withValues(alpha: _dark ? a * 0.16 : a);

class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 24,
    this.padding = const EdgeInsets.all(16),
    this.tint,
    this.blur = 18,
    this.shadow = true,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final Color? tint;
  final double blur;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final t = tint ?? kViolet;
    final br = BorderRadius.circular(radius);
    final base = _dark ? const Color(0xFF161B38) : Colors.white;
    final mix = _dark ? 0.14 : 0.03;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: br,
        boxShadow: shadow
            ? [
                BoxShadow(
                    color: _dark ? Colors.black.withValues(alpha: 0.42) : const Color(0xFF1B1E4B).withValues(alpha: 0.045),
                    blurRadius: 30,
                    offset: const Offset(0, 8)),
                BoxShadow(color: t.withValues(alpha: _dark ? 0.16 : 0.07), blurRadius: 22, spreadRadius: -8, offset: const Offset(0, 4)),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: br,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: br,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(base, t, mix)!.withValues(alpha: _dark ? 0.78 : 0.82),
                  Color.lerp(base, t, mix * 2)!.withValues(alpha: _dark ? 0.60 : 0.58),
                  Color.lerp(base, t, mix * 3)!.withValues(alpha: _dark ? 0.70 : 0.70),
                ],
                stops: const [0, 0.55, 1],
              ),
              border: Border.all(color: _dark ? Colors.white.withValues(alpha: 0.13) : Colors.white.withValues(alpha: 0.95), width: 1.2),
            ),
            child: Stack(children: [
              // diagonal liquid reflection
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: const Alignment(-1, -1),
                        end: const Alignment(0.2, 0.4),
                        colors: [
                          Colors.white.withValues(alpha: _dark ? 0.07 : 0.55),
                          Colors.white.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // tinted bottom edge (light passing through the glass)
              Positioned(
                left: radius * 0.6,
                right: radius * 0.6,
                bottom: 0,
                height: 1.4,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [
                      t.withValues(alpha: 0),
                      t.withValues(alpha: 0.35),
                      t.withValues(alpha: 0),
                    ]),
                  ),
                ),
              ),
              Padding(padding: padding, child: child),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Premium glass card that groups controls: soft drop shadow, gradient rim (bright top-left edge
/// fading to a faint accent at the bottom-right), frosted blur backdrop, subtle translucent fill
/// and a top specular highlight.
class PremiumGlassCard extends StatelessWidget {
  const PremiumGlassCard({
    super.key,
    required this.child,
    this.radius = 24,
    this.padding = const EdgeInsets.all(6),
    this.accent,
    this.blur = 22,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;

  /// null = the theme's violet (read at build time, so it follows the dark/light switch).
  final Color? accent;
  final double blur;

  static const double rim = 1.3;

  @override
  Widget build(BuildContext context) {
    final accent = this.accent ?? kViolet;
    final outer = BorderRadius.circular(radius);
    final inner = BorderRadius.circular(radius - rim);
    final base = _dark ? const Color(0xFF151A36) : Colors.white;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: outer,
        boxShadow: [
          BoxShadow(
              color: _dark ? Colors.black.withValues(alpha: 0.5) : const Color(0xFF1B1E4B).withValues(alpha: 0.07),
              blurRadius: 28,
              offset: const Offset(0, 10)),
          BoxShadow(color: accent.withValues(alpha: _dark ? 0.20 : 0.10), blurRadius: 24, spreadRadius: -10, offset: const Offset(0, 6)),
        ],
      ),
      child: ClipRRect(
        borderRadius: outer,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: DecoratedBox(
            // gradient rim
            decoration: BoxDecoration(
              borderRadius: outer,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: _dark
                    ? [
                        Colors.white.withValues(alpha: 0.22),
                        Color.lerp(const Color(0xFF20264C), accent, 0.35)!.withValues(alpha: 0.75),
                        accent.withValues(alpha: 0.55),
                      ]
                    : [
                        Colors.white.withValues(alpha: 0.98),
                        Color.lerp(Colors.white, accent, 0.18)!.withValues(alpha: 0.55),
                        accent.withValues(alpha: 0.30),
                      ],
                stops: const [0, 0.55, 1],
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(rim),
              child: DecoratedBox(
                // translucent fill
                decoration: BoxDecoration(
                  borderRadius: inner,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: _dark
                        ? [
                            Color.lerp(base, accent, 0.10)!.withValues(alpha: 0.80),
                            Color.lerp(base, accent, 0.06)!.withValues(alpha: 0.66),
                            Color.lerp(base, accent, 0.12)!.withValues(alpha: 0.74),
                          ]
                        : [
                            Colors.white.withValues(alpha: 0.62),
                            Color.lerp(Colors.white, accent, 0.05)!.withValues(alpha: 0.38),
                            Color.lerp(Colors.white, accent, 0.09)!.withValues(alpha: 0.48),
                          ],
                    stops: const [0, 0.6, 1],
                  ),
                ),
                child: Stack(children: [
                  // top specular highlight
                  if (!_dark)
                    Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: 22,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.vertical(top: Radius.circular(radius - rim)),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.white.withValues(alpha: 0.70), Colors.white.withValues(alpha: 0)],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(padding: padding, child: child),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// White page with slowly drifting, faint pastel blobs (gives the glass something to refract).
class AuroraBackground extends StatefulWidget {
  const AuroraBackground({super.key, required this.accent, this.animate = true});
  final Color accent;
  final bool animate;

  @override
  State<AuroraBackground> createState() => _AuroraBackgroundState();
}

class _AuroraBackgroundState extends State<AuroraBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 24));

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: widget.accent),
      duration: const Duration(milliseconds: 900),
      builder: (context, accent, _) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(
          painter: _AuroraPainter(_c.value * 2 * math.pi, accent ?? widget.accent, _dark),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter(this.t, this.accent, this.dark);
  final double t;
  final Color accent;
  final bool dark;

  @override
  void paint(Canvas canvas, Size s) {
    final dark = _dark;
    canvas.drawRect(
        Offset.zero & s,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: dark
                ? [kPageTop, const Color(0xFF0A0E20), kPageBottom]
                : [kPageTop, const Color(0xFFF8F9FD), kPageBottom],
          ).createShader(Offset.zero & s));
    void blob(Offset o, double r, Color c) {
      canvas.drawCircle(
          o,
          r,
          Paint()
            ..color = c
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.7));
    }

    final w = s.width, h = s.height;
    final k = dark ? 1.9 : 1.0;
    blob(Offset(w * (0.15 + 0.08 * math.sin(t)), h * (0.16 + 0.05 * math.cos(t * 2))), w * 0.45,
        const Color(0xFF9D8CFF).withValues(alpha: 0.16 * k));
    blob(Offset(w * (0.88 + 0.06 * math.cos(t)), h * (0.40 + 0.06 * math.sin(t))), w * 0.42,
        accent.withValues(alpha: 0.14 * k));
    blob(Offset(w * (0.3 + 0.1 * math.sin(t + 2)), h * (0.88 + 0.03 * math.cos(t))), w * 0.5,
        const Color(0xFF6CC8FF).withValues(alpha: 0.12 * k));
  }

  @override
  bool shouldRepaint(covariant _AuroraPainter o) => o.t != t || o.accent != accent || o.dark != dark;
}
