import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// One place for human dates and times.
///
/// Before this, dates were hand-built in several screens with hard-coded month
/// names and hand-rolled 12-hour clocks, so the same day could render three
/// different ways and 24-hour users were ignored.
abstract final class MizanFormat {
  /// "Today", "Yesterday", or a short absolute date.
  static String relativeDay(DateTime? value, {DateTime? now}) {
    if (value == null) return '';
    final today = now ?? DateTime.now();
    final a = DateTime(today.year, today.month, today.day);
    final b = DateTime(value.year, value.month, value.day);
    final days = a.difference(b).inDays;
    if (days == 0) return 'Today';
    if (days == 1) return 'Yesterday';
    if (days > 1 && days < 7) {
      return DateFormat.EEEE().format(value); // Monday
    }
    if (value.year == today.year) {
      return DateFormat.MMMd().format(value); // 24 Dec
    }
    return DateFormat.yMMMd().format(value); // 24 Dec 2025
  }

  /// Section headers for a grouped list ("Today", "Yesterday", "This week").
  static String sectionLabel(DateTime? value, {DateTime? now}) {
    if (value == null) return 'Earlier';
    final today = now ?? DateTime.now();
    final a = DateTime(today.year, today.month, today.day);
    final b = DateTime(value.year, value.month, value.day);
    final days = a.difference(b).inDays;
    if (days == 0) return 'Today';
    if (days == 1) return 'Yesterday';
    if (days < 7) return 'This week';
    if (value.year == today.year) return DateFormat.MMMM().format(value);
    return DateFormat.yMMMM().format(value);
  }

  /// Short absolute date, e.g. "24 Dec".
  static String shortDate(DateTime? value) =>
      value == null ? '' : DateFormat.MMMd().format(value);

  /// Time of day honouring the device's 12/24-hour setting.
  static String clock(
    BuildContext context, {
    required int hour,
    required int minute,
  }) {
    final always24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final time = TimeOfDay(hour: hour, minute: minute);
    if (always24) {
      return '${hour.toString().padLeft(2, '0')}:'
          '${minute.toString().padLeft(2, '0')}';
    }
    final h12 = time.hourOfPeriod == 0 ? 12 : time.hourOfPeriod;
    final period = time.period == DayPeriod.am ? 'AM' : 'PM';
    return '${h12.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')} $period';
  }

  /// "9:41" style clock for a [TimeOfDay], honouring the device setting.
  static String timeOfDay(BuildContext context, TimeOfDay time) =>
      clock(context, hour: time.hour, minute: time.minute);
}
