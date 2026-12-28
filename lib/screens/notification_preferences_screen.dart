import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:sadaqah_jar/core/theme/mizan_fonts.dart';

import '../core/theme/theme_extensions.dart';
import '../services/backend_api.dart';
import '../services/location_service.dart';
import '../services/push_notification_service.dart';
import '../core/formatting.dart';

class NotificationPreferencesScreen extends StatefulWidget {
  const NotificationPreferencesScreen({super.key});

  @override
  State<NotificationPreferencesScreen> createState() =>
      _NotificationPreferencesScreenState();
}

class _NotificationPreferencesScreenState
    extends State<NotificationPreferencesScreen> {
  bool _loading = true;
  bool _saving = false;
  bool _allEnabled = true;
  bool _pendingAutoSave = false;
  bool _permissionChecked = false;
  Timer? _autoSaveDebounce;

  @override
  void dispose() {
    _autoSaveDebounce?.cancel();
    super.dispose();
  }

  /// Preference switches save themselves, debounced so quick taps coalesce
  /// into one request. The screen used to require finding and pressing a Save
  /// button far below the fold, so a toggle looked like it had done nothing.
  void _autoSave() {
    _autoSaveDebounce?.cancel();
    _autoSaveDebounce = Timer(
      const Duration(milliseconds: 450),
      _flushAutoSave,
    );
  }

  Future<void> _flushAutoSave() async {
    if (!mounted) return;
    if (_saving) {
      // A request is already in flight: run again once it finishes rather
      // than dropping the latest change on the floor.
      _pendingAutoSave = true;
      return;
    }
    await _save(showFeedback: false);
    if (_pendingAutoSave && mounted) {
      _pendingAutoSave = false;
      await _flushAutoSave();
    }
  }

  String _frequency = 'medium';
  Map<String, bool> _categories = {};
  Map<String, String> _categoryLabels = {};
  Map<String, dynamic> _reminderPreferences = {};
  bool _quietHoursEnabled = false;
  String _quietStart = '22:00';
  String _quietEnd = '07:00';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final prefs = await BackendApi.instance.getNotificationPreferences();
      if (!mounted) return;
      setState(() {
        _allEnabled = prefs['all_enabled'] as bool? ?? true;
        _frequency = prefs['frequency']?.toString() ?? 'medium';
        final cats = prefs['categories'];
        if (cats is Map) {
          _categories = cats.map(
            (k, v) => MapEntry(k.toString(), v as bool? ?? true),
          );
        }
        final reminderPrefs = prefs['reminder_preferences'];
        if (reminderPrefs is Map) {
          _reminderPreferences = Map<String, dynamic>.from(reminderPrefs);
        }
        final labels = prefs['category_labels'];
        if (labels is Map) {
          _categoryLabels = labels.map(
            (k, v) => MapEntry(k.toString(), v.toString()),
          );
        }
        final qh = prefs['quiet_hours'];
        if (qh is Map) {
          _quietHoursEnabled = qh['enabled'] as bool? ?? false;
          _quietStart = qh['start']?.toString() ?? '22:00';
          _quietEnd = qh['end']?.toString() ?? '07:00';
        }
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not load preferences: ${backendErrorMessage(e, fallback: 'Please try again.')}',
            ),
          ),
        );
      }
    }
  }

  Future<void> _save({bool showFeedback = true}) async {
    if (_saving) {
      if (!showFeedback) _pendingAutoSave = true;
      return;
    }
    _autoSaveDebounce?.cancel();
    setState(() => _saving = true);
    String? warning;
    try {
      // Ask for device notification permission once per session, on the first
      // save that leaves notifications enabled. A denial must never block
      // saving the preference itself: the backend still stores it, and the
      // person can grant permission later from device settings.
      if (_allEnabled && !_permissionChecked) {
        _permissionChecked = true;
        final allowed =
            await PushNotificationService.instance.enableForReminders();
        if (!allowed) {
          warning =
              kIsWeb
                  ? 'Preferences saved. Push reminders are delivered on the Mizan mobile app.'
                  : 'Preferences saved. Allow notifications for Mizan in device settings to receive reminders.';
        }
      }
      await BackendApi.instance.updateNotificationPreferences(
        allEnabled: _allEnabled,
        frequency: _frequency,
        categories: _categories,
        quietHours: {
          'enabled': _quietHoursEnabled,
          'start': _quietStart,
          'end': _quietEnd,
        },
        reminderPreferences: _reminderPreferences,
      );
      if (!mounted) return;
      final prayerLocationAvailable =
          await LocationService.instance.getStoredPosition() != null;
      if (!mounted) return;
      if (showFeedback) {
        final locationNote =
            _allEnabled &&
                    (_categories['prayer_fardh'] ?? true) &&
                    !prayerLocationAvailable
                ? 'Preferences saved. Allow location access so Mizan can schedule Salah at your local prayer times.'
                : null;
        _showSnack(
          warning ?? locationNote ?? 'Notification preferences saved.',
        );
      } else if (warning != null) {
        _showSnack(warning);
      }
    } catch (e) {
      if (mounted) {
        _showSnack(
          'Could not save preferences: ${backendErrorMessage(e, fallback: 'Please try again.')}',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        if (_pendingAutoSave) {
          _pendingAutoSave = false;
          _autoSave();
        }
      }
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _sendTestNotification() async {
    try {
      final allowed =
          await PushNotificationService.instance.enableForReminders();
      if (!allowed) {
        throw StateError(
          'Notifications are blocked. Allow notifications for Mizan in device settings.',
        );
      }
      final delivered = await BackendApi.instance.sendTestPush();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Test push sent to $delivered device${delivered == 1 ? '' : 's'}.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            backendErrorMessage(
              error,
              fallback: 'The test notification could not be sent.',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: colors.textPrimary,
            size: 19,
          ),
        ),
        title: Text(
          'Notifications',
          style: TextStyle(
            color: colors.textPrimary,
            fontFamily: MizanFonts.serif,
            fontSize: 21,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child:
            _loading
                ? Center(
                  child: CircularProgressIndicator(color: colors.primary),
                )
                : LayoutBuilder(
                  builder: (context, constraints) {
                    final horizontal = constraints.maxWidth < 380 ? 16.0 : 22.0;
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: ListView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: EdgeInsets.fromLTRB(
                            horizontal,
                            8,
                            horizontal,
                            40,
                          ),
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(2, 0, 2, 16),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.cloud_done_rounded,
                                    size: 16,
                                    color: colors.textMuted,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Changes save automatically as you toggle.',
                                      style: TextStyle(
                                        color: colors.textMuted,
                                        fontSize: 12.5,
                                        height: 1.35,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            _buildMasterToggle(),
                            const SizedBox(height: 22),
                            _buildFrequencySection(),
                            const SizedBox(height: 22),
                            _buildQuietHoursSection(),
                            const SizedBox(height: 22),
                            _buildSalahSection(),
                            const SizedBox(height: 22),
                            _buildAdditionalWorshipSection(),
                            const SizedBox(height: 22),
                            _buildDailyTimeSection(),
                            const SizedBox(height: 22),
                            _buildCategorySection(),
                            const SizedBox(height: 30),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: colors.primary,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                ),
                                onPressed: _saving ? null : _save,
                                child:
                                    _saving
                                        ? SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color:
                                                Theme.of(
                                                  context,
                                                ).colorScheme.onPrimary,
                                          ),
                                        )
                                        : Text(
                                          'Save preferences',
                                          style: TextStyle(
                                            fontSize: 15.5,
                                            color:
                                                Theme.of(
                                                  context,
                                                ).colorScheme.onPrimary,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: colors.primary,
                                  side: BorderSide(color: colors.border),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 15,
                                  ),
                                ),
                                onPressed:
                                    _saving ? null : _sendTestNotification,
                                icon: const Icon(
                                  Icons.notifications_active_outlined,
                                  size: 19,
                                ),
                                label: const Text(
                                  'Send test notification',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
      ),
    );
  }

  void _toggleAll(bool value) {
    setState(() {
      _allEnabled = value;
      if (value) _permissionChecked = false;
    });
    _autoSave();
  }

  Widget _buildMasterToggle() {
    final colors = context.colors;
    // Material, not a coloured Container: SwitchListTile paints its ink and
    // selection on the nearest Material ancestor, and a DecoratedBox in
    // between hides them (and trips a framework assertion).
    return Material(
      color: colors.surfaceElevated,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: colors.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 10, 12),
        child: SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: Text(
            'Enable all notifications',
            style: TextStyle(
              color: colors.textPrimary,
              fontFamily: MizanFonts.serif,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              'Master toggle for every reminder category.',
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
          value: _allEnabled,
          onChanged: _toggleAll,
          activeThumbColor: colors.primary,
        ),
      ),
    );
  }

  Widget _buildFrequencySection() {
    final tokens = context.colors;
    String labelFor(String freq) {
      if (freq == 'low') return 'Low';
      if (freq == 'medium') return 'Medium';
      return 'High';
    }

    String hintFor(String freq) {
      if (freq == 'low') return 'Only the essentials, kept quiet.';
      if (freq == 'medium') return 'A balanced daily rhythm.';
      return 'More frequent, gentle nudges.';
    }

    return _SectionCard(
      title: 'Frequency',
      subtitle: 'How often you receive reminders',
      child: Column(
        children: [
          for (var i = 0; i < const ['low', 'medium', 'high'].length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            Builder(
              builder: (context) {
                final freq = const ['low', 'medium', 'high'][i];
                final selected = _frequency == freq;
                return Material(
                  color:
                      selected
                          ? tokens.primaryContainer
                          : tokens.surfaceContainer,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () {
                      setState(() => _frequency = freq);
                      _autoSave();
                    },
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color:
                              selected ? tokens.primary : tokens.borderSubtle,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  labelFor(freq),
                                  style: TextStyle(
                                    color:
                                        selected
                                            ? tokens.onPrimaryContainer
                                            : tokens.textPrimary,
                                    fontSize: 14.5,
                                    height: 1.25,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  hintFor(freq),
                                  style: TextStyle(
                                    color:
                                        selected
                                            ? tokens.onPrimaryContainer
                                                .withValues(alpha: 0.78)
                                            : tokens.textSecondary,
                                    fontSize: 12.5,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Icon(
                            selected
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            size: 21,
                            color:
                                selected
                                    ? tokens.primary
                                    : tokens.iconSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildQuietHoursSection() {
    final colors = context.colors;
    return _SectionCard(
      title: 'Quiet hours',
      subtitle: 'A calm, do-not-disturb window for reminders',
      child: Column(
        children: [
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Enable quiet hours',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            value: _quietHoursEnabled,
            onChanged: (v) {
              setState(() => _quietHoursEnabled = v);
              _autoSave();
            },
            activeThumbColor: colors.primary,
          ),
          if (_quietHoursEnabled) ...[
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 290;
                final start = _TimeField(
                  label: 'Start',
                  value: _quietStart,
                  onChanged: (v) {
                    setState(() => _quietStart = v);
                    _autoSave();
                  },
                );
                final end = _TimeField(
                  label: 'End',
                  value: _quietEnd,
                  onChanged: (v) {
                    setState(() => _quietEnd = v);
                    _autoSave();
                  },
                );
                if (compact) {
                  return Column(
                    children: [start, const SizedBox(height: 12), end],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: start),
                    const SizedBox(width: 14),
                    Expanded(child: end),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCategorySection() {
    final colors = context.colors;
    final orderedKeys = _categoryLabels.keys.toList();
    return _SectionCard(
      title: 'Reminder categories',
      subtitle: 'Choose what you want to receive',
      child: Column(
        children: [
          for (var i = 0; i < orderedKeys.length; i++) ...[
            if (i > 0) Divider(color: colors.divider, height: 1),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(
                _categoryLabels[orderedKeys[i]] ?? orderedKeys[i],
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              value: _categories[orderedKeys[i]] ?? true,
              onChanged: (v) {
                setState(() => _categories[orderedKeys[i]] = v);
                _autoSave();
              },
              activeThumbColor: colors.primary,
            ),
          ],
        ],
      ),
    );
  }

  Map<String, dynamic> _nestedPreference(String key) {
    final value = _reminderPreferences[key];
    return value is Map ? Map<String, dynamic>.from(value) : {};
  }

  void _setSalahPreference(String prayer, String field, Object value) {
    final prayers = _nestedPreference('prayer_reminders');
    final raw = prayers[prayer];
    final settings =
        raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    settings[field] = value;
    prayers[prayer] = settings;
    setState(
      () =>
          _reminderPreferences = {
            ..._reminderPreferences,
            'prayer_reminders': prayers,
          },
    );
    _autoSave();
  }

  void _setReminderPreference(String key, bool value) {
    setState(() {
      _reminderPreferences = {..._reminderPreferences, key: value};
    });
    _autoSave();
  }

  Widget _buildAdditionalWorshipSection() {
    final colors = context.colors;
    return _SectionCard(
      title: 'Additional worship reminders',
      subtitle: 'Optional reminders beyond the daily prayers.',
      child: Column(
        children: [
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Friday reminder',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'A gentle Jumu’ah prompt, including Al-Kahf.',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
            ),
            value: _reminderPreferences['friday_reminder'] as bool? ?? false,
            onChanged:
                (value) => _setReminderPreference('friday_reminder', value),
            activeThumbColor: colors.primary,
          ),
          Divider(color: colors.divider, height: 1),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Tahajjud reminder',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'A quiet optional reminder before Fajr.',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
            ),
            value: _reminderPreferences['tahajjud'] as bool? ?? false,
            onChanged: (value) => _setReminderPreference('tahajjud', value),
            activeThumbColor: colors.primary,
          ),
          Divider(color: colors.divider, height: 1),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Nawafil after Salah',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '15 minutes after Dhuhr, Maghrib and Isha. No reminder after Fajr or Asr.',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
            ),
            value:
                _reminderPreferences['nawafil_after_salah'] as bool? ?? false,
            onChanged:
                (value) => _setReminderPreference('nawafil_after_salah', value),
            activeThumbColor: colors.primary,
          ),
        ],
      ),
    );
  }

  Widget _buildSalahSection() {
    final colors = context.colors;
    const prayers = ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'];
    const labels = {
      'fajr': 'Fajr',
      'dhuhr': 'Dhuhr',
      'asr': 'Asr',
      'maghrib': 'Maghrib',
      'isha': 'Isha',
    };
    const offsets = <int, String>{
      -10: '10 min before',
      -5: '5 min before',
      0: 'At Salah',
      5: '5 min after',
    };
    final settings = _nestedPreference('prayer_reminders');
    return _SectionCard(
      title: 'Salah reminders',
      subtitle: 'Use your local prayer times and choose a gentle lead-in.',
      child: Column(
        children: [
          for (var i = 0; i < prayers.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            Builder(
              builder: (context) {
                final prayer = prayers[i];
                final raw = settings[prayer];
                final item =
                    raw is Map
                        ? Map<String, dynamic>.from(raw)
                        : <String, dynamic>{};
                final enabled = item['enabled'] as bool? ?? true;
                final offset = (item['offset_minutes'] as num?)?.toInt() ?? 0;
                final selectedOffset = offsets.containsKey(offset) ? offset : 0;
                return Container(
                  padding: const EdgeInsets.fromLTRB(6, 2, 6, 12),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: colors.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SwitchListTile.adaptive(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                        ),
                        title: Text(
                          labels[prayer]!,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        value: enabled,
                        activeThumbColor: colors.primary,
                        onChanged:
                            (value) =>
                                _setSalahPreference(prayer, 'enabled', value),
                      ),
                      if (enabled)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 0, 10, 0),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final entry in offsets.entries)
                                ChoiceChip(
                                  label: Text(entry.value),
                                  selected: selectedOffset == entry.key,
                                  showCheckmark: false,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 6,
                                  ),
                                  labelStyle: TextStyle(
                                    color:
                                        selectedOffset == entry.key
                                            ? colors.onPrimaryContainer
                                            : colors.textSecondary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  selectedColor: colors.primaryContainer,
                                  backgroundColor: colors.surfaceElevated,
                                  side: BorderSide(
                                    color:
                                        selectedOffset == entry.key
                                            ? colors.primary.withValues(
                                              alpha: 0.45,
                                            )
                                            : colors.borderSubtle,
                                  ),
                                  onSelected:
                                      (_) => _setSalahPreference(
                                        prayer,
                                        'offset_minutes',
                                        entry.key,
                                      ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDailyTimeSection() {
    final colors = context.colors;
    final dailyTimes = _nestedPreference('daily_times');
    return _SectionCard(
      title: 'Adhkar and Quran timing',
      subtitle: 'By default, these follow the suggested prayer-relative times.',
      child: Column(
        children: [
          _customTimeRow(
            keyName: 'morning_adhkar',
            title: 'Morning Adhkar',
            subtitle: 'Suggested after Fajr',
            value: dailyTimes['morning_adhkar']?.toString(),
          ),
          Divider(color: colors.divider, height: 1),
          _customTimeRow(
            keyName: 'quran',
            title: 'Quran',
            subtitle: 'Suggested around Maghrib; only when unread today',
            value: dailyTimes['quran']?.toString(),
          ),
          Divider(color: colors.divider, height: 1),
          _customTimeRow(
            keyName: 'evening_adhkar',
            title: 'Evening Adhkar',
            subtitle: 'Suggested after Asr',
            value: dailyTimes['evening_adhkar']?.toString(),
          ),
        ],
      ),
    );
  }

  Widget _customTimeRow({
    required String keyName,
    required String title,
    required String subtitle,
    required String? value,
  }) {
    final colors = context.colors;
    final readable = value == null ? null : _readableTime(value);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  readable == null ? subtitle : 'Custom: $readable',
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: colors.primary,
              minimumSize: const Size(48, 42),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: colors.border),
              ),
            ),
            onPressed: _saving ? null : () => _chooseDailyTime(keyName, value),
            child: Text(
              readable ?? 'Set',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
          if (value != null)
            Padding(
              padding: const EdgeInsets.only(left: 2),
              child: IconButton(
                tooltip: 'Use suggested time',
                visualDensity: VisualDensity.compact,
                onPressed: _saving ? null : () => _setDailyTime(keyName, null),
                icon: Icon(
                  Icons.restart_alt_rounded,
                  color: colors.iconSecondary,
                  size: 20,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _chooseDailyTime(String key, String? current) async {
    final initial = _parseTime(current) ?? const TimeOfDay(hour: 14, minute: 0);
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked == null || !mounted) return;
    _setDailyTime(
      key,
      '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}',
    );
  }

  TimeOfDay? _parseTime(String? value) {
    if (value == null) return null;
    final parts = value.split(':');
    if (parts.length != 2) return null;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null || hour > 23 || minute > 59) return null;
    return TimeOfDay(hour: hour, minute: minute);
  }

  /// "14:00" (stored) -> "2:00 PM" (or "14:00" for 24-hour users).
  String _readableTime(String stored) {
    final parsed = _parseTime(stored);
    return parsed == null ? stored : MizanFormat.timeOfDay(context, parsed);
  }

  void _setDailyTime(String key, String? value) {
    final times = _nestedPreference('daily_times');
    if (value == null) {
      times.remove(key);
    } else {
      times[key] = value;
    }
    setState(
      () =>
          _reminderPreferences = {
            ..._reminderPreferences,
            'daily_times': times,
          },
    );
    _autoSave();
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: colors.surfaceElevated,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: colors.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                color: colors.textPrimary,
                fontFamily: MizanFonts.serif,
                fontSize: 17.5,
                height: 1.2,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              subtitle,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    );
  }
}

class _TimeField extends StatelessWidget {
  const _TimeField({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final parsed = _parse(value);
    final display =
        parsed == null ? value : MizanFormat.timeOfDay(context, parsed);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        final picked = await showTimePicker(
          context: context,
          initialTime: parsed ?? const TimeOfDay(hour: 22, minute: 0),
        );
        if (picked == null) return;
        // Keep storing the machine format; only the label is human now.
        onChanged(
          '${picked.hour.toString().padLeft(2, '0')}:'
          '${picked.minute.toString().padLeft(2, '0')}',
        );
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(color: colors.textSecondary, fontSize: 13),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 12,
          ),
          filled: true,
          fillColor: colors.surfaceContainer,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: colors.inputBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: colors.borderSubtle),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                display,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Icon(Icons.schedule_rounded, size: 17, color: colors.iconSecondary),
          ],
        ),
      ),
    );
  }

  TimeOfDay? _parse(String raw) {
    final parts = raw.split(':');
    if (parts.length != 2) return null;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    return TimeOfDay(hour: hour, minute: minute);
  }
}
