import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Shared, live source of today's prayer ticks.
///
/// Before this existed the tracker wrote to SharedPreferences and the day-arc
/// strip read them independently, so the strip only updated when Home rebuilt.
/// Now both watch one notifier: ticking a prayer updates the pills, the day
/// strip and anything else that cares, in the same frame.
/// Shared key so the tracker, the day strip and backend merges all address the
/// same bucket for a given local date.
String prayerStorageKeyFor(DateTime date) =>
    'prayer_completion_${date.year}-${date.month}-${date.day}';

class PrayerCompletionStore extends ChangeNotifier {
  PrayerCompletionStore();

  static const prayerOrder = ['Fajr', 'Dhuhr', 'Asr', 'Maghrib', 'Isha'];

  DateTime _day = DateTime.now();
  Set<String> _completed = <String>{};
  bool _loaded = false;

  bool get loaded => _loaded;
  DateTime get day => _day;
  Set<String> get completed => Set<String>.unmodifiable(_completed);

  bool isDone(String name) => _completed.contains(name);
  int get count => _completed.length;

  String get storageKey => prayerStorageKeyFor(_day);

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
    _completed = list.map(_displayName).toSet();
    _loaded = true;
    notifyListeners();
  }

  /// Toggle one prayer and persist immediately. Returns the new state.
  Future<bool> toggle(String name) async {
    final display = _displayName(name);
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
  Future<void> replaceAll(Iterable<String> names) async {
    final next = names.map(_displayName).toSet();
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

  static String _displayName(String name) =>
      name.isEmpty ? name : '${name[0].toUpperCase()}${name.substring(1)}';
}

final prayerCompletionProvider = ChangeNotifierProvider<PrayerCompletionStore>(
  (ref) {
    final store = PrayerCompletionStore();
    store.load();
    return store;
  },
);
