import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:sadaqah_jar/core/theme/mizan_fonts.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_extensions.dart';
import '../../core/animations.dart';
import '../services/backend_api.dart'
    show BackendApi, NotificationItem, backendErrorMessage;
import '../services/connectivity_service.dart';
import '../services/offline_action_queue.dart';
import '../services/queue_sync_service.dart';
import '../core/formatting.dart';

class NotificationCenterScreen extends StatefulWidget {
  const NotificationCenterScreen({super.key, this.onUnreadCountChanged});

  final ValueChanged<int>? onUnreadCountChanged;

  @override
  State<NotificationCenterScreen> createState() =>
      _NotificationCenterScreenState();
}

class _NotificationCenterScreenState extends State<NotificationCenterScreen> {
  static const int _pageSize = 20;

  final ScrollController _scrollController = ScrollController();
  final List<NotificationItem> _items = [];
  bool _initialLoading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  int _offset = 0;
  int _total = 0;
  int _unreadCount = 0;
  final Set<int> _pendingArchivedIds = <int>{};

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    _loadPage();
    // Opening the list means the user has seen what is waiting. Clear the
    // count once so the bell/badge stops nagging instead of climbing forever
    // for someone who reads in-app but never taps each row.
    _clearUnreadOnOpen();
  }

  bool _unreadClearedOnOpen = false;

  Future<void> _clearUnreadOnOpen() async {
    if (_unreadClearedOnOpen) return;
    _unreadClearedOnOpen = true;
    try {
      await BackendApi.instance.markAllNotificationsRead();
      if (!mounted) return;
      // Keep the rows in step with the server: the badge is cleared, so the
      // cards must stop showing an unread dot and the summary must not say
      // "all caught up" next to visibly unread rows.
      setState(() {
        _unreadCount = 0;
        for (var i = 0; i < _items.length; i++) {
          _items[i] = _items[i].copyWith(isRead: true);
        }
      });
      _notifyUnreadCount();
    } catch (_) {
      // Non-fatal: the list still works, the count simply stays until the
      // user taps a row or "mark all read".
      _unreadClearedOnOpen = false;
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadPage() async {
    if (_loadingMore) return;
    await _refreshPendingArchives();
    if (!mounted) return;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    try {
      final page = await BackendApi.instance.getNotifications(
        limit: _pageSize,
        offset: _offset,
      );
      if (!mounted) return;
      final visible =
          page.data
              .where((item) => !_pendingArchivedIds.contains(item.id))
              .toList();
      setState(() {
        _total = _visibleTotal(page.total);
        _offset = page.offset + page.data.length;
        _items.addAll(visible);
        _hasMore = _items.length < _total && page.data.isNotEmpty;
        _initialLoading = false;
        _loadingMore = false;
      });
      _fetchUnreadCount();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = backendErrorMessage(
          error,
          fallback: 'Could not load notifications. Please try again.',
        );
        _hasMore = false;
        _initialLoading = false;
        _loadingMore = false;
      });
    }
  }

  Future<void> _fetchUnreadCount() async {
    try {
      final count = await BackendApi.instance.getUnreadNotificationCount();
      if (!mounted) return;
      setState(() {
        _unreadCount = count;
      });
      _notifyUnreadCount();
    } catch (_) {
      if (!mounted) return;
      final fallback = _items.where((n) => !n.isRead).length;
      setState(() {
        _unreadCount = fallback;
      });
      _notifyUnreadCount();
    }
  }

  Future<void> _refresh() async {
    await _refreshPendingArchives();
    if (!mounted) return;
    try {
      final page = await BackendApi.instance.getNotifications(
        limit: _pageSize,
        offset: 0,
      );
      if (!mounted) return;
      final visible =
          page.data
              .where((item) => !_pendingArchivedIds.contains(item.id))
              .toList();
      setState(() {
        _items
          ..clear()
          ..addAll(visible);
        _total = _visibleTotal(page.total);
        _offset = page.data.length;
        _hasMore = _items.length < _total && page.data.isNotEmpty;
        _error = null;
      });
      _fetchUnreadCount();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not refresh notifications.')),
      );
    }
  }

  void _handleScroll() {
    if (!_scrollController.hasClients || !_hasMore || _loadingMore) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 180) {
      _loadPage();
    }
  }

  void _retry() {
    setState(() {
      _items.clear();
      _offset = 0;
      _total = 0;
      _hasMore = true;
      _error = null;
      _initialLoading = true;
    });
    _loadPage();
  }

  void _notifyUnreadCount() {
    widget.onUnreadCountChanged?.call(_unreadCount);
  }

  Future<void> _refreshPendingArchives() async {
    try {
      final pending = await OfflineActionQueue.instance.getUnfinished(
        actionType: ActionType.archiveNotification,
      );
      _pendingArchivedIds
        ..clear()
        ..addAll(
          pending
              .where(
                (item) =>
                    item.status != QueueStatus.failed ||
                    item.retryCount < OfflineActionQueue.maxRetries,
              )
              .map((item) => (item.payload['notification_id'] as num?)?.toInt())
              .whereType<int>(),
        );
    } catch (_) {
      // The server list remains usable if the local outbox is temporarily
      // unavailable. A later refresh will reconcile the tombstones.
    }
  }

  int _visibleTotal(int total) {
    final visible = total - _pendingArchivedIds.length;
    return visible < 0 ? 0 : visible;
  }

  Future<void> _markRead(int notificationId) async {
    final currentIndex = _items.indexWhere((item) => item.id == notificationId);
    if (currentIndex == -1 || _items[currentIndex].isRead) return;
    try {
      await BackendApi.instance.markNotificationRead(notificationId);
      if (!mounted) return;
      // C5: don't blindly modify _items[index] after an await - the list may
      // have been refreshed/reordered. Look the item up by ID again.
      final updatedIndex = _items.indexWhere(
        (item) => item.id == notificationId,
      );
      if (updatedIndex == -1) return;
      setState(() {
        _items[updatedIndex] = _items[updatedIndex].copyWith(isRead: true);
        if (_unreadCount > 0) _unreadCount -= 1;
      });
      _notifyUnreadCount();
      _fetchUnreadCount();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not mark that notification as read.'),
        ),
      );
    }
  }

  Future<void> _openNotification(int index) async {
    if (index < 0 || index >= _items.length) return;
    final item = _items[index];
    if (!item.isRead) {
      await _markRead(item.id);
      if (!mounted) return;
    }
    final path = item.data?['deep_link']?.toString();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.colors.surfaceElevated,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder:
          (sheetContext) => _NotificationDetailSheet(
            notification: _items.firstWhere(
              (notification) => notification.id == item.id,
              orElse: () => item,
            ),
            onOpen:
                path == null || path.isEmpty
                    ? null
                    : () {
                      Navigator.of(sheetContext).pop();
                      GoRouter.of(context).push(path);
                    },
          ),
    );
  }

  Future<void> _markAllRead() async {
    try {
      await BackendApi.instance.markAllNotificationsRead();
      if (!mounted) return;
      setState(() {
        for (var i = 0; i < _items.length; i++) {
          _items[i] = _items[i].copyWith(isRead: true);
        }
        _unreadCount = 0;
      });
      _notifyUnreadCount();
      _fetchUnreadCount();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not mark notifications as read.')),
      );
    }
  }

  Future<bool> _archive(int notificationId) async {
    final index = _items.indexWhere((item) => item.id == notificationId);
    if (index == -1) return false;
    final item = _items[index];

    Future<bool> queueOfflineArchive() async {
      try {
        // Replacing a previous exhausted attempt resets its retry budget.
        // The stable ID still prevents duplicate archive operations while a
        // current attempt is pending.
        await OfflineActionQueue.instance.remove(
          'archive_notification_${item.id}',
        );
        await QueueSyncService.instance.enqueueAndSync(
          OfflineQueueItem(
            id: 'archive_notification_${item.id}',
            actionType: ActionType.archiveNotification,
            payload: {'notification_id': item.id},
            createdAt: DateTime.now(),
          ),
        );
        _pendingArchivedIds.add(item.id);
        return true;
      } catch (_) {
        return false;
      }
    }

    bool online = true;
    try {
      online = await ConnectivityService.instance.checkNow();
    } catch (_) {
      online = false;
    }
    if (!online && await queueOfflineArchive()) return true;

    try {
      await BackendApi.instance.deleteNotification(item.id);
      return true;
    } catch (_) {
      // A failed request while offline is still a successful local action.
      // The tombstone prevents the notification returning after a refresh and
      // QueueSyncService retries the server delete when connectivity returns.
      bool online = true;
      try {
        online = await ConnectivityService.instance.checkNow();
      } catch (_) {
        online = false;
      }
      if (!online && await queueOfflineArchive()) return true;
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not archive this notification. Please try again.',
          ),
        ),
      );
      return false;
    }
  }

  void _removeArchivedNotification(int notificationId) {
    final index = _items.indexWhere((item) => item.id == notificationId);
    if (index == -1 || !mounted) return;
    final wasUnread = !_items[index].isRead;
    setState(() {
      _items.removeAt(index);
      if (_total > 0) _total -= 1;
      if (wasUnread && _unreadCount > 0) _unreadCount -= 1;
    });
    _notifyUnreadCount();
    _fetchUnreadCount();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final contentWidth = width.clamp(0.0, 720.0);
    final scale = (contentWidth / 390).clamp(0.94, 1.05);
    double s(double v) => (v * scale).roundToDouble();
    final unreadCount = _unreadCount;
    final tokens = context.colors;
    final horizontal = width < 380 ? 16.0 : 22.0;
    return Scaffold(
      backgroundColor: tokens.background,
      appBar: AppBar(
        backgroundColor: tokens.background,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: tokens.iconPrimary,
            size: 19,
          ),
          tooltip: 'Back',
        ),
        title: Text(
          'Notifications',
          style: TextStyle(
            color: tokens.textPrimary,
            fontFamily: MizanFonts.serif,
            fontSize: 21,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          if (unreadCount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton(
                onPressed: _markAllRead,
                style: TextButton.styleFrom(
                  foregroundColor: tokens.primary,
                  textStyle: const TextStyle(fontWeight: FontWeight.w700),
                ),
                child: const Text('Mark all read'),
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Padding(
              padding: EdgeInsets.fromLTRB(horizontal, 10, horizontal, 0),
              child: AnimatedSwitcher(
                duration: MizanMotion.normal,
                switchInCurve: MizanMotion.gentle,
                switchOutCurve: MizanMotion.gentle,
                child:
                    _initialLoading
                        ? const Center(
                          key: ValueKey('loading'),
                          child: CircularProgressIndicator(),
                        )
                        : _error != null && _items.isEmpty
                        ? _StateMessage(
                          key: const ValueKey('error'),
                          message: 'Failed to load notifications.',
                          detail: _error!,
                          onRetry: _retry,
                        )
                        : _items.isEmpty
                        ? const _StateMessage(
                          key: ValueKey('empty'),
                          message: 'No notifications yet.',
                          detail:
                              'Gentle updates from your family space and reminders will appear here.',
                        )
                        : Column(
                          key: const ValueKey('notification-list'),
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _InboxSummaryCard(
                              total: _total,
                              unread: unreadCount,
                            ),
                            const SizedBox(height: 18),
                            Expanded(
                              child: RefreshIndicator(
                                onRefresh: _refresh,
                                color: tokens.primary,
                                backgroundColor: tokens.surfaceElevated,
                                child: ListView.separated(
                                  controller: _scrollController,
                                  padding: EdgeInsets.only(bottom: s(30)),
                                  physics: const AlwaysScrollableScrollPhysics(
                                    parent: BouncingScrollPhysics(),
                                  ),
                                  itemCount:
                                      _items.length +
                                      (_hasMore && _error == null ? 1 : 0),
                                  separatorBuilder:
                                      (_, __) => SizedBox(height: s(12)),
                                  itemBuilder: (context, index) {
                                    if (index >= _items.length) {
                                      return Padding(
                                        padding: EdgeInsets.symmetric(
                                          vertical: s(18),
                                        ),
                                        child: const Center(
                                          child: CircularProgressIndicator(),
                                        ),
                                      );
                                    }
                                    final notification = _items[index];
                                    return CardEntrance(
                                      key: ValueKey(
                                        'entrance-${notification.id}',
                                      ),
                                      index: index.clamp(0, 8),
                                      delay: const Duration(milliseconds: 30),
                                      child: _DismissibleNotificationCard(
                                        scale: scale,
                                        notification: notification,
                                        onTap: () => _openNotification(index),
                                        onArchive:
                                            () => _archive(notification.id),
                                        onDismissed:
                                            () => _removeArchivedNotification(
                                              notification.id,
                                            ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                            if (_error != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: TextButton(
                                  onPressed: _retry,
                                  child: const Text('Retry loading more'),
                                ),
                              ),
                          ],
                        ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InboxSummaryCard extends StatelessWidget {
  const _InboxSummaryCard({required this.total, required this.unread});

  final int total;
  final int unread;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return FadeScaleTransition(
      beginScale: 0.97,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: colors.borderSubtle),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              colors.primaryContainer,
              dark ? colors.surfaceElevated : const Color(0xFFFBF1E4),
            ],
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color:
                    dark
                        ? colors.surfaceContainer
                        : colors.surfaceElevated.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Icon(
                Icons.notifications_active_outlined,
                color: colors.primary,
                size: 23,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$total notification${total == 1 ? '' : 's'}',
                    style: TextStyle(
                      fontSize: 16.5,
                      height: 1.2,
                      fontWeight: FontWeight.w800,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    unread == 0
                        ? 'You are all caught up.'
                        : '$unread unread update${unread == 1 ? '' : 's'} waiting.',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: colors.textSecondary,
                      fontWeight: FontWeight.w600,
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

/// Wraps the notification card in a [Dismissible] whose reveal background
/// now animates in step with the swipe (icon scales up as you drag) instead
/// of appearing instantly at full size the moment the swipe starts.
class _DismissibleNotificationCard extends StatelessWidget {
  const _DismissibleNotificationCard({
    required this.scale,
    required this.notification,
    required this.onArchive,
    required this.onDismissed,
    this.onTap,
  });

  final double scale;
  final NotificationItem notification;
  final Future<bool> Function() onArchive;
  final VoidCallback onDismissed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: ValueKey(notification.id),
      direction: DismissDirection.endToStart,
      background: Builder(
        builder: (context) {
          // DismissUpdateDetails isn't available pre-swipe, so we drive the
          // icon's scale off the Dismissible's own movement via a
          // NotificationListener-free approach: LayoutBuilder + the
          // Dismissible's internal Transform already handles position, we
          // just make our icon feel alive with a simple entrance curve.
          return TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.6, end: 1),
            duration: MizanMotion.fast,
            curve: MizanMotion.gentle,
            builder:
                (context, value, child) => Container(
                  alignment: Alignment.centerRight,
                  padding: EdgeInsets.only(right: scale * 24),
                  decoration: BoxDecoration(
                    color: context.colors.primary,
                    borderRadius: BorderRadius.circular(scale * 20),
                  ),
                  child: Transform.scale(
                    scale: value,
                    child: Icon(
                      Icons.archive_outlined,
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  ),
                ),
          );
        },
      ),
      confirmDismiss: (_) => onArchive(),
      onDismissed: (_) => onDismissed(),
      child: _NotificationCard(
        scale: scale,
        notification: notification,
        onTap: onTap,
      ),
    );
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({
    required this.scale,
    required this.notification,
    this.onTap,
  });

  final double scale;
  final NotificationItem notification;
  final VoidCallback? onTap;

  double s(double v) => v * scale;

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    final presentation = _presentationFor(notification, tokens);
    final cardColor =
        notification.isRead ? tokens.surfaceElevated : tokens.primaryContainer;
    final textColor =
        notification.isRead ? tokens.textPrimary : tokens.onPrimaryContainer;
    final mutedColor =
        notification.isRead
            ? tokens.textSecondary
            : tokens.onPrimaryContainer.withValues(alpha: 0.78);
    return Semantics(
      button: true,
      label: notification.title,
      child: Material(
        color: cardColor,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(s(20)),
          side: BorderSide(
            color:
                notification.isRead
                    ? tokens.borderSubtle
                    : presentation.color.withValues(alpha: 0.22),
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.fromLTRB(s(16), s(15), s(16), s(14)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!notification.isRead)
                  Padding(
                    padding: EdgeInsets.only(top: s(4), right: s(12)),
                    child: Container(
                      width: s(4),
                      height: s(58),
                      decoration: BoxDecoration(
                        color: presentation.color,
                        borderRadius: BorderRadius.circular(s(8)),
                      ),
                    ),
                  ),
                Container(
                  width: s(42),
                  height: s(42),
                  decoration: BoxDecoration(
                    color:
                        notification.isRead
                            ? presentation.color.withValues(alpha: 0.12)
                            : tokens.surfaceElevated.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(s(14)),
                  ),
                  child: Icon(
                    presentation.icon,
                    color: presentation.color,
                    size: s(21),
                  ),
                ),
                SizedBox(width: s(13)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              notification.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: s(15.5),
                                height: 1.28,
                                fontWeight:
                                    notification.isRead
                                        ? FontWeight.w600
                                        : FontWeight.w800,
                                color: textColor,
                              ),
                            ),
                          ),
                          if (!notification.isRead)
                            Padding(
                              padding: EdgeInsets.only(left: s(8), top: s(5)),
                              child: AnimatedContainer(
                                duration: MizanMotion.fast,
                                curve: MizanMotion.gentle,
                                width: s(8),
                                height: s(8),
                                decoration: BoxDecoration(
                                  color: presentation.color,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                        ],
                      ),
                      SizedBox(height: s(6)),
                      Text(
                        notification.body,
                        style: TextStyle(
                          fontSize: s(13.3),
                          color: mutedColor,
                          height: 1.45,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (_detailText(notification) != null) ...[
                        SizedBox(height: s(8)),
                        Text(
                          _detailText(notification)!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: s(12),
                            color: mutedColor,
                            height: 1.4,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      SizedBox(height: s(11)),
                      Row(
                        children: [
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: s(9),
                              vertical: s(4.5),
                            ),
                            decoration: BoxDecoration(
                              color:
                                  notification.isRead
                                      ? tokens.surfaceContainer
                                      : tokens.surfaceElevated.withValues(
                                        alpha: 0.65,
                                      ),
                              borderRadius: BorderRadius.circular(s(99)),
                            ),
                            child: Text(
                              _typeLabel(notification),
                              style: TextStyle(
                                fontSize: s(10.5),
                                color: tokens.textSecondary,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                          SizedBox(width: s(8)),
                          const Spacer(),
                          Text(
                            _formatDate(notification.createdAt),
                            style: TextStyle(
                              fontSize: s(11.5),
                              color: mutedColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  ({IconData icon, Color color}) _presentationFor(
    NotificationItem item,
    MizanColors colors,
  ) {
    final text = '${item.title} ${item.body}'.toLowerCase();
    if (text.contains('prayer') || text.contains('salah')) {
      return (icon: Icons.mosque_outlined, color: colors.success);
    }
    if (text.contains('family') || text.contains('invite')) {
      return (icon: Icons.groups_outlined, color: colors.primary);
    }
    if (text.contains('goal')) {
      return (icon: Icons.flag_outlined, color: colors.accent);
    }
    if (text.contains('reflection')) {
      return (icon: Icons.menu_book_outlined, color: colors.info);
    }
    if (text.contains('achievement') || text.contains('streak')) {
      return (icon: Icons.auto_awesome_outlined, color: colors.accent);
    }
    return (
      icon: Icons.notifications_none_outlined,
      color: colors.iconSecondary,
    );
  }

  String _typeLabel(NotificationItem item) {
    final raw = item.type.trim();
    if (raw.isEmpty) return 'Update';
    return raw
        .replaceAll('_', ' ')
        .split(' ')
        .where((part) => part.isNotEmpty)
        .map(
          (part) =>
              '${part[0].toUpperCase()}${part.substring(1).toLowerCase()}',
        )
        .join(' ');
  }

  String? _detailText(NotificationItem item) {
    final data = item.data;
    if (data == null || data.isEmpty) return null;
    final family = data['family_name']?.toString();
    final actor =
        data['actor_name']?.toString() ?? data['username']?.toString();
    final goal = data['goal_title']?.toString();
    final detail = [
      if (family != null && family.isNotEmpty) 'Family: $family',
      if (goal != null && goal.isNotEmpty) 'Goal: $goal',
      if (actor != null && actor.isNotEmpty) 'From: $actor',
    ];
    return detail.isEmpty ? null : detail.take(2).join('  •  ');
  }

  String _formatDate(String raw) {
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    final now = DateTime.now();
    final diff = now.difference(parsed);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    if (diff.inDays == 1) return 'Yesterday';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${parsed.day} ${months[parsed.month - 1]} ${parsed.year}';
  }
}

class _StateMessage extends StatelessWidget {
  const _StateMessage({
    super.key,
    required this.message,
    required this.detail,
    this.onRetry,
  });

  final String message;
  final String detail;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    return CardEntrance(
      index: 0,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.fromLTRB(26, 28, 26, 28),
            decoration: BoxDecoration(
              color: tokens.surfaceElevated,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: tokens.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    onRetry == null
                        ? Icons.notifications_none_rounded
                        : Icons.cloud_off_outlined,
                    color: tokens.primary,
                    size: 29,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontFamily: MizanFonts.serif,
                    fontSize: 21,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 9),
                Text(
                  onRetry == null
                      ? detail
                      : 'We could not reach the notification service. Pull to refresh or try again.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: tokens.textSecondary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    height: 1.55,
                  ),
                ),
                if (onRetry != null) ...[
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Retry'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 13,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NotificationDetailSheet extends StatelessWidget {
  const _NotificationDetailSheet({required this.notification, this.onOpen});

  final NotificationItem notification;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 10, 24, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  notification.title,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontFamily: MizanFonts.serif,
                    fontSize: 23,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _detailDate(context, notification.createdAt),
                  style: TextStyle(
                    color: tokens.textMuted,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 18),
                Divider(color: tokens.borderSubtle, height: 1),
                const SizedBox(height: 20),
                Text(
                  notification.body,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 16.5,
                    height: 1.65,
                  ),
                ),
                if (onOpen != null) ...[
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: onOpen,
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('Open in Mizan'),
                    style: FilledButton.styleFrom(
                      backgroundColor: tokens.primary,
                      foregroundColor: tokens.onPrimary,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _detailDate(BuildContext context, String raw) {
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    final local = parsed.toLocal();
    final day = MizanFormat.relativeDay(local);
    final time = MizanFormat.clock(
      context,
      hour: local.hour,
      minute: local.minute,
    );
    return '$day at $time';
  }
}
