import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/prayer_completion_store.dart';

import '../core/theme/app_theme.dart' show MizanColors;
import '../core/theme/theme_extensions.dart';

/// The shape of a day, told as seven small glyphs from first light to night.
///
/// A percentage bar answers "how much". This answers "how did the day go" —
/// dawn, morning, noon, afternoon, sunset, evening, night — and fills each
/// point as that moment is prayed. It is deliberately not a score: an empty
/// glyph is simply a moment that has not arrived or passed quietly.
class DayArcStrip extends ConsumerWidget {
  const DayArcStrip({super.key, this.compact = true});

  final bool compact;
  static const _moments = <_Moment>[
    _Moment('Fajr', Icons.nightlight_round, 'Dawn'),
    _Moment('Duha', Icons.wb_twilight, 'Morning'),
    _Moment('Dhuhr', Icons.wb_sunny_rounded, 'Noon'),
    _Moment('Asr', Icons.light_mode_rounded, 'Afternoon'),
    _Moment('Maghrib', Icons.wb_twilight_rounded, 'Sunset'),
    _Moment('Isha', Icons.nightlight_outlined, 'Evening'),
    _Moment('Tahajjud', Icons.dark_mode_outlined, 'Night'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    // Live: ticking a prayer in the tracker repaints this strip immediately.
    final done = ref.watch(prayerCompletionProvider).completed;
    return Semantics(
      label: 'Daily prayer rhythm, ${done.length} of ${_moments.length} marked',
      excludeSemantics: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final moment in _moments)
            _MomentGlyph(
              moment: moment,
              done: done.contains(moment.name),
              compact: compact,
              colors: colors,
            ),
        ],
      ),
    );
  }
}

class _Moment {
  const _Moment(this.name, this.icon, this.hint);
  final String name;
  final IconData icon;
  final String hint;
}

class _MomentGlyph extends StatelessWidget {
  const _MomentGlyph({
    required this.moment,
    required this.done,
    required this.compact,
    required this.colors,
  });

  final _Moment moment;
  final bool done;
  final bool compact;
  final MizanColors colors;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 22.0 : 28.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: done ? colors.accentSoft : Colors.transparent,
            shape: BoxShape.circle,
            border: Border.all(
              color: done ? colors.accent : colors.borderSubtle,
              width: done ? 1.2 : 1,
            ),
          ),
          child: Icon(
            moment.icon,
            size: compact ? 12 : 14,
            color: done ? colors.accent : colors.iconSecondary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          moment.hint,
          maxLines: 1,
          style: TextStyle(
            fontSize: 8.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.1,
            color: done ? colors.textSecondary : colors.textMuted,
          ),
        ),
      ],
    );
  }
}
