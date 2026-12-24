import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/prayer_countdown_service.dart';

/// A quiet 600ms wash of colour across the screen at each salah, once.
///
/// It ties the app to the sky instead of to a timer: dawn-rose for Fajr, cream
/// for Dhuhr, amber for Asr, plum for Maghrib, deep blue for Isha. No text, no
/// dialog, no sound — just the room changing light for a moment. Skipped on the
/// first minute after launch so it never interrupts app opening.
class SalahMomentWash extends StatefulWidget {
  const SalahMomentWash({required this.child, this.enabled = true, super.key});

  final Widget child;
  final bool enabled;

  @override
  State<SalahMomentWash> createState() => _SalahMomentWashState();
}

class _SalahMomentWashState extends State<SalahMomentWash>
    with SingleTickerProviderStateMixin {
  static const _windows = <_SalahWindow>[
    _SalahWindow('Fajr', Color(0xFFE7A7A0), Color(0xFFF6E3C8)),
    _SalahWindow('Dhuhr', Color(0xFFF3E4C6), Color(0xFFFFFBF2)),
    _SalahWindow('Asr', Color(0xFFE8B678), Color(0xFFF7E2BE)),
    _SalahWindow('Maghrib', Color(0xFFB07C9E), Color(0xFF6E4A63)),
    _SalahWindow('Isha', Color(0xFF4C5A80), Color(0xFF232B40)),
  ];

  late final AnimationController _wash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );
  _SalahWindow? _active;
  Timer? _ticker;
  bool _primed = false;

  @override
  void initState() {
    super.initState();
    if (!widget.enabled) return;
    _ticker = Timer.periodic(const Duration(seconds: 45), (_) => _check());
    // Give the app a moment before the first evaluation.
    Timer(const Duration(seconds: 75), () {
      _primed = true;
      _check();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _wash.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (!mounted || !_primed) return;
    final reduce = MediaQuery.of(context).disableAnimations;
    if (reduce) return;
    try {
      final now = DateTime.now();
      final times = await PrayerCountdownService.instance.getTimingsForDate(
        now,
      );
      final prefs = await SharedPreferences.getInstance();
      final dayKey = 'salah_wash_${now.year}-${now.month}-${now.day}';
      final shown = (prefs.getStringList(dayKey) ?? const <String>[]).toSet();

      for (final window in _windows) {
        if (shown.contains(window.name)) continue;
        final match = times.where(
          (t) => t.name.toLowerCase() == window.name.toLowerCase(),
        );
        if (match.isEmpty) continue;
        final time = match.first;
        final at = DateTime(
          now.year,
          now.month,
          now.day,
          time.hour,
          time.minute,
        );
        // A 3-minute catch window covers a slow app resume or a missed tick.
        final delta = now.difference(at);
        if (delta.isNegative || delta.inMinutes >= 3) continue;

        shown.add(window.name);
        await prefs.setStringList(dayKey, shown.toList());
        if (!mounted) return;
        setState(() => _active = window);
        await _wash.forward(from: 0);
        if (!mounted) return;
        setState(() => _active = null);
        break;
      }
    } catch (_) {
      // Prayer times unavailable: stay silent rather than guess.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _wash,
              builder: (context, _) {
                final window = _active;
                if (window == null || _wash.value == 0 || _wash.value >= 1) {
                  return const SizedBox.shrink();
                }
                // Fade in fast, hold, fade out gently.
                final t = _wash.value;
                final opacity =
                    t < 0.35 ? t / 0.35 : (1 - (t - 0.35) / 0.65).clamp(0.0, 1.0);
                return Opacity(
                  opacity: opacity * 0.55,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [window.from, window.to],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _SalahWindow {
  const _SalahWindow(this.name, this.from, this.to);
  final String name;
  final Color from;
  final Color to;
}
