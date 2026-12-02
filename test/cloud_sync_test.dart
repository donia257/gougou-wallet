import 'dart:io';

import 'package:daily_ledger/cloud_api.dart';
import 'package:daily_ledger/cloud_sync.dart';
import 'package:daily_ledger/ledger.dart';
import 'package:daily_ledger/ledger_merge.dart';
import 'package:daily_ledger/repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class MemoryCloud extends CloudApi {
  CloudVersion remote = (revision: 0, ledger: null);
  bool offline = false;

  @override
  Future<String> signIn(
    String username,
    String password, {
    required bool register,
  }) async => 'session';

  @override
  Future<CloudVersion> read(String token, {CloudVersion? cached}) async {
    if (offline) throw const SocketException('offline');
    return remote;
  }

  @override
  Future<void> write(String token, CloudVersion expected, Ledger ledger) async {
    if (expected.revision != remote.revision) throw const CloudException(409);
    remote = (revision: remote.revision + 1, ledger: ledger);
  }
}

class MemorySession extends CloudSessionStore {
  String? token;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String? next) async => token = next;
}

LedgerEntry entry(String id, {int cents = 100}) => LedgerEntry(
  id: id,
  type: EntryType.expense,
  cents: cents,
  date: DateTime(2026, 12, 2),
  category: 'expense-0',
  accountId: 'cash',
);

void main() {
  sqfliteFfiInit();

  test('merges edits to different entries, including offline deletion', () {
    final base = Ledger.empty().copyWith(
      entries: [entry('a'), entry('b'), entry('c')],
    );
    final local = base.copyWith(entries: [entry('b'), entry('a', cents: 119)]);
    final remote = base.copyWith(
      entries: [entry('a'), entry('c'), entry('b', cents: 222)],
    );
    final next = mergeLedgers(base, local, remote)!;
    expect({for (final e in next.entries) e.id: e.cents}, {'a': 119, 'b': 222});
  });

  test(
    'prompts on first sync of two populated ledgers and overlapping edits',
    () {
      final base = Ledger.empty().copyWith(entries: [entry('a')]);
      final local = base.copyWith(entries: [entry('a', cents: 119)]);
      final remote = base.copyWith(entries: [entry('a', cents: 222)]);
      expect(mergeLedgers(null, local, remote), isNull);
      expect(mergeLedgers(base, local, remote), isNull);
      expect(
        sameLedger(mergeLedgers(null, Ledger.empty(), remote)!, remote),
        isTrue,
      );
    },
  );

  test(
    'keeps offline data, syncs two clients, and snapshots conflicts',
    () async {
      final first = LedgerRepository(
        factory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      final second = LedgerRepository(
        factory: databaseFactoryFfiNoIsolate,
        databasePath: inMemoryDatabasePath,
      );
      addTearDown(first.close);
      addTearDown(second.close);
      final api = MemoryCloud();
      var firstLedger = await first.open();
      var secondLedger = await second.open();
      CloudSyncController controller(
        LedgerRepository repository,
        Ledger Function() read,
        void Function(Ledger) update,
      ) {
        final client = CloudSyncController(
          repository: repository,
          currentLedger: read,
          canSync: () => true,
          apply: (user, expected, next, time) async {
            final success = await repository.applySync(
              username: user,
              expected: expected,
              next: next,
              completedAt: time,
            );
            if (success) update(next);
            return success;
          },
          api: api,
          store: MemorySession(),
        );
        addTearDown(client.dispose);
        return client;
      }

      final a = controller(first, () => firstLedger, (l) => firstLedger = l);
      final b = controller(second, () => secondLedger, (l) => secondLedger = l);
      await a.start();
      await a.signIn('shared', 'test-password', register: true);
      firstLedger = firstLedger.copyWith(entries: [entry('a')]);
      await first.save(firstLedger);
      api.offline = true;
      await a.sync();
      expect(a.pending, isTrue);
      expect((await first.open()).entries.single.cents, 100);
      api.offline = false;
      await a.sync();
      await b.start();
      await b.signIn('shared', 'test-password', register: false);
      await b.sync();
      expect(secondLedger.entries.single.cents, 100);
      expect(
        (await second.readSyncState())!.baseline!.entries.single.cents,
        100,
      );

      firstLedger = firstLedger.copyWith(entries: [entry('a', cents: 119)]);
      secondLedger = secondLedger.copyWith(entries: [entry('a', cents: 222)]);
      await first.save(firstLedger);
      await second.save(secondLedger);
      await a.sync();
      await b.sync();
      expect(b.conflict, isNotNull);
      expect(api.remote.ledger!.entries.single.cents, 119);
      await b.sync(preferLocal: false);
      expect(b.conflict, isNull);
      expect(secondLedger.entries.single.cents, 119);
      expect((await second.snapshots()).first.ledger.entries.single.cents, 222);
      await expectLater(second.bindSyncAccount('other'), throwsStateError);
    },
  );
}
