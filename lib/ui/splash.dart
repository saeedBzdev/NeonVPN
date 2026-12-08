// 4-second animated entry (v2.2.0: was 3 s; maker credit line at the bottom): the glass globe assembles while spinning down (wireframe, continents and
// halo appear progressively), then the app name and tagline fade in. The hidden subscription
// refresh is already running in the background (VpnController.init) during this time.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import 'glass.dart';
import 'globe.dart';
import 'maker.dart';

const Duration kSplashDuration = Duration(seconds: 4);

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: kSplashDuration)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone();
    })
    ..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  static double _iv(double t, double a, double b, [Curve curve = Curves.easeInOut]) =>
      curve.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final size = MediaQuery.sizeOf(context);
    final globe = math.min(size.width * 0.5, 230.0);
    return Scaffold(
      backgroundColor: kPageTop,
      body: Stack(
        children: [
          const Positioned.fill(child: AuroraBackground(accent: Color(0xFF8A7CFF), animate: false)),
          AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = _c.value;
              final build = _iv(t, 0.04, 0.62);
              final scale = 0.55 + 0.45 * _iv(t, 0.0, 0.5, Curves.easeOutBack);
              // fast spin that settles: integral of a decaying angular speed
              final rot = 7.0 * (1 - math.pow(1 - _iv(t, 0, 0.85, Curves.linear), 3)) + 0.4 * t;
              final color = Color.lerp(const Color(0xFF8A7CFF), const Color(0xFF2EF2C2), _iv(t, 0.45, 0.85))!;
              final title = _iv(t, 0.40, 0.68);
              final sub = _iv(t, 0.58, 0.86);
              final maker = _iv(t, 0.50, 0.75);
              return Stack(
                children: [
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Opacity(
                          opacity: _iv(t, 0, 0.18),
                          child: Transform.scale(
                            scale: scale,
                            child: SizedBox.square(
                              dimension: globe * 1.35,
                              child: CustomPaint(
                                key: const Key('splash-globe'),
                                painter: GlobePainter(
                                  rotation: rot,
                                  color: color,
                                  glow: 0.25 + 0.75 * build,
                                  pulse: 0,
                                  breathe: 0.5 + 0.5 * math.sin(t * 6),
                                  ripple: _iv(t, 0.62, 0.98, Curves.linear),
                                  rippleOut: true,
                                  build: build,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Opacity(
                          opacity: title,
                          child: Transform.translate(
                            offset: Offset(0, 14 * (1 - title)),
                            child: Text(
                              s.t('appName'),
                              key: const Key('splash-title'),
                              style: const TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w700,
                                color: kInk,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Opacity(
                          opacity: sub,
                          child: Text(
                            s.fa ? 'Neon VPN · ${s.t('tagline')}' : s.t('tagline'),
                            style: const TextStyle(fontSize: 14, color: kInkSoft),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // «ساخته شده توسط saeedbzdev» + glass Telegram icon
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: MediaQuery.paddingOf(context).bottom + 34,
                    child: Opacity(
                      opacity: maker,
                      child: Transform.translate(
                        offset: Offset(0, 10 * (1 - maker)),
                        child: const Center(child: MakerLine(key: Key('splash-maker'), fontSize: 13.5, iconSize: 22)),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
