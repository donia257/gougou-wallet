import 'dart:convert';

import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import 'ledger.dart';

class RecoverySnapshot {
  const RecoverySnapshot({
    required this.id,
    required this.createdAt,
    required this.reason,
    required this.ledger,
  });
  final int id;
  final DateTime createdAt;
  final String reason;
  final Ledger ledger;
}

class LedgerRepository {
  LedgerRepository({DatabaseFactory? factory, String? databasePath})
    : _providedFactory = factory,
      _path = databasePath;
  final DatabaseFactory? _providedFactory;
  DatabaseFactory get _factory => _providedFactory ?? databaseFactory;
  final String? _path;
  Database? _database;

  Future<void> _openDatabase() async {
    _database ??= await _factory.openDatabase(
      _path ?? path.join(await getDatabasesPath(), 'daily_ledger.db'),
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, version) async {
          await db.execute(
            'CREATE TABLE ledger (id INTEGER PRIMARY KEY CHECK(id = 1), data TEXT NOT NULL)',
          );
          await _createSnapshots(db);
          await _createSyncState(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) await _createSnapshots(db);
          await _createSyncState(db);
        },
      ),
    );
  }

  static Future<void> _createSnapshots(DatabaseExecutor db) => db.execute(
    'CREATE TABLE IF NOT EXISTS snapshots (id INTEGER PRIMARY KEY AUTOINCREMENT, createdAt TEXT NOT NULL, reason TEXT NOT NULL, data TEXT NOT NULL)',
  );

  static Future<void> _createSyncState(DatabaseExecutor db) => db.execute(
    'CREATE TABLE cloud_sync (id INTEGER PRIMARY KEY CHECK(id = 1), '
    'username TEXT NOT NULL, baseline TEXT, completed_at TEXT)',
  );

  Future<({String username, Ledger? baseline, DateTime? completedAt})?>
  readSyncState() async {
    await _openDatabase();
    final rows = await _database!.query('cloud_sync');
    if (rows.isEmpty) return null;
    final row = rows.single;
    final raw = row['baseline'] as String?;
    final completedAt = row['completed_at'] as String?;
    return (
      username: row['username'] as String,
      baseline: raw == null ? null : Ledger.decode(raw),
      completedAt: completedAt == null ? null : DateTime.parse(completedAt),
    );
  }

  Future<void> bindSyncAccount(String username) async {
    await _openDatabase();
    await _database!.transaction((db) async {
      final rows = await db.query('cloud_sync', columns: ['username']);
      if (rows.isEmpty) {
        await db.insert('cloud_sync', {'id': 1, 'username': username});
      } else if (rows.single['username'] != username) {
        throw StateError('This ledger is already linked to another account');
      }
    });
  }

  Future<void> archiveCloudLedger(Ledger remote) async {
    await _openDatabase();
    await _database!.transaction(
      (db) => _snapshot(db, remote.encode(), '解决同步冲突前的云端账本'),
    );
  }

  Future<bool> applySync({
    required String username,
    required Ledger expected,
    required Ledger next,
    required DateTime completedAt,
  }) async {
    next.validate();
    await _openDatabase();
    return _database!.transaction((db) async {
      final rows = await db.query('ledger', columns: ['data']);
      final raw = rows.isEmpty
          ? Ledger.empty().encode()
          : rows.single['data'] as String;
      final expectedData = expected.encode();
      if (raw != expectedData && Ledger.decode(raw).encode() != expectedData) {
        return false;
      }
      final nextData = next.encode();
      final changed = await db.update(
        'cloud_sync',
        {'baseline': nextData, 'completed_at': completedAt.toIso8601String()},
        where: 'id = 1 AND username = ?',
        whereArgs: [username],
      );
      if (changed != 1) return false;
      if (expectedData != nextData) {
        await _snapshot(db, raw, '云端同步之前');
        await _write(db, next);
      }
      return true;
    });
  }

  Future<Ledger> open() async {
    await _openDatabase();
    final rows = await _database!.query(
      'ledger',
      where: 'id = ?',
      whereArgs: [1],
    );
    if (rows.isEmpty) return Ledger.empty();
    final raw = rows.single['data'] as String;
    final ledger = Ledger.decode(raw);
    if ((jsonDecode(raw) as Map)['version'] != 3) {
      await _database!.transaction((transaction) async {
        await _snapshot(transaction, raw, '升级到 v0.3.0 之前');
        await _write(transaction, ledger);
      });
    }
    return ledger;
  }

  Future<void> save(Ledger ledger, {String? snapshotReason}) async {
    ledger.validate();
    await _openDatabase();
    await _database!.transaction((transaction) async {
      final rows = await transaction.query(
        'ledger',
        where: 'id = ?',
        whereArgs: [1],
      );
      if (rows.isNotEmpty) {
        final raw = rows.single['data'] as String;
        var valid = true;
        try {
          Ledger.decode(raw);
        } catch (_) {
          valid = false;
        }
        if (valid) {
          final today = '${dayKey(DateTime.now())}%';
          final snapshots = await transaction.query(
            'snapshots',
            columns: ['id'],
            where: 'createdAt LIKE ?',
            whereArgs: [today],
            limit: 1,
          );
          if (snapshotReason != null || snapshots.isEmpty) {
            await _snapshot(transaction, raw, snapshotReason ?? '每日首次修改之前');
          }
        }
      } else if (snapshotReason != null) {
        await _snapshot(transaction, Ledger.empty().encode(), snapshotReason);
      }
      await _write(transaction, ledger);
    });
  }

  Future<void> _write(DatabaseExecutor db, Ledger ledger) async {
    await db.insert('ledger', {
      'id': 1,
      'data': ledger.encode(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> _snapshot(DatabaseExecutor db, String raw, String reason) async {
    Ledger.decode(raw);
    await db.insert('snapshots', {
      'createdAt': DateTime.now().toIso8601String(),
      'reason': reason,
      'data': raw,
    });
    await db.execute(
      'DELETE FROM snapshots WHERE id NOT IN (SELECT id FROM snapshots ORDER BY id DESC LIMIT 5)',
    );
  }

  Future<List<RecoverySnapshot>> snapshots() async {
    await _openDatabase();
    final rows = await _database!.query('snapshots', orderBy: 'id DESC');
    final result = <RecoverySnapshot>[];
    for (final row in rows) {
      try {
        result.add(
          RecoverySnapshot(
            id: row['id'] as int,
            createdAt: DateTime.parse(row['createdAt'] as String),
            reason: row['reason'] as String,
            ledger: Ledger.decode(row['data'] as String),
          ),
        );
      } catch (_) {
        /* A damaged snapshot cannot be used as a recovery point. */
      }
    }
    return result;
  }

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }
}
