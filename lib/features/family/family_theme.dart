import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/theme/theme_extensions.dart';
import '../../widgets/mizan_surface.dart';
import 'package:sadaqah_jar/core/theme/mizan_fonts.dart';

// ─────────────────────────────────────────────────────────────
// MIZAN · FAMILY - DESIGN TOKENS
// Warm ivory, paper textures, walnut / clay / bronze / muted olive.
// All tokens are aliases of the canonical app_theme.dart values.
// ─────────────────────────────────────────────────────────────

const Color fIvory = kIvory;
const Color fPaper = kPaper;
const Color fSurface = kSurface;
const Color fWalnut = kInk;
const Color fWalnutLight = Color(0xFF3C2F26);
const Color fBronze = kBronze;
const Color fBronzeDark = kBronzeDark;
const Color fBronzeLight = kBronzeLight;
const Color fClay = kClay;
const Color fClayLight = kClayLight;
const Color fClayPale = kClayPale;
const Color fOlive = kOlive;
const Color fOliveSoft = kOliveSoft;
const Color fStone = kMuted;
const Color fStoneLight = kMutedLight;
const Color fStonePale = kStonePale;
const Color fWhite = kWhite;
const Color fShadow = Colors.black12;
const Color fShadowWarm = Color(0x1A8B6842);

const EdgeInsets fScreenPad = MizanSpacing.screen;
const double fRadius = MizanRadii.card;

const TextStyle fSerif = TextStyle(fontFamily: MizanFonts.serif, color: fWalnut);

// ─────────────────────────────────────────────────────────────
// SOFT CARD
// ─────────────────────────────────────────────────────────────

class SoftCard extends StatelessWidget {
  const SoftCard({
    required this.child,
    super.key,
    this.padding = MizanSpacing.card,
    this.color,
    this.borderColor,
    this.radius = MizanRadii.card,
    this.onTap,
  });

  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final Color? borderColor;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return MizanSurface(
      padding: padding,
      color: color,
      borderColor: borderColor,
      radius: radius,
      onTap: onTap,
      child: child,
    );
  }
}

// ─────────────────────────────────────────────────────────────
// AVATAR (initials, warm accents, gentle contribution ring)
// ─────────────────────────────────────────────────────────────

class MizanAvatar extends StatelessWidget {
  const MizanAvatar({
    required this.name,
    this.accent,
    this.size = 52,
    this.contributed = false,
    this.showRing = true,
    super.key,
  });

  final String name;
  final Color? accent;
  final double size;
  final bool contributed;
  final bool showRing;

  String get _initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    final avatarAccent = accent ?? tokens.primary;
    final ring = contributed && showRing ? tokens.success : tokens.border;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: avatarAccent.withValues(alpha: 0.14),
        border: Border.all(
          color: contributed && showRing ? ring : tokens.borderSubtle,
          width: contributed && showRing ? 2 : 1.2,
        ),
      ),
      child: Center(
        child: Text(
          _initials,
          style: TextStyle(
            fontFamily: MizanFonts.serif,
            fontSize: size * 0.34,
            fontWeight: FontWeight.w700,
          color: avatarAccent,
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// PROGRESS TRACK (matte clay track, warm bronze fill, no neon)
// ─────────────────────────────────────────────────────────────

class ProgressTrack extends StatelessWidget {
  const ProgressTrack({
    required this.value,
    this.height = 8,
    this.color,
    super.key,
  });

  final double value;
  final double height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final v = value.clamp(0.0, 1.0);
    final fillColor = color ?? context.colors.primary;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: context.colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(99),
      ),
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: v,
        child: Container(
          decoration: BoxDecoration(
            color: fillColor,
            borderRadius: BorderRadius.circular(99),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// SCREEN HEADER (editorial back + title + optional action)
// ─────────────────────────────────────────────────────────────

class ScreenHeader extends StatelessWidget {
  const ScreenHeader({
    required this.title,
    this.subtitle,
    this.action,
    this.onBack,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? action;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          _RoundButton(
            icon: Icons.arrow_back_ios_new,
            onTap: onBack ?? () => context.pop(),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 22,
                    height: 1.1,
                    fontWeight: FontWeight.w700,
                    color: context.colors.textPrimary,
                    fontFamily: MizanFonts.serif,
                  ),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: 11,
                        color: context.colors.textMuted,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    return Material(
      color: tokens.surfaceElevated,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: Icon(icon, size: 16, color: tokens.iconSecondary),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// BUTTONS (soft compress on press, restrained spring)
// ─────────────────────────────────────────────────────────────

class MizanButton extends StatefulWidget {
  const MizanButton({
    required this.label,
    required this.onTap,
    super.key,
    this.fullWidth = true,
  });

  final String label;
  final VoidCallback onTap;
  final bool fullWidth;

  @override
  State<MizanButton> createState() => _MizanButtonState();
}

class _MizanButtonState extends State<MizanButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
  );
  late final Animation<double> _a = Tween<double>(
    begin: 1,
    end: 0.97,
  ).animate(CurvedAnimation(parent: _c, curve: Curves.easeOut));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ScaleTransition(
      scale: _a,
      child: Semantics(
        button: true,
        label: widget.label,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: widget.onTap,
            onTapDown: (_) => _c.forward(),
            onTapUp: (_) => _c.reverse(),
            onTapCancel: () => _c.reverse(),
            child: Container(
              width: widget.fullWidth ? double.infinity : null,
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
              decoration: BoxDecoration(
                color: tokens.primary,
                borderRadius: BorderRadius.circular(18),
                boxShadow:
                    isDark
                        ? const []
                        : [
                          BoxShadow(
                            color: tokens.primary.withValues(alpha: 0.16),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
              ),
              child: Text(
                widget.label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: tokens.onPrimary,
                  letterSpacing: 0,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MizanOutlineButton extends StatefulWidget {
  const MizanOutlineButton({
    required this.label,
    required this.onTap,
    super.key,
    this.fullWidth = true,
  });

  final String label;
  final VoidCallback onTap;
  final bool fullWidth;

  @override
  State<MizanOutlineButton> createState() => _MizanOutlineButtonState();
}

class _MizanOutlineButtonState extends State<MizanOutlineButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
  );
  late final Animation<double> _a = Tween<double>(
    begin: 1,
    end: 0.97,
  ).animate(CurvedAnimation(parent: _c, curve: Curves.easeOut));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    return ScaleTransition(
      scale: _a,
      child: Semantics(
        button: true,
        label: widget.label,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: widget.onTap,
            onTapDown: (_) => _c.forward(),
            onTapUp: (_) => _c.reverse(),
            onTapCancel: () => _c.reverse(),
            child: Container(
              width: widget.fullWidth ? double.infinity : null,
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
              decoration: BoxDecoration(
                color: tokens.surfaceElevated,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: tokens.border),
              ),
              child: Text(
                widget.label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: tokens.textSecondary,
                  letterSpacing: 0,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// SECTION LABEL
// ─────────────────────────────────────────────────────────────

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 10,
        letterSpacing: 1.4,
        fontWeight: FontWeight.w800,
        color: context.colors.textMuted,
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// PAPER BACKGROUND HELPER
// ─────────────────────────────────────────────────────────────

class PaperBackground extends StatelessWidget {
  const PaperBackground({required this.child, super.key, this.color});

  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: color ?? context.colors.background,
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: _SoftGrainPainter())),
          child,
        ],
      ),
    );
  }
}

class _SoftGrainPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint =
        Paint()
          ..color = fWalnut.withValues(alpha: 0.012)
          ..style = PaintingStyle.fill;
    final random = math.Random(7);
    for (int i = 0; i < 160; i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * size.height;
      final s = random.nextDouble() * 2 + 0.5;
      canvas.drawRect(Rect.fromLTWH(x, y, s, s), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ─────────────────────────────────────────────────────────────
// FAMILY JAR PAINTER - ceramic jar filled with warm LIGHT
// (never coins, never money - generosity is light)
// ─────────────────────────────────────────────────────────────

class FamilyJarView extends StatefulWidget {
  const FamilyJarView({
    required this.fill,
    super.key,
    this.size = 200,
    this.glow = 0.0,
  });

  final double fill;
  final double size;
  final double glow;

  @override
  State<FamilyJarView> createState() => _FamilyJarViewState();
}

class _FamilyJarViewState extends State<FamilyJarView>
    with TickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  // Continuous, slow flicker so the light inside the jar is alive even when
  // nothing is being recorded.
  late final AnimationController _fire = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  );
  late Animation<double> _fill = Tween<double>(
    begin: 0,
    end: widget.fill,
  ).animate(CurvedAnimation(parent: _c, curve: Curves.easeOutBack));

  @override
  void initState() {
    super.initState();
    _c.forward();
    _fire.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    _fire.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant FamilyJarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fill == widget.fill) return;
    _fill = Tween<double>(
      begin: oldWidget.fill,
      end: widget.fill.clamp(0.0, 1.0),
    ).animate(CurvedAnimation(parent: _c, curve: Curves.easeOutBack));
    _c.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_fill, _fire]),
      builder: (context, _) {
        // A damped slosh that only exists while the level is changing: the
        // surface tilts, overshoots, then settles flat.
        final t = _c.value.clamp(0.0, 1.0);
        final wobble =
            _c.isAnimating ? math.sin(t * math.pi * 3) * (1 - t) : 0.0;
        return SizedBox(
          width: widget.size,
          height: widget.size * 1.22,
          child: CustomPaint(
            painter: _FamilyJarPainter(
              fill: _fill.value,
              glow: widget.glow + (_c.isAnimating ? (1 - _c.value) * .35 : 0),
              wobble: wobble,
              fire: _fire.value,
            ),
          ),
        );
      },
    );
  }
}

class _FamilyJarPainter extends CustomPainter {
  _FamilyJarPainter({
    required this.fill,
    required this.glow,
    this.wobble = 0,
    this.fire = 0,
  });

  final double fill;
  final double glow;

  /// -1..1 tilt of the water surface, used for the slosh after a change.
  final double wobble;

  /// 0..1 idle flicker phase for the light (fire) inside the jar.
  final double fire;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final s = size.width / 200; // scale factor

    // Gentle ambient glow behind jar
    if (glow > 0) {
      final gp =
          Paint()
            ..shader = RadialGradient(
              colors: [
                fBronzeLight.withValues(alpha: glow * 0.16),
                fBronzeLight.withValues(alpha: glow * 0.04),
                Colors.transparent,
              ],
            ).createShader(
              Rect.fromCircle(center: Offset(cx, cy + 10 * s), radius: 130 * s),
            );
      canvas.drawCircle(Offset(cx, cy + 10 * s), 130 * s, gp);
    }

    // Jar body path
    final jarPath =
        Path()
          ..moveTo(cx - 40 * s, cy - 78 * s)
          ..quadraticBezierTo(
            cx - 50 * s,
            cy - 72 * s,
            cx - 55 * s,
            cy - 58 * s,
          )
          ..quadraticBezierTo(
            cx - 60 * s,
            cy - 38 * s,
            cx - 58 * s,
            cy - 18 * s,
          )
          ..lineTo(cx - 55 * s, cy + 42 * s)
          ..quadraticBezierTo(
            cx - 50 * s,
            cy + 72 * s,
            cx - 30 * s,
            cy + 78 * s,
          )
          ..lineTo(cx + 30 * s, cy + 78 * s)
          ..quadraticBezierTo(
            cx + 50 * s,
            cy + 72 * s,
            cx + 55 * s,
            cy + 42 * s,
          )
          ..lineTo(cx + 58 * s, cy - 18 * s)
          ..quadraticBezierTo(
            cx + 60 * s,
            cy - 38 * s,
            cx + 55 * s,
            cy - 58 * s,
          )
          ..quadraticBezierTo(
            cx + 50 * s,
            cy - 72 * s,
            cx + 40 * s,
            cy - 78 * s,
          )
          ..close();

    // Matte clay body
    final bodyPaint =
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: const [kClayLight, kClay, kBronzeLight],
            stops: const [0.0, 0.5, 1.0],
          ).createShader(
            Rect.fromLTWH(cx - 60 * s, cy - 80 * s, 120 * s, 160 * s),
          );
    canvas.drawPath(jarPath, bodyPaint);

    // Light inside the jar - rises with `fill`
    if (fill > 0.001) {
      canvas.save();
      canvas.clipPath(jarPath);
      final innerTop = cy - 60 * s;
      final innerBottom = cy + 74 * s;
      final lightH = (innerBottom - innerTop) * fill.clamp(0.0, 1.0);
      final lightTop = innerBottom - lightH;
      final lightPaint =
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                fBronzeLight.withValues(alpha: 0.05),
                fBronzeLight.withValues(alpha: 0.28),
                fBronze.withValues(alpha: 0.42),
              ],
              stops: const [0.0, 0.5, 1.0],
            ).createShader(
              Rect.fromLTRB(cx - 60 * s, lightTop, cx + 60 * s, innerBottom),
            );
      // The water surface is a curved meniscus, tilted by the slosh. Drawing
      // it as a path (instead of a flat rect) is what makes the level read as
      // liquid rather than a fill percentage.
      final tilt = 5.0 * s * wobble;
      final curve = 5.0 * s * (1 - wobble.abs().clamp(0.0, 1.0) * 0.55);
      final surface = Path()
        ..moveTo(cx - 60 * s, lightTop + tilt)
        ..quadraticBezierTo(
          cx,
          lightTop - curve + tilt * 0.35,
          cx + 60 * s,
          lightTop - tilt,
        )
        ..lineTo(cx + 60 * s, innerBottom)
        ..lineTo(cx - 60 * s, innerBottom)
        ..close();
      canvas.drawPath(surface, lightPaint);

      // A bright lip on the surface sells the meniscus.
      final lip = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7 * s
        ..strokeCap = StrokeCap.round
        ..color = fBronzeLight.withValues(alpha: 0.42);
      canvas.drawPath(
        Path()
          ..moveTo(cx - 58 * s, lightTop + tilt)
          ..quadraticBezierTo(
            cx,
            lightTop - curve + tilt * 0.35,
            cx + 58 * s,
            lightTop - tilt,
          ),
        lip,
      );

      // Floating specks of light within the glow
      final speck = Paint()..color = fBronzeLight.withValues(alpha: 0.5);
      final rng = math.Random(11);
      for (int i = 0; i < 14; i++) {
        final t = rng.nextDouble();
        final yy = innerBottom - t * lightH;
        final xx = cx + (rng.nextDouble() - 0.5) * 92 * s;
        final r = (0.6 + rng.nextDouble() * 1.8) * s;
        canvas.drawCircle(Offset(xx, yy), r, speck);
      }
      canvas.restore();
    }

    // Living fire, drawn over the clay body and clipped inside the jar. It
    // always burns a little (even on an empty jar), and grows brighter and
    // taller as the jar fills.
    canvas.save();
    canvas.clipPath(jarPath);
    _paintJarFire(canvas, cx: cx, cy: cy, s: s, fill: fill, fire: fire);
    canvas.restore();

    // Rim
    final rimPaint =
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: const [kClayLight, kClay, kClayPale],
          ).createShader(
            Rect.fromLTWH(cx - 42 * s, cy - 86 * s, 84 * s, 16 * s),
          );
    canvas.drawPath(
      Path()..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(cx, cy - 80 * s),
            width: 84 * s,
            height: 14 * s,
          ),
          Radius.circular(7 * s),
        ),
      ),
      rimPaint,
    );

    // Inner opening (dark)
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, cy - 80 * s),
        width: 60 * s,
        height: 10 * s,
      ),
      Paint()..color = kBronzeLight,
    );

    // Decorative bands
    final band =
        Paint()
          ..color = fBronzeLight.withValues(alpha: 0.18)
          ..strokeWidth = 1.5 * s
          ..style = PaintingStyle.stroke;
    final top =
        Path()
          ..moveTo(cx - 48 * s, cy - 12 * s)
          ..quadraticBezierTo(cx, cy - 7 * s, cx + 48 * s, cy - 12 * s);
    canvas.drawPath(top, band);
    final bot =
        Path()
          ..moveTo(cx - 45 * s, cy + 46 * s)
          ..quadraticBezierTo(cx, cy + 51 * s, cx + 45 * s, cy + 46 * s);
    canvas.drawPath(bot, band);

    // Side shine
    final shine =
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              fWhite.withValues(alpha: 0.18),
              fWhite.withValues(alpha: 0.0),
            ],
          ).createShader(
            Rect.fromLTWH(cx - 50 * s, cy - 70 * s, 30 * s, 100 * s),
          );
    canvas.drawPath(
      Path()
        ..moveTo(cx - 45 * s, cy - 65 * s)
        ..quadraticBezierTo(cx - 40 * s, cy - 30 * s, cx - 42 * s, cy + 10 * s)
        ..quadraticBezierTo(cx - 38 * s, cy + 20 * s, cx - 35 * s, cy + 30 * s)
        ..lineTo(cx - 30 * s, cy + 30 * s)
        ..quadraticBezierTo(cx - 33 * s, cy + 10 * s, cx - 35 * s, cy - 30 * s)
        ..quadraticBezierTo(cx - 38 * s, cy - 60 * s, cx - 45 * s, cy - 65 * s)
        ..close(),
      shine,
    );
  }

  @override
  bool shouldRepaint(covariant _FamilyJarPainter old) =>
      old.fill != fill ||
      old.glow != glow ||
      old.wobble != wobble ||
      old.fire != fire;
}

/// A single flame tongue: broad base, narrow wavering tip. [phase] is 0..1 and
/// drives the sway/height flicker so each tongue moves independently.
Path _flamePath({
  required double cx,
  required double baseY,
  required double height,
  required double width,
  required double phase,
}) {
  final t = phase * math.pi * 2;
  final h = height * (0.92 + 0.08 * math.sin(t * 1.7 + phase * 3));
  final sway = math.sin(t) * width * 0.18;
  final tipX = cx + math.sin(t + 0.9) * width * 0.42;
  return Path()
    ..moveTo(cx, baseY + width * 0.16)
    ..cubicTo(
      cx - width * 0.62,
      baseY + width * 0.08,
      cx - width * 0.64,
      baseY - h * 0.30,
      cx - width * 0.24 + sway,
      baseY - h * 0.58,
    )
    ..cubicTo(
      cx - width * 0.08 + sway,
      baseY - h * 0.74,
      tipX - width * 0.16,
      baseY - h * 0.86,
      tipX,
      baseY - h,
    )
    ..cubicTo(
      cx + width * 0.18 + sway,
      baseY - h * 0.80,
      cx + width * 0.40,
      baseY - h * 0.60,
      cx + width * 0.50,
      baseY - h * 0.32,
    )
    ..cubicTo(
      cx + width * 0.64,
      baseY - h * 0.10,
      cx + width * 0.44,
      baseY + width * 0.08,
      cx,
      baseY + width * 0.16,
    )
    ..close();
}

/// Paints one flame in three layers (deep orange outer, amber middle, pale
/// yellow core) so it reads as fire rather than a soft light blob.
void _paintFlame(
  Canvas canvas, {
  required double cx,
  required double baseY,
  required double height,
  required double width,
  required double phase,
}) {
  final bounds = Rect.fromLTRB(
    cx - width,
    baseY - height,
    cx + width,
    baseY + width * 0.3,
  );

  _paintFlameLayer(
    canvas,
    _flamePath(
      cx: cx,
      baseY: baseY,
      height: height,
      width: width,
      phase: phase,
    ),
    bounds,
    const [Color(0xFFFFB43C), Color(0xFFFF7A1A), Color(0xFFE84300)],
    const [0.0, 0.45, 1.0],
  );

  _paintFlameLayer(
    canvas,
    _flamePath(
      cx: cx,
      baseY: baseY - height * 0.02,
      height: height * 0.68,
      width: width * 0.66,
      phase: phase + 0.06,
    ),
    bounds,
    const [Color(0xFFFFE28A), Color(0xFFFFB43C), Color(0xFFFF8A1F)],
    const [0.0, 0.5, 1.0],
  );

  _paintFlameLayer(
    canvas,
    _flamePath(
      cx: cx,
      baseY: baseY - height * 0.04,
      height: height * 0.40,
      width: width * 0.36,
      phase: phase + 0.12,
    ),
    bounds,
    const [Color(0xFFFFFBE8), Color(0xFFFFE9A8), Color(0xFFFFD166)],
    const [0.0, 0.55, 1.0],
  );
}

void _paintFlameLayer(
  Canvas canvas,
  Path path,
  Rect bounds,
  List<Color> colors,
  List<double> stops,
) {
  final paint =
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: colors,
          stops: stops,
        ).createShader(bounds);
  canvas.drawPath(path, paint);
}

void _paintJarFire(
  Canvas canvas, {
  required double cx,
  required double cy,
  required double s,
  required double fill,
  required double fire,
}) {
  final level = fill.clamp(0.0, 1.0);
  final intensity = 0.55 + 0.45 * level;
  final baseY = cy + 63 * s;
  final t = fire * math.pi * 2;

  // Warm atmosphere around the flame, inside the jar.
  final haloCenter = Offset(cx, baseY - 20 * s);
  final haloRadius =
      (50 + 18 * intensity) * s * (0.94 + 0.06 * math.sin(t * 2));
  canvas.drawCircle(
    haloCenter,
    haloRadius,
    Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFFFC56B).withValues(alpha: 0.34 * intensity),
          const Color(0xFFFF8A2B).withValues(alpha: 0.16 * intensity),
          Colors.transparent,
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(Rect.fromCircle(center: haloCenter, radius: haloRadius)),
  );

  // Smaller tongues behind and beside the main flame.
  _paintFlame(
    canvas,
    cx: cx - 15 * s,
    baseY: baseY,
    height: 38 * s * intensity,
    width: 15 * s,
    phase: (fire + 0.27) % 1.0,
  );
  _paintFlame(
    canvas,
    cx: cx + 14 * s,
    baseY: baseY,
    height: 34 * s * intensity,
    width: 14 * s,
    phase: (fire + 0.61) % 1.0,
  );
  _paintFlame(
    canvas,
    cx: cx,
    baseY: baseY + 1 * s,
    height: 68 * s * intensity,
    width: 27 * s,
    phase: fire,
  );
  _paintFlame(
    canvas,
    cx: cx - 6 * s,
    baseY: baseY + 1 * s,
    height: 30 * s * intensity,
    width: 12 * s,
    phase: (fire + 0.43) % 1.0,
  );

  // Sparks drifting upward from the flame.
  for (var i = 0; i < 7; i++) {
    final p = (fire * (0.85 + 0.04 * i) + i * 0.137) % 1.0;
    final rise = (18 + p * (46 + 20 * level)) * s;
    final x =
        cx +
        math.sin((p * 2.2 + i * 0.7) * math.pi) *
            (11 + i * 1.6) *
            s *
            (0.4 + p);
    final y = baseY - rise;
    final radius = (2.1 * (1 - p) + 0.45) * s;
    final color =
        Color.lerp(const Color(0xFFFFE7A8), const Color(0xFFFF7A1A), p) ??
        const Color(0xFFFFC56B);
    canvas.drawCircle(
      Offset(x, y),
      radius,
      Paint()..color = color.withValues(alpha: (1 - p) * 0.85),
    );
  }
}
