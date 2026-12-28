import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../../core/theme/theme_extensions.dart';
import '../../../services/backend_api.dart';
import '../../../services/quran_download_service.dart';
import '../../../widgets/mizan_async_state.dart';
import 'quran_data.dart';
import '../reflection_action_suggestion.dart';
import 'package:sadaqah_jar/core/theme/mizan_fonts.dart';

class QuranTab extends StatefulWidget {
  const QuranTab({super.key, this.initialSurahId, this.initialPage});

  final int? initialSurahId;
  final int? initialPage;

  @override
  State<QuranTab> createState() => _QuranTabState();
}

class _QuranTabState extends State<QuranTab>
    with SingleTickerProviderStateMixin {
  late final TabController _controller;
  final _repo = QuranRepository.instance;
  QuranProgress _progress = const QuranProgress(
    surahId: 1,
    verseKey: '1:1',
    page: 1,
  );
  bool _offlineReady = false;
  bool _downloadStarted = false;
  bool _hasProgress = false;
  bool _openedInitialSurah = false;
  Set<int> _downloadedSurahs = <int>{};
  Map<int, SurahDownloadStatus> _surahStatuses = <int, SurahDownloadStatus>{};
  Map<int, QuranProgress> _surahPositions = <int, QuranProgress>{};
  int _pollTicks = 0;
  StreamSubscription<QuranDownloadStatus>? _downloadSubscription;
  StreamSubscription<SurahDownloadStatus>? _surahDownloadSubscription;
  Timer? _downloadPoller;
  String? _loadError;
  late Future<List<QuranSurah>> _surahsFuture;

  @override
  void initState() {
    super.initState();
    _controller = TabController(length: 4, vsync: this);
    _surahsFuture = _repo.surahs();
    _restore();
    _downloadSubscription = _repo.downloadStatus.listen((status) {
      if (!mounted) return;
      if (status.state == QuranDownloadState.complete) {
        setState(() {
          _offlineReady = true;
          _downloadStarted = false;
          _surahsFuture = _repo.surahs();
        });
        unawaited(_refreshReadingState());
      } else if (status.state != QuranDownloadState.downloading &&
          status.state != QuranDownloadState.queued) {
        setState(() => _downloadStarted = false);
      }
    });
    _surahDownloadSubscription = _repo.surahDownloadStatus.listen((status) {
      if (!mounted) return;
      setState(() {
        _surahStatuses = {..._surahStatuses, status.surahId: status};
        if (status.state == SurahDownloadState.downloaded) {
          _downloadedSurahs = {..._downloadedSurahs, status.surahId};
        }
      });
      if (status.state == SurahDownloadState.downloaded) {
        unawaited(_refreshReadingState());
      }
    });
    _downloadPoller = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!_downloadStarted) return;
      await _repo.refreshPersistedDownloadStatus();
      // The background worker may complete individual chapters between global
      // status ticks; refresh the saved/continue state periodically too.
      _pollTicks++;
      if (_pollTicks % 3 == 0) await _refreshReadingState();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _downloadSubscription?.cancel();
    _surahDownloadSubscription?.cancel();
    _downloadPoller?.cancel();
    super.dispose();
  }

  Future<void> _refreshReadingState() async {
    try {
      final hasProgress = await _repo.hasSavedProgress();
      final downloaded = await _repo.completedSurahIds();
      final positions = await _repo.allSurahProgress();
      if (!mounted) return;
      setState(() {
        _hasProgress = hasProgress;
        _downloadedSurahs = downloaded;
        _surahPositions = positions;
        _surahStatuses = {
          ..._surahStatuses,
          for (final id in downloaded)
            id: SurahDownloadStatus(
              surahId: id,
              state: SurahDownloadState.downloaded,
              completed: 1,
              total: 1,
              message: 'Saved for offline reading',
            ),
        };
      });
    } catch (_) {}
  }

  Future<void> _restore() async {
    try {
      final progress = await _repo.loadProgress();
      final ready = await _repo.isOfflineReady();
      final downloadStatus = await _repo.loadDownloadStatus();
      final hasProgress = await _repo.hasSavedProgress();
      final downloaded = await _repo.completedSurahIds();
      final positions = await _repo.allSurahProgress();
      if (!mounted) return;
      _repo.emitDownloadStatus(downloadStatus);
      setState(() {
        _progress = progress;
        _offlineReady = ready;
        _hasProgress = hasProgress;
        _downloadedSurahs = downloaded;
        _surahPositions = positions;
        _surahStatuses = {
          for (final id in downloaded)
            id: SurahDownloadStatus(
              surahId: id,
              state: SurahDownloadState.downloaded,
              completed: 1,
              total: 1,
              message: 'Saved for offline reading',
            ),
        };
        _downloadStarted =
            downloadStatus.state == QuranDownloadState.queued ||
            downloadStatus.state == QuranDownloadState.downloading;
      });
      _openInitialSurahIfNeeded();
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadError =
              'Quran data could not be loaded yet. Check your connection and try again.';
        });
      }
    }
  }

  void _openInitialSurahIfNeeded() {
    final surahId = widget.initialSurahId;
    if (_openedInitialSurah || surahId == null) return;
    _openedInitialSurah = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openSurah(surahId, page: widget.initialPage);
    });
  }

  Future<void> _startDownload() async {
    if (_downloadStarted) return;
    setState(() => _downloadStarted = true);
    try {
      await QuranDownloadService.instance.enqueue();
      await _repo.refreshPersistedDownloadStatus();
    } catch (error) {
      _downloadStarted = false;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Quran download paused. Your completed files were kept. Tap retry when the connection is stable.',
          ),
        ),
      );
    }
  }

  Future<void> _openSurah(int surahId, {int? page}) async {
    if (!mounted) return;
    // Opening a surah that is not saved yet starts its background download
    // immediately. The reader uses cached text when available, or the same
    // in-flight download, and its Mushaf pages continue saving behind it.
    final downloaded =
        _downloadedSurahs.contains(surahId) ||
        await _repo.isSurahAvailableOffline(surahId);
    if (!mounted) return;
    if (!downloaded) {
      unawaited(QuranDownloadService.instance.requestSurahDownload(surahId));
    }
    QuranProgress? saved;
    final stored = await _repo.loadSurahProgress(surahId);
    if (!mounted) return;
    if (page == null) {
      // Resume the exact place this surah was left, instead of forcing every
      // visit back to its first page.
      saved = stored;
      if (saved == null) {
        final surah = await _repo.surahById(surahId);
        if (!mounted) return;
        page = surah?.firstPage;
      }
    } else if (stored != null && stored.page == page) {
      // The continue card opens by page; keep its exact verse on that page so
      // continuous and ayah modes scroll back to the same ayah too.
      saved = stored;
    }
    if (!mounted) return;
    final progress = await Navigator.of(context).push<QuranProgress>(
      PageRouteBuilder<QuranProgress>(
        opaque: false,
        barrierColor: context.colors.scrim.withValues(alpha: 0.18),
        transitionDuration: const Duration(milliseconds: 360),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder:
            (_, animation, __) => SlideTransition(
              position: Tween(
                begin: const Offset(0, 1),
                end: Offset.zero,
              ).animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
              ),
              child: QuranReaderOverlay(
                surahId: surahId,
                initialPage: page ?? saved?.page,
                initialVerseKey: saved?.verseKey,
              ),
            ),
      ),
    );
    final updatedProgress = progress ?? await _repo.loadProgress();
    if (!mounted) return;
    setState(() => _progress = updatedProgress);
    await _refreshReadingState();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<QuranSurah>>(
      future: _surahsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const MizanLoadingState(label: 'Loading your Quran...');
        }
        if (snapshot.hasError || _loadError != null) {
          return _QuranUnavailableState(
            message: _loadError ?? 'Quran data could not be loaded yet.',
            onRetry: () {
              setState(() {
                _loadError = null;
                _surahsFuture = _repo.surahs();
              });
              _restore();
            },
          );
        }
        final surahs = snapshot.data ?? const <QuranSurah>[];
        final currentMatches = surahs.where(
          (surah) => surah.id == _progress.surahId,
        );
        final current = currentMatches.isEmpty ? null : currentMatches.first;
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          physics: const BouncingScrollPhysics(),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _ContinueCard(
                    surah: current,
                    progress: _progress,
                    hasProgress: _hasProgress,
                    offlineReady: _offlineReady,
                    onTap:
                        current == null
                            ? null
                            : () => _openSurah(
                              _progress.surahId,
                              page: _progress.page,
                            ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _DownloadProgressCard(
                    offlineReady: _offlineReady,
                    onDownload: _startDownload,
                    onCancel: QuranDownloadService.instance.cancel,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _QuranSegments(controller: _controller),
            SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.62,
              child: TabBarView(
                controller: _controller,
                children: [
                  _SurahList(
                    surahs: surahs,
                    downloadedSurahs: _downloadedSurahs,
                    statuses: _surahStatuses,
                    positions: _surahPositions,
                    onOpen: (surah) => _openSurah(surah.id),
                  ),
                  _AsyncRangeList(
                    load: _repo.juzItems,
                    icon: Icons.view_agenda_outlined,
                    onOpen:
                        (item) =>
                            _openSurah(item.startSurahId, page: item.startPage),
                  ),
                  _AsyncRangeList(
                    load: _repo.hizbItems,
                    icon: Icons.density_medium_rounded,
                    onOpen:
                        (item) =>
                            _openSurah(item.startSurahId, page: item.startPage),
                  ),
                  _AsyncRangeList(
                    load: _repo.pageItems,
                    icon: Icons.chrome_reader_mode_outlined,
                    onOpen:
                        (item) =>
                            _openSurah(item.startSurahId, page: item.startPage),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _QuranUnavailableState extends StatelessWidget {
  const _QuranUnavailableState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.menu_book_outlined, size: 44, color: colors.primary),
            const SizedBox(height: 14),
            Text(
              'Your Quran is safe',
              style: TextStyle(
                color: colors.textPrimary,
                fontFamily: MizanFonts.serif,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textSecondary, height: 1.45),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DownloadProgressCard extends StatelessWidget {
  const _DownloadProgressCard({
    required this.offlineReady,
    required this.onDownload,
    required this.onCancel,
  });

  final bool offlineReady;
  final VoidCallback onDownload;
  final Future<void> Function() onCancel;

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    return StreamBuilder<QuranDownloadStatus>(
      stream: QuranRepository.instance.downloadStatus,
      builder: (context, snapshot) {
        final status = snapshot.data;
        final downloading = status?.state == QuranDownloadState.downloading;
        final queued = status?.state == QuranDownloadState.queued;
        final waiting = status?.state == QuranDownloadState.waitingForNetwork;
        final active = downloading || queued || waiting;
        final failed = status?.state == QuranDownloadState.failed;
        final paused = status?.state == QuranDownloadState.paused;
        final cancelled = status?.state == QuranDownloadState.cancelled;
        final resumable = failed || paused || cancelled;
        return Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap: offlineReady || active ? null : onDownload,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              constraints: const BoxConstraints(minHeight: 104),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: tokens.surfaceElevated,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color:
                      resumable
                          ? tokens.warning.withValues(alpha: 0.45)
                          : tokens.borderSubtle,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        offlineReady
                            ? Icons.offline_pin_rounded
                            : resumable
                            ? Icons.cloud_off_rounded
                            : Icons.cloud_download_outlined,
                        color: resumable ? tokens.warning : tokens.primary,
                        size: 20,
                      ),
                      const Spacer(),
                      if (active)
                        InkResponse(
                          onTap: onCancel,
                          radius: 18,
                          child: Tooltip(
                            message: 'Pause download',
                            child: Icon(
                              Icons.pause_circle_outline_rounded,
                              size: 20,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    offlineReady
                        ? 'Saved offline'
                        : failed
                        ? 'Retry download'
                        : paused
                        ? 'Resume download'
                        : cancelled
                        ? 'Resume download'
                        : queued
                        ? 'Preparing download'
                        : waiting
                        ? 'Waiting for internet'
                        : downloading
                        ? 'Downloading · ${status!.percent}%'
                        : 'Download Quran',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w900,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 5),
                  if (active || resumable) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        minHeight: 5,
                        value: status!.progress.clamp(0.0, 1.0),
                        color: resumable ? tokens.warning : tokens.primary,
                        backgroundColor: tokens.surfaceContainerHigh,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      waiting
                          ? 'Will resume when online'
                          : resumable
                          ? 'Tap to resume • ${status.completed} saved'
                          : '${status.completed} of ${status.total} ready',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color:
                            resumable ? tokens.warning : tokens.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ] else
                    Text(
                      offlineReady
                          ? 'Text and Mushaf pages saved'
                          : 'Save Mushaf pages for offline',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 11.5,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({
    required this.surah,
    required this.progress,
    required this.hasProgress,
    required this.offlineReady,
    required this.onTap,
  });

  final QuranSurah? surah;
  final QuranProgress progress;
  final bool hasProgress;
  final bool offlineReady;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 104),
      child: Material(
        color: tokens.surfaceElevated,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.menu_book_rounded, color: tokens.primary, size: 20),
                const SizedBox(height: 10),
                Text(
                  'Continue',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontFamily: MizanFonts.serif,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  surah == null ? 'Start Quran' : surah!.nameTransliteration,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tokens.primary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  hasProgress
                      ? '${progress.verseKey} · page ${progress.page}'
                      : offlineReady
                      ? 'Quran saved offline'
                      : 'Tap to begin reading',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tokens.textSecondary,
                    fontSize: 11,
                    height: 1.25,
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

class _QuranSegments extends StatelessWidget {
  const _QuranSegments({required this.controller});
  final TabController controller;

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    return Container(
      height: 46,
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: tokens.primaryContainer,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.border),
      ),
      child: TabBar(
        controller: controller,
        dividerColor: Colors.transparent,
        indicatorSize: TabBarIndicatorSize.tab,
        indicator: BoxDecoration(
          color: context.colors.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
        ),
        labelColor: tokens.textPrimary,
        unselectedLabelColor: tokens.textSecondary,
        labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
        tabs: const [
          Tab(text: 'Surah'),
          Tab(text: 'Juz'),
          Tab(text: 'Hizb'),
          Tab(text: 'Page'),
        ],
      ),
    );
  }
}

class _SurahList extends StatelessWidget {
  const _SurahList({
    required this.surahs,
    required this.downloadedSurahs,
    required this.statuses,
    required this.positions,
    required this.onOpen,
  });
  final List<QuranSurah> surahs;
  final Set<int> downloadedSurahs;
  final Map<int, SurahDownloadStatus> statuses;
  final Map<int, QuranProgress> positions;
  final ValueChanged<QuranSurah> onOpen;

  @override
  Widget build(BuildContext context) {
    if (surahs.isEmpty) return const _UnavailableList();
    return ListView.separated(
      padding: const EdgeInsets.only(top: 4, bottom: 20),
      itemCount: surahs.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final surah = surahs[index];
        final status = statuses[surah.id];
        final downloaded =
            downloadedSurahs.contains(surah.id) ||
            status?.state == SurahDownloadState.downloaded;
        final saved = positions[surah.id];
        final downloading =
            status != null &&
            status.state == SurahDownloadState.downloading &&
            !downloaded;
        final meta =
            downloaded && saved != null
                ? 'Continue at ${saved.verseKey} · p.${saved.page}'
                : '${surah.versesCount} verses · pages ${surah.firstPage}-${surah.lastPage}';
        return _BrowseTile(
          number: surah.id,
          title: surah.nameTransliteration,
          arabic: surah.nameArabic,
          subtitle: '${surah.nameEnglish} · ${surah.revelationPlace}',
          meta: meta,
          trailingStatus: _SurahDownloadBadge(
            status: status,
            downloaded: downloaded,
          ),
          progress: downloading ? status.progress : null,
          onTap: () => onOpen(surah),
        );
      },
    );
  }
}

class _SurahDownloadBadge extends StatelessWidget {
  const _SurahDownloadBadge({required this.status, required this.downloaded});

  final SurahDownloadStatus? status;
  final bool downloaded;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final state = status?.state;
    late final Widget icon;
    late final String label;
    late final Color color;
    if (downloaded || state == SurahDownloadState.downloaded) {
      icon = Icon(Icons.offline_pin_rounded, size: 12, color: colors.primary);
      label = 'Saved';
      color = colors.primary;
    } else if (state == SurahDownloadState.downloading) {
      icon = SizedBox(
        width: 11,
        height: 11,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          value: (status?.progress ?? 0) > 0 ? status!.progress : null,
          color: colors.primary,
        ),
      );
      label = '${status?.percent ?? 0}%';
      color = colors.primary;
    } else if (state == SurahDownloadState.waitingForNetwork) {
      icon = Icon(Icons.wifi_off_rounded, size: 12, color: colors.warning);
      label = 'Waiting';
      color = colors.warning;
    } else if (state == SurahDownloadState.paused) {
      icon = Icon(
        Icons.pause_circle_outline_rounded,
        size: 12,
        color: colors.primary,
      );
      label = 'Paused';
      color = colors.primary;
    } else if (state == SurahDownloadState.failed) {
      icon = Icon(Icons.sync_problem_rounded, size: 12, color: colors.warning);
      label = 'Retry';
      color = colors.warning;
    } else {
      icon = Icon(
        Icons.cloud_download_outlined,
        size: 12,
        color: colors.textSecondary,
      );
      label = 'Download';
      color = colors.textSecondary;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon,
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AsyncRangeList extends StatefulWidget {
  const _AsyncRangeList({
    required this.load,
    required this.icon,
    required this.onOpen,
  });
  final Future<List<QuranRangeItem>> Function() load;
  final IconData icon;
  final ValueChanged<QuranRangeItem> onOpen;

  @override
  State<_AsyncRangeList> createState() => _AsyncRangeListState();
}

class _AsyncRangeListState extends State<_AsyncRangeList> {
  late Future<List<QuranRangeItem>> _future = widget.load();

  @override
  void didUpdateWidget(covariant _AsyncRangeList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.load != widget.load) _future = widget.load();
  }

  void _retry() => setState(() {
    _future = widget.load();
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<List<QuranRangeItem>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const MizanLoadingState(label: 'Loading Quran sections...');
      }
      if (snapshot.hasError) {
        return MizanErrorState(
          title: 'Could not load this section',
          message: 'Your Quran is safe. Check your connection and try again.',
          onRetry: _retry,
        );
      }
      final items = snapshot.data ?? const <QuranRangeItem>[];
      if (items.isEmpty) return const _UnavailableList();
      return ListView.separated(
        padding: const EdgeInsets.only(top: 4, bottom: 20),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final item = items[index];
          return _BrowseTile(
            number: item.number,
            icon: widget.icon,
            title: item.title,
            arabic: '${item.number}',
            subtitle: item.subtitle,
            meta: item.rangeLabel,
            onTap: () => widget.onOpen(item),
          );
        },
      );
    },
  );
}

class _UnavailableList extends StatelessWidget {
  const _UnavailableList();

  @override
  Widget build(BuildContext context) => const MizanEmptyState(
    icon: Icons.menu_book_outlined,
    title: 'No Quran sections yet',
    message: 'Start the download to make Quran reading available offline.',
  );
}

class _BrowseTile extends StatelessWidget {
  const _BrowseTile({
    required this.number,
    required this.title,
    required this.arabic,
    required this.subtitle,
    required this.meta,
    required this.onTap,
    this.icon,
    this.trailingStatus,
    this.progress,
  });
  final int number;
  final String title;
  final String arabic;
  final String subtitle;
  final String meta;
  final VoidCallback onTap;
  final IconData? icon;
  final Widget? trailingStatus;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    return Material(
      color: tokens.surfaceElevated,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: tokens.primaryContainer,
                  shape: BoxShape.circle,
                  border: Border.all(color: tokens.border),
                ),
                child: Center(
                  child:
                      icon == null
                          ? Text(
                            '$number',
                            style: TextStyle(
                              color: tokens.primary,
                              fontWeight: FontWeight.w900,
                            ),
                          )
                          : Icon(icon, color: tokens.primary, size: 20),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontFamily: MizanFonts.serif,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.primary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (progress != null) ...[
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          minHeight: 4,
                          value: progress!.clamp(0.0, 1.0),
                          color: tokens.primary,
                          backgroundColor: tokens.surfaceContainerHigh,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 96),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      arabic,
                      maxLines: 1,
                      textDirection: TextDirection.rtl,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (trailingStatus != null) ...[
                      const SizedBox(height: 6),
                      trailingStatus!,
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class QuranReaderOverlay extends StatefulWidget {
  const QuranReaderOverlay({
    super.key,
    required this.surahId,
    this.initialPage,
    this.initialVerseKey,
  });
  final int surahId;
  final int? initialPage;
  final String? initialVerseKey;

  @override
  State<QuranReaderOverlay> createState() => _QuranReaderOverlayState();
}

class _QuranReaderOverlayState extends State<QuranReaderOverlay> {
  final _repo = QuranRepository.instance;
  final _player = AudioPlayer();
  QuranSettings _settings = QuranSettings.defaults;
  late int _page = widget.initialPage ?? 1;
  String? _currentVerseKey;
  bool _hasLoadedOnce = false;
  String? _playingVerse;
  bool _translationRevealed = false;
  List<QuranVerse> _currentVerses = const [];
  bool _continuousPlayback = false;
  bool _audioPaused = false;
  bool _audioTrayOpen = false;
  bool _audioDownloading = false;
  Timer? _settingsSaveTimer;
  Timer? _progressSaveTimer;
  QuranProgress? _pendingProgress;
  StreamSubscription<void>? _playerCompleteSubscription;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  StreamSubscription<SurahDownloadStatus>? _surahDownloadSubscription;
  SurahDownloadStatus? _surahDownloadStatus;
  StreamSubscription<QuranDownloadStatus>? _globalDownloadSubscription;
  late Future<(QuranSurah?, List<QuranVerse>)> _readerFuture;

  @override
  void initState() {
    super.initState();
    _currentVerseKey = widget.initialVerseKey;
    _surahDownloadStatus = _repo.latestSurahStatus(widget.surahId);
    _readerFuture = _readerData();
    _bootstrapDownload();
    _surahDownloadSubscription = _repo.surahDownloadStatus.listen((status) {
      if (!mounted || status.surahId != widget.surahId) return;
      setState(() => _surahDownloadStatus = status);
      if (status.state == SurahDownloadState.downloaded &&
          (!_hasLoadedOnce || _currentVerses.isEmpty)) {
        _reloadReader();
      }
    });
    _globalDownloadSubscription = _repo.downloadStatus.listen((status) {
      if (!mounted) return;
      if (status.state == QuranDownloadState.complete &&
          (!_hasLoadedOnce || _currentVerses.isEmpty)) {
        _reloadReader();
      }
    });
    _repo.loadSettings().then((settings) {
      if (mounted) setState(() => _settings = settings);
    });
    _playerCompleteSubscription = _player.onPlayerComplete.listen(
      (_) => _playNextVerse(),
    );
    _playerStateSubscription = _player.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      if (state == PlayerState.stopped || state == PlayerState.completed) {
        setState(() => _audioPaused = false);
      }
    });
  }

  Future<void> _bootstrapDownload() async {
    try {
      if (await _repo.isSurahAvailableOffline(widget.surahId)) return;
      if (!mounted) return;
      unawaited(
        QuranDownloadService.instance.requestSurahDownload(widget.surahId),
      );
    } catch (_) {}
  }

  void _reloadReader() {
    if (!mounted) return;
    setState(() {
      _readerFuture = _readerData();
    });
  }

  void _scheduleProgressSave(QuranProgress progress) {
    _pendingProgress = progress;
    if (_progressSaveTimer?.isActive ?? false) return;
    _progressSaveTimer = Timer(const Duration(milliseconds: 500), () {
      final next = _pendingProgress;
      _pendingProgress = null;
      if (next != null) {
        unawaited(_repo.saveProgress(next).catchError((_) {}));
      }
    });
  }

  void _onVisibleVerse(QuranVerse verse) {
    _currentVerseKey = verse.key;
    if (_page != verse.page) _page = verse.page;
    _scheduleProgressSave(
      QuranProgress(
        surahId: verse.surahId,
        verseKey: verse.key,
        page: verse.page,
      ),
    );
  }

  void _onMushafProgress(QuranProgress progress) {
    if (!mounted) return;
    _currentVerseKey = progress.verseKey;
    if (_page != progress.page) setState(() => _page = progress.page);
  }

  @override
  void dispose() {
    _settingsSaveTimer?.cancel();
    _progressSaveTimer?.cancel();
    final pending = _pendingProgress;
    if (pending != null) {
      unawaited(_repo.saveProgress(pending).catchError((_) {}));
    }
    _playerCompleteSubscription?.cancel();
    _playerStateSubscription?.cancel();
    _surahDownloadSubscription?.cancel();
    _globalDownloadSubscription?.cancel();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<(QuranSurah?, List<QuranVerse>)>(
    future: _readerFuture,
    builder: (context, snapshot) {
      final tokens = context.colors;
      final surah = snapshot.data?.$1;
      final verses = snapshot.data?.$2 ?? const <QuranVerse>[];
      _currentVerses = verses;
      final isMushaf = _settings.readingMode == QuranReadingMode.mushaf;
      final title =
          surah == null
              ? 'Quran'
              : '${surah.nameArabic} - ${surah.nameTransliteration}';
      void back() {
        final fallback =
            verses.where((verse) => verse.page == _page).firstOrNull ??
            (verses.isEmpty ? null : verses.first);
        Navigator.of(context).pop(
          QuranProgress(
            surahId: widget.surahId,
            verseKey: _currentVerseKey ?? fallback?.key ?? '1:1',
            page: _page,
          ),
        );
      }

      final topBar = _ReaderTopBar(
        title: title,
        mode: _settings.readingMode,
        isMushaf: isMushaf,
        translationRevealed: _translationRevealed,
        audioOpen: _audioTrayOpen,
        onBack: back,
        onMode: _toggleMode,
        onSettings: _openSettings,
        onTranslation:
            () => setState(() => _translationRevealed = !_translationRevealed),
        onAudio: () => setState(() => _audioTrayOpen = !_audioTrayOpen),
      );
      final player = _MiniPlayer(
        reciter: _settings.reciter,
        playingVerse: _playingVerse,
        continuousPlayback: _continuousPlayback,
        paused: _audioPaused,
        downloading: _audioDownloading,
        floating: isMushaf,
        onToggle: verses.isEmpty ? null : _toggleSurahPlayback,
        onDownload:
            verses.isEmpty || _audioDownloading
                ? null
                : () => _downloadSurahAudio(widget.surahId),
      );

      if (isMushaf &&
          (verses.isNotEmpty ||
              snapshot.connectionState == ConnectionState.waiting)) {
        return Scaffold(
          backgroundColor: tokens.background,
          body: Stack(
            fit: StackFit.expand,
            children: [
              _MushafPageMode(
                page: _page,
                surahId: widget.surahId,
                settings: _settings,
                initialVerseKey: _currentVerseKey,
                onArabicSizeChanged:
                    (value) =>
                        _applySettings(_settings.copyWith(arabicSize: value)),
                playingVerse: _playingVerse,
                translationRevealed: _translationRevealed,
                onTapTranslation:
                    () => setState(
                      () => _translationRevealed = !_translationRevealed,
                    ),
                onPageChanged: (page) {
                  setState(() {
                    _page = page;
                    _translationRevealed = false;
                  });
                },
                onProgress: _onMushafProgress,
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(bottom: false, child: topBar),
              ),
              if (_audioTrayOpen)
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: MediaQuery.paddingOf(context).bottom + 12,
                  child: player,
                ),
            ],
          ),
        );
      }

      return Scaffold(
        backgroundColor: tokens.background,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              topBar,
              Expanded(
                child:
                    snapshot.connectionState == ConnectionState.waiting
                        ? const MizanLoadingState(
                          label: 'Opening your Quran...',
                        )
                        : verses.isEmpty
                        ? _UnavailableReader(
                          surahName:
                              surah?.nameTransliteration ??
                              'Surah ${widget.surahId}',
                          status:
                              _surahDownloadStatus ??
                              _repo.latestSurahStatus(widget.surahId),
                          onRetry:
                              _surahDownloadStatus?.state ==
                                      SurahDownloadState.downloading
                                  ? null
                                  : _retrySurahDownload,
                        )
                        : _VerseReadingMode(
                          verses: verses,
                          settings: _settings,
                          playingVerse: _playingVerse,
                          initialVerseKey: _currentVerseKey,
                          onVisibleVerse: _onVisibleVerse,
                          onPlay: _playVerse,
                          onReflect: _reflect,
                          onWord: _showWordMeaning,
                        ),
              ),
              player,
            ],
          ),
        ),
      );
    },
  );

  void _retrySurahDownload() {
    setState(() {
      _surahDownloadStatus = SurahDownloadStatus(
        surahId: widget.surahId,
        state: SurahDownloadState.downloading,
        message: 'Starting download...',
      );
    });
    unawaited(
      QuranDownloadService.instance.requestSurahDownload(widget.surahId).then((
        _,
      ) async {
        if (!mounted) return;
        if (await _repo.isSurahAvailableOffline(widget.surahId)) {
          _reloadReader();
        }
      }),
    );
  }

  Future<(QuranSurah?, List<QuranVerse>)> _readerData() async {
    final surah = await _repo.surahById(widget.surahId);
    final verses = await _repo.versesForSurah(widget.surahId);
    if (verses.isNotEmpty && _hasLoadedOnce) {
      // A background surah/page download finished while the reader was
      // already open. Keep the reader exactly where the user is.
      return (surah, verses);
    }
    if (verses.isNotEmpty) {
      _hasLoadedOnce = true;
      var start = verses.first;
      final preferredKey = _currentVerseKey ?? widget.initialVerseKey;
      if (preferredKey != null) {
        final match = verses.where((verse) => verse.key == preferredKey);
        if (match.isNotEmpty) start = match.first;
      }
      if (start.key == verses.first.key && widget.initialPage != null) {
        final onPage = verses.where(
          (verse) => verse.page == widget.initialPage,
        );
        if (onPage.isNotEmpty) start = onPage.first;
      }
      _page = widget.initialPage ?? start.page;
      _currentVerseKey = start.key;
      unawaited(
        _repo
            .saveProgress(
              QuranProgress(
                surahId: widget.surahId,
                verseKey: start.key,
                page: _page,
              ),
            )
            .catchError((_) {}),
      );
    }
    return (surah, verses);
  }

  void _toggleMode() {
    final nextMode = switch (_settings.readingMode) {
      QuranReadingMode.mushaf => QuranReadingMode.continuous,
      QuranReadingMode.continuous => QuranReadingMode.ayah,
      QuranReadingMode.ayah => QuranReadingMode.mushaf,
    };
    if (_canSetReadingMode(nextMode)) {
      _applySettings(_settings.copyWith(readingMode: nextMode));
    }
  }

  Future<void> _openSettings() async {
    await showModalBottomSheet<QuranSettings>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder:
          (_) => _QuranSettingsSheet(
            settings: _settings,
            onSettingsChanged: _applySettings,
            onModeChanged: _canSetReadingMode,
          ),
    );
  }

  void _applySettings(QuranSettings next) {
    if (!mounted) return;
    setState(() => _settings = next);
    // The slider updates the reader immediately, while writes are coalesced so
    // dragging it does not create a storage write for every pixel moved.
    _settingsSaveTimer?.cancel();
    _settingsSaveTimer = Timer(const Duration(milliseconds: 140), () {
      unawaited(_repo.saveSettings(next).catchError((_) {}));
    });
  }

  bool _canSetReadingMode(QuranReadingMode mode) {
    if (mode == QuranReadingMode.ayah && _currentVerses.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Verse-by-verse is not ready yet. Please let this Quran section finish loading or downloading.',
          ),
        ),
      );
      return false;
    }
    return true;
  }

  Future<void> _playVerse(QuranVerse verse) async {
    if (!mounted) return;
    setState(() {
      _playingVerse = verse.key;
      _page = verse.page;
      _currentVerseKey = verse.key;
      _audioTrayOpen = true;
      _audioPaused = false;
    });
    try {
      await _repo.saveProgress(
        QuranProgress(
          surahId: verse.surahId,
          verseKey: verse.key,
          page: verse.page,
        ),
      );
      final local = await _repo.localVerseAudio(verse, _settings);
      if (local != null) {
        await _player.play(DeviceFileSource(local.path));
      } else {
        final url = await _repo.audioUriFor(verse, _settings);
        await _player.play(UrlSource(url.toString()));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _continuousPlayback = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.toString().contains('not available')
                ? 'Recitation audio is not ready for this ayah yet.'
                : 'Could not play recitation. Check your connection and try again.',
          ),
        ),
      );
    }
  }

  Future<void> _toggleSurahPlayback() async {
    if (_continuousPlayback) {
      setState(() {
        _continuousPlayback = false;
        _audioPaused = true;
      });
      await _player.pause();
      return;
    }
    if (_currentVerses.isEmpty) return;
    if (_audioPaused) {
      setState(() {
        _continuousPlayback = true;
        _audioPaused = false;
      });
      await _player.resume();
      return;
    }
    setState(() => _continuousPlayback = true);
    final start =
        _playingVerse == null
            ? _currentVerses.first
            : _currentVerses.firstWhere(
              (verse) => verse.key == _playingVerse,
              orElse: () => _currentVerses.first,
            );
    await _playVerse(start);
  }

  Future<void> _playNextVerse() async {
    if (!_continuousPlayback ||
        _currentVerses.isEmpty ||
        _playingVerse == null) {
      return;
    }
    final index = _currentVerses.indexWhere(
      (verse) => verse.key == _playingVerse,
    );
    if (index == -1 || index >= _currentVerses.length - 1) {
      if (mounted) {
        setState(() {
          _continuousPlayback = false;
          _audioPaused = false;
        });
      }
      return;
    }
    await _playVerse(_currentVerses[index + 1]);
  }

  Future<void> _downloadSurahAudio(int surahId) async {
    if (_audioDownloading) return;
    setState(() => _audioDownloading = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Saving ${_settings.reciter} audio to this device...'),
      ),
    );
    try {
      final bytes = await _repo.downloadSurahAudio(surahId, _settings);
      if (!mounted) return;
      final mb = (bytes / (1024 * 1024)).toStringAsFixed(1);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Recitation saved on this device ($mb MB).')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Audio could not be saved. Check your connection and retry.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _audioDownloading = false);
    }
  }

  void _showWordMeaning(QuranWord word) {
    if (_settings.showWordMeanings) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('${word.text}: ${word.meaning}')));
    }
  }

  Future<void> _reflect(QuranVerse verse) async {
    final reflection = await showModalBottomSheet<JourneyReflection>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _ReflectionSheet(verse: verse),
    );
    if (reflection != null && mounted) {
      await showReflectionActionSuggestion(context, reflection);
    }
  }
}

class _UnavailableReader extends StatelessWidget {
  const _UnavailableReader({
    required this.surahName,
    required this.status,
    required this.onRetry,
  });

  final String surahName;
  final SurahDownloadStatus? status;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    final state = status?.state ?? SurahDownloadState.downloading;
    final downloading =
        state == SurahDownloadState.idle ||
        state == SurahDownloadState.downloading;
    final waiting = state == SurahDownloadState.waitingForNetwork;
    final failed = state == SurahDownloadState.failed;
    final message =
        waiting
            ? 'No internet right now. $surahName is queued and will finish saving, then open automatically when you are back online.'
            : failed
            ? (status?.message.isNotEmpty == true
                ? status!.message
                : '$surahName could not be saved yet. Tap retry.')
            : 'Saving $surahName for offline reading in the background. The reader will open as soon as it is ready.';
    final progress = status?.progress ?? 0;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: tokens.surfaceElevated,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: tokens.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  waiting
                      ? Icons.wifi_off_rounded
                      : failed
                      ? Icons.sync_problem_rounded
                      : Icons.download_for_offline_rounded,
                  size: 38,
                  color: tokens.primary,
                ),
                const SizedBox(height: 14),
                Text(
                  surahName,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontFamily: MizanFonts.serif,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: tokens.textSecondary,
                    fontSize: 13.5,
                    height: 1.5,
                  ),
                ),
                if (downloading || (waiting && progress > 0)) ...[
                  const SizedBox(height: 18),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      minHeight: 6,
                      value: status?.total == 0 ? null : progress,
                      color: tokens.primary,
                      backgroundColor: tokens.surfaceContainerHigh,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    status != null && status!.total > 0
                        ? '${status!.percent}% · ${status!.completed}/${status!.total} saved'
                        : 'Preparing download...',
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                if ((failed || waiting) && onRetry != null) ...[
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Retry download'),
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

class _ReaderTopBar extends StatelessWidget {
  static const height = 51.0;

  const _ReaderTopBar({
    required this.title,
    required this.mode,
    required this.isMushaf,
    required this.translationRevealed,
    required this.audioOpen,
    required this.onBack,
    required this.onMode,
    required this.onSettings,
    required this.onTranslation,
    required this.onAudio,
  });
  final String title;
  final QuranReadingMode mode;
  final bool isMushaf;
  final bool translationRevealed;
  final bool audioOpen;
  final VoidCallback onBack;
  final VoidCallback onMode;
  final VoidCallback onSettings;
  final VoidCallback onTranslation;
  final VoidCallback onAudio;

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 3, 6, 6),
      decoration: BoxDecoration(
        color: tokens.surfaceElevated.withValues(alpha: 0.94),
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Row(
        children: [
          _CircleButton(
            icon: Icons.keyboard_arrow_down_rounded,
            tooltip: 'Close Quran',
            onTap: onBack,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (isMushaf)
            _CircleButton(
              icon:
                  translationRevealed
                      ? Icons.translate_rounded
                      : Icons.translate_outlined,
              tooltip: translationRevealed ? 'Hide translation' : 'Translation',
              onTap: onTranslation,
            ),
          _CircleButton(
            icon:
                audioOpen ? Icons.graphic_eq_rounded : Icons.headphones_rounded,
            tooltip:
                audioOpen ? 'Hide recitation controls' : 'Recitation audio',
            onTap: onAudio,
          ),
          if (!isMushaf)
            _CircleButton(
              icon: switch (mode) {
                QuranReadingMode.mushaf => Icons.menu_book_outlined,
                QuranReadingMode.continuous => Icons.format_list_numbered_rtl,
                QuranReadingMode.ayah => Icons.view_stream_outlined,
              },
              tooltip: 'Switch reading mode',
              onTap: onMode,
            ),
          _CircleButton(
            icon: Icons.tune_rounded,
            tooltip: 'Quran settings',
            onTap: onSettings,
          ),
        ],
      ),
    );
  }
}

class _VerseReadingMode extends StatefulWidget {
  const _VerseReadingMode({
    required this.verses,
    required this.settings,
    required this.playingVerse,
    required this.initialVerseKey,
    required this.onVisibleVerse,
    required this.onPlay,
    required this.onReflect,
    required this.onWord,
  });
  final List<QuranVerse> verses;
  final QuranSettings settings;
  final String? playingVerse;
  final String? initialVerseKey;
  final ValueChanged<QuranVerse> onVisibleVerse;
  final ValueChanged<QuranVerse> onPlay;
  final ValueChanged<QuranVerse> onReflect;
  final ValueChanged<QuranWord> onWord;

  @override
  State<_VerseReadingMode> createState() => _VerseReadingModeState();
}

class _VerseReadingModeState extends State<_VerseReadingMode> {
  final ItemScrollController _scrollController = ItemScrollController();
  final ItemPositionsListener _positionsListener =
      ItemPositionsListener.create();
  int _initialIndex = 0;
  String? _announcedKey;

  @override
  void initState() {
    super.initState();
    final key = widget.initialVerseKey;
    if (key != null) {
      final index = widget.verses.indexWhere((verse) => verse.key == key);
      if (index > 0) _initialIndex = index;
    }
    _announcedKey = widget.initialVerseKey;
    _positionsListener.itemPositions.addListener(_handlePositions);
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToInitial(0));
  }

  @override
  void dispose() {
    _positionsListener.itemPositions.removeListener(_handlePositions);
    super.dispose();
  }

  void _jumpToInitial(int attempt) {
    if (!mounted || _initialIndex <= 0) return;
    if (_scrollController.isAttached) {
      _scrollController.jumpTo(index: _initialIndex, alignment: 0.04);
      return;
    }
    if (attempt < 8) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _jumpToInitial(attempt + 1),
      );
    }
  }

  void _handlePositions() {
    if (!mounted) return;
    final positions = _positionsListener.itemPositions.value;
    if (positions.isEmpty) return;
    ItemPosition? top;
    for (final position in positions) {
      if (position.index < 0 || position.index >= widget.verses.length) {
        continue;
      }
      if (position.itemTrailingEdge <= 0.05) continue;
      if (top == null || position.itemLeadingEdge < top.itemLeadingEdge) {
        top = position;
      }
    }
    if (top == null) return;
    final verse = widget.verses[top.index];
    if (verse.key == _announcedKey) return;
    _announcedKey = verse.key;
    widget.onVisibleVerse(verse);
  }

  @override
  Widget build(BuildContext context) => ScrollablePositionedList.builder(
    itemScrollController: _scrollController,
    itemPositionsListener: _positionsListener,
    padding: const EdgeInsets.fromLTRB(18, 18, 18, 110),
    itemCount: widget.verses.length,
    itemBuilder:
        (context, index) => Padding(
          padding: EdgeInsets.only(
            bottom: index == widget.verses.length - 1 ? 0 : 14,
          ),
          child: _VerseCard(
            verse: widget.verses[index],
            settings: widget.settings,
            active: widget.playingVerse == widget.verses[index].key,
            onPlay: () => widget.onPlay(widget.verses[index]),
            onReflect: () => widget.onReflect(widget.verses[index]),
            onWord: widget.onWord,
          ),
        ),
  );
}

class _VerseCard extends StatefulWidget {
  const _VerseCard({
    required this.verse,
    required this.settings,
    required this.active,
    required this.onPlay,
    required this.onReflect,
    required this.onWord,
  });
  final QuranVerse verse;
  final QuranSettings settings;
  final bool active;
  final VoidCallback onPlay;
  final VoidCallback onReflect;
  final ValueChanged<QuranWord> onWord;

  @override
  State<_VerseCard> createState() => _VerseCardState();
}

class _VerseCardState extends State<_VerseCard> {
  bool _tafsirOpen = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color:
            widget.active ? tokens.secondaryContainer : tokens.surfaceElevated,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: widget.active ? tokens.secondary : tokens.border,
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                widget.verse.key,
                style: TextStyle(
                  color: tokens.primary,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: widget.onReflect,
                icon: Icon(Icons.edit_note_rounded, color: tokens.primary),
              ),
              IconButton(
                onPressed: widget.onPlay,
                icon: Icon(
                  Icons.play_circle_fill_rounded,
                  color: tokens.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (widget.verse.words.isEmpty)
            Directionality(
              textDirection: TextDirection.rtl,
              child: Text(
                widget.verse.arabic,
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontFamily: MizanFonts.arabic,
                  fontSize: widget.settings.arabicSize,
                  height: 1.8,
                ),
              ),
            )
          else
            Align(
              alignment: Alignment.centerRight,
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: Wrap(
                  alignment: WrapAlignment.start,
                  runAlignment: WrapAlignment.end,
                  textDirection: TextDirection.rtl,
                  spacing: 7,
                  runSpacing: 10,
                  children:
                      widget.verse.words
                          .map(
                            (word) => InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => widget.onWord(word),
                              child: Text(
                                word.text,
                                textDirection: TextDirection.rtl,
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  color: tokens.textPrimary,
                                  fontSize: widget.settings.arabicSize,
                                  height: 1.7,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                ),
              ),
            ),
          if (widget.settings.showPronunciation) ...[
            const SizedBox(height: 14),
            Text(
              widget.verse.transliteration,
              style: TextStyle(
                color: tokens.primary,
                fontSize: 14,
                height: 1.5,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
          if (widget.settings.showTranslation) ...[
            const SizedBox(height: 10),
            Text(
              widget.verse.translation,
              style: TextStyle(
                color: tokens.textSecondary,
                fontSize: 14.5,
                height: 1.55,
              ),
            ),
          ],
          if (widget.settings.showTafsir) ...[
            const SizedBox(height: 12),
            InkWell(
              onTap: () => setState(() => _tafsirOpen = !_tafsirOpen),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.surfaceContainer,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: tokens.border),
                ),
                child: Text(
                  _tafsirOpen
                      ? widget.verse.tafsir
                      : 'Tafsir Ibn Kathir - tap to expand',
                  style: TextStyle(
                    color: tokens.textSecondary,
                    height: 1.45,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MushafPageMode extends StatefulWidget {
  const _MushafPageMode({
    required this.page,
    required this.surahId,
    required this.settings,
    required this.initialVerseKey,
    required this.onArabicSizeChanged,
    required this.playingVerse,
    required this.translationRevealed,
    required this.onTapTranslation,
    required this.onPageChanged,
    required this.onProgress,
  });
  final int page;
  final int surahId;
  final QuranSettings settings;
  final String? initialVerseKey;
  final ValueChanged<double> onArabicSizeChanged;
  final String? playingVerse;
  final bool translationRevealed;
  final VoidCallback onTapTranslation;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<QuranProgress> onProgress;

  @override
  State<_MushafPageMode> createState() => _MushafPageModeState();
}

class _MushafPageModeState extends State<_MushafPageMode> {
  late Future<List<QuranVerse>> _versesFuture;
  File? _pageImage;
  bool _pageImageLoading = true;
  bool _showArtwork = false;
  bool _modeChosen = false;
  bool _textReady = false;
  bool _pinchWaitingMessageShown = false;
  final Map<int, Offset> _pointers = {};
  bool _canTurnPage = false;
  Offset? _singleFingerStart;
  Offset? _singleFingerEnd;
  double _pinchStartDistance = 0;
  double _pinchStartArabicSize = 30;
  double _lastPinchSize = 30;
  int _pageRequest = 0;
  bool _initialVerseConsumed = false;

  @override
  void initState() {
    super.initState();
    _beginPageLoad();
  }

  @override
  void didUpdateWidget(covariant _MushafPageMode oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page) {
      _beginPageLoad();
    }
    if (oldWidget.settings.arabicSize != widget.settings.arabicSize &&
        _showArtwork) {
      _showArtwork = false;
      _modeChosen = true;
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length == 2) _pinchWaitingMessageShown = false;
    if (_pointers.length == 1) {
      _canTurnPage = true;
      _singleFingerStart = event.localPosition;
      _singleFingerEnd = event.localPosition;
    } else {
      _canTurnPage = false;
      if (_pointers.length == 2) {
        final points = _pointers.values.take(2).toList();
        _pinchStartDistance = (points[0] - points[1]).distance;
        _pinchStartArabicSize = widget.settings.arabicSize;
        _lastPinchSize = _pinchStartArabicSize;
      }
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_pointers.containsKey(event.pointer)) return;
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length == 1 && _canTurnPage) {
      _singleFingerEnd = event.localPosition;
      return;
    }
    if (_pointers.length < 2 || _pinchStartDistance <= 0) return;
    if (_showArtwork && !_textReady) {
      if (!_pinchWaitingMessageShown) {
        _pinchWaitingMessageShown = true;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Quran text is still loading.')),
        );
      }
      return;
    }
    final points = _pointers.values.take(2).toList();
    final distance = (points[0] - points[1]).distance;
    final size = QuranSettings.normalizeArabicSize(
      _pinchStartArabicSize * distance / _pinchStartDistance,
    );
    if ((size - _lastPinchSize).abs() < 0.35) return;
    _lastPinchSize = size;
    if (_showArtwork || !_modeChosen) {
      setState(() {
        _showArtwork = false;
        _modeChosen = true;
      });
    }
    widget.onArabicSizeChanged(size);
  }

  void _onPointerUp(PointerEvent event, {bool allowPageTurn = true}) {
    final wasSinglePointer = _pointers.length == 1 && _canTurnPage;
    if (wasSinglePointer && allowPageTurn) {
      _singleFingerEnd = event.localPosition;
      _turnPageFromSwipe();
    }
    _pointers.remove(event.pointer);
    if (_pointers.length < 2) _pinchStartDistance = 0;
    if (_pointers.isEmpty) {
      _canTurnPage = false;
      _singleFingerStart = null;
      _singleFingerEnd = null;
    }
  }

  void _turnPageFromSwipe() {
    final start = _singleFingerStart;
    final end = _singleFingerEnd;
    if (start == null || end == null) return;
    final delta = end - start;
    if (delta.dx.abs() < 56 || delta.dx.abs() < delta.dy.abs() * 1.2) return;
    if (delta.dx < 0 && widget.page < 604) {
      widget.onPageChanged(widget.page + 1);
    } else if (delta.dx > 0 && widget.page > 1) {
      widget.onPageChanged(widget.page - 1);
    }
  }

  void _beginPageLoad() {
    final request = ++_pageRequest;
    _versesFuture = QuranRepository.instance.versesForPage(widget.page);
    _textReady = false;
    _pageImage = null;
    _pageImageLoading = true;
    _modeChosen = false;
    _versesFuture.then<void>((verses) {
      if (!mounted || request != _pageRequest) return;
      setState(() => _textReady = verses.isNotEmpty);
      if (verses.isNotEmpty) _recordPageViewed(widget.page, verses);
    }, onError: (Object _) {});
    // Artwork is deliberately independent of text. A cached/local page can
    // render immediately while a missing image is fetched in the background.
    QuranRepository.instance.pageImage(widget.page).then((file) {
      if (!mounted || request != _pageRequest) return;
      setState(() {
        _pageImage = file;
        _pageImageLoading = false;
        if (!_modeChosen) _showArtwork = file != null;
      });
      if (file != null) _recordPageViewed(widget.page);
    });
  }

  void _recordPageViewed(int page, [List<QuranVerse>? verses]) {
    if (verses != null && verses.isNotEmpty) {
      final inSurah =
          verses.where((verse) => verse.surahId == widget.surahId).toList();
      final pool = inSurah.isEmpty ? verses : inSurah;
      var chosen = pool.first;
      final preferred = widget.initialVerseKey;
      if (!_initialVerseConsumed) {
        _initialVerseConsumed = true;
        if (preferred != null) {
          final match = pool.where((verse) => verse.key == preferred);
          if (match.isNotEmpty) chosen = match.first;
        }
      }
      final progress = QuranProgress(
        surahId: chosen.surahId,
        verseKey: chosen.key,
        page: page,
      );
      widget.onProgress(progress);
      unawaited(
        QuranRepository.instance.saveProgress(progress).catchError((_) {}),
      );
      return;
    }
    unawaited(QuranRepository.instance.recordPageRead(page).catchError((_) {}));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<QuranVerse>>(
    future: _versesFuture,
    builder: (context, snapshot) {
      final tokens = context.colors;
      final file = _pageImage;
      final hasArtwork = file != null || kIsWeb;
      final verses = snapshot.data ?? const <QuranVerse>[];
      final safeTop = MediaQuery.paddingOf(context).top;
      final safeBottom = MediaQuery.paddingOf(context).bottom;
      final loading =
          !hasArtwork &&
          verses.isEmpty &&
          (snapshot.connectionState != ConnectionState.done ||
              _pageImageLoading);
      return Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: ColoredBox(
              color: tokens.background,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  0,
                  safeTop + _ReaderTopBar.height,
                  0,
                  safeBottom,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // The reader owns the complete area between the header and
                    // the system navigation inset. The page controls float on
                    // top of this viewport; only the content inside it scrolls.
                    final pageWidth = constraints.maxWidth;
                    final pageHeight = constraints.maxHeight;
                    final Widget pageContent;

                    if (loading) {
                      pageContent = Center(
                        child: CircularProgressIndicator(color: tokens.primary),
                      );
                    } else if (hasArtwork && (_showArtwork || verses.isEmpty)) {
                      if (file == null) {
                        // Web and unsaved pages: render the same public Mushaf
                        // artwork directly. The bundled Uthmani text is always
                        // available as the instant default and fallback.
                        pageContent = SizedBox(
                          width: pageWidth,
                          height: pageHeight,
                          child: Image.network(
                            QuranRepository.pageImageUrl(widget.page),
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.medium,
                            loadingBuilder: (context, child, progress) {
                              if (progress == null) return child;
                              return Center(
                                child: CircularProgressIndicator(
                                  color: tokens.primary,
                                  value:
                                      progress.expectedTotalBytes == null
                                          ? null
                                          : progress.cumulativeBytesLoaded /
                                              progress.expectedTotalBytes!,
                                ),
                              );
                            },
                            errorBuilder:
                                (_, __, ___) => Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Text(
                                      'Mushaf artwork could not be loaded. Switch to readable text to continue.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: tokens.textSecondary,
                                        height: 1.5,
                                      ),
                                    ),
                                  ),
                                ),
                          ),
                        );
                      } else {
                        // flutter_svg publishes its own web `File` shim, and
                        // that class is what dart2js sees for dart:io File in
                        // this file, so Image.file (material) rejects it. Only
                        // branch to SVG when the platform can show one.
                        final pagePath = file.path;
                        final isSvg = pagePath.toLowerCase().endsWith('.svg');
                        pageContent = SizedBox(
                          width: pageWidth,
                          height: pageHeight,
                          child:
                              isSvg && kIsWeb
                                  ? FutureBuilder<Uint8List>(
                                    future: file.readAsBytes(),
                                    builder: (context, snapshot) {
                                      final bytes = snapshot.data;
                                      if (bytes == null) {
                                        return const Center(
                                          child: CircularProgressIndicator(),
                                        );
                                      }
                                      return SvgPicture.memory(
                                        bytes,
                                        fit: BoxFit.contain,
                                      );
                                    },
                                  )
                                  : isSvg
                                  ? SvgPicture.string(
                                    file.readAsBytesSync().toString(),
                                    fit: BoxFit.contain,
                                  )
                                  : Image.memory(
                                    file.readAsBytesSync(),
                                    fit: BoxFit.contain,
                                  ),
                        );
                      }
                    } else if (verses.isNotEmpty) {
                      pageContent = _UthmaniTextPage(
                        page: widget.page,
                        verses: verses,
                        arabicSize: widget.settings.arabicSize,
                        pageWidth: pageWidth,
                        pageHeight: pageHeight,
                      );
                    } else {
                      pageContent = Padding(
                        padding: const EdgeInsets.all(24),
                        child: Center(
                          child: Text(
                            'This Mushaf page is not available yet. Connect to the internet or continue the offline download.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: tokens.textSecondary,
                              height: 1.5,
                            ),
                          ),
                        ),
                      );
                    }
                    return SizedBox(
                      width: pageWidth,
                      height: pageHeight,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: tokens.surfaceElevated,
                          border: Border.symmetric(
                            horizontal: BorderSide(color: tokens.borderSubtle),
                          ),
                        ),
                        child: ClipRect(
                          child: Listener(
                            behavior: HitTestBehavior.opaque,
                            onPointerDown: _onPointerDown,
                            onPointerMove: _onPointerMove,
                            onPointerUp: _onPointerUp,
                            onPointerCancel:
                                (event) =>
                                    _onPointerUp(event, allowPageTurn: false),
                            child: SingleChildScrollView(
                              physics: const ClampingScrollPhysics(),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  minWidth: pageWidth,
                                  minHeight: pageHeight,
                                ),
                                child: pageContent,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          if (widget.translationRevealed)
            Positioned(
              left: 14,
              right: 14,
              bottom: safeBottom + 60,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight:
                      (MediaQuery.sizeOf(context).height * 0.38)
                          .clamp(190.0, 320.0)
                          .toDouble(),
                ),
                child: Material(
                  color: tokens.surfaceElevated.withValues(alpha: 0.98),
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Translation',
                                style: TextStyle(
                                  color: tokens.textPrimary,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Hide translation',
                              onPressed: widget.onTapTranslation,
                              icon: Icon(
                                Icons.close_rounded,
                                color: tokens.iconSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          child: Text(
                            verses
                                .where((verse) => verse.page == widget.page)
                                .map(
                                  (verse) =>
                                      '${verse.key}  ${verse.translation}',
                                )
                                .join('\n\n'),
                            style: TextStyle(
                              color: tokens.textSecondary,
                              height: 1.55,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (hasArtwork && verses.isNotEmpty)
            Positioned(
              top: safeTop + 70,
              right: 18,
              child: _MushafEdgeButton(
                icon:
                    _showArtwork
                        ? Icons.text_fields_rounded
                        : Icons.menu_book_rounded,
                tooltip:
                    _showArtwork ? 'Show readable text' : 'Show page artwork',
                onPressed:
                    () => setState(() {
                      _showArtwork = !_showArtwork;
                      _modeChosen = true;
                    }),
              ),
            ),
          Positioned(
            left: 12,
            bottom: safeBottom + 8,
            child: _MushafEdgeButton(
              icon: Icons.chevron_left_rounded,
              tooltip: 'Previous page',
              onPressed:
                  widget.page > 1
                      ? () => widget.onPageChanged(widget.page - 1)
                      : null,
            ),
          ),
          Positioned(
            right: 12,
            bottom: safeBottom + 8,
            child: _MushafEdgeButton(
              icon: Icons.chevron_right_rounded,
              tooltip: 'Next page',
              onPressed:
                  widget.page < 604
                      ? () => widget.onPageChanged(widget.page + 1)
                      : null,
            ),
          ),
          Positioned(
            left: 66,
            right: 66,
            bottom: safeBottom + 16,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceElevated.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: tokens.borderSubtle),
                  ),
                  child: Text(
                    'Page ${widget.page} of 604',
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _MushafEdgeButton extends StatelessWidget {
  const _MushafEdgeButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: colors.surfaceElevated.withValues(alpha: 0.96),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(
              icon,
              color:
                  onPressed == null ? colors.iconDisabled : colors.iconPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _UthmaniTextPage extends StatelessWidget {
  const _UthmaniTextPage({
    required this.page,
    required this.verses,
    required this.arabicSize,
    required this.pageWidth,
    required this.pageHeight,
  });

  final int page;
  final List<QuranVerse> verses;
  final double arabicSize;
  final double pageWidth;
  final double pageHeight;

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    final size = QuranSettings.normalizeArabicSize(arabicSize);
    return Container(
      width: pageWidth,
      constraints: BoxConstraints(minHeight: pageHeight),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
      decoration: BoxDecoration(
        color: tokens.surfaceElevated,
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Divider(color: tokens.borderSubtle)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  '\u0645\u0635\u062D\u0641  \u2022  $page',
                  textDirection: TextDirection.rtl,
                  style: TextStyle(
                    color: tokens.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Expanded(child: Divider(color: tokens.borderSubtle)),
            ],
          ),
          const SizedBox(height: 16),
          Directionality(
            textDirection: TextDirection.rtl,
            child: Text.rich(
              TextSpan(
                children: [
                  for (final verse in verses) ...[
                    TextSpan(
                      text: verse.arabic,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontFamily: MizanFonts.arabic,
                        fontSize: size,
                        height: 2.0,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    TextSpan(
                      text: '  \u06DD${_arabicIndicNumber(verse.ayah)}  ',
                      style: TextStyle(
                        color: tokens.primary,
                        fontFamily: MizanFonts.arabic,
                        fontSize: size * 0.72,
                        height: 2.0,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
              textAlign: TextAlign.justify,
              textDirection: TextDirection.rtl,
            ),
          ),
        ],
      ),
    );
  }
}

String _arabicIndicNumber(int value) {
  const digits = '\u0660\u0661\u0662\u0663\u0664\u0665\u0666\u0667\u0668\u0669';
  return value
      .toString()
      .split('')
      .map((digit) => digits[int.parse(digit)])
      .join();
}

class _MiniPlayer extends StatelessWidget {
  const _MiniPlayer({
    required this.reciter,
    required this.playingVerse,
    required this.continuousPlayback,
    required this.paused,
    required this.downloading,
    required this.floating,
    required this.onToggle,
    required this.onDownload,
  });
  final String reciter;
  final String? playingVerse;
  final bool continuousPlayback;
  final bool paused;
  final bool downloading;
  final bool floating;
  final VoidCallback? onToggle;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    return Container(
      padding: EdgeInsets.fromLTRB(
        12,
        8,
        10,
        floating ? 8 : 14 + MediaQuery.paddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: tokens.surfaceElevated.withValues(alpha: 0.97),
        border: Border.all(color: tokens.borderSubtle),
        borderRadius: BorderRadius.circular(floating ? 18 : 0),
        boxShadow:
            floating
                ? [
                  BoxShadow(
                    color: tokens.scrim.withValues(alpha: 0.22),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ]
                : null,
      ),
      child: Row(
        children: [
          _CircleButton(
            icon:
                continuousPlayback
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
            tooltip:
                continuousPlayback ? 'Pause recitation' : 'Play recitation',
            onTap: onToggle,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  playingVerse == null
                      ? 'Ready to recite'
                      : paused
                      ? 'Recitation paused at $playingVerse'
                      : 'Now reciting $playingVerse',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  reciter,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip:
                downloading
                    ? 'Saving recitation audio'
                    : 'Save recitation on this device',
            onPressed: onDownload,
            icon:
                downloading
                    ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: tokens.primary,
                      ),
                    )
                    : Icon(
                      Icons.download_for_offline_outlined,
                      color: tokens.primary,
                    ),
          ),
        ],
      ),
    );
  }
}

class _QuranSettingsSheet extends StatefulWidget {
  const _QuranSettingsSheet({
    required this.settings,
    required this.onSettingsChanged,
    required this.onModeChanged,
  });
  final QuranSettings settings;
  final ValueChanged<QuranSettings> onSettingsChanged;
  final bool Function(QuranReadingMode mode) onModeChanged;

  @override
  State<_QuranSettingsSheet> createState() => _QuranSettingsSheetState();
}

class _QuranSettingsSheetState extends State<_QuranSettingsSheet> {
  late QuranSettings _settings = widget.settings;

  @override
  Widget build(BuildContext context) {
    final tokens = context.colors;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Quran settings',
              style: TextStyle(
                color: tokens.textPrimary,
                fontFamily: MizanFonts.serif,
                fontSize: 24,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 14),
            _SettingSwitch(
              'Pronunciation',
              _settings.showPronunciation,
              (value) => _update(_settings.copyWith(showPronunciation: value)),
            ),
            _SettingSwitch(
              'Translation',
              _settings.showTranslation,
              (value) => _update(_settings.copyWith(showTranslation: value)),
            ),
            _SettingSwitch(
              'Word meanings',
              _settings.showWordMeanings,
              (value) => _update(_settings.copyWith(showWordMeanings: value)),
            ),
            _SettingSwitch(
              'Explanation',
              _settings.showTafsir,
              (value) => _update(_settings.copyWith(showTafsir: value)),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _settings.reciter,
              decoration: const InputDecoration(labelText: 'Reciter'),
              items:
                  QuranRepository.reciters.keys
                      .map(
                        (reciter) => DropdownMenuItem(
                          value: reciter,
                          child: Text(reciter, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
              onChanged: (value) => _update(_settings.copyWith(reciter: value)),
            ),
            const SizedBox(height: 14),
            Text(
              'Mushaf text size: ${_settings.arabicSize.round()}',
              style: TextStyle(
                color: context.colors.textSecondary,
                fontWeight: FontWeight.w700,
              ),
            ),
            Slider(
              value: _settings.arabicSize,
              min: QuranSettings.minArabicSize,
              max: QuranSettings.maxArabicSize,
              divisions: QuranSettings.arabicSizeDivisions,
              activeColor: tokens.primary,
              onChanged:
                  (value) => _update(_settings.copyWith(arabicSize: value)),
            ),
            SegmentedButton<QuranReadingMode>(
              segments: const [
                ButtonSegment(
                  value: QuranReadingMode.mushaf,
                  icon: Icon(Icons.menu_book_outlined),
                  label: Text('Mushaf'),
                ),
                ButtonSegment(
                  value: QuranReadingMode.continuous,
                  icon: Icon(Icons.format_align_right_rounded),
                  label: Text('Flow'),
                ),
                ButtonSegment(
                  value: QuranReadingMode.ayah,
                  icon: Icon(Icons.format_list_numbered_rtl),
                  label: Text('Ayah'),
                ),
              ],
              selected: {_settings.readingMode},
              onSelectionChanged: (value) {
                final mode = value.first;
                if (widget.onModeChanged(mode)) {
                  _update(_settings.copyWith(readingMode: mode));
                }
              },
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context, _settings),
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _update(QuranSettings next) {
    setState(() => _settings = next);
    widget.onSettingsChanged(next);
  }
}

class _SettingSwitch extends StatelessWidget {
  const _SettingSwitch(this.label, this.value, this.onChanged);
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(
            color: context.colors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      Switch(value: value, onChanged: onChanged),
    ],
  );
}

class _ReflectionSheet extends StatefulWidget {
  const _ReflectionSheet({required this.verse});
  final QuranVerse verse;

  @override
  State<_ReflectionSheet> createState() => _ReflectionSheetState();
}

class _ReflectionSheetState extends State<_ReflectionSheet> {
  late final TextEditingController _controller = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final body = _controller.text.trim();
    if (body.isEmpty || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final reflection = await BackendApi.instance.createReflection(
        title: widget.verse.key,
        body: body,
        mood: 'Quran',
        isPrivate: true,
        requestId:
            'quran_${widget.verse.key}_${DateTime.now().microsecondsSinceEpoch}',
      );
      await QuranRepository.instance.recordReflection();
      if (mounted) Navigator.of(context).pop(reflection);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save. Your reflection is still here; please retry.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      22,
      18,
      22,
      22 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Reflect on ${widget.verse.key}',
          style: TextStyle(
            color: context.colors.textPrimary,
            fontFamily: MizanFonts.serif,
            fontSize: 23,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _controller,
          minLines: 4,
          maxLines: 7,
          decoration: InputDecoration(
            hintText: 'Write what this ayah opens in you',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 14),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: context.colors.error)),
        ],
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child:
                _saving
                    ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                    : const Text('Save reflection'),
          ),
        ),
      ],
    ),
  );
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: context.colors.primaryContainer,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 42,
          height: 42,
          child: Icon(icon, color: context.colors.primary, size: 22),
        ),
      ),
    ),
  );
}
