import 'package:flutter/material.dart';

import '../core/haptics.dart';
import '../core/theme/theme_extensions.dart';

/// Adhkar as a string of beads, not a counter.
///
/// Tapping presses the next bead down and the completed stretch turns bronze,
/// so progress is something you feel and see rather than a number you read.
/// The numeral stays available to assistive tech and as a quiet caption.
class AdhkarBeads extends StatelessWidget {
  const AdhkarBeads({
    required this.count,
    required this.onTap,
    this.beads = 33,
    this.color,
    super.key,
  });

  /// How many times the dhikr has been said.
  final int count;

  final VoidCallback onTap;

  /// Length of the string. Counts above this keep cycling the string.
  final int beads;

  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final accent = color ?? colors.primary;
    final filled = count == 0 ? 0 : (count % beads == 0 ? beads : count % beads);
    final laps = count ~/ beads;

    return Semantics(
      button: true,
      label: 'Adhkar counter, $count of $beads',
      excludeSemantics: true,
      child: InkWell(
        onTap: () {
          MizanHaptics.adhkarBead();
          onTap();
        },
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Two rows of beads keeps the string readable on a phone while
              // still reading as one continuous loop.
              SizedBox(
                width: 132,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (var i = 0; i < beads; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOut,
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < filled
                              ? accent
                              : colors.surfaceContainerHigh,
                          border: Border.all(
                            color: i < filled
                                ? accent
                                : colors.borderSubtle,
                            width: 0.8,
                          ),
                          boxShadow:
                              i == filled - 1
                                  ? [
                                    BoxShadow(
                                      color: accent.withValues(alpha: 0.55),
                                      blurRadius: 6,
                                      spreadRadius: 0.5,
                                    ),
                                  ]
                                  : null,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 5),
              Text(
                laps > 0 ? '$count · lap $laps' : '$count/$beads',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  color: filled == 0 ? colors.textMuted : accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
