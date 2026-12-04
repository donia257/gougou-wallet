import 'dart:io';

import 'package:daily_ledger/ledger.dart';
import 'package:daily_ledger/repository.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test(
    'v3 upgrade preserves the ledger and moves and restores records atomically',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'wallet-recycle-',
      );
      final dbPath = path.join(directory.path, 'wallet.db');
      final current = Ledger.empty().copyWith(
        budgets: {'2026-12': 120000},
        entries: [
          LedgerEntry(
            id: 'lunch',
            type: EntryType.expense,
            cents: 2350,
            date: DateTime(2026, 12, 1, 12, 42),
            category: 'expense-0',
            accountId: 'wechat',
            note: '午餐',
          ),
          LedgerEntry(
            id: 'transfer',
            type: EntryType.transfer,
            cents: 12345,
            date: DateTime(2026, 12, 2, 17, 30),
            category: 'transfer',
            accountId: 'cash',
            toAccountId: 'bank',
          ),
        ],
      );
      final old = await databaseFactoryFfi.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (db, version) async {
            await db.execute(
              'CREATE TABLE ledger (id INTEGER PRIMARY KEY, data TEXT NOT NULL)',
            );
            await db.execute(
              'CREATE TABLE snapshots (id INTEGER PRIMARY KEY AUTOINCREMENT, createdAt TEXT, reason TEXT, data TEXT)',
            );
            await db.execute(
              'CREATE TABLE cloud_sync (id INTEGER PRIMARY KEY, username TEXT NOT NULL, baseline TEXT, completed_at TEXT)',
            );
            await db.insert('ledger', {'id': 1, 'data': current.encode()});
            await db.insert('cloud_sync', {
              'id': 1,
              'username': 'existing',
              'baseline': current.encode(),
            });
          },
        ),
      );
      await old.close();
      final repository = LedgerRepository(
        factory: databaseFactoryFfi,
        databasePath: dbPath,
      );
      addTearDown(() async {
        await repository.close();
        await directory.delete(recursive: true);
      });
      final migrated = await repository.open();
      expect(migrated.encode(), current.encode());
      expect(
        (await repository.readSyncState())!.baseline!.encode(),
        current.encode(),
      );
      expect(await repository.hasRecycleBinPassword(), isFalse);

      final ids = {'lunch', 'transfer'};
      final empty = await repository.moveToRecycleBin(migrated, ids);
      expect(empty.entries, isEmpty);
      expect(empty.balance('bank'), 0);
      expect(empty.budgets, current.budgets);
      expect(await repository.hasRecycleBinPassword(), isFalse);
      final access = (await repository.unlockRecycleBin(
        'local-pass',
        create: true,
      ))!;
      expect(await repository.hasRecycleBinPassword(), isTrue);
      expect(
        await repository.unlockRecycleBin('another', create: true),
        isNull,
      );
      expect(
        await repository.unlockRecycleBin('incorrect', create: false),
        isNull,
      );
      expect(
        (await repository.readRecycleBin(
          access,
        )).map((item) => item.entry.id).toSet(),
        ids,
      );

      await repository.close();
      final lockedLedger = await repository.open();
      expect(lockedLedger.entries, isEmpty);
      final reopened = (await repository.unlockRecycleBin(
        'local-pass',
        create: false,
      ))!;
      final records = await repository.readRecycleBin(reopened);
      final transfer = records.firstWhere(
        (record) => record.entry.id == 'transfer',
      );
      expect(transfer.account, '现金 → 银行卡');
      final restored = await repository.restoreRecycledEntry(
        reopened,
        lockedLedger,
        transfer.id,
      );
      expect(restored.balance('bank'), 12345);
      expect(restored.entries.single.toJson(), current.entries.last.toJson());

      final db = await databaseFactoryFfi.openDatabase(dbPath);
      await db.execute(
        "CREATE TRIGGER fail_trash_write BEFORE INSERT ON ledger BEGIN "
        "SELECT RAISE(ABORT, 'storage failure'); END",
      );
      await expectLater(
        repository.moveToRecycleBin(restored, {'transfer'}),
        throwsA(anything),
      );
      expect((await repository.open()).encode(), restored.encode());
      expect(
        (await repository.readRecycleBin(reopened)).single.entry.id,
        'lunch',
      );
      await db.execute('DROP TRIGGER fail_trash_write');
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'fingerprint access requires an existing password and cannot set up fingerprints',
    () async {
      const channel = MethodChannel('wangwang_wallet/recycle_biometrics');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final operations = <String>[];
      var matches = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        operations.add(call.method);
        return call.method == 'enable' || matches;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final repository = LedgerRepository(
        factory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      addTearDown(repository.close);
      expect(await repository.unlockRecycleBinWithFingerprint(), isNull);
      expect(operations, isEmpty);
      final passwordAccess = (await repository.unlockRecycleBin(
        'local-pass',
        create: true,
      ))!;
      expect(
        await repository.changeRecycleBinFingerprint(
          passwordAccess,
          enable: true,
        ),
        isTrue,
      );
      expect(await repository.unlockRecycleBinWithFingerprint(), isNull);
      matches = true;
      final fingerprintAccess = (await repository
          .unlockRecycleBinWithFingerprint())!;
      await expectLater(
        repository.changeRecycleBinFingerprint(
          fingerprintAccess,
          enable: false,
        ),
        throwsStateError,
      );
      expect(await repository.readRecycleBin(fingerprintAccess), isEmpty);
      expect(operations, ['enable', 'unlock', 'unlock']);
    },
  );
}
