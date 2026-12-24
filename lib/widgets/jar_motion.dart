import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A visible "the water just moved" pop.
///
/// The previous version scaled by ~0.7px, which is why nothing appeared to
/// happen. This is deliberately large enough to notice at 88px: the jar
/// compresses, springs up, then settles.
class JarWaterBounce extends StatelessWidget {
  const JarWaterBounce({
    required this.trigger,
    required this.child,
    this.strength = 0.075,
    super.key,
  });

  /// Increases on every recorded act; changing it replays the bounce.
  final int trigger;
  final Widget child;
  final double strength;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 820),
      curve: Curves.easeOutCubic,
      key: ValueKey<int>(trigger),
      builder: (context, t, child) {
        if (t >= 1 || t == 0) return child!;
        // Fast dip, overshoot, decay.
        final wobble =
            math.sin(t * math.pi * 3.1) * math.pow(1 - t, 1.5) * 1.35 +
            math.sin(t * math.pi) * 0.35;
        return Transform.translate(
          offset: Offset(0, -wobble * strength * 46),
          child: Transform.scale(
            scaleX: 1 - wobble * strength * 0.55,
            scaleY: 1 + wobble * strength,
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// A warm breathing halo behind the jar, so it reads as "lit from inside".
///
/// [warmth] (0..1) and [lastActAt] let the glow follow the day: a fresh act
/// makes it bright and warm for a while, then it cools to a quiet ember. With
/// no act at all it still breathes faintly, so the jar never looks switched off.
class JarIdleGlow extends StatefulWidget {
  const JarIdleGlow({
    required this.child,
    this.intensity = 1.0,
    this.color,
    this.lastActAt,
    this.warmth,
    super.key,
  });

  final Widget child;
  final double intensity;
  final Color? color;

  /// Last recorded act. When provided, warmth is derived from its age.
  final DateTime? lastActAt;

  /// Optional explicit warmth (0..1) overriding [lastActAt].
  final double? warmth;

  /// How long a fresh act keeps the jar at full warmth.
  static const Duration warmWindow = Duration(hours: 2);

  @override
  State<JarIdleGlow> createState() => _JarIdleGlowState();
}

class _JarIdleGlowState extends State<JarIdleGlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.of(context).disableAnimations ||
        MediaQuery.of(context).accessibleNavigation;
    if (reduce) {
      _breath.stop();
      _breath.value = 0.5;
    } else if (!_breath.isAnimating) {
      _breath.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.color ?? Theme.of(context).colorScheme.primary;
    // Cool ember colour the glow settles into when nothing recent happened.
    final cool = Color.lerp(accent, const Color(0xFF6E7A8A), 0.55)!;
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        AnimatedBuilder(
          animation: _breath,
          builder: (context, _) {
            final t = Curves.easeInOut.transform(_breath.value);
            final warmth = _warmth();
            // Warmth raises both how bright and how far the glow reaches.
            final strength =
                (0.45 + 0.55 * t) * widget.intensity * (0.45 + 0.75 * warmth);
            final glowColor = Color.lerp(cool, accent, warmth)!;
            final diameter = 104.0 + 26.0 * warmth;
            return IgnorePointer(
              child: Container(
                width: diameter,
                height: diameter,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      glowColor.withValues(alpha: 0.34 * strength),
                      glowColor.withValues(alpha: 0.12 * strength),
                      glowColor.withValues(alpha: 0),
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                ),
              ),
            );
          },
        ),
        widget.child,
      ],
    );
  }

  /// 1.0 immediately after an act, easing to ~0.1 once the warm window passes.
  double _warmth() {
    if (widget.warmth != null) return widget.warmth!.clamp(0.0, 1.0);
    final last = widget.lastActAt;
    if (last == null) return 0.12;
    final age = DateTime.now().difference(last);
    if (age.isNegative) return 1.0;
    final window = JarIdleGlow.warmWindow.inSeconds.toDouble();
    final ratio = (age.inSeconds / window).clamp(0.0, 1.0);
    // Hold full warmth briefly, then fall away smoothly.
    if (ratio < 0.12) return 1.0;
    final cooled = 1 - Curves.easeInOutCubic.transform((ratio - 0.12) / 0.88);
    return (0.12 + cooled * 0.88).clamp(0.0, 1.0);
  }
}

/// Ripple + rising embers + a warm flash, on top of the jar, each time an act
/// is recorded. Everything is driven by [trigger] so it replays reliably.
class JarSettleOverlay extends StatefulWidget {
  const JarSettleOverlay({
    required this.trigger,
    required this.child,
    this.rippleColor,
    this.sheenColor,
    super.key,
  });

  final int trigger;
  final Widget child;
  final Color? rippleColor;
  final Color? sheenColor;

  @override
  State<JarSettleOverlay> createState() => _JarSettleOverlayState();
}

class _JarSettleOverlayState extends State<JarSettleOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void initState() {
    super.initState();
    if (widget.trigger > 0) _c.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant JarSettleOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trigger != widget.trigger && widget.trigger > 0) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final t = _c.value;
                if (t == 0 || t >= 1) return const SizedBox.shrink();
                return CustomPaint(
                  painter: _SettlePainter(
                    t: Curves.easeOutCubic.transform(t),
                    seed: widget.trigger,
                    rippleColor: widget.rippleColor ?? scheme.primary,
                    sheenColor: widget.sheenColor ?? scheme.primary,
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _SettlePainter extends CustomPainter {
  _SettlePainter({
    required this.t,
    required this.seed,
    required this.rippleColor,
    required this.sheenColor,
  });

  final double t;
  final int seed;
  final Color rippleColor;
  final Color sheenColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = Offset(size.width / 2, size.height * 0.60);
    final fade = (1 - t).clamp(0.0, 1.0);

    // 1. Warm flash behind the jar: brightest at the start.
    final flashAlpha = (1 - t).clamp(0.0, 1.0) * 0.45;
    canvas.drawCircle(
      center,
      size.width * (0.45 + 0.45 * t),
      Paint()
        ..shader = RadialGradient(
          colors: [
            sheenColor.withValues(alpha: flashAlpha),
            rippleColor.withValues(alpha: flashAlpha * 0.45),
            rippleColor.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(
          Rect.fromCircle(center: center, radius: size.width * 0.9),
        ),
    );

    // 2. Two expanding water rings.
    for (final ring in [
      (t, 3.0, 0.55),
      (t * 0.68, 2.0, 0.30),
    ]) {
      final (progress, width, alpha) = ring;
      if (progress <= 0 || progress >= 1) continue;
      canvas.drawCircle(
        center,
        size.width * (0.30 + 0.75 * progress),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (width * (1 - progress) + 0.6)
          ..color = rippleColor.withValues(alpha: alpha * (1 - progress)),
      );
    }

    // 3. Embers rising out of the mouth of the jar, like warm light lifting.
    final rng = math.Random(seed * 7919 + 13);
    final mouth = Offset(size.width / 2, size.height * 0.22);
    for (var i = 0; i < 9; i++) {
      final delay = rng.nextDouble() * 0.35;
      final local = ((t - delay) / (1 - delay)).clamp(0.0, 1.0);
      if (local <= 0 || local >= 1) continue;
      final spread = (rng.nextDouble() - 0.5) * size.width * 0.55;
      final rise = 26 + rng.nextDouble() * 40;
      final position = Offset(
        mouth.dx + spread * (0.4 + local),
        mouth.dy - rise * local,
      );
      final radius = (1.6 + rng.nextDouble() * 1.8) * (1 - local * 0.6);
      canvas.drawCircle(
        position,
        radius,
        Paint()
          ..color = Color.lerp(
            sheenColor,
            Colors.white,
            0.35,
          )!.withValues(alpha: 0.75 * (1 - local)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SettlePainter old) =>
      old.t != t ||
      old.seed != seed ||
      old.rippleColor != rippleColor ||
      old.sheenColor != sheenColor;
}
