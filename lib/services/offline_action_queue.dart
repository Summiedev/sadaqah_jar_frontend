import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

enum QueueStatus { pending, syncing, failed, synced }

/// Changes whenever the durable offline outbox changes.
///
/// Screens that render optimistic local activity can listen to this instead
/// of waiting for a restart or a manual refresh after an action is queued or
/// synchronized.
final ValueNotifier<int> offlineQueueRevision = ValueNotifier<int>(0);

enum ActionType {
  addJarStar,
  addFamilyAct,
  createReflection,
  archiveNotification,
}

extension ActionTypeExtension on ActionType {
  String get value {
    switch (this) {
      case ActionType.addJarStar:
        return 'add_jar_star';
      case ActionType.addFamilyAct:
        return 'add_family_act';
      case ActionType.createReflection:
        return 'create_reflection';
      case ActionType.archiveNotification:
        return 'archive_notification';
    }
  }

  static ActionType? tryParse(String? value) {
    switch (value) {
      case 'add_jar_star':
        return ActionType.addJarStar;
      case 'add_family_act':
        return ActionType.addFamilyAct;
      case 'create_reflection':
        return ActionType.createReflection;
      case 'archive_notification':
        return ActionType.archiveNotification;
      default:
        return null;
    }
  }
}

class OfflineQueueItem {
  OfflineQueueItem({
    required this.id,
    required this.actionType,
    required this.payload,
    required this.createdAt,
    this.status = QueueStatus.pending,
    this.retryCount = 0,
    this.lastError,
  });

  final String id;
  final ActionType actionType;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  QueueStatus status;
  int retryCount;
  String? lastError;

  /// Safe factory that never throws on a malformed row. If a row is corrupt
  /// (missing id, bad action type, bad date, non-map payload), it returns null
  /// so the caller can quarantine/remove it instead of retrying forever.
  static OfflineQueueItem? tryFromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString();
    if (id == null || id.isEmpty) return null;

    final actionType = ActionTypeExtension.tryParse(
      json['action_type']?.toString(),
    );
    if (actionType == null) return null;

    final payloadRaw = json['payload'];
    Map<String, dynamic> payload;
    try {
      final decoded =
          payloadRaw is String ? jsonDecode(payloadRaw) : payloadRaw;
      if (decoded is! Map) return null;
      payload = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }

    DateTime createdAt;
    try {
      createdAt = DateTime.parse(json['created_at']?.toString() ?? '');
    } catch (_) {
      return null;
    }

    final statusRaw = json['status']?.toString();
    QueueStatus status;
    try {
      status = QueueStatus.values.firstWhere(
        (s) => s.name == statusRaw,
        orElse: () => QueueStatus.pending,
      );
    } catch (_) {
      status = QueueStatus.pending;
    }

    return OfflineQueueItem(
      id: id,
      actionType: actionType,
      payload: payload,
      createdAt: createdAt,
      status: status,
      retryCount:
          (json['retry_count'] is num)
              ? (json['retry_count'] as num).toInt()
              : int.tryParse(json['retry_count']?.toString() ?? '') ?? 0,
      lastError: json['last_error']?.toString(),
    );
  }

  factory OfflineQueueItem.fromJson(Map<String, dynamic> json) {
    return tryFromJson(json) ??
        (throw FormatException('Invalid OfflineQueueItem row: $json'));
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'action_type': actionType.value,
      'payload': jsonEncode(payload),
      'created_at': createdAt.toIso8601String(),
      'status': status.name,
      'retry_count': retryCount,
      'last_error': lastError,
    };
  }
}

/// Durable outbox for actions taken while offline.
///
/// Mobile keeps the queue in SQLite. The web build has no sqflite factory
/// (and no reason to ship a wasm database for at most a handful of queued
/// actions), so it stores the same JSON rows in shared preferences. Both paths
/// expose the identical API, which keeps the reflection tab and notification
/// archiving usable on the web app instead of failing to open at all.
class OfflineActionQueue {
  OfflineActionQueue._();
  static final OfflineActionQueue instance = OfflineActionQueue._();

  static const maxRetries = 5;
  static const _webKey = 'offline_queue_items_v1';

  Database? _db;
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    if (kIsWeb) {
      _initialized = true;
      return;
    }
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'offline_queue.db');
    _db = await openDatabase(
      path,
      version: 2,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE offline_queue (
            id TEXT PRIMARY KEY,
            action_type TEXT NOT NULL,
            payload TEXT NOT NULL,
            created_at TEXT NOT NULL,
            status TEXT NOT NULL DEFAULT 'pending',
            retry_count INTEGER NOT NULL DEFAULT 0,
            last_error TEXT
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          // A killed process must not leave work permanently marked as
          // syncing. The remote APIs are idempotent via the queue item id.
          await db.update(
            'offline_queue',
            {'status': QueueStatus.pending.name},
            where: 'status = ?',
            whereArgs: [QueueStatus.syncing.name],
          );
        }
      },
    );
    // A process can be killed without changing the database schema. Recover
    // rows that were being sent so the next launch can safely retry them.
    await _db!.update(
      'offline_queue',
      {'status': QueueStatus.pending.name},
      where: 'status = ?',
      whereArgs: [QueueStatus.syncing.name],
    );
    _initialized = true;
  }

  Future<List<OfflineQueueItem>> _loadItems() async {
    await _ensureInitialized();
    final rows =
        kIsWeb
            ? await _webRows()
            : await _db!.query('offline_queue', orderBy: 'created_at ASC');
    final items = <OfflineQueueItem>[];
    final corruptIds = <String>[];
    for (final row in rows) {
      final item = OfflineQueueItem.tryFromJson(Map<String, dynamic>.from(row));
      if (item == null) {
        // Quarantine corrupt rows so one bad row can't poison the queue.
        final id = row['id']?.toString();
        if (id != null && id.isNotEmpty) corruptIds.add(id);
        continue;
      }
      items.add(item);
    }
    if (corruptIds.isNotEmpty) {
      items.removeWhere((item) => corruptIds.contains(item.id));
      await _persist(items);
    }
    items.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return items;
  }

  Future<List<Map<String, dynamic>>> _webRows() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_webKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _persist(List<OfflineQueueItem> items) async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _webKey,
        jsonEncode(items.map((item) => item.toJson()).toList()),
      );
      return;
    }
    final db = _db!;
    await db.transaction((txn) async {
      await txn.delete('offline_queue');
      for (final item in items) {
        await txn.insert(
          'offline_queue',
          item.toJson(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> enqueue(OfflineQueueItem item) async {
    final items = await _loadItems();
    // A retry or a rapid double tap must not create a second logical action.
    if (items.any((existing) => existing.id == item.id)) return;
    items.add(item);
    await _persist(items);
    offlineQueueRevision.value++;
  }

  Future<List<OfflineQueueItem>> getPending() async {
    final items = await _loadItems();
    return items
        .where(
          (item) =>
              item.status == QueueStatus.pending ||
              (item.status == QueueStatus.failed &&
                  item.retryCount < maxRetries),
        )
        .toList();
  }

  /// Returns unfinished actions, including a currently syncing action. This
  /// is used to restore optimistic local UI after a process restart.
  Future<List<OfflineQueueItem>> getUnfinished({ActionType? actionType}) async {
    final items = await _loadItems();
    return items
        .where(
          (item) =>
              (actionType == null || item.actionType == actionType) &&
              (item.status == QueueStatus.pending ||
                  item.status == QueueStatus.syncing ||
                  item.status == QueueStatus.failed),
        )
        .toList();
  }

  Future<void> updateStatus(
    String id,
    QueueStatus status, {
    String? error,
  }) async {
    final items = await _loadItems();
    final index = items.indexWhere((item) => item.id == id);
    if (index == -1) return;
    final item = items[index];
    // Increment on failure in Dart rather than with a SQL expression, which
    // sqflite treats as a literal and never increments.
    final retryCount =
        status == QueueStatus.failed
            ? (item.retryCount + 1 < 1 ? 1 : item.retryCount + 1)
            : item.retryCount;
    item
      ..status = status
      ..retryCount = retryCount
      ..lastError = error;
    await _persist(items);
    offlineQueueRevision.value++;
  }

  Future<void> remove(String id) async {
    final items = await _loadItems();
    final before = items.length;
    items.removeWhere((item) => item.id == id);
    if (items.length == before) return;
    await _persist(items);
    offlineQueueRevision.value++;
  }

  Future<int> getPendingCount() async {
    final pending = await getPending();
    return pending.length;
  }

  Future<void> clearSynced() async {
    final items = await _loadItems();
    final before = items.length;
    items.removeWhere((item) => item.status == QueueStatus.synced);
    if (items.length == before) return;
    await _persist(items);
  }

  /// Removes every queued item — used on logout so a signed-out user's pending
  /// actions can never be replayed into a different account.
  Future<void> clearForLogout() async {
    await _ensureInitialized();
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_webKey);
    } else {
      await _db!.delete('offline_queue');
    }
    offlineQueueRevision.value++;
  }

  Future<void> _ensureInitialized() async {
    if (!_initialized) await initialize();
  }
}

final offlineQueueProvider = Provider<OfflineActionQueue>((ref) {
  return OfflineActionQueue.instance;
});

final pendingQueueCountProvider = FutureProvider<int>((ref) {
  final queue = ref.watch(offlineQueueProvider);
  return queue.getPendingCount();
});
