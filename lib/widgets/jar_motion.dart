import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// A quiet pop on top of the existing water level.
///
/// The jar keeps its own smooth fill animation; this sits beside it and only
/// contributes a tiny bounce when a new act lands, so the water reads as
/// "filled and settling" rather than "jumping".
class JarWaterBounce extends StatelessWidget {
  const JarWaterBounce({
    required this.trigger,
    required this.child,
    this.strength = 0.018,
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
      duration: const Duration(milliseconds: 720),
      curve: Curves.easeOutCubic,
      key: ValueKey<int>(trigger),
      builder: (context, t, child) {
        if (t >= 1 || t == 0) return child!;
        // Two quick decaying overshoots then a gentle settle.
        final wobble =
            math.sin(t * math.pi * 2.4) * (1 - t) * 0.9 + math.sin(t * math.pi) * 0.25;
        return Transform.translate(
          offset: Offset(0, -wobble * strength * 40),
          child: Transform.scale(
            scaleY: 1 + wobble * strength,
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// Replays [trigger]'s animation each time the value changes. Drop it inside
/// the widget whose state you want to signal (a jar, a ring, a counter).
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
    duration: const Duration(milliseconds: 900),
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
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        widget.child,
        IgnorePointer(
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              if (_c.value == 0 || _c.value >= 1) return const SizedBox.shrink();
              return CustomPaint(
                size: Size.infinite,
                painter: _SettlePainter(
                  t: Curves.easeOutCubic.transform(_c.value),
                  rippleColor:
                      widget.rippleColor ??
                      Theme.of(context).colorScheme.primary,
                  sheenColor:
                      widget.sheenColor ??
                      Theme.of(context).colorScheme.primary,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SettlePainter extends CustomPainter {
  _SettlePainter({
    required this.t,
    required this.rippleColor,
    required this.sheenColor,
  });

  final double t;
  final Color rippleColor;
  final Color sheenColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.62);
    final maxRadius = size.width * 0.75;
    final fade = (1 - t).clamp(0.0, 1.0);

    // Expanding ripple: "the water just moved".
    final ripple =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (2.4 * (1 - t) + 0.6).clamp(0.6, 3.0)
          ..color = rippleColor.withValues(alpha: 0.38 * fade);
    canvas.drawCircle(center, maxRadius * t, ripple);
    final ripple2 =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = rippleColor.withValues(alpha: 0.2 * fade * fade);
    canvas.drawCircle(center, maxRadius * t * 0.66, ripple2);

    // A thin glint sweeping across the body, then gone.
    final sheen =
        Paint()
          ..shader = LinearGradient(
            begin: Alignment(-1.4 + 2.8 * t, -0.6),
            end: Alignment(-0.9 + 2.8 * t, 0.6),
            colors: [
              sheenColor.withValues(alpha: 0),
              sheenColor.withValues(alpha: 0.22 * fade),
              Colors.white.withValues(alpha: 0.16 * fade),
              sheenColor.withValues(alpha: 0),
            ],
            stops: const [0.0, 0.4, 0.55, 1.0],
          ).createShader(Offset.zero & size);
    canvas.drawRect(
      Rect.fromCenter(
        center: Offset(size.width / 2, size.height * 0.55),
        width: size.width * 0.9,
        height: size.height * 0.85,
      ),
      sheen,
    );
  }

  @override
  bool shouldRepaint(covariant _SettlePainter old) =>
      old.t != t ||
      old.rippleColor != rippleColor ||
      old.sheenColor != sheenColor;
}

/// Interpolates a value only when a change was "earned" (a new act), letting
/// widgets compare old and new progress cheaply.
double lerpProgress(double a, double b, double t) =>
    lerpDouble(a, b, t) ?? b;
