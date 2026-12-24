import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A single continuous bronze ribbon that folds and unfolds into a star
/// polygon — the geometric motif behind most Islamic tile work.
///
/// Used as the quiet "character" of empty states: hand-drawn feel, no icon,
/// no illustration to ship, and it scales from a small list to a full screen.
class ArabesqueMotif extends StatefulWidget {
  const ArabesqueMotif({
    super.key,
    this.size = 120,
    this.color,
    this.points = 8,
    this.animate = true,
    this.strokeWidth = 1.4,
  });

  final double size;
  final Color? color;
  final int points;
  final bool animate;
  final double strokeWidth;

  @override
  State<ArabesqueMotif> createState() => _ArabesqueMotifState();
}

class _ArabesqueMotifState extends State<ArabesqueMotif>
    with SingleTickerProviderStateMixin {
  late final AnimationController _draw = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _draw.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.of(context).disableAnimations ||
        MediaQuery.of(context).accessibleNavigation;
    if (reduce) {
      _draw.value = 1;
    } else if (widget.animate && _draw.value == 0) {
      _draw.forward();
    }
  }

  @override
  void dispose() {
    _draw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color =
        widget.color ?? Theme.of(context).colorScheme.primary;
    return ExcludeSemantics(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _draw,
          builder: (context, _) => CustomPaint(
            painter: _ArabesquePainter(
              progress: widget.animate ? _draw.value : 1,
              color: color,
              points: widget.points,
              strokeWidth: widget.strokeWidth,
            ),
          ),
        ),
      ),
    );
  }
}

class _ArabesquePainter extends CustomPainter {
  _ArabesquePainter({
    required this.progress,
    required this.color,
    required this.points,
    required this.strokeWidth,
  });

  final double progress;
  final Color color;
  final int points;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width * 0.46;
    final n = points;
    final step = 2 * math.pi / n;
    final inner = radius * 0.42;
    final outer = radius;

    Offset vertex(int i) {
      final angle = -math.pi / 2 + i * step;
      return center +
          Offset(math.cos(angle) * outer, math.sin(angle) * outer);
    }

    Offset innerVertex(int i) {
      final angle = -math.pi / 2 + i * step + step / 2;
      return center +
          Offset(math.cos(angle) * inner, math.sin(angle) * inner);
    }

    // The ribbon: outer point -> inner dip -> next outer point, closed with
    // a slight curve so it reads as one continuous fold rather than a polygon.
    final ribbon = Path()..moveTo(vertex(0).dx, vertex(0).dy);
    for (var i = 0; i < n; i++) {
      final dip = innerVertex(i);
      final next = vertex((i + 1) % n);
      ribbon.quadraticBezierTo(dip.dx, dip.dy, next.dx, next.dy);
    }
    ribbon.close();

    // Interlaced star: connect points two apart around the ring.
    final stars = Path()..moveTo(vertex(0).dx, vertex(0).dy);
    var k = 0;
    for (var i = 0; i < n; i++) {
      k = (k + 2) % n;
      final p = vertex(k);
      stars.lineTo(p.dx, p.dy);
    }
    stars.close();

    final ribbonPaint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeJoin = StrokeJoin.round
          ..color = color.withValues(alpha: 0.55);

    final starPaint =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * 0.8
          ..color = color.withValues(alpha: 0.3);

    final dot =
        Paint()..color = color.withValues(alpha: 0.45);

    for (final (path, paint) in [(ribbon, ribbonPaint), (stars, starPaint)]) {
      if (progress >= 1) {
        canvas.drawPath(path, paint);
        continue;
      }
      for (final metric in path.computeMetrics()) {
        final visible = metric.length * progress;
        canvas.drawPath(metric.extractPath(0, visible), paint);
      }
    }

    // A single centre seed.
    if (progress > 0.75) {
      canvas.drawCircle(center, radius * 0.035, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _ArabesquePainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.points != points ||
      old.strokeWidth != strokeWidth;
}
