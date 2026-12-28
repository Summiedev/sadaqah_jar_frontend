import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/prayer_countdown_service.dart';
import '../services/backend_api.dart';
import '../core/haptics.dart';
import '../core/formatting.dart';
import '../core/prayer_completion_store.dart';
import '../core/theme/design_tokens.dart';
import '../core/theme/theme_extensions.dart';
import 'package:sadaqah_jar/core/theme/mizan_fonts.dart';

class PrayerTrackerCard extends ConsumerStatefulWidget {
  const PrayerTrackerCard({super.key});

  @override
  ConsumerState<PrayerTrackerCard> createState() => _PrayerTrackerCardState();
}

class _PrayerTrackerCardState extends ConsumerState<PrayerTrackerCard> {
  List<PrayerTime> _times = kPrayerTimesFallback;

  static const _prayerOrder = PrayerCompletionStore.prayerOrder;

  @override
  void initState() {
    super.initState();
    _load();
    _loadTimes();
  }

  Future<void> _loadTimes() async {
    final times = await PrayerCountdownService.instance.getTimingsForDate(
      DateTime.now(),
    );
    if (!mounted) return;
    setState(() => _times = times);
  }

  Future<void> _load() async {
    final store = ref.read(prayerCompletionProvider);
    await store.load();
    final prefs = await SharedPreferences.getInstance();
    await _syncWithBackend(prefs, store.day);
  }

  Future<void> _syncWithBackend(
    SharedPreferences prefs,
    DateTime localDate,
  ) async {
    final pendingKey = 'prayer_completion_pending_${_dateKey(localDate)}';
    final pending =
        _readPending(prefs.getString(pendingKey)).entries
            .where(
              (entry) => PrayerCompletionStore.canonicalName(entry.key) != null,
            )
            .toList();
    try {
      for (final entry in pending) {
        final canonical = PrayerCompletionStore.canonicalName(entry.key)!;
        await BackendApi.instance.setPrayerCompletion(
          localDate: localDate,
          prayerName: canonical,
          completed: entry.value,
        );
        final remaining = _readPending(prefs.getString(pendingKey))
          ..removeWhere(
            (key, _) =>
                PrayerCompletionStore.canonicalName(key)?.toLowerCase() ==
                canonical.toLowerCase(),
          );
        await prefs.setString(pendingKey, jsonEncode(remaining));
      }

      final remote =
          PrayerCompletionStore.onlyObligatory(
            await BackendApi.instance.getPrayerCompletions(localDate),
          ).toSet();
      final local =
          PrayerCompletionStore.onlyObligatory(
            prefs.getStringList(prayerStorageKeyFor(localDate)) ??
                const <String>[],
          ).toSet();
      final merged = <String>{...remote, ...local};
      for (final name in local.difference(remote)) {
        await BackendApi.instance.setPrayerCompletion(
          localDate: localDate,
          prayerName: name,
          completed: true,
        );
      }
      if (!mounted) return;
      await ref.read(prayerCompletionProvider).replaceAll(merged);
    } catch (_) {
      // Keep the local checklist usable; pending changes sync on the next visit.
    }
  }

  Map<String, bool> _readPending(String? raw) {
    if (raw == null) return {};
    try {
      final value = jsonDecode(raw);
      if (value is! Map) return {};
      return value.map((key, item) => MapEntry(key.toString(), item == true));
    } catch (_) {
      return {};
    }
  }

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  Future<void> _saveCompletion(String name, bool completed) async {
    final canonical = PrayerCompletionStore.canonicalName(name);
    if (canonical == null) return;
    final prefs = await SharedPreferences.getInstance();
    final date = ref.read(prayerCompletionProvider).day;
    final pendingKey = 'prayer_completion_pending_${_dateKey(date)}';
    final pending = _readPending(prefs.getString(pendingKey));
    pending[canonical.toLowerCase()] = completed;
    await prefs.setString(pendingKey, jsonEncode(pending));
    try {
      await BackendApi.instance.setPrayerCompletion(
        localDate: date,
        prayerName: canonical,
        completed: completed,
      );
      pending.remove(canonical.toLowerCase());
      await prefs.setString(pendingKey, jsonEncode(pending));
    } catch (_) {
      // Retain the queued local change for the next successful sync.
    }
  }

  /// Determines if a prayer's time has arrived for today.
  ///
  /// A prayer is available to mark once the local time has reached the prayer
  /// time. This respects the Islamic daily cycle:
  /// - Fajr becomes available at dawn
  /// - Dhuhr at noon
  /// - Asr in the afternoon
  /// - Maghrib at sunset
  /// - Isha at night
  ///
  /// Fajr is special: it is available from the start of the Islamic day (which
  /// starts the previous evening at Maghrib), so Fajr is always available.
  bool _isAvailable(String prayerName, PrayerTime time, DateTime now) {
    if (PrayerCompletionStore.canonicalName(prayerName) == null) return false;
    final nowMinutes = now.hour * 60 + now.minute;
    final prayerMinutes = time.hour * 60 + time.minute;
    // A prayer can only be marked once its own time has entered. Fajr is not
    // available the night before; ticking it before dawn would record an act
    // that has not happened yet.
    return nowMinutes >= prayerMinutes;
  }

  Future<void> _toggle(String name) async {
    // Only allow toggling if the prayer time has arrived.
    final time = _times.firstWhere(
      (t) => t.name == name,
      orElse: () => kPrayerTimesFallback[_prayerOrder.indexOf(name)],
    );
    if (!_isAvailable(name, time, DateTime.now())) {
      MizanHaptics.blocked();
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              duration: const Duration(milliseconds: 1600),
              content: Text('$name is at ${_formatTime(time)}.'),
            ),
          );
      }
      return;
    }

    if (PrayerCompletionStore.canonicalName(name) == null) return;
    final store = ref.read(prayerCompletionProvider);
    final nowDone = await store.toggle(name);
    if (nowDone) MizanHaptics.prayerTick();
    if (!mounted) return;
    await _saveCompletion(name, nowDone);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final now = DateTime.now();
    final times = _times;
    final completed = ref.watch(prayerCompletionProvider).completed;
    final completedCount =
        PrayerCompletionStore.prayerOrder.where(completed.contains).length;
    const totalCount = 5;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  'Today\'s Salah',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontFamily: MizanFonts.serif,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: FutureBuilder<int>(
                  future: PrayerCountdownService.instance
                      .minutesUntilNextPrayer(now),
                  builder: (c, s) {
                    final minutes = s.data ?? 0;
                    final countdown = PrayerCountdownService.instance
                        .formatCountdown(minutes);
                    return FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerEnd,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Next in $countdown',
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '$completedCount/$totalCount',
                            style: TextStyle(
                              color: colors.primary,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children:
                times.map((p) {
                  final done = completed.contains(p.name);
                  final available = _isAvailable(p.name, p, now);
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: _PrayerPill(
                        name: p.name,
                        done: done,
                        available: available,
                        timeLabel: _formatTime(p),
                        onTap: () => _toggle(p.name),
                        onLongPress: available ? () => _showOptions(p) : null,
                      ),
                    ),
                  );
                }).toList(),
          ),
        ],
      ),
    );
  }

  void _showOptions(PrayerTime p) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text('${p.name} details'),
                subtitle: Text('Time: ${_formatTime(p)}'),
              ),
              ListTile(
                leading: const Icon(Icons.undo),
                title: const Text('Undo completion'),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await _undo(p.name);
                },
              ),
              ListTile(
                leading: const Icon(Icons.menu_book_outlined),
                title: const Text('Add reflection'),
                onTap: () => Navigator.of(ctx).pop(),
              ),
            ],
          ),
        );
      },
    );
  }

  String _formatTime(PrayerTime p) =>
      MizanFormat.clock(context, hour: p.hour, minute: p.minute);

  Future<void> _undo(String name) async {
    final canonical = PrayerCompletionStore.canonicalName(name);
    if (canonical == null) return;
    final store = ref.read(prayerCompletionProvider);
    if (store.isDone(canonical)) {
      await store.toggle(canonical);
    }
    if (!mounted) return;
    await _saveCompletion(canonical, false);
  }
}

class _PrayerPill extends StatelessWidget {
  const _PrayerPill({
    required this.name,
    required this.done,
    required this.available,
    required this.onTap,
    this.onLongPress,
    this.timeLabel,
  });

  final String name;
  final bool done;
  final bool available;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Local time of the prayer. Shown while the prayer is still ahead so the
  /// card teaches the rule ("Asr · 3:42 PM") instead of silently refusing taps.
  final String? timeLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // Semi-transparent when prayer time hasn't arrived yet.
    final opacity = available ? 1.0 : 0.55;
    final showTime = !available && !done && timeLabel != null;

    return Semantics(
      button: true,
      enabled: available,
      checked: done,
      label:
          available
              ? '$name prayer${done ? ', completed' : ''}'
              : '$name prayer not yet due${timeLabel == null ? '' : ', at $timeLabel'}',
      child: Opacity(
        opacity: opacity,
        child: GestureDetector(
          // Taps stay enabled so the card can explain *why* nothing happened
          // (haptic + message) rather than feeling broken.
          onTap: onTap,
          onLongPress: onLongPress,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
            decoration: BoxDecoration(
              color:
                  done
                      ? colors.primary
                      : available
                      ? colors.surface
                      : colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(MizanRadii.control),
              border: Border.all(
                color:
                    done
                        ? colors.primary
                        : available
                        ? colors.borderSubtle
                        : colors.border,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  done
                      ? Icons.check_circle
                      : available
                      ? Icons.radio_button_unchecked
                      : Icons.schedule,
                  color:
                      done
                          ? colors.onPrimary
                          : available
                          ? colors.primary
                          : colors.textMuted,
                  size: 18,
                ),
                const SizedBox(height: 6),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color:
                        done
                            ? colors.onPrimary
                            : available
                            ? colors.textPrimary
                            : colors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (showTime)
                  Text(
                    timeLabel!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textMuted,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
