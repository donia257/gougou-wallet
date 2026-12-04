import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import 'ledger.dart';
import 'recycle_biometrics.dart';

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

class RecycleBinAccess {
  const RecycleBinAccess._(this._repository, {this.passwordVerified = true});
  final LedgerRepository _repository;
  final bool passwordVerified;
}

class DeletedEntry {
  const DeletedEntry({
    required this.id,
    required this.entry,
    required this.removedAt,
    required this.category,
    required this.account,
  });

  final int id;
  final LedgerEntry entry;
  final DateTime removedAt;
  final String category;
  final String account;

  factory DeletedEntry._fromRow(Map<String, Object?> row) => DeletedEntry(
    id: row['id'] as int,
    entry: LedgerEntry.fromJson(
      jsonDecode(row['entry'] as String) as Map<String, dynamic>,
    ),
    removedAt: DateTime.parse(row['removed_at'] as String),
    category: row['category'] as String,
    account: row['account'] as String,
  );
}

class LedgerRepository {
  LedgerRepository({DatabaseFactory? factory, String? databasePath})
    : _providedFactory = factory,
      _path = databasePath;
  final DatabaseFactory? _providedFactory;
  DatabaseFactory get _factory => _providedFactory ?? databaseFactory;
  final String? _path;
  Database? _database;
  final recycleBiometrics = const RecycleBiometrics();

  Future<void> _openDatabase() async {
    _database ??= await _factory.openDatabase(
      _path ?? path.join(await getDatabasesPath(), 'daily_ledger.db'),
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: (db, version) async {
          await db.execute(
            'CREATE TABLE ledger (id INTEGER PRIMARY KEY CHECK(id = 1), data TEXT NOT NULL)',
          );
          await _createSnapshots(db);
          await _createSyncState(db);
          await _createRecycleBin(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) await _createSnapshots(db);
          if (oldVersion < 3) await _createSyncState(db);
          if (oldVersion < 4) await _createRecycleBin(db);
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

  static Future<void> _createRecycleBin(DatabaseExecutor db) async {
    await db.execute(
      'CREATE TABLE recycle_bin (id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'removed_at TEXT NOT NULL, entry TEXT NOT NULL, '
      'category TEXT NOT NULL, account TEXT NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE recycle_bin_password (id INTEGER PRIMARY KEY CHECK(id = 1), '
      'salt BLOB NOT NULL, verifier BLOB NOT NULL, rounds INTEGER NOT NULL)',
    );
  }

  Future<bool> hasRecycleBinPassword() async {
    await _openDatabase();
    return (await _database!.query(
      'recycle_bin_password',
      columns: ['id'],
    )).isNotEmpty;
  }

  Future<RecycleBinAccess?> unlockRecycleBin(
    String password, {
    required bool create,
  }) async {
    final length = password.runes.length;
    if (length < 6 || length > 64) {
      throw const FormatException('密码须为 6–64 个字符');
    }
    await _openDatabase();
    final db = _database!;
    final rows = await db.query('recycle_bin_password');
    if (create != rows.isEmpty) return null;
    if (create) {
      final random = Random.secure();
      final salt = Uint8List.fromList(
        List.generate(16, (_) => random.nextInt(256)),
      );
      const rounds = 600000;
      final verifier = await Isolate.run(
        () => _recycleVerifier(password, salt, rounds),
      );
      return db.transaction((txn) async {
        if ((await txn.query(
          'recycle_bin_password',
          columns: ['id'],
        )).isNotEmpty) {
          return null;
        }
        await txn.insert('recycle_bin_password', {
          'id': 1,
          'salt': salt,
          'verifier': verifier,
          'rounds': rounds,
        });
        return RecycleBinAccess._(this);
      });
    }
    final salt = rows.single['salt'] as Uint8List;
    final rounds = rows.single['rounds'] as int;
    final stored = rows.single['verifier'] as Uint8List;
    final verifier = await Isolate.run(
      () => _recycleVerifier(password, salt, rounds),
    );
    var difference = 0;
    for (var i = 0; i < verifier.length; i++) {
      difference |= verifier[i] ^ stored[i];
    }
    return difference == 0 ? RecycleBinAccess._(this) : null;
  }

  Future<RecycleBinAccess?> unlockRecycleBinWithFingerprint() async {
    if (!await hasRecycleBinPassword() ||
        !await recycleBiometrics.authenticate(enroll: false)) {
      return null;
    }
    return RecycleBinAccess._(this, passwordVerified: false);
  }

  Future<bool> changeRecycleBinFingerprint(
    RecycleBinAccess access, {
    required bool enable,
  }) async {
    _requireRecycleBinAccess(access);
    if (!access.passwordVerified) {
      throw StateError('The recycle bin password must be verified');
    }
    if (enable) return recycleBiometrics.authenticate(enroll: true);
    await recycleBiometrics.disable();
    return true;
  }

  Future<Ledger> moveToRecycleBin(Ledger expected, Set<String> entryIds) async {
    await _openDatabase();
    return _database!.transaction((db) async {
      final current = await _requireCurrentLedger(db, expected);
      final removed = current.entries
          .where((entry) => entryIds.contains(entry.id))
          .toList();
      if (removed.length != entryIds.length || removed.isEmpty) {
        throw const FormatException('所选账单已变更，请返回账单页后重试');
      }
      final now = DateTime.now().toIso8601String();
      final archive = db.batch();
      for (final entry in removed) {
        final account = current.accountName(entry.accountId);
        archive.insert('recycle_bin', {
          'removed_at': now,
          'entry': jsonEncode(entry.toJson()),
          'category': current.categoryName(entry),
          'account': entry.toAccountId == null
              ? account
              : '$account → ${current.accountName(entry.toAccountId!)}',
        });
      }
      await archive.commit(noResult: true);
      final next = current.copyWith(
        entries: current.entries
            .where((entry) => !entryIds.contains(entry.id))
            .toList(),
      );
      await _write(db, next);
      return next;
    });
  }

  Future<List<DeletedEntry>> readRecycleBin(RecycleBinAccess access) async {
    _requireRecycleBinAccess(access);
    await _openDatabase();
    final rows = await _database!.query('recycle_bin', orderBy: 'id DESC');
    return rows.map(DeletedEntry._fromRow).toList();
  }

  Future<Ledger> restoreRecycledEntry(
    RecycleBinAccess access,
    Ledger expected,
    int deletedId,
  ) async {
    _requireRecycleBinAccess(access);
    await _openDatabase();
    return _database!.transaction((db) async {
      final current = await _requireCurrentLedger(db, expected);
      final rows = await db.query(
        'recycle_bin',
        where: 'id = ?',
        whereArgs: [deletedId],
      );
      if (rows.isEmpty) throw const FormatException('这笔账单已恢复');
      final original = DeletedEntry._fromRow(rows.single).entry;
      final sameId = current.entries
          .where((entry) => entry.id == original.id)
          .firstOrNull;
      var next = current;
      if (sameId == null) {
        next = current.copyWith(entries: [...current.entries, original]);
        try {
          next.validate();
        } on FormatException {
          throw const FormatException('原分类、账户或导入记录已变更，暂时无法恢复这笔账单');
        }
        await _write(db, next);
      } else if (jsonEncode(sameId.toJson()) != jsonEncode(original.toJson())) {
        throw const FormatException('账本已有同编号的账单，这笔记录已保留在回收站');
      }
      await db.delete('recycle_bin', where: 'id = ?', whereArgs: [deletedId]);
      return next;
    });
  }

  void _requireRecycleBinAccess(RecycleBinAccess access) {
    if (!identical(access._repository, this)) {
      throw StateError('Recycle bin must be unlocked');
    }
  }

  Future<Ledger> _requireCurrentLedger(
    DatabaseExecutor db,
    Ledger expected,
  ) async {
    final rows = await db.query('ledger', columns: ['data']);
    final current = rows.isEmpty
        ? Ledger.empty()
        : Ledger.decode(rows.single['data'] as String);
    if (current.encode() != expected.encode()) {
      throw const FormatException('账本已变更，请重试');
    }
    return current;
  }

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

  Future<void> bindSyncAccount(String username, {String? replaceFrom}) async {
    await _openDatabase();
    await _database!.transaction((db) async {
      final rows = await db.query('cloud_sync', columns: ['username']);
      if (rows.isEmpty) {
        if (replaceFrom != null) {
          throw StateError('The previous sync account no longer exists');
        }
        await db.insert('cloud_sync', {'id': 1, 'username': username});
      } else if (rows.single['username'] != username) {
        if (rows.single['username'] != replaceFrom) {
          throw StateError('This ledger is already linked to another account');
        }
        await db.update('cloud_sync', {
          'username': username,
          'baseline': null,
          'completed_at': null,
        }, where: 'id = 1');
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

// PBKDF2-HMAC-SHA256 with a single 32-byte output block.
Uint8List _recycleVerifier(String password, Uint8List salt, int rounds) {
  final hmac = Hmac(sha256, utf8.encode(password));
  var block = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
  final output = Uint8List.fromList(block);
  for (var round = 1; round < rounds; round++) {
    block = hmac.convert(block).bytes;
    for (var i = 0; i < output.length; i++) {
      output[i] ^= block[i];
    }
  }
  return output;
}
