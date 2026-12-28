import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/backend_api.dart';
import 'quran_catalogue.dart';

enum QuranReadingMode { mushaf, continuous, ayah }

enum QuranDownloadState {
  idle,
  queued,
  downloading,
  waitingForNetwork,
  paused,
  complete,
  failed,
  cancelled,
}

class QuranDownloadStatus {
  const QuranDownloadStatus({
    required this.state,
    required this.completed,
    required this.total,
    this.message = '',
  });

  final QuranDownloadState state;
  final int completed;
  final int total;
  final String message;

  double get progress => total <= 0 ? 0 : completed / total;
  int get percent => (progress * 100).clamp(0, 100).round();
}

enum SurahDownloadState {
  idle,
  downloading,
  downloaded,
  waitingForNetwork,
  paused,
  failed,
}

/// Progress for a single surah download. Each surah saves its Mushaf pages
/// independently; completed pages are skipped on retry so an interrupted
/// download resumes where it stopped.
class SurahDownloadStatus {
  const SurahDownloadStatus({
    required this.surahId,
    required this.state,
    this.completed = 0,
    this.total = 0,
    this.message = '',
  });

  final int surahId;
  final SurahDownloadState state;
  final int completed;
  final int total;
  final String message;

  double get progress =>
      total <= 0 ? 0 : (completed / total).clamp(0.0, 1.0).toDouble();
  int get percent => (progress * 100).round();
}

class QuranSurah {
  const QuranSurah({
    required this.id,
    required this.nameArabic,
    required this.nameTransliteration,
    required this.nameEnglish,
    required this.versesCount,
    required this.revelationPlace,
    required this.firstPage,
    required this.lastPage,
    required this.firstJuz,
  });

  final int id;
  final String nameArabic;
  final String nameTransliteration;
  final String nameEnglish;
  final int versesCount;
  final String revelationPlace;
  final int firstPage;
  final int lastPage;
  final int firstJuz;

  static QuranSurah fromMap(Map<String, Object?> row) => QuranSurah(
    id: QuranRepository._asInt(row['id'], fallback: 1),
    nameArabic: (row['name_ar'] ?? row['name_arabic'])?.toString() ?? '',
    nameTransliteration:
        (row['name_transliteration'] ?? row['name_transliterated'])
            ?.toString() ??
        'Surah',
    nameEnglish:
        (row['name_english'] ?? row['translated_name'])?.toString() ?? '',
    versesCount: QuranRepository._asInt(
      row['ayah_count'] ?? row['verses_count'],
      fallback: 0,
    ),
    revelationPlace:
        (row['revelation_type'] ?? row['revelation_place'])?.toString() ?? '',
    firstPage: QuranRepository._asInt(row['first_page'], fallback: 1),
    lastPage: QuranRepository._asInt(row['last_page'], fallback: 1),
    firstJuz: QuranRepository._asInt(row['first_juz'], fallback: 1),
  );
}

class QuranWord {
  const QuranWord({
    required this.text,
    required this.meaning,
    required this.transliteration,
  });

  final String text;
  final String meaning;
  final String transliteration;
}

class QuranVerse {
  const QuranVerse({
    required this.key,
    required this.surahId,
    required this.ayah,
    required this.juz,
    required this.hizb,
    required this.page,
    required this.arabic,
    required this.transliteration,
    required this.translation,
    required this.tafsir,
    required this.audioUrl,
    required this.words,
  });

  final String key;
  final int surahId;
  final int ayah;
  final int juz;
  final int hizb;
  final int page;
  final String arabic;
  final String transliteration;
  final String translation;
  final String tafsir;
  final String? audioUrl;
  final List<QuranWord> words;
}

class QuranRangeItem {
  const QuranRangeItem({
    required this.number,
    required this.title,
    required this.subtitle,
    required this.rangeLabel,
    required this.startSurahId,
    required this.startVerseKey,
    required this.startPage,
  });

  final int number;
  final String title;
  final String subtitle;
  final String rangeLabel;
  final int startSurahId;
  final String startVerseKey;
  final int startPage;
}

class QuranSettings {
  static const minArabicSize = 24.0;
  static const maxArabicSize = 40.0;
  static const arabicSizeDivisions = 16;

  static double normalizeArabicSize(double value) =>
      value.clamp(minArabicSize, maxArabicSize).roundToDouble();

  const QuranSettings({
    required this.showPronunciation,
    required this.showTranslation,
    required this.showWordMeanings,
    required this.showTafsir,
    required this.reciter,
    required this.arabicSize,
    required this.readingMode,
  });

  static const defaults = QuranSettings(
    showPronunciation: true,
    showTranslation: true,
    showWordMeanings: true,
    showTafsir: false,
    reciter: 'Mishary Rashid Alafasy',
    arabicSize: 30,
    readingMode: QuranReadingMode.mushaf,
  );

  final bool showPronunciation;
  final bool showTranslation;
  final bool showWordMeanings;
  final bool showTafsir;
  final String reciter;
  final double arabicSize;
  final QuranReadingMode readingMode;

  QuranSettings copyWith({
    bool? showPronunciation,
    bool? showTranslation,
    bool? showWordMeanings,
    bool? showTafsir,
    String? reciter,
    double? arabicSize,
    QuranReadingMode? readingMode,
  }) {
    return QuranSettings(
      showPronunciation: showPronunciation ?? this.showPronunciation,
      showTranslation: showTranslation ?? this.showTranslation,
      showWordMeanings: showWordMeanings ?? this.showWordMeanings,
      showTafsir: showTafsir ?? this.showTafsir,
      reciter: reciter ?? this.reciter,
      arabicSize: normalizeArabicSize(arabicSize ?? this.arabicSize),
      readingMode: readingMode ?? this.readingMode,
    );
  }

  Map<String, Object> toJson() => {
    'showPronunciation': showPronunciation,
    'showTranslation': showTranslation,
    'showWordMeanings': showWordMeanings,
    'showTafsir': showTafsir,
    'reciter': reciter,
    'arabicSize': arabicSize,
    'readingMode': readingMode.name,
  };

  static QuranSettings fromJson(Map<String, dynamic> json) => QuranSettings(
    showPronunciation:
        json['showPronunciation'] as bool? ?? defaults.showPronunciation,
    showTranslation:
        json['showTranslation'] as bool? ?? defaults.showTranslation,
    showWordMeanings:
        json['showWordMeanings'] as bool? ?? defaults.showWordMeanings,
    showTafsir: json['showTafsir'] as bool? ?? defaults.showTafsir,
    reciter: json['reciter'] as String? ?? defaults.reciter,
    arabicSize: normalizeArabicSize(
      (json['arabicSize'] as num?)?.toDouble() ?? defaults.arabicSize,
    ),
    readingMode: _readingModeFromJson(json['readingMode']),
  );

  static QuranReadingMode _readingModeFromJson(Object? value) {
    final name = value?.toString();
    if (name == 'page') return QuranReadingMode.mushaf;
    if (name == 'verses') return QuranReadingMode.continuous;
    return QuranReadingMode.values.firstWhere(
      (mode) => mode.name == name,
      orElse: () => defaults.readingMode,
    );
  }
}

class QuranProgress {
  const QuranProgress({
    required this.surahId,
    required this.verseKey,
    required this.page,
  });

  final int surahId;
  final String verseKey;
  final int page;
}

/// Single source of truth for the Quran on every platform.
///
/// The complete Uthmani text, transliteration, translation and recitation
/// metadata is bundled as app assets so all 114 surahs and every Juz, Hizb and
/// Mushaf page section open immediately — including on the web and before any
/// download. "Downloading" a surah or the full Quran saves the Mushaf page
/// artwork for offline use (and keeps progress resumable page by page).
class QuranRepository {
  QuranRepository._();

  static final instance = QuranRepository._();

  static const sourcePlan =
      'Quran text is bundled with Mizan for instant, reliable reading on every platform. Mushaf page artwork is downloaded on demand for offline use.';
  static const hilaliKhanTranslationId = 203;
  static const reciters = <String, int>{'Mishary Rashid Alafasy': 7};

  /// Public, CORS-friendly Mushaf page artwork (standard 604-page Madinah
  /// Mushaf, MIT licensed). Each page is 442x645 PNG.
  static const pageArtworkBaseUrl =
      'https://raw.githubusercontent.com/Miftah-Fentaw/quran-images/main/png';

  static String pageImageUrl(int page) =>
      '$pageArtworkBaseUrl/${page.clamp(1, 604)}.png';

  static const _settingsKey = 'mizan.quran.settings';
  static const _progressKey = 'mizan.quran.progress';
  static const _surahProgressKey = 'mizan.quran.surah_progress.v1';
  static const _requestedSurahsKey = 'mizan.quran.offline.requested_surahs.v1';
  static const _offlineReadyKey = 'mizan.quran.offline.ready.v3';
  static const _completedChaptersKey =
      'mizan.quran.offline.completed_chapters.v3';
  static const _completedPagesKey = 'mizan.quran.offline.completed_pages.v3';
  static const _downloadJobKey = 'mizan.quran.offline.job.v3';
  static const _readingDaysKey = 'mizan.quran.reading.days.v1';
  static const _readingReflectionsKey = 'mizan.quran.reading.reflections.v1';
  static const _datasetVersion = 4;
  static const _downloadTotal = 114 + 604;

  final _statusController = StreamController<QuranDownloadStatus>.broadcast();
  final _surahStatusController =
      StreamController<SurahDownloadStatus>.broadcast();
  final _readingActivityController = StreamController<DateTime>.broadcast();
  final Map<int, SurahDownloadStatus> _surahStatuses = {};
  final Map<int, Future<void>> _surahDownloads = {};
  final Map<int, List<QuranVerse>> _verseCache = {};
  final Map<int, Future<List<QuranVerse>>> _verseLoading = {};
  Directory? _filesDir;
  Future<void>? _activeDownload;
  bool _resumingRequestedSurahs = false;
  bool _cancelRequested = false;
  QuranProgress? _pendingRemoteProgress;
  bool _remoteProgressSyncing = false;

  Stream<QuranDownloadStatus> get downloadStatus => _statusController.stream;
  Stream<SurahDownloadStatus> get surahDownloadStatus =>
      _surahStatusController.stream;
  SurahDownloadStatus? latestSurahStatus(int surahId) =>
      _surahStatuses[surahId];
  Stream<DateTime> get readingActivity => _readingActivityController.stream;

  void emitDownloadStatus(QuranDownloadStatus status) {
    _statusController.add(status);
  }

  void _emitSurahStatus(SurahDownloadStatus status) {
    _surahStatuses[status.surahId] = status;
    _surahStatusController.add(status);
  }

  /// Stops an in-flight full Quran download after the current page. Completed
  /// pages and surahs stay saved and a later retry resumes from them.
  void cancelActiveDownload() {
    _cancelRequested = true;
  }

  Future<void> persistDownloadStatus(QuranDownloadStatus status) async {
    final prefs = await SharedPreferences.getInstance();
    var localPath = '';
    if (!kIsWeb) {
      try {
        localPath = (await filesDir).path;
      } catch (_) {}
    }
    await prefs.setString(
      _downloadJobKey,
      jsonEncode({
        'download_id': 'quran-dataset-v$_datasetVersion',
        'content_id': 'full-quran-uthmani-hilali-khan-mushaf',
        'status': status.state.name,
        'completed': status.completed,
        'total': status.total,
        'downloaded_bytes': prefs.getInt('$_downloadJobKey.bytes') ?? 0,
        'total_bytes': 0,
        'local_file_path': localPath,
        'failure_reason':
            status.state == QuranDownloadState.failed ? status.message : null,
        'message': status.message,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }),
    );
  }

  Future<void> refreshPersistedDownloadStatus() async {
    emitDownloadStatus(await loadDownloadStatus());
  }

  Future<QuranDownloadStatus> loadDownloadStatus() async {
    final ready = await isOfflineReady();
    if (ready) {
      return const QuranDownloadStatus(
        state: QuranDownloadState.complete,
        completed: _downloadTotal,
        total: _downloadTotal,
        message: 'Quran is ready offline',
      );
    }
    final completed = await _downloadedUnitCount();
    final prefs = await SharedPreferences.getInstance();
    var persistedState = QuranDownloadState.idle;
    var persistedMessage = '';
    try {
      final raw = prefs.getString(_downloadJobKey);
      final job = raw == null ? null : jsonDecode(raw);
      if (job is Map) {
        persistedState = QuranDownloadState.values.firstWhere(
          (state) => state.name == job['status']?.toString(),
          orElse: () => QuranDownloadState.idle,
        );
        persistedMessage = job['message']?.toString() ?? '';
      }
    } catch (_) {}
    if (persistedState == QuranDownloadState.complete) {
      persistedState = QuranDownloadState.paused;
    }
    if ((persistedState == QuranDownloadState.downloading ||
            persistedState == QuranDownloadState.queued) &&
        _activeDownload == null) {
      persistedState = QuranDownloadState.paused;
    }
    if (persistedState == QuranDownloadState.idle && completed > 0) {
      persistedState = QuranDownloadState.paused;
    }
    return QuranDownloadStatus(
      state: persistedState,
      completed: completed,
      total: _downloadTotal,
      message:
          persistedMessage.isNotEmpty
              ? persistedMessage
              : completed == 0
              ? 'Quran download is ready to start'
              : 'Quran download can resume from $completed of $_downloadTotal',
    );
  }

  Future<Directory> get filesDir async {
    if (_filesDir != null) return _filesDir!;
    final dir = await getApplicationSupportDirectory();
    _filesDir = Directory(p.join(dir.path, 'quran'));
    await _filesDir!.create(recursive: true);
    await Directory(p.join(_filesDir!.path, 'pages')).create(recursive: true);
    await Directory(p.join(_filesDir!.path, 'audio')).create(recursive: true);
    return _filesDir!;
  }

  Future<Set<int>> _completedChapterIds() async {
    final prefs = await SharedPreferences.getInstance();
    final ids =
        (prefs.getStringList(_completedChaptersKey) ?? const <String>[])
            .map(int.tryParse)
            .whereType<int>()
            .where((id) => id >= 1 && id <= 114)
            .toSet();
    return ids;
  }

  Future<Set<int>> _completedPageIds() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_completedPagesKey) ?? const <String>[])
        .map(int.tryParse)
        .whereType<int>()
        .where((page) => page >= 1 && page <= 604)
        .toSet();
  }

  Future<void> _markPageDownloaded(int page) async {
    final prefs = await SharedPreferences.getInstance();
    final pages = {
      ...?prefs.getStringList(_completedPagesKey)?.map(int.tryParse),
    }..removeWhere((value) => value == null);
    if (!pages.contains(page)) {
      pages.add(page);
      final sorted = pages.whereType<int>().toList()..sort();
      await prefs.setStringList(
        _completedPagesKey,
        sorted.map((value) => '$value').toList(),
      );
    }
  }

  Future<bool> isOfflineReady() async {
    final chapters = await _completedChapterIds();
    final pages = await _completedPageIds();
    var complete = chapters.length == 114 && pages.length == 604;
    if (complete && !kIsWeb) {
      // Verify a sample of files so a cleared app cache cannot masquerade as
      // a complete download.
      for (final page in const [1, 100, 300, 604]) {
        if (!await _pageFileExists(page)) {
          complete = false;
          break;
        }
      }
    }
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_offlineReadyKey) != complete) {
      await prefs.setBool(_offlineReadyKey, complete);
    }
    return complete;
  }

  /// Returns whether a single page can be rendered without a session or
  /// network. All Quran text is bundled, so this is true on every platform.
  Future<bool> isPageAvailableOffline(int page) async {
    if (page < 1 || page > 604) return false;
    return true;
  }

  Future<bool> isSurahAvailableOffline(int surahId) async {
    if (surahId < 1 || surahId > 114) return false;
    return _isChapterDownloaded(surahId);
  }

  /// IDs of surahs the person has saved for offline reading.
  Future<Set<int>> completedSurahIds() => _completedChapterIds();

  Future<List<int>> requestedSurahIds() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getStringList(_requestedSurahsKey) ?? const <String>[];
    final seen = <int>{};
    final ids = <int>[];
    for (final raw in stored) {
      final id = int.tryParse(raw);
      if (id != null && id >= 1 && id <= 114 && seen.add(id)) ids.add(id);
    }
    return ids;
  }

  Future<void> _rememberRequestedSurah(int surahId) async {
    final ids = await requestedSurahIds();
    if (!ids.contains(surahId)) ids.add(surahId);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _requestedSurahsKey,
      ids.map((id) => '$id').toList(),
    );
  }

  Future<void> _forgetRequestedSurah(int surahId) async {
    final ids = await requestedSurahIds();
    if (!ids.remove(surahId)) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _requestedSurahsKey,
      ids.map((id) => '$id').toList(),
    );
  }

  Future<void> resumeRequestedSurahs() async {
    if (_resumingRequestedSurahs) return;
    final ids = await requestedSurahIds();
    if (ids.isEmpty) return;
    _cancelRequested = false;
    _resumingRequestedSurahs = true;
    try {
      for (final surahId in ids) {
        if (_surahDownloads.containsKey(surahId)) continue;
        if (await _isChapterDownloaded(surahId)) {
          await _forgetRequestedSurah(surahId);
          _emitSurahStatus(
            SurahDownloadStatus(
              surahId: surahId,
              state: SurahDownloadState.downloaded,
              completed: 1,
              total: 1,
              message: 'Saved for offline reading',
            ),
          );
          continue;
        }
        if (await _surahPagesDownloaded(surahId)) {
          await _markChapterDownloaded(surahId);
          await _forgetRequestedSurah(surahId);
          _emitSurahStatus(
            SurahDownloadStatus(
              surahId: surahId,
              state: SurahDownloadState.downloaded,
              completed: 1,
              total: 1,
              message: 'Saved for offline reading',
            ),
          );
          continue;
        }
        await downloadSurah(surahId);
      }
    } finally {
      _resumingRequestedSurahs = false;
    }
  }

  /// Queues [surahId] to be saved for offline reading and starts downloading
  /// its Mushaf pages in the background. Calls while a download is active
  /// share the same future so the surah is never fetched twice.
  Future<void> requestSurahDownload(int surahId) async {
    if (surahId < 1 || surahId > 114) return;
    _cancelRequested = false;
    if (await _isChapterDownloaded(surahId)) {
      await _forgetRequestedSurah(surahId);
      _emitSurahStatus(
        SurahDownloadStatus(
          surahId: surahId,
          state: SurahDownloadState.downloaded,
          completed: 1,
          total: 1,
          message: 'Saved for offline reading',
        ),
      );
      return;
    }
    await _rememberRequestedSurah(surahId);
    await downloadSurah(surahId);
  }

  Future<bool> _surahPagesDownloaded(int surahId) async {
    final surah = await surahById(surahId);
    if (surah == null) return false;
    final first = surah.firstPage.clamp(1, 604);
    final last = surah.lastPage.clamp(first, 604);
    for (var page = first; page <= last; page++) {
      if (!await _isPageDownloaded(page)) return false;
    }
    return true;
  }

  Future<void> downloadSurah(int surahId, {bool refreshGlobalStatus = true}) {
    final active = _surahDownloads[surahId];
    if (active != null) return active;
    final operation = _downloadSurahInternal(
      surahId,
      refreshGlobalStatus: refreshGlobalStatus,
    );
    _surahDownloads[surahId] = operation;
    return operation.whenComplete(() {
      if (identical(_surahDownloads[surahId], operation)) {
        _surahDownloads.remove(surahId);
      }
    });
  }

  Future<void> _downloadSurahInternal(
    int surahId, {
    required bool refreshGlobalStatus,
  }) async {
    var completed = 0;
    var total = 0;
    var surahName = 'Surah $surahId';
    try {
      final surah = await surahById(surahId);
      if (surah == null) throw StateError('Surah $surahId is not in the Quran');
      surahName = surah.nameTransliteration;
      final firstPage = surah.firstPage.clamp(1, 604);
      final lastPage = surah.lastPage.clamp(firstPage, 604);
      total = 1 + (lastPage - firstPage + 1);
      final chapterReady = await _isChapterDownloaded(surahId);
      if (chapterReady) completed++;
      final missingPages = <int>[];
      for (var page = firstPage; page <= lastPage; page++) {
        if (await _isPageDownloaded(page)) {
          completed++;
        } else {
          missingPages.add(page);
        }
      }
      if (chapterReady && missingPages.isEmpty) {
        await _forgetRequestedSurah(surahId);
        _emitSurahStatus(
          SurahDownloadStatus(
            surahId: surahId,
            state: SurahDownloadState.downloaded,
            completed: total,
            total: total,
            message: 'Saved for offline reading',
          ),
        );
        return;
      }
      _emitSurahStatus(
        SurahDownloadStatus(
          surahId: surahId,
          state: SurahDownloadState.downloading,
          completed: completed,
          total: total,
          message:
              'Saving $surahName • page ${missingPages.isEmpty ? lastPage : missingPages.first}',
        ),
      );
      for (final page in missingPages) {
        if (_cancelRequested) {
          _emitSurahStatus(
            SurahDownloadStatus(
              surahId: surahId,
              state: SurahDownloadState.paused,
              completed: completed,
              total: total,
              message:
                  '$surahName paused • completed pages are kept. Tap to resume.',
            ),
          );
          return;
        }
        if (!await _isPageDownloaded(page)) {
          await _downloadPageImage(page);
        }
        completed++;
        _emitSurahStatus(
          SurahDownloadStatus(
            surahId: surahId,
            state: SurahDownloadState.downloading,
            completed: completed,
            total: total,
            message: 'Saving $surahName • page $page of $lastPage',
          ),
        );
      }
      await _markChapterDownloaded(surahId);
      await _forgetRequestedSurah(surahId);
      _emitSurahStatus(
        SurahDownloadStatus(
          surahId: surahId,
          state: SurahDownloadState.downloaded,
          completed: total,
          total: total,
          message: 'Saved for offline reading',
        ),
      );
      if (refreshGlobalStatus && _activeDownload == null) {
        await refreshPersistedDownloadStatus();
      }
    } catch (error) {
      final waiting = _isNetworkError(error);
      _emitSurahStatus(
        SurahDownloadStatus(
          surahId: surahId,
          state:
              waiting
                  ? SurahDownloadState.waitingForNetwork
                  : SurahDownloadState.failed,
          completed: completed,
          total: total,
          message:
              waiting
                  ? 'Waiting for internet. Your download will resume where it stopped.'
                  : _friendlyError(error),
        ),
      );
    }
  }

  Future<void> _markChapterDownloaded(int surahId) async {
    final prefs = await SharedPreferences.getInstance();
    final completedChapters = {...?prefs.getStringList(_completedChaptersKey)};
    if (completedChapters.add('$surahId')) {
      final sorted =
          completedChapters.toList()..sort(
            (a, b) => (int.tryParse(a) ?? 0).compareTo(int.tryParse(b) ?? 0),
          );
      await prefs.setStringList(_completedChaptersKey, sorted);
    }
  }

  Future<int> offlineAyahCount() async => 6236;

  Future<void> ensureOfflineDataset() {
    final active = _activeDownload;
    if (active != null) return active;
    _cancelRequested = false;
    final operation = _ensureOfflineDataset();
    _activeDownload = operation;
    return operation.whenComplete(() {
      if (identical(_activeDownload, operation)) _activeDownload = null;
    });
  }

  Future<void> _ensureOfflineDataset() async {
    if (await isOfflineReady()) {
      await _publishDownloadStatus(
        const QuranDownloadStatus(
          state: QuranDownloadState.complete,
          completed: _downloadTotal,
          total: _downloadTotal,
          message: 'Quran is ready offline',
        ),
      );
      return;
    }
    var completed = await _downloadedUnitCount();
    await _publishDownloadStatus(
      QuranDownloadStatus(
        state: QuranDownloadState.downloading,
        completed: completed,
        total: _downloadTotal,
        message: 'Preparing Quran download',
      ),
    );
    try {
      // Surahs the person explicitly opened while offline come first.
      for (final surahId in await requestedSurahIds()) {
        if (_cancelRequested) break;
        await downloadSurah(surahId, refreshGlobalStatus: false);
        if ((await _isChapterDownloaded(surahId))) {
          await _forgetRequestedSurah(surahId);
        }
      }

      // Mushaf pages next, four at a time. Completed pages are skipped, so a
      // retry or app restart resumes at the exact next missing page.
      final completedPages = await _completedPageIds();
      final missingPages = [
        for (var page = 1; page <= 604; page++)
          if (!completedPages.contains(page)) page,
      ];
      for (var index = 0; index < missingPages.length; index += 4) {
        if (_cancelRequested) break;
        final batch = missingPages.sublist(
          index,
          (index + 4).clamp(0, missingPages.length),
        );
        await Future.wait(batch.map((page) => _downloadPageImage(page)));
        completed = await _downloadedUnitCount();
        await _publishDownloadStatus(
          QuranDownloadStatus(
            state: QuranDownloadState.downloading,
            completed: completed,
            total: _downloadTotal,
            message:
                'Saving Mushaf page ${batch.last} of 604 • ${((completed / _downloadTotal) * 100).round()}%',
          ),
        );
      }

      if (_cancelRequested) {
        completed = await _downloadedUnitCount();
        await _publishDownloadStatus(
          QuranDownloadStatus(
            state: QuranDownloadState.cancelled,
            completed: completed,
            total: _downloadTotal,
            message: 'Download paused. Completed pages are saved.',
          ),
        );
        return;
      }

      // Text is bundled with the app, so saving the remaining surahs is
      // immediate and never stalls on a long serial network queue.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_completedChaptersKey, [
        for (var i = 1; i <= 114; i++) '$i',
      ]);
      completed = await _downloadedUnitCount();
      await _publishDownloadStatus(
        QuranDownloadStatus(
          state: QuranDownloadState.downloading,
          completed: completed,
          total: _downloadTotal,
          message: 'Finishing surah library',
        ),
      );

      await prefs.setBool(_offlineReadyKey, true);
      await prefs.setInt('$_datasetVersion', _datasetVersion);
      await _publishDownloadStatus(
        const QuranDownloadStatus(
          state: QuranDownloadState.complete,
          completed: _downloadTotal,
          total: _downloadTotal,
          message: 'Quran is ready offline',
        ),
      );
    } catch (error) {
      try {
        completed = await _downloadedUnitCount();
      } catch (_) {}
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_offlineReadyKey, false);
      final waiting = _isNetworkError(error);
      await _publishDownloadStatus(
        QuranDownloadStatus(
          state:
              waiting
                  ? QuranDownloadState.waitingForNetwork
                  : QuranDownloadState.failed,
          completed: completed,
          total: _downloadTotal,
          message:
              waiting
                  ? 'Waiting for internet. Saved pages are kept and will resume.'
                  : _friendlyError(error),
        ),
      );
      rethrow;
    }
  }

  Future<void> _publishDownloadStatus(QuranDownloadStatus status) async {
    await persistDownloadStatus(status);
    _statusController.add(status);
  }

  Future<int> _downloadedUnitCount() async {
    final chapters = await _completedChapterIds();
    final pages = await _completedPageIds();
    if (!kIsWeb) {
      // Keep the count honest if local files were cleared by the OS.
      final actualPages = <int>{};
      for (final page in pages) {
        if (await _pageFileExists(page)) actualPages.add(page);
      }
      return (chapters.length + actualPages.length).clamp(0, _downloadTotal);
    }
    return (chapters.length + pages.length).clamp(0, _downloadTotal);
  }

  Future<bool> _isChapterDownloaded(int chapter) async {
    final chapters = await _completedChapterIds();
    return chapters.contains(chapter);
  }

  Future<bool> _pageFileExists(int page) async {
    if (kIsWeb) return (await _completedPageIds()).contains(page);
    final dir = Directory(p.join((await filesDir).path, 'pages'));
    if (!await dir.exists()) return false;
    return ['png', 'jpg', 'jpeg', 'svg'].any((extension) {
      final file = File(p.join(dir.path, '$page.$extension'));
      return file.existsSync() && file.lengthSync() > 0;
    });
  }

  Future<bool> _isPageDownloaded(int page) async {
    if (kIsWeb) return (await _completedPageIds()).contains(page);
    return _pageFileExists(page);
  }

  // ---------------------------------------------------------------------
  // Quran catalogue (always available, no network or database required)
  // ---------------------------------------------------------------------

  Future<List<QuranSurah>> surahs() async => QuranCatalogue.surahs;

  Future<QuranSurah?> surahById(int id) async {
    if (id < 1 || id > 114) return null;
    return QuranCatalogue.surahs[id - 1];
  }

  String _surahAssetPath(int surahId) =>
      'lib/assets/quran/surahs/${surahId.toString().padLeft(3, '0')}.json';

  Future<List<QuranVerse>> _loadBundledSurah(int surahId) {
    final cached = _verseCache[surahId];
    if (cached != null) return Future.value(cached);
    final active = _verseLoading[surahId];
    if (active != null) return active;
    final future = _readBundledSurah(surahId);
    _verseLoading[surahId] = future;
    return future.whenComplete(() {
      if (identical(_verseLoading[surahId], future)) {
        _verseLoading.remove(surahId);
      }
    });
  }

  Future<List<QuranVerse>> _readBundledSurah(int surahId) async {
    try {
      final raw = await rootBundle.loadString(_surahAssetPath(surahId));
      final decoded = jsonDecode(raw);
      final ayahs = _mapList((decoded as Map)['ayahs']);
      final verses = ayahs.map(_verseFromBundledMap).toList(growable: false);
      _verseCache[surahId] = verses;
      return verses;
    } catch (_) {
      // Fallback for development builds where assets are missing: try the
      // backend if it has been seeded.
      try {
        final remote = await BackendApi.instance.getQuranSurahAyahs(surahId);
        final verses = remote.map(_verseFromBackendMap).toList(growable: false);
        if (verses.isNotEmpty) {
          _verseCache[surahId] = verses;
          return verses;
        }
      } catch (_) {}
      return const <QuranVerse>[];
    }
  }

  QuranVerse _verseFromBundledMap(Map<String, dynamic> row) {
    final key = row['k']?.toString() ?? '1:1';
    return QuranVerse(
      key: key,
      surahId: _surahFromVerseKey(key),
      ayah: _ayahFromVerseKey(key),
      juz: _asInt(row['j'], fallback: 1),
      hizb: _asInt(row['h'], fallback: 1),
      page: _asInt(row['p'], fallback: 1),
      arabic: row['a']?.toString() ?? '',
      transliteration: row['r']?.toString() ?? '',
      translation: row['t']?.toString() ?? '',
      tafsir: row['tafsir']?.toString() ?? '',
      audioUrl: row['u']?.toString(),
      words: const <QuranWord>[],
    );
  }

  QuranVerse _verseFromBackendMap(Map<String, dynamic> ayah) {
    final key = (ayah['verse_key'] ?? '').toString();
    final arabic = Map<String, dynamic>.from((ayah['arabic'] as Map?) ?? {});
    final translation = Map<String, dynamic>.from(
      (ayah['translation'] as Map?) ?? {},
    );
    return QuranVerse(
      key: key,
      surahId: _asInt(ayah['surah_id'], fallback: _surahFromVerseKey(key)),
      ayah: _asInt(ayah['ayah_number'], fallback: _ayahFromVerseKey(key)),
      juz: _metaInt(ayah, 'juz', fallback: 1),
      hizb: _metaInt(ayah, 'hizb', fallback: 1),
      page: _pageFromBackendAyah(ayah),
      arabic: (arabic['uthmani'] ?? '').toString(),
      transliteration: (ayah['transliteration'] ?? '').toString(),
      translation: _stripHtml((translation['text'] ?? '').toString()),
      tafsir: '',
      audioUrl: _audioUrlFromBackendAyah(ayah, reciters.values.first),
      words: const <QuranWord>[],
    );
  }

  Future<List<QuranVerse>> versesForSurah(int surahId) async {
    if (surahId < 1 || surahId > 114) return const [];
    return _loadBundledSurah(surahId);
  }

  Future<List<QuranVerse>> versesForPage(int page) async {
    if (page < 1 || page > 604) return const [];
    final candidates =
        QuranCatalogue.surahs
            .where((surah) => page >= surah.firstPage && page <= surah.lastPage)
            .toList();
    final result = <QuranVerse>[];
    for (final surah in candidates) {
      final verses = await _loadBundledSurah(surah.id);
      result.addAll(verses.where((verse) => verse.page == page));
    }
    result.sort((a, b) {
      final surahCompare = a.surahId.compareTo(b.surahId);
      return surahCompare != 0 ? surahCompare : a.ayah.compareTo(b.ayah);
    });
    return result;
  }

  Future<List<QuranRangeItem>> juzItems() async {
    return [
      for (final start in QuranCatalogue.juzStarts) _rangeItem('Juz', start),
    ];
  }

  Future<List<QuranRangeItem>> hizbItems() async {
    return [
      for (final start in QuranCatalogue.hizbStarts) _rangeItem('Hizb', start),
    ];
  }

  Future<List<QuranRangeItem>> pageItems() async {
    final items = <QuranRangeItem>[];
    for (final start in QuranCatalogue.pageStarts) {
      final page = _asInt(start['page'], fallback: 1);
      final surahId = _asInt(start['surah'], fallback: 1);
      final surah = QuranCatalogue.surahs[surahId - 1];
      final ayah = start['ayah']?.toString() ?? '1:1';
      final juz = _juzForPage(page);
      items.add(
        QuranRangeItem(
          number: page,
          title: 'Page $page',
          subtitle: '${surah.nameTransliteration} · ${surah.nameEnglish}',
          rangeLabel: 'Juz $juz · Starts $ayah',
          startSurahId: surahId,
          startVerseKey: ayah,
          startPage: page,
        ),
      );
    }
    return items;
  }

  QuranRangeItem _rangeItem(String label, Map<String, Object> start) {
    final number = _asInt(start['number'], fallback: 1);
    final surahId = _asInt(start['surah'], fallback: 1);
    final page = _asInt(start['page'], fallback: 1);
    final ayah = start['ayah']?.toString() ?? '1:1';
    final surah = QuranCatalogue.surahs[surahId - 1];
    return QuranRangeItem(
      number: number,
      title: '$label $number',
      subtitle: '${surah.nameTransliteration} · ${surah.nameEnglish}',
      rangeLabel: 'Starts $ayah · Page $page',
      startSurahId: surahId,
      startVerseKey: ayah,
      startPage: page,
    );
  }

  int _juzForPage(int page) {
    var juz = 1;
    for (final start in QuranCatalogue.juzStarts) {
      if (_asInt(start['page'], fallback: 1) <= page) {
        juz = _asInt(start['number'], fallback: juz);
      } else {
        break;
      }
    }
    return juz;
  }

  // ---------------------------------------------------------------------
  // Mushaf page artwork and recitation audio
  // ---------------------------------------------------------------------

  Future<File?> localPageImage(int page) async {
    if (kIsWeb) return null;
    final directory = await filesDir;
    for (final extension in ['png', 'jpg', 'jpeg', 'svg']) {
      final file = File(p.join(directory.path, 'pages', '$page.$extension'));
      if (file.existsSync() && file.lengthSync() > 0) return file;
    }
    return null;
  }

  /// Returns a cached Mushaf page file on native platforms, fetching the
  /// artwork once if needed. The web renders the same URL with Image.network.
  Future<File?> pageImage(int page) async {
    if (kIsWeb) return null;
    final local = await localPageImage(page);
    if (local != null) return local;
    if (!await _isPageDownloaded(page)) {
      // Do not auto-download artwork just from browsing; only render what is
      // already saved. The reader falls back to the bundled Uthmani text.
      return null;
    }
    try {
      final bytes = await _fetchPageBytes(page);
      final pagesDir = p.join((await filesDir).path, 'pages');
      final file = File(p.join(pagesDir, '$page.png'));
      final partial = File('${file.path}.part');
      await partial.writeAsBytes(bytes, flush: true);
      if (await file.exists()) await file.delete();
      await partial.rename(file.path);
      await _markPageDownloaded(page);
      return file;
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List> _fetchPageBytes(int page) async {
    final uri = Uri.parse(pageImageUrl(page));
    final response = await http.get(uri).timeout(const Duration(seconds: 25));
    if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
      throw Exception(
        'Could not download Mushaf page $page (${response.statusCode})',
      );
    }
    // Verify it is actually an image and not a proxy error page.
    final bytes = response.bodyBytes;
    final isPng =
        bytes.length > 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
    if (!isPng) {
      throw Exception(
        'Mushaf page $page arrived incomplete. Retrying is safe.',
      );
    }
    return bytes;
  }

  Future<void> _downloadPageImage(int page) async {
    final bytes = await _fetchPageBytes(page);
    if (kIsWeb) {
      // The browser HTTP cache keeps the artwork; the completion marker makes
      // the status survive a refresh.
      await _markPageDownloaded(page);
      return;
    }
    final pagesDir = p.join((await filesDir).path, 'pages');
    final file = File(p.join(pagesDir, '$page.png'));
    final partial = File('${file.path}.part');
    if (await partial.exists()) await partial.delete();
    await partial.writeAsBytes(bytes, flush: true);
    if (await file.exists()) await file.delete();
    await partial.rename(file.path);
    await _markPageDownloaded(page);
    final prefs = await SharedPreferences.getInstance();
    final bytesKey = '$_downloadJobKey.bytes';
    await prefs.setInt(bytesKey, (prefs.getInt(bytesKey) ?? 0) + bytes.length);
  }

  Future<Uri> audioUriFor(QuranVerse verse, QuranSettings settings) async {
    if (_isPlayableAudioUrl(verse.audioUrl)) {
      return Uri.parse(verse.audioUrl!);
    }
    final parts = verse.key.split(':');
    final surah = int.tryParse(parts.first) ?? verse.surahId;
    final ayah =
        parts.length > 1 ? int.tryParse(parts[1]) ?? verse.ayah : verse.ayah;
    return Uri.parse(
      'https://verses.quran.com/Alafasy/mp3/'
      '${surah.toString().padLeft(3, '0')}${ayah.toString().padLeft(3, '0')}.mp3',
    );
  }

  Future<int> downloadSurahAudio(int surahId, QuranSettings settings) async {
    if (kIsWeb) {
      throw Exception(
        'Recitation download is available in the installed app. You can stream recitation here.',
      );
    }
    final verses = await versesForSurah(surahId);
    if (verses.isEmpty) {
      throw Exception(
        'Surah audio cannot be downloaded before the surah text is available',
      );
    }
    final reciter = reciters[settings.reciter] ?? reciters.values.first;
    final audioDir = Directory(
      p.join((await filesDir).path, 'audio', '$reciter', '$surahId'),
    );
    await audioDir.create(recursive: true);
    var bytes = 0;
    for (final verse in verses) {
      final file = File(
        p.join(audioDir.path, '${verse.key.replaceAll(':', '_')}.mp3'),
      );
      if (await file.exists()) {
        final length = await file.length();
        if (length > 0) {
          bytes += length;
          continue;
        }
        await file.delete();
      }
      final uri = await audioUriFor(verse, settings);
      final response = await http.get(uri).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        throw Exception('Could not download audio for ${verse.key}');
      }
      final partial = File('${file.path}.part');
      await partial.writeAsBytes(response.bodyBytes, flush: true);
      if (await file.exists()) await file.delete();
      await partial.rename(file.path);
      bytes += response.bodyBytes.length;
    }
    return bytes;
  }

  Future<File?> localVerseAudio(
    QuranVerse verse,
    QuranSettings settings,
  ) async {
    if (kIsWeb) return null;
    final reciter = reciters[settings.reciter] ?? reciters.values.first;
    final file = File(
      p.join(
        (await filesDir).path,
        'audio',
        '$reciter',
        '${verse.surahId}',
        '${verse.key.replaceAll(':', '_')}.mp3',
      ),
    );
    return file.existsSync() && await file.length() > 0 ? file : null;
  }

  // ---------------------------------------------------------------------
  // Settings and reading progress
  // ---------------------------------------------------------------------

  Future<QuranSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_settingsKey);
    if (raw == null) return QuranSettings.defaults;
    try {
      final saved = QuranSettings.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      if (reciters.containsKey(saved.reciter)) return saved;
      return saved.copyWith(reciter: reciters.keys.first);
    } catch (_) {
      return QuranSettings.defaults;
    }
  }

  Future<void> saveSettings(QuranSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_settingsKey, jsonEncode(settings.toJson()));
  }

  Future<QuranProgress> loadProgress() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_progressKey);
    if (raw != null) {
      try {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        return QuranProgress(
          surahId: _asInt(json['surahId'], fallback: 1),
          verseKey: json['verseKey']?.toString() ?? '1:1',
          page: _asInt(json['page'], fallback: 1),
        );
      } catch (_) {}
    }
    final remote = await _loadRemoteProgress();
    if (remote != null) {
      await _saveLocalProgress(remote);
      return remote;
    }
    return const QuranProgress(surahId: 1, verseKey: '1:1', page: 1);
  }

  Future<QuranProgress?> loadSurahProgress(int surahId) async {
    if (surahId < 1 || surahId > 114) return null;
    final prefs = await SharedPreferences.getInstance();
    final map = _readSurahProgressMap(prefs);
    final saved = _progressFromJson(map['$surahId']);
    if (saved != null && saved.surahId == surahId) return saved;
    final global = _progressFromJson(prefs.getString(_progressKey));
    if (global != null && global.surahId == surahId) return global;
    return null;
  }

  Future<Map<int, QuranProgress>> allSurahProgress() async {
    final prefs = await SharedPreferences.getInstance();
    final result = <int, QuranProgress>{};
    final map = _readSurahProgressMap(prefs);
    for (final entry in map.entries) {
      final surahId = int.tryParse(entry.key);
      final progress = _progressFromJson(entry.value);
      if (surahId != null &&
          surahId >= 1 &&
          surahId <= 114 &&
          progress != null &&
          progress.surahId == surahId) {
        result[surahId] = progress;
      }
    }
    final global = _progressFromJson(prefs.getString(_progressKey));
    if (global != null && !result.containsKey(global.surahId)) {
      result[global.surahId] = global;
    }
    return result;
  }

  Map<String, dynamic> _readSurahProgressMap(SharedPreferences prefs) {
    final raw = prefs.getString(_surahProgressKey);
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return <String, dynamic>{};
  }

  QuranProgress? _progressFromJson(Object? raw) {
    try {
      final json = raw is String ? jsonDecode(raw) : raw;
      if (json is! Map) return null;
      final surahId = _asInt(json['surahId'], fallback: 0);
      final page = _asInt(json['page'], fallback: 0);
      if (surahId < 1 || surahId > 114) return null;
      if (page < 1 || page > 604) return null;
      final verseKey = json['verseKey']?.toString() ?? '$surahId:1';
      return QuranProgress(surahId: surahId, verseKey: verseKey, page: page);
    } catch (_) {
      return null;
    }
  }

  Future<bool> hasSavedProgress() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.containsKey(_progressKey);
  }

  /// Local-first: the position is durable immediately, while the server copy
  /// is coalesced so scrolling or turning pages does not spam the API.
  Future<void> saveProgress(QuranProgress progress) async {
    await _saveLocalProgress(progress);
    await recordPageRead(progress.page);
    _queueRemoteProgressSync(progress);
  }

  void _queueRemoteProgressSync(QuranProgress progress) {
    _pendingRemoteProgress = progress;
    if (_remoteProgressSyncing) return;
    _remoteProgressSyncing = true;
    unawaited(_drainRemoteProgressSync());
  }

  Future<void> _drainRemoteProgressSync() async {
    try {
      while (_pendingRemoteProgress != null) {
        await Future<void>.delayed(const Duration(milliseconds: 700));
        final next = _pendingRemoteProgress;
        _pendingRemoteProgress = null;
        if (next == null) break;
        try {
          final token = await BackendApi.instance.getToken();
          if (token == null || token.isEmpty) continue;
          await BackendApi.instance.saveQuranProgress(
            surahId: next.surahId,
            verseKey: next.verseKey,
            page: next.page,
          );
        } catch (_) {}
      }
    } finally {
      _remoteProgressSyncing = false;
      if (_pendingRemoteProgress != null) {
        _remoteProgressSyncing = true;
        unawaited(_drainRemoteProgressSync());
      }
    }
  }

  Future<void> recordReflection() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      _readingReflectionsKey,
      (prefs.getInt(_readingReflectionsKey) ?? 0) + 1,
    );
    _readingActivityController.add(DateTime.now());
  }

  Future<void> recordPageRead(int page) async {
    if (page < 1 || page > 604) return;
    final prefs = await SharedPreferences.getInstance();
    final today = _dayKey(DateTime.now());
    final days = {...?prefs.getStringList(_readingDaysKey)};
    final isNewReadingDay = days.add(today);
    final sorted = days.toList()..sort();
    await prefs.setStringList(
      _readingDaysKey,
      sorted.length > 120 ? sorted.sublist(sorted.length - 120) : sorted,
    );
    if (isNewReadingDay) _readingActivityController.add(DateTime.now());
  }

  Future<int> readingDaysLast30() async {
    final prefs = await SharedPreferences.getInstance();
    final cutoff = DateTime.now().subtract(const Duration(days: 29));
    return (prefs.getStringList(_readingDaysKey) ?? const <String>[])
        .map(_parseDay)
        .whereType<DateTime>()
        .where(
          (day) =>
              !day.isBefore(DateTime(cutoff.year, cutoff.month, cutoff.day)),
        )
        .length;
  }

  Future<List<DateTime>> readingDays() async {
    final prefs = await SharedPreferences.getInstance();
    final days =
        (prefs.getStringList(_readingDaysKey) ?? const <String>[])
            .map(_parseDay)
            .whereType<DateTime>()
            .toList()
          ..sort((a, b) => b.compareTo(a));
    return days;
  }

  Future<int> readingReflectionCount() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_readingReflectionsKey) ?? 0;
  }

  String _dayKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  DateTime? _parseDay(String value) {
    final parsed = DateTime.tryParse(value);
    return parsed == null
        ? null
        : DateTime(parsed.year, parsed.month, parsed.day);
  }

  Future<void> _saveLocalProgress(QuranProgress progress) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode({
      'surahId': progress.surahId,
      'verseKey': progress.verseKey,
      'page': progress.page,
    });
    await prefs.setString(_progressKey, encoded);
    final map = _readSurahProgressMap(prefs);
    map['${progress.surahId}'] = jsonDecode(encoded);
    await prefs.setString(_surahProgressKey, jsonEncode(map));
  }

  Future<QuranProgress?> _loadRemoteProgress() async {
    try {
      final token = await BackendApi.instance.getToken();
      if (token == null || token.isEmpty) return null;
      final json = await BackendApi.instance.getQuranProgress();
      if (json == null) return null;
      return QuranProgress(
        surahId: _asInt(json['surah_id'], fallback: 1),
        verseKey: json['verse_key']?.toString() ?? '1:1',
        page: _asInt(json['page'], fallback: 1),
      );
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------
  // Parsing helpers
  // ---------------------------------------------------------------------

  String? _audioUrlFromBackendAyah(Map<String, dynamic> ayah, int reciterId) {
    final audio = _mapList(ayah['audio']);
    final matching = audio.firstWhere(
      (item) => item['reciter_id']?.toString() == '$reciterId',
      orElse: () => const <String, dynamic>{},
    );
    final selected =
        matching.isEmpty ? (audio.isEmpty ? null : audio.first) : matching;
    final candidate = selected?['url']?.toString();
    return _isPlayableAudioUrl(candidate) ? candidate : null;
  }

  bool _isPlayableAudioUrl(String? value) {
    if (value == null || value.isEmpty) return false;
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.host.isNotEmpty &&
        (uri.scheme == 'https' || uri.scheme == 'http');
  }

  static String _stripHtml(String input) =>
      input
          .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .replaceAll('&quot;', '"')
          .replaceAll('&amp;', '&')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .trim();

  static List<Map<String, dynamic>> _mapList(Object? value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  static int _asInt(Object? value, {required int fallback}) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }

  static int _metaInt(
    Map<String, dynamic> ayah,
    String key, {
    required int fallback,
  }) {
    final meta = Map<String, dynamic>.from((ayah['meta'] as Map?) ?? {});
    return _asInt(meta[key], fallback: fallback);
  }

  static int _pageFromBackendAyah(Map<String, dynamic> ayah) =>
      _metaInt(ayah, 'page', fallback: 1);

  static int _surahFromVerseKey(String key) =>
      int.tryParse(key.split(':').first) ?? 1;

  static int _ayahFromVerseKey(String key) {
    final parts = key.split(':');
    return parts.length > 1 ? int.tryParse(parts[1]) ?? 1 : 1;
  }

  static String _friendlyError(Object error) {
    final text = error.toString();
    if (text.contains('SocketException') ||
        text.contains('TimeoutException') ||
        text.contains('ClientException')) {
      return 'Connection dropped. Your saved Quran pages are kept, and you can resume when internet returns.';
    }
    return text.replaceFirst('Exception: ', '');
  }

  static bool _isNetworkError(Object error) {
    final text = error.toString().toLowerCase();
    return error is SocketException ||
        error is TimeoutException ||
        error is http.ClientException ||
        text.contains('timeout') ||
        text.contains('socket') ||
        text.contains('connection') ||
        text.contains('network') ||
        text.contains('failed host lookup');
  }
}
