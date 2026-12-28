import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/prayer_completion_store.dart';
import '../core/theme/app_theme.dart' show MizanColors;
import '../core/theme/theme_extensions.dart';

/// The shape of a day told through the five obligatory prayers.
///
/// A percentage bar answers "how much". This answers "which salah have I
/// prayed today" — Fajr, Dhuhr, Asr, Maghrib, Isha. Only the five fard prayers
/// appear here, and a point fills only when the person marks that prayer in
/// the tracker. Voluntary prayers have their own home and never tick these.
class DayArcStrip extends ConsumerWidget {
  const DayArcStrip({super.key, this.compact = true});

  final bool compact;
  static const _moments = <_Moment>[
    _Moment('Fajr', Icons.nightlight_round, 'Fajr'),
    _Moment('Dhuhr', Icons.wb_sunny_rounded, 'Dhuhr'),
    _Moment('Asr', Icons.light_mode_rounded, 'Asr'),
    _Moment('Maghrib', Icons.wb_twilight_rounded, 'Maghrib'),
    _Moment('Isha', Icons.nightlight_outlined, 'Isha'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    // Live: ticking a prayer in the tracker repaints this strip immediately.
    final done = ref.watch(prayerCompletionProvider).completed;
    final marked = _moments.where((m) => done.contains(m.name)).length;
    return Semantics(
      label: 'Today\'s five prayers, $marked of 5 marked',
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
    final size = compact ? 24.0 : 30.0;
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
            done ? Icons.check_rounded : moment.icon,
            size: compact ? 13 : 15,
            color: done ? colors.accent : colors.iconSecondary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          moment.hint,
          maxLines: 1,
          style: TextStyle(
            fontSize: 9,
            fontWeight: done ? FontWeight.w800 : FontWeight.w600,
            letterSpacing: 0.1,
            color: done ? colors.primary : colors.textMuted,
          ),
        ),
      ],
    );
  }
}
