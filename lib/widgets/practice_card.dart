import 'package:flutter/material.dart';

import '../core/haptics.dart';
import '../core/theme/design_tokens.dart';
import '../core/theme/theme_extensions.dart';
import '../services/backend_api.dart';

/// Today's practice, told as a quiet record instead of a competition.
///
/// Replaces the rank/badge style of feedback ("top 10 globally") with things a
/// person can actually act on: how many verses I recited, how many reflections
/// I wrote, how many adhkar I finished, how many prayers I prayed. There is no
/// leaderboard and no score to chase — only a mirror.
class PracticeCard extends StatefulWidget {
  const PracticeCard({super.key, this.onOpenJourney});

  final VoidCallback? onOpenJourney;

  @override
  State<PracticeCard> createState() => _PracticeCardState();
}

class _PracticeCardState extends State<PracticeCard> {
  _PracticeToday? _today;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      // One call powers the whole card: the history feed already carries one
      // row per reflection, verse reading, adhkar update, prayer and act.
      final page = await BackendApi.instance.getJourneyHistory(limit: 120);
      final today = DateTime.now();
      bool isToday(String iso) {
        final stamp = DateTime.tryParse(iso)?.toLocal();
        return stamp != null &&
            stamp.year == today.year &&
            stamp.month == today.month &&
            stamp.day == today.day;
      }

      final counts = <String, int>{};
      for (final item in page.items) {
        if (!isToday(item.occurredAt)) continue;
        counts[item.kind] = (counts[item.kind] ?? 0) + 1;
      }
      if (!mounted) return;
      setState(() {
        _today = _PracticeToday(
          verses: counts['quran'] ?? 0,
          reflections: counts['reflection'] ?? 0,
          adhkar: counts['adhkar'] ?? 0,
          prayers: counts['prayer'] ?? 0,
          acts: counts['activity'] ?? 0,
          sadaqah: counts['sadaqah'] ?? 0,
        );
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final data = _today;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(MizanRadii.card),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_outlined, size: 14, color: colors.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'YOUR PRACTICE TODAY',
                  style: TextStyle(
                    color: colors.accent,
                    fontSize: 10,
                    letterSpacing: 1.1,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (widget.onOpenJourney != null)
                TextButton(
                  onPressed: () {
                    MizanHaptics.tap();
                    widget.onOpenJourney!.call();
                  },
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    foregroundColor: colors.textSecondary,
                  ),
                  child: const Text('Journey', style: TextStyle(fontSize: 11.5)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading)
            _PracticeSkeletonRow(color: colors.borderSubtle)
          else if (_failed)
            Text(
              'Your practice is resting. Pull to refresh later.',
              style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
            )
          else
            Row(
              children: [
                _PracticeStat(
                  icon: Icons.menu_book_rounded,
                  value: data!.verses,
                  label: 'verses',
                  hint: 'recited today',
                ),
                _PracticeStat(
                  icon: Icons.edit_note_rounded,
                  value: data.reflections,
                  label: 'notes',
                  hint: 'written today',
                ),
                _PracticeStat(
                  icon: Icons.radio_button_checked_rounded,
                  value: data.prayers,
                  label: 'salah',
                  hint: 'prayed today',
                ),
                _PracticeStat(
                  icon: Icons.spa_rounded,
                  value: data.adhkar,
                  label: 'adhkar',
                  hint: 'remembered',
                ),
              ],
            ),
          if (!_loading && !_failed && data != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                _sentence(data),
                style: TextStyle(
                  color: colors.onPrimaryContainer,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _sentence(_PracticeToday t) {
    if (t.isEmpty) return 'Nothing recorded yet today. One small act is enough.';
    final parts = <String>[];
    if (t.verses > 0) {
      parts.add(t.verses == 1 ? 'a verse' : '${t.verses} verses');
    }
    if (t.reflections > 0) parts.add('${t.reflections} reflection${t.reflections == 1 ? '' : 's'}');
    if (t.acts > 0) parts.add('${t.acts} act${t.acts == 1 ? '' : 's'} of sadaqah');
    if (parts.isEmpty && t.adhkar > 0) return 'You remembered Allah today. Keep going.';
    if (parts.isEmpty) return 'You showed up today. That counts.';
    return 'Today you read ${_join(parts)}.';
  }

  String _join(List<String> parts) {
    if (parts.length == 1) return parts.first;
    if (parts.length == 2) return '${parts[0]} and ${parts[1]}';
    return '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
  }
}

class _PracticeToday {
  const _PracticeToday({
    required this.verses,
    required this.reflections,
    required this.adhkar,
    required this.prayers,
    required this.acts,
    required this.sadaqah,
  });

  final int verses;
  final int reflections;
  final int adhkar;
  final int prayers;
  final int acts;
  final int sadaqah;

  bool get isEmpty =>
      verses == 0 && reflections == 0 && adhkar == 0 && prayers == 0 && acts == 0 && sadaqah == 0;
}

class _PracticeStat extends StatelessWidget {
  const _PracticeStat({
    required this.icon,
    required this.value,
    required this.label,
    required this.hint,
  });

  final IconData icon;
  final int value;
  final String label;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final empty = value == 0;
    return Expanded(
      child: Semantics(
        label: '$value $hint',
        excludeSemantics: true,
        child: Column(
          children: [
            Icon(
              icon,
              size: 17,
              color: empty ? colors.iconSecondary : colors.primary,
            ),
            const SizedBox(height: 5),
            Text(
              '$value',
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'MizanSerif',
                fontSize: 19,
                height: 1.05,
                fontWeight: FontWeight.w700,
                color: empty ? colors.textMuted : colors.textPrimary,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PracticeSkeletonRow extends StatelessWidget {
  const _PracticeSkeletonRow({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(
        4,
        (i) => Expanded(
          child: Column(
            children: [
              Container(
                width: 34,
                height: 14,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: 26,
                height: 8,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
