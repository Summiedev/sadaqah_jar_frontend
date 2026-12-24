import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/act_store.dart';
import '../core/animations.dart';
import '../core/haptics.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/mizan_text_scale.dart';
import '../core/theme/theme_extensions.dart';
import 'package:sadaqah_jar/core/theme/mizan_fonts.dart';

class StreakProgressRectangular extends ConsumerWidget {
  const StreakProgressRectangular({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(actStoreProvider);
    final colors = context.colors;
    final streak = store.currentStreak ?? 0;
    final progress = store.progress.clamp(0.0, 1.0).toDouble();
    final totalStars = store.totalStars;
    final remaining = store.remainingActs;

    return Semantics(
      label:
          streak > 0
              ? '$streak day streak'
              : '${(progress * 100).round()} percent goal progress',
      child: _WidgetPreviewCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  streak > 0 ? '$streak' : '${(progress * 100).round()}%',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontFamily: MizanFonts.serif,
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    streak > 0 ? 'day streak' : 'monthly progress',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                _WidgetChip('Week', colors: colors),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: colors.borderSubtle),
              ),
              child:
                  streak > 0
                      ? _WeekDots(streak: streak)
                      : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 8,
                              backgroundColor: colors.border,
                              valueColor: AlwaysStoppedAnimation(colors.accent),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '$totalStars of ${totalStars + remaining} acts',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.accent,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeekDots extends StatefulWidget {
  const _WeekDots({required this.streak});

  final int streak;

  @override
  State<_WeekDots> createState() => _WeekDotsState();
}

class _WeekDotsState extends State<_WeekDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  late int _lastStreak = widget.streak;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && MizanMotion.enabled(context)) _pulse.repeat();
    });
  }

  @override
  void didUpdateWidget(covariant _WeekDots oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.streak > _lastStreak) {
      _lastStreak = widget.streak;
      if (kStreakMilestones.contains(widget.streak) && mounted) {
        MizanHaptics.streakMilestone();
      }
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final days = const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    final completed = min(widget.streak, days.length);
    // The most recent completed day is "today" for the streak strip.
    final todayIndex = completed == 0 ? -1 : completed - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'This week',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            Text(
              '$completed/${days.length}',
              style: TextStyle(
                color: colors.accent,
                fontSize: 11.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        AnimatedBuilder(
          animation: _pulse,
          builder: (context, _) {
            final breathe = 0.5 + 0.5 * sin(_pulse.value * 2 * pi);
            return Row(
              children: [
                for (var i = 0; i < days.length; i++)
                  Expanded(
                    child: _WeekCell(
                      label: days[i],
                      done: i < completed,
                      isFirst: i == 0,
                      isToday: i == todayIndex,
                      pulse: breathe,
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _WeekCell extends StatelessWidget {
  const _WeekCell({
    required this.label,
    required this.done,
    required this.isFirst,
    this.isToday = false,
    this.pulse = 0,
  });

  final String label;
  final bool done;
  final bool isFirst;
  final bool isToday;
  final double pulse;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final highlight = isToday ? 0.35 + 0.35 * pulse : 0.0;
    final stateLabel = done
        ? '$label, completed'
        : isToday
        ? '$label, today, not yet complete'
        : '$label, not completed';
    return Semantics(
      container: true,
      label: stateLabel,
      excludeSemantics: true,
      child: Container(
        margin: EdgeInsets.only(left: isFirst ? 0 : 5),
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 7),
        decoration: BoxDecoration(
          color: done ? colors.accentSoft : colors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color:
                isToday
                    ? colors.accent.withValues(alpha: 0.55 + 0.45 * pulse)
                    : (done ? colors.accent : colors.borderSubtle),
            width: isToday ? 1.6 : 1,
          ),
          boxShadow:
              isToday && MizanMotion.enabled(context)
                  ? [
                    BoxShadow(
                      color: colors.accent.withValues(alpha: 0.22 * highlight),
                      blurRadius: 10,
                      spreadRadius: 1,
                    ),
                  ]
                  : null,
        ),
        // A single short label in a fixed-height cell: cap scaling here so
        // "Wed" never grows into the next cell.
        child: MizanTextScale.dense(
          context: context,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                done ? Icons.check_rounded : Icons.remove_rounded,
                color: done ? colors.primary : colors.iconSecondary,
                size: 14,
              ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    color: done ? colors.primary : colors.textSecondary,
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Streak milestones worth celebrating (days).
const List<int> kStreakMilestones = [7, 30, 100];

class StreakProgressCircular extends ConsumerWidget {
  const StreakProgressCircular({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(actStoreProvider);
    final colors = context.colors;
    final streak = store.currentStreak ?? 0;
    final progress = store.progress;
    // 30 days fills the ring; milestones mark the points worth celebrating.
    final target =
        kStreakMilestones.firstWhere((m) => streak < m, orElse: () => 100);
    final ratio = streak > 0 ? min(streak / target, 1.0) : progress;
    final milestoneHit = kStreakMilestones.contains(streak);

    return _MomentumRing(
      ratio: ratio,
      streak: streak,
      milestoneHit: milestoneHit,
      onSurface: colors.textPrimary,
      accent: colors.accent,
      child: Center(
        child: AnimatedNumber(
          value: streak > 0 ? streak : (progress * 100).round(),
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 22,
            fontWeight: FontWeight.w800,
            fontFamily: MizanFonts.serif,
          ),
        ),
      ),
    );
  }
}

/// The ring grows toward the next milestone, drops a faint "smoke" arc behind
/// the leading edge, pulses the day you are on, and finishes with a bronze
/// shimmer + haptic when a milestone lands.
class _MomentumRing extends StatefulWidget {
  const _MomentumRing({
    required this.ratio,
    required this.streak,
    required this.milestoneHit,
    required this.onSurface,
    required this.accent,
    required this.child,
  });

  final double ratio;
  final int streak;
  final bool milestoneHit;
  final Color onSurface;
  final Color accent;
  final Widget child;

  @override
  State<_MomentumRing> createState() => _MomentumRingState();
}

class _MomentumRingState extends State<_MomentumRing>
    with TickerProviderStateMixin {
  late final AnimationController _grow = AnimationController(
    vsync: this,
    duration: MizanMotion.slow * 2,
  );
  late Animation<double> _ratio = AlwaysStoppedAnimation(widget.ratio);
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  late final AnimationController _shimmer = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  late double _shown = 0;

  @override
  void initState() {
    super.initState();
    _shown = widget.ratio;
    _ratio = Tween<double>(
      begin: 0,
      end: widget.ratio,
    ).animate(CurvedAnimation(parent: _grow, curve: MizanMotion.soft));
    _grow.forward();
    if (widget.milestoneHit) _celebrate();
  }

  @override
  void didUpdateWidget(covariant _MomentumRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ratio != widget.ratio) {
      _ratio = Tween<double>(
        begin: _shown,
        end: widget.ratio,
      ).animate(CurvedAnimation(parent: _grow, curve: MizanMotion.soft));
      _grow.forward(from: 0);
      _shown = widget.ratio;
    }
    if (widget.milestoneHit && !oldWidget.milestoneHit) _celebrate();
  }

  void _celebrate() {
    if (!MizanMotion.enabled(context)) return;
    _shimmer.forward(from: 0);
    MizanHaptics.streakMilestone();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MizanMotion.enabled(context)) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _grow.dispose();
    _pulse.dispose();
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 120,
      height: 120,
      child: AnimatedBuilder(
        animation: Listenable.merge([_ratio, _pulse, _shimmer]),
        builder: (context, child) => CustomPaint(
          painter: _MomentumPainter(
            ratio: _ratio.value.clamp(0.0, 1.0),
            pulse: _pulse.value,
            shimmer: _shimmer.value,
            onSurface: widget.onSurface,
            accent: widget.accent,
          ),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

class _MomentumPainter extends CustomPainter {
  _MomentumPainter({
    required this.ratio,
    required this.pulse,
    required this.shimmer,
    required this.onSurface,
    required this.accent,
  });

  final double ratio;
  final double pulse;
  final double shimmer;
  final Color onSurface;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    const strokeWidth = 6.0;
    final arcRect = Rect.fromCircle(
      center: center,
      radius: radius - strokeWidth / 2,
    );
    const start = -pi / 2;

    final track =
        Paint()
          ..color = onSurface.withValues(alpha: 0.12)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius - strokeWidth / 2, track);

    if (ratio <= 0) return;
    final sweep = 2 * pi * ratio;

    // Smoke: a wider, fainter arc trailing the leading edge.
    final smoke =
        Paint()
          ..color = accent.withValues(alpha: 0.16)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * 2.1
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawArc(arcRect, start, sweep, false, smoke);

    final arc =
        Paint()
          ..shader =
              SweepGradient(
                startAngle: start,
                endAngle: start + 2 * pi,
                colors: [
                  accent.withValues(alpha: 0.55),
                  accent,
                  accent.withValues(alpha: 0.55),
                ],
                stops: const [0.0, 0.55, 1.0],
              ).createShader(arcRect)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round;
    canvas.drawArc(arcRect, start, sweep, false, arc);

    // Milestone shimmer: one soft bronze pass over the completed arc.
    if (shimmer > 0 && shimmer < 1) {
      final glow =
          Paint()
            ..color = accent.withValues(alpha: 0.5 * sin(shimmer * pi))
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeWidth * (1.6 + shimmer)
            ..strokeCap = StrokeCap.round
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
      canvas.drawArc(arcRect, start, sweep, false, glow);
    }

    // Today's dot: a small pulsing bead at the leading edge.
    final angle = start + sweep;
    final dotCenter =
        center +
        Offset(cos(angle) * (radius - strokeWidth / 2),
            sin(angle) * (radius - strokeWidth / 2));
    final breathe = 0.5 + 0.5 * sin(pulse * 2 * pi);
    canvas.drawCircle(
      dotCenter,
      5.5 + breathe * 2.5,
      Paint()
        ..color = accent.withValues(alpha: 0.12 + 0.12 * breathe)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(dotCenter, 3.2, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(covariant _MomentumPainter old) =>
      old.ratio != ratio ||
      old.pulse != pulse ||
      old.shimmer != shimmer ||
      old.onSurface != onSurface ||
      old.accent != accent;
}

class StreakProgressInline extends ConsumerWidget {
  const StreakProgressInline({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(actStoreProvider);
    final colors = context.colors;
    final streak = store.currentStreak ?? 0;
    final label =
        streak > 0 ? '$streak day streak' : '${store.totalStars} this month';

    return Semantics(
      label: label,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            streak > 0
                ? Icons.local_fire_department_rounded
                : Icons.track_changes_rounded,
            size: 14,
            color: colors.iconSecondary,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              _inlineText(label),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                fontFamily: MizanFonts.serif,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _inlineText(String text) {
    if (text.length <= 30) return text;
    final words = text.split(' ');
    final buffer = StringBuffer();
    for (final word in words) {
      if ((buffer.length + word.length + 1) > 30) break;
      if (buffer.isNotEmpty) buffer.write(' ');
      buffer.write(word);
    }
    final result = buffer.toString().trim();
    if (result.length < text.length) return '$result...';
    return result;
  }
}

class _WidgetPreviewCard extends StatelessWidget {
  const _WidgetPreviewCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      constraints: const BoxConstraints(minHeight: 132),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: colors.scrim.withValues(alpha: 0.16),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _WidgetChip extends StatelessWidget {
  const _WidgetChip(this.text, {required this.colors});

  final String text;
  final MizanColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: colors.accent.withValues(alpha: 0.45)),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: colors.accent,
          fontSize: 11,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}
