import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/mode_provider.dart';
import '../../core/theme/theme_extensions.dart';
import '../../core/animations.dart';
import '../../services/backend_api.dart';
import '../../services/push_notification_service.dart';
import 'package:sadaqah_jar/core/theme/mizan_fonts.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _remindersBusy = false;
  bool _scrolled = false;
  Future<UserProfile>? _profileFuture;
  String? _profileError;

  /// Master notification switch, stored as `all_enabled` on the
  /// notification-preferences document. Kept separately from the profile so a
  /// tap can update optimistically and stay in sync with Settings.
  bool? _masterNotifications;
  bool? _masterOverride;

  Color _appBarColor(BuildContext context) =>
      _scrolled ? context.colors.surfaceElevated : context.colors.background;
  double get _appBarElevation => _scrolled ? 2 : 0;

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _loadNotificationPrefs();
  }

  Future<void> _loadNotificationPrefs() async {
    try {
      final prefs = await BackendApi.instance.getNotificationPreferences();
      if (!mounted) return;
      setState(() {
        _masterNotifications = prefs['all_enabled'] as bool? ?? true;
      });
    } catch (_) {
      // Fall back to the profile flag / last known value; the switch still
      // works when tapped because saves surface their own errors.
    }
  }

  void _loadProfile() {
    setState(() {
      _profileError = null;
      _profileFuture = BackendApi.instance.getUserProfile().catchError((e) {
        _profileError = 'Could not load profile';
        throw e;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final selectedMode = ref.watch(modeProvider);
    final tokens = context.colors;

    return Scaffold(
      backgroundColor: tokens.background,
      body: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          final offset = notification.metrics.pixels;
          if (offset > 8 && !_scrolled) {
            setState(() => _scrolled = true);
          } else if (offset <= 4 && _scrolled) {
            setState(() => _scrolled = false);
          }
          return false;
        },
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverAppBar(
              pinned: true,
              floating: false,
              toolbarHeight: 64,
              elevation: _appBarElevation,
              backgroundColor: _appBarColor(context),
              foregroundColor: tokens.textPrimary,
              surfaceTintColor: Colors.transparent,
              title: Text(
                'Profile',
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontFamily: MizanFonts.serif,
                  fontWeight: FontWeight.w700,
                ),
              ),
              actions: [
                IconButton(
                  onPressed: () => context.push('/notifications'),
                  tooltip: 'Notifications',
                  icon: Icon(
                    Icons.notifications_none_outlined,
                    color: tokens.iconPrimary,
                  ),
                ),
              ],
            ),
            SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FutureBuilder<UserProfile>(
                      future: _profileFuture,
                      builder: (context, snapshot) {
                        final profile = snapshot.data;
                        final loading =
                            snapshot.connectionState == ConnectionState.waiting;
                        return AnimatedSwitcher(
                          key: const ValueKey('profile-content'),
                          duration: MizanMotion.normal,
                          switchInCurve: MizanMotion.gentle,
                          switchOutCurve: MizanMotion.gentle,
                          child: Column(
                            key: ValueKey(profile),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!loading &&
                                  profile != null &&
                                  !profile.emailVerified) ...[
                                Container(
                                  margin: const EdgeInsets.only(bottom: 14),
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: tokens.successContainer,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: tokens.success.withValues(
                                        alpha: 0.4,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.email_outlined,
                                        color: tokens.error,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Verify your email',
                                              style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w700,
                                                color: tokens.error,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              'Please verify your email to access all features.',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: tokens.textSecondary,
                                                height: 1.4,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () async {
                                          final messenger =
                                              ScaffoldMessenger.of(context);
                                          try {
                                            await BackendApi.instance
                                                .resendVerificationEmail();
                                            if (mounted) {
                                              messenger.showSnackBar(
                                                SnackBar(
                                                  behavior:
                                                      SnackBarBehavior.floating,
                                                  margin: const EdgeInsets.only(
                                                    bottom: 80,
                                                    left: 16,
                                                    right: 16,
                                                  ),
                                                  content: const Text(
                                                    'Verification email sent!',
                                                  ),
                                                ),
                                              );
                                            }
                                          } catch (e) {
                                            if (mounted) {
                                              messenger.showSnackBar(
                                                SnackBar(
                                                  behavior:
                                                      SnackBarBehavior.floating,
                                                  margin: const EdgeInsets.only(
                                                    bottom: 80,
                                                    left: 16,
                                                    right: 16,
                                                  ),
                                                  content: const Text(
                                                    'Could not resend email. Please try again.',
                                                  ),
                                                ),
                                              );
                                            }
                                          }
                                        },
                                        child: Text(
                                          'Resend',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: tokens.error,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              const SizedBox(height: 15),
                              CardEntrance(
                                index: 0,
                                child: _AccountCard(
                                  profile: profile,
                                  error: _profileError,
                                  onRetry: _loadProfile,
                                ),
                              ),
                              const SizedBox(height: 18),
                              CardEntrance(
                                index: 1,
                                child: _Group(
                                  title: 'Your companion',
                                  children: [
                                    _ModeRow(
                                      icon: Icons.spa_outlined,
                                      title: 'Personal sanctuary',
                                      body:
                                          'For private reflection and remembrance.',
                                      mode: kModePersonal,
                                      isSelected: selectedMode == kModePersonal,
                                    ),
                                    _ModeRow(
                                      icon: Icons.groups_outlined,
                                      title: 'Family home',
                                      body:
                                          'For gentle growth with the people you love.',
                                      mode: kModeFamily,
                                      isSelected: selectedMode == kModeFamily,
                                    ),
                                    _ModeRow(
                                      icon: Icons.auto_awesome_outlined,
                                      title: 'Balanced',
                                      body: 'Keep both spaces close at hand.',
                                      mode: kModeBoth,
                                      isSelected: selectedMode == kModeBoth,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 18),
                              CardEntrance(
                                index: 2,
                                child: _Group(
                                  title: 'Notifications',
                                  subtitle: 'Gentle nudges and preferences',
                                  // _Group is the Material surface, so the
                                  // SwitchListTile paints its ink and selection
                                  // highlight there and the card keeps its corners.
                                  child: SwitchListTile.adaptive(
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 4,
                                    ),
                                    title: Text(
                                      'Daily rhythm reminders',
                                      style: TextStyle(
                                        color: tokens.textPrimary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    subtitle: Text(
                                      loading
                                          ? 'Loading your preference...'
                                          : 'Prayer-aware reminders for adhkar, Quran, sadaqah, and Fridays.',
                                      style: TextStyle(
                                        color: tokens.textSecondary,
                                        fontSize: 12.5,
                                        height: 1.4,
                                      ),
                                    ),
                                    value:
                                        _masterOverride ??
                                        _masterNotifications ??
                                        profile?.generalNotifications ??
                                        false,
                                    onChanged:
                                        _remindersBusy
                                            ? null
                                            : (value) {
                                              unawaited(
                                                _toggleNotifications(value),
                                              );
                                            },
                                    activeThumbColor: tokens.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 18),
                    CardEntrance(
                      index: 3,
                      child: _Group(
                        title: 'Settings',
                        subtitle: 'Reminders and account details',
                        child: _SettingsCard(
                          icon: Icons.tune_outlined,
                          title: 'Settings',
                          subtitle: 'Reminders and account details',
                          onTap: () async {
                            await context.push('/settings');
                            _loadProfile();
                            await _loadNotificationPrefs();
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    CardEntrance(index: 4, child: _AdminPortalTile()),
                    const SizedBox(height: 18),
                    CardEntrance(
                      index: 5,
                      child: _Group(
                        title: 'About Mizan',
                        subtitle: 'Product information',
                        children: const [_InfoRow()],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Center(
                      child: Text(
                        'MIZAN • PRIVATE JOURNAL',
                        style: TextStyle(
                          fontSize: 10,
                          letterSpacing: 1.6,
                          fontWeight: FontWeight.w700,
                          color: tokens.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleNotifications(bool value) async {
    setState(() {
      _masterOverride = value;
      _remindersBusy = true;
    });
    try {
      var permissionWarning = false;
      if (value) {
        // Best-effort permission request; a denial must not stop the
        // preference from saving (it can be granted later in device settings).
        permissionWarning =
            !await PushNotificationService.instance.enableForReminders();
      }
      await BackendApi.instance.updateNotificationPreferences(
        allEnabled: value,
      );
      // Keep the legacy profile flag aligned with Settings > General
      // notifications. Failure here must not undo the master toggle.
      try {
        await BackendApi.instance.updatePreferences(generalNotifications: value);
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _masterNotifications = value;
        _masterOverride = null;
      });
      if (permissionWarning) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Preference saved. Allow notifications for Mizan in device settings to receive reminders.',
            ),
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _masterOverride = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            backendErrorMessage(
              error,
              fallback: 'Unable to update your notification settings.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _remindersBusy = false);
    }
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({this.profile, this.error, this.onRetry});

  final UserProfile? profile;
  final String? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    final p = profile;
    if (p == null && error != null && onRetry != null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: tokens.surfaceElevated,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: tokens.borderSubtle),
        ),
        child: Row(
          children: [
            Icon(Icons.wifi_off_rounded, size: 28, color: tokens.primary),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Could not load profile',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: tokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Tap retry to try again.',
                    style: TextStyle(fontSize: 13, color: tokens.textSecondary),
                  ),
                ],
              ),
            ),
            TextButton.icon(
              onPressed: onRetry,
              icon: Icon(
                Icons.refresh_rounded,
                size: 16,
                color: tokens.primary,
              ),
              label: Text(
                'Retry',
                style: TextStyle(
                  color: tokens.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (p == null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: tokens.surfaceElevated,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: tokens.borderSubtle),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: tokens.surfaceContainerHigh,
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: tokens.primary,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Loading...',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: tokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Loading...',
                    style: TextStyle(fontSize: 13, color: tokens.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final initial = p.username.isNotEmpty ? p.username[0].toUpperCase() : '?';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surfaceElevated,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: tokens.surfaceContainerHigh,
            backgroundImage:
                p.avatarData != null && p.avatarData!.isNotEmpty
                    ? MemoryImage(base64Decode(p.avatarData!))
                    : null,
            child:
                p.avatarData == null || p.avatarData!.isEmpty
                    ? Text(
                      initial,
                      style: TextStyle(
                        color: tokens.primary,
                        fontWeight: FontWeight.w800,
                        fontSize: 22,
                        fontFamily: MizanFonts.serif,
                      ),
                    )
                    : null,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.username,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: tokens.textPrimary,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  p.email,
                  style: TextStyle(
                    fontSize: 13,
                    color: tokens.textSecondary,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: tokens.successContainer,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              p.emailVerified ? 'Verified' : 'Unverified',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: tokens.success,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, this.subtitle, this.child, this.children});

  final String title;
  final String? subtitle;
  final Widget? child;
  final List<Widget>? children;

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            title.toUpperCase(),
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w700,
              color: tokens.primary,
            ),
          ),
        ),
        Material(
          color: tokens.surfaceElevated,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: tokens.borderSubtle),
          ),
          child: child ?? Column(children: children ?? const <Widget>[]),
        ),
      ],
    );
  }
}

class _ModeRow extends ConsumerWidget {
  const _ModeRow({
    required this.icon,
    required this.title,
    required this.body,
    required this.mode,
    required this.isSelected,
  });

  final IconData icon;
  final String title;
  final String body;
  final int mode;
  final bool isSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.colors;
    return InkWell(
      onTap: () => ref.read(modeProvider.notifier).setMode(mode),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          border: Border(
            bottom:
                mode != kModeBoth
                    ? BorderSide(color: tokens.divider)
                    : BorderSide.none,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color:
                    isSelected
                        ? tokens.primaryContainer
                        : tokens.surfaceContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                icon,
                size: 20,
                color: isSelected ? tokens.primary : tokens.iconSecondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight:
                          isSelected ? FontWeight.w800 : FontWeight.w700,
                      color: tokens.textPrimary,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    body,
                    style: TextStyle(
                      fontSize: 12,
                      color: tokens.textSecondary,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              Icon(Icons.check_circle_rounded, color: tokens.primary, size: 20),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow();

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Text(
        'Mizan is designed to hold space for your intentions, reflections, and quiet acts of goodness - without comparison or a public feed.',
        style: TextStyle(
          fontSize: 13,
          height: 1.55,
          color: tokens.textSecondary,
        ),
      ),
    );
  }
}

class _AdminPortalTile extends StatelessWidget {
  const _AdminPortalTile();

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    return FutureBuilder<bool>(
      future: BackendApi.instance.isCurrentUserAdmin(),
      builder: (context, snapshot) {
        final isAdmin = snapshot.data == true;
        if (!isAdmin) return const SizedBox.shrink();
        return Material(
          color: tokens.surfaceElevated,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: tokens.border),
          ),
          child: _SettingsCard(
            icon: Icons.shield_outlined,
            title: 'Admin Portal',
            subtitle: 'Manage books, charities, evidence, and analytics',
            onTap: () => context.push('/admin'),
          ),
        );
      },
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    final accent = tokens.primary;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: accent, size: 21),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: tokens.iconSecondary,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
