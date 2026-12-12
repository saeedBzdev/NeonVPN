// v2.2.0: maker credit («ساخته شده توسط saeedbzdev»), a liquid-glass Telegram-style paper-plane
// icon (drawn here, no logo asset), the small glass maker box at the bottom of the home screen and
// the About sheet.
import 'package:material_ui/material_ui.dart';

import '../core/about.dart';
import '../l10n/strings.dart';
import 'glass.dart';
import 'licence.dart';

typedef UrlOpener = Future<bool> Function(String url);

/// Glass sphere (sky-blue, specular highlight, bright rim) with a white paper plane.
class TelegramGlassIcon extends StatelessWidget {
  const TelegramGlassIcon({super.key, this.size = 22});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: const TelegramGlassPainter()),
      );
}

class TelegramGlassPainter extends CustomPainter {
  const TelegramGlassPainter();

  @override
  void paint(Canvas canvas, Size sz) {
    final d = sz.shortestSide;
    final c = Offset(sz.width / 2, sz.height / 2);
    final r = d / 2;
    final rect = Rect.fromCircle(center: c, radius: r);
    // soft coloured shadow under the glass
    canvas.drawCircle(
      c.translate(0, r * 0.12),
      r * 0.92,
      Paint()
        ..color = const Color(0xFF1E96E8).withValues(alpha: 0.30)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.25),
    );
    // glass body
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.35, -0.45),
          radius: 1.05,
          colors: [Color(0xE67FD6FF), Color(0xD936AEF2), Color(0xE01A7FD4)],
          stops: [0, 0.55, 1],
        ).createShader(rect),
    );
    // light passing through the bottom of the sphere
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.2, 1.1),
          radius: 0.75,
          colors: [Colors.white.withValues(alpha: 0.35), Colors.white.withValues(alpha: 0)],
        ).createShader(rect),
    );
    // paper plane (own simple glyph)
    Offset p(double x, double y) => Offset(rect.left + x * d, rect.top + y * d);
    final plane = Path()
      ..moveTo(p(0.22, 0.50).dx, p(0.22, 0.50).dy)
      ..lineTo(p(0.75, 0.29).dx, p(0.75, 0.29).dy)
      ..lineTo(p(0.66, 0.73).dx, p(0.66, 0.73).dy)
      ..lineTo(p(0.505, 0.62).dx, p(0.505, 0.62).dy)
      ..lineTo(p(0.44, 0.70).dx, p(0.44, 0.70).dy)
      ..lineTo(p(0.425, 0.575).dx, p(0.425, 0.575).dy)
      ..close();
    canvas.drawPath(
      plane.shift(Offset(0, d * 0.03)),
      Paint()
        ..color = const Color(0xFF0B5FA8).withValues(alpha: 0.35)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, d * 0.03),
    );
    canvas.drawPath(plane, Paint()..color = Colors.white.withValues(alpha: 0.97));
    // fold line
    canvas.drawLine(
      p(0.425, 0.575),
      p(0.68, 0.36),
      Paint()
        ..color = const Color(0xFF7CC4F2)
        ..strokeWidth = d * 0.045
        ..strokeCap = StrokeCap.round,
    );
    // specular highlight (top-left)
    final hl = Rect.fromLTWH(rect.left + d * 0.14, rect.top + d * 0.06, d * 0.6, d * 0.34);
    canvas.drawOval(
      hl,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white.withValues(alpha: 0.75), Colors.white.withValues(alpha: 0)],
        ).createShader(hl),
    );
    // bright rim
    canvas.drawCircle(
      c,
      r - d * 0.02,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = d * 0.045
        ..shader = SweepGradient(colors: [
          Colors.white.withValues(alpha: 0.95),
          Colors.white.withValues(alpha: 0.25),
          Colors.white.withValues(alpha: 0.7),
          Colors.white.withValues(alpha: 0.25),
          Colors.white.withValues(alpha: 0.95),
        ]).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant TelegramGlassPainter oldDelegate) => false;
}

/// «ساخته شده توسط saeedbzdev» + glass Telegram icon (splash + maker box).
class MakerLine extends StatelessWidget {
  const MakerLine({super.key, this.fontSize = 13, this.iconSize = 20, this.color = kInkSoft});
  final double fontSize, iconSize;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TelegramGlassIcon(size: iconSize),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            s.t('madeBy', kMakerId),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: fontSize, color: color, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}

/// Small glass box at the bottom of the home screen; tap → Telegram.
class MakerBox extends StatelessWidget {
  const MakerBox({super.key, required this.onOpen});
  final UrlOpener onOpen;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      link: true,
      child: GestureDetector(
        key: const Key('maker-box'),
        behavior: HitTestBehavior.opaque,
        onTap: () => openLink(context, onOpen, kTelegramUrl),
        child: const Glass(
          radius: 16,
          blur: 14,
          tint: Color(0xFF2AA6EE),
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: MakerLine(fontSize: 12, iconSize: 18),
        ),
      ),
    );
  }
}

Future<void> openLink(BuildContext context, UrlOpener onOpen, String url) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final msg = Strings.of(context).t('linkFailed');
  final ok = await onOpen(url);
  if (!ok) messenger?.showSnackBar(SnackBar(content: Text(msg)));
}

/// About sheet: app name + version, maker, GitHub, Telegram.
class AboutSheet extends StatelessWidget {
  const AboutSheet({super.key, required this.onOpen});
  final UrlOpener onOpen;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: SafeArea(
        top: false,
        child: Glass(
          radius: 28,
          blur: 30,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
          child: SingleChildScrollView(
            child: Column(
              key: const Key('about-sheet'),
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: kInk.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF7B4DFF).withValues(alpha: 0.30),
                        blurRadius: 22,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: Image.asset('assets/images/app_icon.png', width: 76, height: 76, filterQuality: FilterQuality.medium),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  s.t('appName'),
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: kInk),
                ),
                if (s.fa)
                  const Text('Neon VPN', style: TextStyle(fontSize: 13, color: kInkSoft, fontWeight: FontWeight.w500)),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: kViolet.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    s.t('version').replaceAll('{}', kAppVersion),
                    key: const Key('about-version'),
                    style: const TextStyle(fontSize: 12, color: kViolet, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$kCoreLabel v$kMihomoVersion',
                  key: const Key('about-core'),
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontSize: 11.5, color: kInkSoft, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 10),
                Text(
                  s.t('aboutDesc'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: kInkSoft, height: 1.5),
                ),
                const SizedBox(height: 16),
                _AboutRow(
                  key: const Key('about-maker'),
                  leading: const _GlyphCircle(icon: Icons.person_rounded, colors: [Color(0xFFA08CFF), Color(0xFF6A55F0)]),
                  title: s.t('maker'),
                  value: kMakerId,
                ),
                const SizedBox(height: 8),
                _AboutRow(
                  key: const Key('about-github'),
                  leading: const _GlyphCircle(icon: Icons.code_rounded, colors: [Color(0xFF4A4F6A), Color(0xFF1A1D3A)]),
                  title: s.t('github'),
                  value: linkLabel(kGithubUrl),
                  onTap: () => openLink(context, onOpen, kGithubUrl),
                ),
                const SizedBox(height: 8),
                _AboutRow(
                  key: const Key('about-telegram'),
                  leading: const TelegramGlassIcon(size: 34),
                  title: s.t('telegram'),
                  value: linkLabel(kTelegramUrl),
                  onTap: () => openLink(context, onOpen, kTelegramUrl),
                ),
                const SizedBox(height: 8),
                _AboutRow(
                  key: const Key('about-licence'),
                  leading: const _GlyphCircle(icon: Icons.gavel_rounded, colors: [Color(0xFF45E8C0), Color(0xFF00A985)]),
                  title: s.t('licence'),
                  value: 'AGPL-3.0',
                  onTap: () => showLicenceSheet(context, onOpen),
                ),
                const SizedBox(height: 14),
                const MakerLine(fontSize: 12, iconSize: 16, color: kInkFaint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GlyphCircle extends StatelessWidget {
  const _GlyphCircle({required this.icon, required this.colors});
  final IconData icon;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) => Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
          border: Border.all(color: Colors.white.withValues(alpha: 0.7), width: 1.2),
          boxShadow: [BoxShadow(color: colors.last.withValues(alpha: 0.3), blurRadius: 10, offset: const Offset(0, 3))],
        ),
        child: Icon(icon, size: 18, color: Colors.white),
      );
}

class _AboutRow extends StatelessWidget {
  const _AboutRow({super.key, required this.leading, required this.title, required this.value, this.onTap});
  final Widget leading;
  final String title, value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: Colors.white.withValues(alpha: 0.55),
          border: Border.all(color: kInk.withValues(alpha: 0.08)),
        ),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: kInk)),
            const SizedBox(width: 10),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    value,
                    maxLines: 1,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontSize: 13, color: onTap != null ? const Color(0xFF1E88E5) : kInkSoft),
                  ),
                ),
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 6),
              const Directionality(
                textDirection: TextDirection.ltr,
                child: Icon(Icons.open_in_new_rounded, size: 15, color: kInkFaint),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
