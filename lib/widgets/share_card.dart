import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/act_store.dart';
import '../core/haptics.dart';
import '../core/theme/theme_extensions.dart';
import 'arabesque_motif.dart';
import 'package:sadaqah_jar/core/theme/mizan_fonts.dart';

/// Quiet, screenshot-ready summary of what someone gave today.
///
/// Kept intentionally dependency-free: the card renders as a normal widget, so
/// it can be screenshotted from the sheet, and the caption can be copied to the
/// clipboard for any messenger. (A true image-share needs `share_plus`; this is
/// the zero-dependency version of the same idea.)
@immutable
class ShareCardData {
  const ShareCardData({
    required this.today,
    required this.streak,
    this.goalTitle,
    this.isGoalComplete = false,
  });

  factory ShareCardData.fromStore(ActStore store, {String? goalTitle}) {
    return ShareCardData(
      today: store.today,
      streak: store.currentStreak ?? 0,
      goalTitle: goalTitle,
      isGoalComplete: store.progress >= 1.0 && store.totalStars > 0,
    );
  }

  final int today;
  final int streak;
  final String? goalTitle;
  final bool isGoalComplete;

  String get headline => today == 1 ? 'I gave today' : 'I gave $today times today';

  String get caption {
    final parts = <String>['$today ${today == 1 ? 'act' : 'acts'} today'];
    if (streak > 1) parts.add('$streak-day streak');
    final goal = goalTitle;
    if (goal != null && goal.isNotEmpty) parts.add('for "$goal"');
    return '${parts.join(' · ')} — Mizan';
  }
}

/// Opens the share sheet for [data]. Returns true when the caption was copied.
Future<bool> showShareCard(BuildContext context, ShareCardData data) async {
  final colors = context.colors;
  final copied = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: colors.surface,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) => _ShareCardSheet(data: data),
  );
  return copied ?? false;
}

class _ShareCardSheet extends StatelessWidget {
  const _ShareCardSheet({required this.data});

  final ShareCardData data;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Share today',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: MizanFonts.serif,
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'A quiet record of what you gave. Screenshot it or copy the note.',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
            ),
            const SizedBox(height: 18),
            ShareDuaCard(data: data),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: data.caption),
                      );
                      await MizanHaptics.tap();
                      if (context.mounted) Navigator.of(context).pop(true);
                    },
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copy note'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Done'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The card itself — bronze paper, one continuous arabesque line, no photos.
class ShareDuaCard extends StatelessWidget {
  const ShareDuaCard({required this.data, super.key});

  final ShareCardData data;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final paper = dark ? colors.surfaceElevated : colors.background;
    final ink = colors.textPrimary;

    return AspectRatio(
      aspectRatio: 4 / 5,
      child: Container(
        decoration: BoxDecoration(
          color: paper,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: colors.accent.withValues(alpha: 0.35)),
          boxShadow: dark
              ? null
              : [
                BoxShadow(
                  color: colors.scrim.withValues(alpha: 0.14),
                  blurRadius: 22,
                  offset: const Offset(0, 10),
                ),
              ],
        ),
        child: Stack(
          children: [
            // Hydro-style watermark in the corner.
            Positioned(
              right: -34,
              top: -34,
              child: ArabesqueMotif(
                size: 170,
                color: colors.accent.withValues(alpha: 0.22),
                animate: false,
                strokeWidth: 1.1,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: colors.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'MIZAN',
                        style: TextStyle(
                          color: colors.accent,
                          fontSize: 10.5,
                          letterSpacing: 2.4,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    data.headline,
                    style: TextStyle(
                      color: ink,
                      fontFamily: MizanFonts.serif,
                      fontSize: 30,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    data.isGoalComplete
                        ? 'Intention fulfilled.'
                        : (data.goalTitle ?? 'A small act, quietly given.'),
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.accentSoft,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.local_fire_department_rounded,
                          size: 14,
                          color: colors.accent,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${data.streak} day streak',
                          style: TextStyle(
                            color: colors.accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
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
