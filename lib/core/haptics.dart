import 'package:flutter/services.dart';

/// The app's touch vocabulary.
///
/// Every "sacred / quiet" action gets its own feel, so the phone agrees with
/// the intention instead of just registering a tap. Keep this the single source
/// of truth — screens should call these helpers rather than HapticFeedback
/// directly, so the whole app feels like one instrument.
///
/// All calls are fire-and-forget and silently ignored where the platform or
/// the user's settings do not support them (e.g. haptics disabled). Callers
/// should additionally respect reduced-motion / low-power modes where the
/// feedback would be purely decorative.
abstract final class MizanHaptics {
  /// Ticking off a prayer — a confident, single "done" beat.
  static Future<void> prayerTick() => HapticFeedback.lightImpact();

  /// One bead on an adhkar counter — the softest click, safe to fire 100x.
  static Future<void> adhkarBead() => HapticFeedback.selectionClick();

  /// A sadaqah act is recorded — a gentle double-beat, like sealing a jar.
  static Future<void> actComplete() async {
    await HapticFeedback.mediumImpact();
    await Future<void>.delayed(const Duration(milliseconds: 90));
    await HapticFeedback.lightImpact();
  }

  /// A streak milestone (7 / 30 / 100 days) — a celebration you can feel.
  static Future<void> streakMilestone() async {
    await HapticFeedback.heavyImpact();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await HapticFeedback.mediumImpact();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await HapticFeedback.lightImpact();
  }

  /// Something is not available yet (e.g. prayer time hasn't arrived).
  static Future<void> blocked() => HapticFeedback.vibrate();

  /// Generic small interaction (opening a share sheet, sheet confirmations).
  static Future<void> tap() => HapticFeedback.selectionClick();
}
