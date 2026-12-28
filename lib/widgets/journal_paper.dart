import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/theme_extensions.dart';
import 'arabesque_motif.dart';

/// A sheet of warm paper with faint ruled lines and a small pressed-flower
/// corner motif.
///
/// Built for reflections: the journal is where people write something personal,
/// so it should look like paper you would keep, not like a list row. The rules
/// sit behind the text at very low contrast so they read as texture, not as a
/// form to fill in.
class JournalPaper extends StatelessWidget {
  const JournalPaper({
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(18, 16, 18, 18),
    this.showCorner = true,
    this.showRules = true,
    this.elevated = false,
    this.radius = 18,
    this.selected = false,
    super.key,
  });

  final Widget child;
  final EdgeInsets padding;
  final bool showCorner;
  final bool showRules;
  final bool elevated;
  final double radius;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final paper =
        selected
            ? colors.primaryContainer
            : (dark ? colors.surfaceElevated : colors.surface);
    final paperTop =
        selected
            ? colors.primaryContainer
            : (dark ? colors.surfaceContainer : const Color(0xFFFFFBF5));

    return Container(
      decoration: BoxDecoration(
        color: paper,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [paperTop, paper],
        ),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color:
              selected
                  ? colors.primary
                  : colors.borderSubtle.withValues(alpha: dark ? 0.9 : 0.85),
        ),
        boxShadow:
            elevated && !dark
                ? [
                  BoxShadow(
                    color: colors.scrim.withValues(alpha: 0.08),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ]
                : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(
        painter:
            showRules
                ? _RuledPaperPainter(
                  lineColor: colors.borderSubtle.withValues(
                    alpha: dark ? 0.35 : 0.5,
                  ),
                  marginColor: colors.accent.withValues(
                    alpha: dark ? 0.18 : 0.22,
                  ),
                )
                : null,
        child: Stack(
          children: [
            if (showCorner)
              Positioned(
                right: -18,
                bottom: -18,
                child: ArabesqueMotif(
                  size: 76,
                  color: colors.accent.withValues(alpha: dark ? 0.20 : 0.16),
                  animate: false,
                  strokeWidth: 1,
                ),
              ),
            Padding(padding: padding, child: child),
          ],
        ),
      ),
    );
  }
}

class _RuledPaperPainter extends CustomPainter {
  _RuledPaperPainter({required this.lineColor, required this.marginColor});

  final Color lineColor;
  final Color marginColor;

  @override
  void paint(Canvas canvas, Size size) {
    final pen =
        Paint()
          ..color = lineColor
          ..strokeWidth = 1;

    const spacing = 26.0;
    // Start below the title area so rules do not fight the heading.
    for (var y = spacing; y < size.height; y += spacing) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), pen);
    }

    // The faint margin rule of a notebook, drawn as a soft vertical wash.
    final wash =
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [marginColor, marginColor.withValues(alpha: 0)],
          ).createShader(
            Rect.fromLTWH(0, 0, math.min(46, size.width * 0.18), size.height),
          );
    canvas.drawRect(
      Rect.fromLTWH(0, 0, math.min(46, size.width * 0.18), size.height),
      wash,
    );
  }

  @override
  bool shouldRepaint(covariant _RuledPaperPainter old) =>
      old.lineColor != lineColor || old.marginColor != marginColor;
}
