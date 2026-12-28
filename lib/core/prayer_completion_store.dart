import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Shared, live source of today's salah ticks.
///
/// Only the five obligatory prayers can be stored here. A tick is added when
/// the person marks a prayer in the tracker; opening the app, merging remote
/// history or receiving a reminder never ticks a prayer on their behalf.
String prayerStorageKeyFor(DateTime date) =>
    'prayer_completion_${date.year}-${date.month}-${date.day}';

class PrayerCompletionStore extends ChangeNotifier {
  PrayerCompletionStore();

  /// The five daily fard prayers, in order. Voluntary prayers are tracked
  /// elsewhere and must never appear in this set.
  static const prayerOrder = ['Fajr', 'Dhuhr', 'Asr', 'Maghrib', 'Isha'];

  DateTime _day = DateTime.now();
  Set<String> _completed = <String>{};
  bool _loaded = false;

  bool get loaded => _loaded;
  DateTime get day => _day;
  Set<String> get completed => Set<String>.unmodifiable(_completed);

  bool isDone(String name) => _completed.contains(canonicalName(name) ?? '');

  /// Count only the five obligatory prayers, even if legacy storage held
  /// extra names such as Duha or Tahajjud.
  int get count => _completed.length;

  String get storageKey => prayerStorageKeyFor(_day);

  /// Returns the canonical capitalised name when [name] is one of the five
  /// obligatory prayers, otherwise null.
  static String? canonicalName(String name) {
    final normalized = name.trim().toLowerCase();
    for (final prayer in prayerOrder) {
      if (prayer.toLowerCase() == normalized) return prayer;
    }
    return null;
  }

  static Iterable<String> onlyObligatory(Iterable<String> names) sync* {
    final seen = <String>{};
    for (final name in names) {
      final canonical = canonicalName(name);
      if (canonical != null && seen.add(canonical)) yield canonical;
    }
  }

  /// Roll the day over if midnight passed while the app stayed open.
  bool rolloverIfNeeded() {
    final now = DateTime.now();
    if (now.year == _day.year &&
        now.month == _day.month &&
        now.day == _day.day) {
      return false;
    }
    _day = DateTime(now.year, now.month, now.day);
    _completed = <String>{};
    _loaded = false;
    notifyListeners();
    unawaited(load());
    return true;
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    rolloverIfNeeded();
    final list = prefs.getStringList(storageKey) ?? const <String>[];
    _completed = onlyObligatory(list).toSet();
    _loaded = true;
    notifyListeners();
  }

  /// Toggle one obligatory prayer and persist immediately. Returns the new
  /// state. Non-obligatory names are ignored.
  Future<bool> toggle(String name) async {
    final display = canonicalName(name);
    if (display == null) return false;
    final next = Set<String>.from(_completed);
    final nowDone = !next.contains(display);
    if (nowDone) {
      next.add(display);
    } else {
      next.remove(display);
    }
    _completed = next;
    _loaded = true;
    notifyListeners();
    await _persist();
    return nowDone;
  }

  /// Replace the whole set (used when backend completions are merged in).
  /// Any names outside the five obligatory prayers are dropped.
  Future<void> replaceAll(Iterable<String> names) async {
    final next = onlyObligatory(names).toSet();
    if (setEquals(next, _completed)) return;
    _completed = next;
    _loaded = true;
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(storageKey, _completed.toList());
  }
}

final prayerCompletionProvider = ChangeNotifierProvider<PrayerCompletionStore>((
  ref,
) {
  final store = PrayerCompletionStore();
  store.load();
  return store;
});
