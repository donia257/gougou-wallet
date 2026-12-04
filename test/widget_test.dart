import 'dart:io';
import 'dart:ui' as ui;
import 'package:daily_ledger/ledger.dart';
import 'package:daily_ledger/main.dart';
import 'package:daily_ledger/cloud_password_dialog.dart';
import 'package:daily_ledger/selection_ui.dart';
import 'package:flutter/cupertino.dart';
import 'package:daily_ledger/repository.dart';
import 'package:daily_ledger/category_page.dart';
import 'package:daily_ledger/update_page.dart';
import 'package:daily_ledger/update_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryRepository extends LedgerRepository {
  MemoryRepository([Ledger? initial]) {
    if (initial != null) data = initial;
  }
  Ledger data = Ledger.empty();
  @override
  Future<Ledger> open() async => data;
  @override
  Future<void> save(Ledger ledger, {String? snapshotReason}) async {
    data = ledger;
  }

  Set<String> removedBills = {};

  @override
  Future<Ledger> moveToRecycleBin(Ledger expected, Set<String> entryIds) async {
    removedBills = Set.of(entryIds);
    data = expected.copyWith(
      entries: expected.entries
          .where((entry) => !entryIds.contains(entry.id))
          .toList(),
    );
    return data;
  }

  @override
  Future<List<RecoverySnapshot>> snapshots() async => [];

  @override
  Future<({String username, Ledger? baseline, DateTime? completedAt})?>
  readSyncState() async => null;
}

class LinkedMemoryRepository extends MemoryRepository {
  @override
  Future<({String username, Ledger? baseline, DateTime? completedAt})?>
  readSyncState() async =>
      (username: 'ceshi', baseline: null, completedAt: null);
}

class FakeUpdateService extends UpdateService {
  FakeUpdateService(UpdateInstaller installer) : super(installer: installer);

  int calls = 0;
  int downloads = 0;

  @override
  Future<UpdateRelease> latest() async {
    calls++;
    return UpdateRelease(
      version: '0.8.3',
      build: 22,
      size: 40000000,
      sha256Hex: 'a' * 64,
      notes: '更新内容',
    );
  }

  @override
  Future<File> download(
    UpdateRelease release, {
    void Function(int)? onProgress,
  }) async {
    downloads++;
    onProgress?.call(release.size);
    return File('fake.apk');
  }
}

class FakeUpdateInstaller extends UpdateInstaller {
  int settingsOpened = 0;

  @override
  Future<UpdateInstallResult> install(File file, UpdateRelease release) async =>
      settingsOpened == 0
      ? UpdateInstallResult.permissionRequired
      : UpdateInstallResult.opened;

  @override
  Future<void> openSettings() async {
    settingsOpened++;
  }
}

void mockAccountPreference({required bool enabled}) {
  const channel = MethodChannel('wangwang_wallet/preferences');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var stored = enabled;
  messenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'readAccountBreakdown') return stored;
    stored = call.arguments as bool;
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

void main() {
  testWidgets('account visibility follows a persistent local preference', (
    tester,
  ) async {
    mockAccountPreference(enabled: false);
    final repository = MemoryRepository();
    Future<void> launch() async {
      await tester.pumpWidget(
        DailyApp(home: LedgerHome(repository: repository)),
      );
      await tester.pumpAndSettle();
    }

    final add = find.byKey(const ValueKey('wallet-add'));
    final account = find.byKey(const ValueKey('entry-field-记入账户'));
    await launch();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(account, findsNothing);
    expect(find.text('转账'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('wallet-tab-3')));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('account-breakdown'));
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await launch();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(account, findsOneWidget);
    expect(find.text('转账'), findsOneWidget);
    expect(repository.data.accounts, isNotEmpty);
  });

  testWidgets(
    'password dialog validates confirmation and shows server errors',
    (tester) async {
      final received = <(String, String)>[];
      await tester.pumpWidget(
        DailyApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                child: const Text('打开密码设置'),
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => CloudPasswordDialog(
                    onSubmit: (current, replacement) async {
                      received.add((current, replacement));
                      return received.length == 1 ? '当前密码不正确' : null;
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开密码设置'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'previous-password');
      await tester.enterText(fields.at(1), 'new-pass');
      await tester.enterText(fields.at(2), 'mistyped');
      await tester.tap(find.text('保存新密码'));
      await tester.pumpAndSettle();
      expect(find.text('两次输入的密码不一致'), findsOneWidget);
      expect(received, isEmpty);
      await tester.enterText(fields.at(2), 'new-pass');
      await tester.tap(find.text('保存新密码'));
      await tester.pumpAndSettle();
      expect(find.text('当前密码不正确'), findsOneWidget);
      await tester.tap(find.text('保存新密码'));
      await tester.pumpAndSettle();
      expect(find.text('更改密码'), findsNothing);
      expect(received.last, ('previous-password', 'new-pass'));
    },
  );
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    await (FontLoader(
      'DailySans',
    )..addFont(rootBundle.load('assets/fonts/Manrope.ttf'))).load();
    await (FontLoader(
      'DailyChinese',
    )..addFont(rootBundle.load('assets/fonts/NotoSansSC-bundled.ttf'))).load();
  });
  testWidgets('long press opens bulk selection and moves the selected bills', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now();
    final repository = MemoryRepository(
      Ledger.empty().copyWith(
        entries: [
          for (var i = 0; i < 3; i++)
            LedgerEntry(
              id: 'bulk-$i',
              type: EntryType.expense,
              cents: (i + 1) * 100,
              category: 'expense-0',
              date: now.subtract(Duration(minutes: i)),
              accountId: 'cash',
              note: '选择测试 $i',
            ),
        ],
      ),
    );
    await tester.pumpWidget(DailyApp(home: LedgerHome(repository: repository)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('wallet-tab-1')));
    await tester.pumpAndSettle();
    final first = find.byKey(const ValueKey('entry-bulk-0'));
    await tester.scrollUntilVisible(
      first,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.longPress(first);
    await tester.pumpAndSettle();
    expect(find.text('已选择 1 笔'), findsOneWidget);
    await tester.tap(find.text('全选'));
    await tester.pumpAndSettle();
    expect(find.text('已选择 3 笔'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('select-bulk-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移到回收站'));
    await tester.pumpAndSettle();
    expect(find.text('将 2 笔账单移到回收站？'), findsOneWidget);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(repository.removedBills, {'bulk-0', 'bulk-1'});
    expect(repository.data.entries.single.id, 'bulk-2');
    expect(find.text('已将 2 笔账单移到回收站'), findsOneWidget);
  });
  testWidgets('home, entry save, filters and settings work on a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = MemoryRepository();
    await tester.pumpWidget(DailyApp(home: LedgerHome(repository: repository)));
    await tester.pumpAndSettle();
    expect(find.text('从今天的第一笔开始'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('wallet-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '12.30');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('放弃这次修改？'), findsNothing);
    expect(find.byKey(const ValueKey('entry-amount')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('wallet-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('entry-amount')), '12.30');
    await tester.ensureVisible(find.byKey(const ValueKey('entry-save')));
    await tester.tap(find.byKey(const ValueKey('entry-save')));
    await tester.pumpAndSettle();
    expect(repository.data.entries.single.cents, 1230);
    expect(repository.data.balance('cash'), -1230);
    expect(find.byKey(const ValueKey('entry-amount')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('wallet-tab-1')));
    await tester.pumpAndSettle();
    expect(find.text('共 1 笔'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('wallet-tab-2')));
    await tester.pumpAndSettle();
    expect(find.text('支出构成'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('wallet-tab-3')));
    await tester.pumpAndSettle();
    expect(find.text('登录汪汪钱包'), findsOneWidget);
    expect(find.text('登录后自动同步账本'), findsOneWidget);
    expect(find.text('分类管理'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('My budget edits this month after browsing another month', (
    tester,
  ) async {
    final now = DateTime.now();
    final previous = DateTime(now.year, now.month - 1);
    final repository = MemoryRepository(
      Ledger.empty().copyWith(
        budgets: {monthKey(previous): 12345, monthKey(now): 45678},
      ),
    );
    await tester.pumpWidget(DailyApp(home: LedgerHome(repository: repository)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('wallet-tab-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('上个月'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('wallet-tab-3')));
    await tester.pumpAndSettle();
    expect(find.text('${now.month} 月 · ¥ 456.78'), findsOneWidget);
    await tester.tap(find.text('生活预算'));
    await tester.pumpAndSettle();
    expect(find.text('${now.month} 月生活预算'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '789.10');
    await tester.tap(find.text('保存预算'));
    await tester.pumpAndSettle();
    expect(repository.data.budgets[monthKey(now)], 78910);
    expect(repository.data.budgets[monthKey(previous)], 12345);
    expect(find.text('${now.month} 月 · ¥ 789.10'), findsOneWidget);
  });

  testWidgets(
    'time selection, save and continue, copy and direct back navigation',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = MemoryRepository();
      await tester.pumpWidget(
        DailyApp(home: LedgerHome(repository: repository)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('wallet-add')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('entry-amount')),
        '11.22',
      );
      await tester.ensureVisible(find.text('时间'));
      await tester.tap(find.text('时间'));
      await tester.pumpAndSettle();
      tester
          .widget<CupertinoPicker>(find.byKey(const ValueKey('hour-wheel')))
          .scrollController!
          .jumpToItem(8);
      tester
          .widget<CupertinoPicker>(find.byKey(const ValueKey('minute-wheel')))
          .scrollController!
          .jumpToItem(45);
      await tester.pumpAndSettle();
      await tester.tap(find.text('应用时间'));
      await tester.pumpAndSettle();
      expect(find.text('08:45'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('entry-save-again')),
      );
      await tester.tap(find.byKey(const ValueKey('entry-save-again')));
      await tester.pumpAndSettle();
      expect(repository.data.entries.single.date.hour, 8);
      expect(repository.data.entries.single.date.minute, 45);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const ValueKey('entry-amount')))
            .controller!
            .text,
        isEmpty,
      );
      for (final amount in ['20.00', '30.00']) {
        await tester.ensureVisible(find.byKey(const ValueKey('entry-amount')));
        await tester.enterText(
          find.byKey(const ValueKey('entry-amount')),
          amount,
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('entry-save-again')),
        );
        await tester.tap(find.byKey(const ValueKey('entry-save-again')));
        await tester.pumpAndSettle();
      }
      expect(repository.data.entries.length, 3);
      expect(repository.data.entries.map((e) => e.id).toSet().length, 3);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('放弃这次修改？'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('wallet-tab-1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(ValueKey('entry-${repository.data.entries.first.id}')),
      );
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey('entry-${repository.data.entries.first.id}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('复制'));
      await tester.pumpAndSettle();
      expect(find.text('复制记一笔'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('entry-save')));
      await tester.tap(find.byKey(const ValueKey('entry-save')));
      await tester.pumpAndSettle();
      expect(repository.data.entries.length, 4);
      expect(
        repository.data.entries.last.id,
        isNot(repository.data.entries.first.id),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'category add, rename, reorder and delete migrate historical entries',
    (tester) async {
      var ledger = Ledger.empty();
      ledger = ledger.copyWith(
        categories: [
          ledger.categories[0],
          ledger.categories[1],
          ledger.categoriesFor(EntryType.income).first,
        ],
        entries: [
          LedgerEntry(
            id: 'old',
            type: EntryType.expense,
            cents: 100,
            date: DateTime.now(),
            category: 'expense-0',
            accountId: 'cash',
          ),
        ],
      );
      await tester.pumpWidget(
        DailyApp(
          home: CategoryPage(
            ledger: ledger,
            onSave: (next) async {
              ledger = next;
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加分类'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '宠物');
      await tester.tap(find.text('保存分类'));
      await tester.pumpAndSettle();
      expect(ledger.categoriesFor(EntryType.expense).length, 3);
      await tester.tap(find.text('餐饮'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '三餐');
      await tester.tap(find.text('保存分类'));
      await tester.pumpAndSettle();
      expect(ledger.categoryName(ledger.entries.single), '三餐');
      await tester.tap(find.byTooltip('分类操作').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('上移'));
      await tester.pumpAndSettle();
      expect(ledger.categoriesFor(EntryType.expense)[1].name, '宠物');
      await tester.tap(find.byTooltip('分类操作').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(find.text('此分类有 1 笔账单，请选择迁入分类。'), findsOneWidget);
      await tester.tap(find.text('删除分类'));
      await tester.pumpAndSettle();
      expect(ledger.categoryName(ledger.entries.single), '宠物');
      expect(ledger.entries.single.cents, 100);
      expect(ledger.balance('cash'), -100);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'manual update checking waits for the user and shows a newer stable release',
    (tester) async {
      final installer = FakeUpdateInstaller();
      final service = FakeUpdateService(installer);
      await tester.pumpWidget(DailyApp(home: UpdatePage(service: service)));
      await tester.pumpAndSettle();
      expect(service.calls, 0);
      await tester.tap(find.widgetWithText(FilledButton, '检查更新'));
      await tester.pumpAndSettle();
      expect(service.calls, 1);
      expect(find.text('发现新版本 v0.8.3'), findsOneWidget);
      await tester.tap(find.text('下载并安装'));
      await tester.pumpAndSettle();
      expect(service.downloads, 1);
      expect(find.text('前往系统设置'), findsOneWidget);
      await tester.tap(find.text('前往系统设置'));
      await tester.pumpAndSettle();
      expect(installer.settingsOpened, 1);
      await tester.tap(find.text('安装更新'));
      await tester.pumpAndSettle();
      expect(service.downloads, 1);
      expect(find.text('请在 Android 安装界面确认更新。'), findsOneWidget);
    },
  );

  testWidgets(
    'daily summarizes a large ledger while bills keep lazy day sections',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      final entries = List.generate(
        10000,
        (index) => LedgerEntry(
          id: 'large-$index',
          type: EntryType.expense,
          cents: 100,
          date: DateTime(
            now.year,
            now.month,
            1 + index % 28,
            index % 24,
            index % 60,
          ),
          category: 'expense-0',
          accountId: 'cash',
        ),
      );
      final repository = MemoryRepository(
        Ledger.empty().copyWith(entries: entries),
      );
      await tester.pumpWidget(
        DailyApp(home: LedgerHome(repository: repository)),
      );
      await tester.pumpAndSettle();
      expect(find.text('今天的流水'), findsOneWidget);
      expect(find.byKey(const ValueKey('entry-large-0')), findsNothing);
      expect(
        find
            .byWidgetPredicate(
              (widget) => widget.key.toString().contains('entry-large-'),
            )
            .evaluate()
            .length,
        lessThan(30),
      );
      await tester.tap(find.byKey(const ValueKey('wallet-tab-1')));
      await tester.pumpAndSettle();
      expect(find.text('共 10000 笔'), findsOneWidget);
      expect(
        find
            .byWidgetPredicate(
              (widget) => widget.key.toString().contains('entry-large-'),
            )
            .evaluate()
            .length,
        lessThan(30),
      );
      expect(
        find.byKey(
          ValueKey(
            'day-${now.year}-${now.month.toString().padLeft(2, '0')}-28',
          ),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'daily links reset stale filters and focus today in the weekly bill strip',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      final repository = MemoryRepository(
        Ledger.empty().copyWith(
          entries: [
            LedgerEntry(
              id: 'today',
              type: EntryType.expense,
              cents: 1230,
              date: now,
              category: 'expense-0',
              accountId: 'cash',
            ),
            LedgerEntry(
              id: 'other',
              type: EntryType.expense,
              cents: 9900,
              date: dayStart(now).subtract(const Duration(days: 1)),
              category: 'expense-0',
              accountId: 'cash',
            ),
          ],
        ),
      );
      await tester.pumpWidget(
        DailyApp(home: LedgerHome(repository: repository)),
      );
      await tester.pumpAndSettle();
      expect(find.text('¥12.30'), findsOneWidget);
      expect(find.byKey(const ValueKey('entry-today')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('today-ledger')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('week-${dayKey(now)}')), findsOneWidget);
      expect(find.byKey(const ValueKey('bill-week-strip')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('bill-expand-month')));
      await tester.pumpAndSettle();
      final searchToggle = find.byKey(const ValueKey('bill-search-toggle'));
      await tester.ensureVisible(searchToggle);
      await tester.tap(searchToggle);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'missing');
      await tester.pumpAndSettle();
      expect(find.text('共 0 笔'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('wallet-tab-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('today-ledger')));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.byKey(ValueKey('week-${dayKey(now)}')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'billing heatmap folds, keeps its week in place and returns to the saved day',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      final middle = DateTime(now.year, now.month, 16);
      final monday = DateTime(now.year, now.month, 17 - middle.weekday);
      final tue = DateTime(now.year, now.month, monday.day + 1);
      final wed = DateTime(now.year, now.month, monday.day + 2);
      final thu = DateTime(now.year, now.month, monday.day + 3);
      final repository = MemoryRepository(
        Ledger.empty().copyWith(
          entries: [
            for (final day in [tue, wed, thu])
              LedgerEntry(
                id: 'week-${day.day}',
                type: EntryType.expense,
                cents: day.day * 100,
                date: day,
                category: 'expense-0',
                accountId: 'cash',
              ),
          ],
        ),
      );
      await tester.pumpWidget(
        DailyApp(home: LedgerHome(repository: repository)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('wallet-tab-1')));
      await tester.pumpAndSettle();
      final heat = find.byKey(ValueKey('heat-${dayKey(thu)}'));
      expect(heat.hitTestable(), findsOneWidget);
      await tester.tap(heat);
      await tester.pumpAndSettle();
      final week = find.byKey(const ValueKey('bill-week-strip'));
      final months = find.byKey(const ValueKey('bill-month-pages'));
      expect(week, findsNothing);
      expect(heat.hitTestable(), findsOneWidget);
      expect(
        find.byKey(ValueKey('day-${dayKey(thu)}')).hitTestable(),
        findsOneWidget,
      );
      await tester.drag(months, const Offset(-345, 0));
      await tester.pumpAndSettle();
      final nextMonth = DateTime(now.year, now.month + 1, 15);
      expect(
        find.byKey(ValueKey('heat-${dayKey(nextMonth)}')).hitTestable(),
        findsOneWidget,
      );
      await tester.drag(months, const Offset(345, 0));
      await tester.pumpAndSettle();
      await tester.tap(heat.hitTestable());
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const ValueKey('bill-scroll')),
        const Offset(0, -360),
      );
      await tester.pumpAndSettle();
      expect(week, findsOneWidget);
      final pages = find.byKey(const ValueKey('bill-week-pages'));
      final position = tester.getTopLeft(week);
      final controller = tester.widget<PageView>(pages).controller!;
      final offset = controller.offset;
      final element = tester.element(week);
      await tester.tap(find.byKey(ValueKey('week-${dayKey(wed)}')));
      await tester.pump(const Duration(milliseconds: 30));
      await tester.tap(find.byKey(ValueKey('week-${dayKey(tue)}')));
      await tester.pumpAndSettle();
      expect(tester.element(week), same(element));
      expect(tester.getTopLeft(week), position);
      expect(controller.offset, offset);
      final add = find.byKey(const ValueKey('wallet-add'));
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.text(dayKey(tue)), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(week, findsOneWidget);
      await tester.tap(add);
      await tester.pumpAndSettle();
      for (final key in ['1', '2', '.', '3', '0']) {
        await tester.tap(find.byKey(ValueKey('entry-key-$key')));
      }
      await tester.tap(find.byKey(const ValueKey('entry-save')));
      await tester.pumpAndSettle();
      expect(repository.data.entries.last.date, isA<DateTime>());
      expect(dayKey(repository.data.entries.last.date), dayKey(tue));
      expect(repository.data.entries.last.cents, 1230);
      expect(week, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('bill-expand-month')));
      await tester.pumpAndSettle();
      expect(heat.hitTestable(), findsOneWidget);
      expect(week, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'spending treemap fills the chart and sizes every category by its share',
    (tester) async {
      tester.view.physicalSize = const Size(392, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      final repository = MemoryRepository(
        Ledger.empty().copyWith(
          entries: [
            for (final (id, category, cents) in [
              ('main', 'expense-0', 4850),
              ('other', 'expense-8', 1500),
              ('tiny', 'expense-2', 100),
            ])
              LedgerEntry(
                id: id,
                category: category,
                cents: cents,
                type: EntryType.expense,
                date: now,
                accountId: 'cash',
              ),
          ],
        ),
      );
      await tester.pumpWidget(
        DailyApp(home: LedgerHome(repository: repository)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('wallet-tab-2')));
      await tester.pumpAndSettle();
      final chart = tester.getRect(
        find.byKey(const ValueKey('spending-treemap')),
      );
      final main = tester.getRect(
        find.byKey(const ValueKey('spending-tile-expense-0')),
      );
      final other = tester.getRect(
        find.byKey(const ValueKey('spending-tile-expense-8')),
      );
      final tiny = tester.getRect(
        find.byKey(const ValueKey('spending-tile-expense-2')),
      );
      final chartArea = chart.width * chart.height;
      for (final (tile, cents) in [(main, 4850), (other, 1500), (tiny, 100)]) {
        expect(
          tile.width * tile.height / chartArea,
          closeTo(cents / 6450, 1e-9),
        );
      }
      expect(main.topLeft, chart.topLeft);
      expect(tiny.bottomRight, chart.bottomRight);
      expect(main.bottom, chart.bottom);
      expect(other.top, chart.top);
      expect(main.right, closeTo(other.left, .001));
      expect(other.bottom, closeTo(tiny.top, .001));
      expect(other.right, tiny.right);
      expect(find.textContaining('见下方明细'), findsNothing);
      expect(find.byTooltip('交通 ¥1.00，占比 1.6%，查看账单'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('stat-category-expense-2')),
        findsOneWidget,
      );
      await tester.tapAt(tiny.center);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('entry-tiny')), findsOneWidget);
      expect(find.byKey(const ValueKey('entry-other')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('spending treemap drills down to the selected expense category', (
    tester,
  ) async {
    final now = DateTime.now();
    final repository = MemoryRepository(
      Ledger.empty().copyWith(
        entries: [
          for (var i = 0; i < 2; i++)
            LedgerEntry(
              id: 'chart-$i',
              type: EntryType.expense,
              cents: 2400 - i * 1000,
              date: now,
              category: 'expense-$i',
              accountId: 'cash',
            ),
        ],
      ),
    );
    await tester.pumpWidget(DailyApp(home: LedgerHome(repository: repository)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('wallet-tab-2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('spending-treemap')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('stat-category-expense-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('entry-chart-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('entry-chart-1')), findsNothing);
    expect(find.byKey(const ValueKey('bill-week-strip')), findsOneWidget);
  });

  testWidgets(
    'previously linked account has an editable blank username and registration',
    (tester) async {
      const sessionChannel = MethodChannel('wangwang_wallet/cloud_session');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(sessionChannel, (_) async => null);
      addTearDown(
        () => messenger.setMockMethodCallHandler(sessionChannel, null),
      );
      await tester.pumpWidget(
        DailyApp(home: LedgerHome(repository: LinkedMemoryRepository())),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('wallet-tab-3')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('登录 / 注册'));
      await tester.pumpAndSettle();
      expect(find.text('登录汪汪钱包'), findsOneWidget);
      final fields = find.byType(TextFormField);
      expect(
        tester.widget<TextFormField>(fields.first).controller!.text,
        isEmpty,
      );
      final usernameField = find.descendant(
        of: fields.first,
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(usernameField).readOnly, isFalse);
      await tester.enterText(fields.first, 'wallet_account');
      await tester.enterText(fields.last, 'local-test-pass-123');
      await tester.tap(find.byTooltip('显示密码'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('隐藏密码'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('auth-register')));
      await tester.pumpAndSettle();
      expect(find.text('创建账号'), findsOneWidget);
      expect(find.text('8–16 个字符'), findsOneWidget);
      expect(
        tester.widget<TextFormField>(fields.first).controller!.text,
        'wallet_account',
      );
      expect(
        tester.widget<TextFormField>(fields.last).controller!.text,
        isEmpty,
      );
      expect(find.byTooltip('显示密码'), findsOneWidget);
      final registerButton = find.text('注册并登录');
      for (final length in [7, 17]) {
        await tester.enterText(fields.last, 'a' * length);
        await tester.ensureVisible(registerButton);
        await tester.tap(registerButton);
        await tester.pumpAndSettle();
        expect(find.text('请输入 8–16 个字符的密码'), findsOneWidget);
        expect(find.text('使用 wallet_account 同步本机账本？'), findsNothing);
      }
      for (final length in [8, 16]) {
        await tester.enterText(fields.last, 'a' * length);
        await tester.ensureVisible(registerButton);
        await tester.tap(registerButton);
        await tester.pumpAndSettle();
        expect(find.text('使用 wallet_account 同步本机账本？'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
      }
      expect(find.text('创建账号'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [const Size(320, 720), const Size(768, 1024)]) {
    testWidgets('all pages fit at $size with larger text', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      final repository = MemoryRepository(
        Ledger.empty().copyWith(
          entries: [
            LedgerEntry(
              id: 'layout',
              type: EntryType.expense,
              cents: 12345,
              date: now,
              category: 'expense-0',
              accountId: 'cash',
              note: '一笔有很长备注的生活支出，用来检查窄屏排版',
            ),
          ],
        ),
      );
      await tester.pumpWidget(
        DailyApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: const TextScaler.linear(1.4),
            ),
            child: LedgerHome(repository: repository),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (var tab = 0; tab < 4; tab++) {
        await tester.tap(find.byKey(ValueKey('wallet-tab-$tab')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$size $tab expanded');
        await tester.drag(
          find.byType(Scrollable).hitTestable().first,
          const Offset(0, -700),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$size $tab collapsed');
      }
      for (final title in ['登录 / 注册', '分类管理', '账单导入', '数据与备份', '检查更新']) {
        await tester.drag(
          find.byType(Scrollable).hitTestable().first,
          const Offset(0, 2000),
        );
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(
          tester.element(find.text(title)),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(AppBar, title == '登录 / 注册' ? '账号' : title),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull, reason: '$size $title');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('wallet-tab-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('wallet-add')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$size editor');
    });
  }

  testWidgets('pages stay clamped while dragging past either scroll boundary', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      DailyApp(home: LedgerHome(repository: MemoryRepository())),
    );
    await tester.pumpAndSettle();
    for (var tab = 0; tab < 4; tab++) {
      await tester.tap(find.byKey(ValueKey('wallet-tab-$tab')));
      await tester.pumpAndSettle();
      final viewport = find.byType(Scrollable).hitTestable().first;
      final scrollable = tester.state<ScrollableState>(viewport);
      final position = scrollable.position;
      for (final bottom in [false, true]) {
        position.jumpTo(
          bottom ? position.maxScrollExtent : position.minScrollExtent,
        );
        await tester.pumpAndSettle();
        final gesture = await tester.startGesture(tester.getCenter(viewport));
        await gesture.moveBy(Offset(0, bottom ? -240 : 240));
        await tester.pump();
        expect(
          position.pixels,
          bottom ? position.maxScrollExtent : position.minScrollExtent,
          reason: '$tab boundary',
        );
        expect(find.byType(StretchingOverscrollIndicator), findsNothing);
        expect(find.byType(GlowingOverscrollIndicator), findsNothing);
        await gesture.up();
        await tester.pumpAndSettle();
      }
    }
    expect(tester.takeException(), isNull);
  });

  test('date presets include today and use Monday-based calendar weeks', () {
    final presets = walletDatePresets(DateTime(2026, 1, 1, 23, 59));
    expect(
      presets['今天'],
      DateTimeRange(start: DateTime(2026), end: DateTime(2026)),
    );
    expect(
      presets['近三天'],
      DateTimeRange(start: DateTime(2025, 12, 30), end: DateTime(2026)),
    );
    expect(
      presets['本周'],
      DateTimeRange(start: DateTime(2025, 12, 29), end: DateTime(2026, 1, 4)),
    );
    expect(presets['本月']!.end, DateTime(2026, 1, 31));
    expect(presets['本年']!.end, DateTime(2026, 12, 31));
  });

  testWidgets(
    'bill filters apply date presets, types and category compatibility',
    (tester) async {
      mockAccountPreference(enabled: true);
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      final repository = MemoryRepository(
        Ledger.empty().copyWith(
          entries: [
            LedgerEntry(
              id: 'today-expense',
              type: EntryType.expense,
              cents: 100,
              date: now,
              category: 'expense-0',
              accountId: 'cash',
            ),
            LedgerEntry(
              id: 'today-income',
              type: EntryType.income,
              cents: 200,
              date: now,
              category: 'income-0',
              accountId: 'cash',
            ),
            LedgerEntry(
              id: 'previous-month',
              type: EntryType.expense,
              cents: 400,
              date: DateTime(now.year, now.month - 1, 15),
              category: 'expense-0',
              accountId: 'cash',
            ),
            LedgerEntry(
              id: 'older',
              type: EntryType.expense,
              cents: 300,
              date: DateTime(now.year, now.month, now.day - 4),
              category: 'expense-0',
              accountId: 'cash',
            ),
          ],
        ),
      );
      await tester.pumpWidget(
        DailyApp(home: LedgerHome(repository: repository)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('wallet-tab-1')));
      await tester.pumpAndSettle();
      final cells = find.byType(WalletFilterCell);
      final dateFilter = find.byKey(const ValueKey('bill-date-filter'));
      expect(cells, findsNWidgets(4));
      expect(find.text('全部类型'), findsOneWidget);
      expect(find.text('本月'), findsOneWidget);
      expect(
        tester.getTopLeft(cells.first).dy,
        tester.getTopLeft(dateFilter).dy,
      );
      expect(
        tester.getCenter(cells.first).dy,
        tester.getCenter(find.byKey(const ValueKey('bill-search-toggle'))).dy,
      );
      await tester.tap(dateFilter);
      await tester.pumpAndSettle();
      for (final label in ['今天', '近三天', '本周', '本月', '本年']) {
        expect(find.text(label), findsWidgets);
      }
      await tester.tap(find.text('今天').last);
      await tester.tap(find.text('应用日期'));
      await tester.pumpAndSettle();
      expect(find.text('共 2 笔'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('bill-expand-month')));
      await tester.pumpAndSettle();
      await tester.tap(cells.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('支出'));
      await tester.pumpAndSettle();
      expect(find.text('共 1 笔'), findsOneWidget);
      await tester.tap(cells.at(2));
      await tester.pumpAndSettle();
      await tester.tap(find.text('支出 · 餐饮'));
      await tester.pumpAndSettle();
      expect(tester.widget<WalletFilterCell>(cells.at(2)).active, isTrue);
      await tester.tap(cells.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('转账'));
      await tester.pumpAndSettle();
      expect(tester.widget<WalletFilterCell>(cells.at(2)).onTap, isNull);
      await tester.tap(find.text('清除筛选'));
      await tester.pumpAndSettle();
      expect(tester.widget<WalletFilterCell>(cells.at(2)).onTap, isNotNull);
      await tester.tap(dateFilter);
      await tester.pumpAndSettle();
      await tester.tap(find.text('全部日期').last);
      await tester.tap(find.text('应用日期'));
      await tester.pumpAndSettle();
      expect(find.text('全部日期'), findsOneWidget);
      expect(find.text('共 4 笔'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final narrow in [false, true]) {
    testWidgets(
      'new selection sheets fit and preserve selections, narrow=$narrow',
      (tester) async {
        final size = narrow ? const Size(320, 720) : const Size(390, 844);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final key = GlobalKey();
        DateTimeRange? result;
        TimeOfDay? time;
        tester.platformDispatcher.textScaleFactorTestValue = narrow ? 1.4 : 1;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: DailyApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FilledButton(
                          onPressed: () async {
                            result = await showWalletDateSheet(
                              context,
                              initial: DateTimeRange(
                                start: DateTime(2026, 12, 28),
                                end: DateTime(2026, 12, 30),
                              ),
                            );
                          },
                          child: const Text('open-date'),
                        ),
                        FilledButton(
                          onPressed: () async {
                            time = await showWalletTimeSheet(
                              context,
                              const TimeOfDay(hour: 23, minute: 59),
                            );
                          },
                          child: const Text('open-time'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> capture(String name) async {
          // Capture the Navigator overlay as well as the underlying page.
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 2);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final file = File(
              'build/ui-review/$name-${narrow ? 'narrow' : 'phone'}.png',
            );
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }

        await tester.tap(find.text('open-date'));
        await tester.pumpAndSettle();
        await capture('date-range');
        expect(tester.takeException(), isNull);
        final startCell = find.byKey(const ValueKey('calendar-2026-12-31'));
        await Scrollable.ensureVisible(
          tester.element(startCell),
          alignment: .5,
        );
        await tester.tap(startCell);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, '应用日期'))
              .onPressed,
          isNull,
        );
        await tester.tap(find.byTooltip('日历下个月'));
        await tester.pumpAndSettle();
        final endCell = find.byKey(const ValueKey('calendar-2027-01-02'));
        await Scrollable.ensureVisible(tester.element(endCell), alignment: .5);
        await tester.tap(endCell);
        await tester.pumpAndSettle();
        await tester.tap(find.text('应用日期'));
        await tester.pumpAndSettle();
        expect(
          result,
          DateTimeRange(
            start: DateTime(2026, 12, 31),
            end: DateTime(2027, 1, 2),
          ),
        );
        await tester.tap(find.text('open-time'));
        await tester.pumpAndSettle();
        await capture('time-wheel');
        final hour = tester.widget<CupertinoPicker>(
          find.byKey(const ValueKey('hour-wheel')),
        );
        final minute = tester.widget<CupertinoPicker>(
          find.byKey(const ValueKey('minute-wheel')),
        );
        expect(hour.childDelegate, isA<ListWheelChildLoopingListDelegate>());
        hour.scrollController!.jumpToItem(24);
        minute.scrollController!.jumpToItem(60);
        await tester.pumpAndSettle();
        await tester.tap(find.text('应用时间'));
        await tester.pumpAndSettle();
        expect(time, const TimeOfDay(hour: 0, minute: 0));
        await tester.tap(find.text('open-time'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('关闭'));
        await tester.pumpAndSettle();
        expect(time, isNull);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'account sheets keep transfer accounts distinct and save the destination',
    (tester) async {
      mockAccountPreference(enabled: true);
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = MemoryRepository();
      await tester.pumpWidget(
        DailyApp(home: LedgerHome(repository: repository)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('wallet-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('转账'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('entry-amount')), '20');
      var accountField = find.byKey(const ValueKey('entry-field-转出账户'));
      await tester.ensureVisible(accountField);
      await tester.tap(accountField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('银行卡').last);
      await tester.pumpAndSettle();
      accountField = find.byKey(const ValueKey('entry-field-转入账户'));
      await tester.ensureVisible(accountField);
      await tester.tap(accountField);
      await tester.pumpAndSettle();
      expect(find.text('银行卡').hitTestable(), findsNothing);
      await tester.tap(find.text('现金').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('entry-save')));
      await tester.pumpAndSettle();
      expect(repository.data.entries.single.accountId, 'bank');
      expect(repository.data.entries.single.toAccountId, 'cash');
      expect(repository.data.balance('bank'), -2000);
      expect(repository.data.balance('cash'), 2000);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'returning from editor selectors does not restore input focus or reopen keyboard',
    (tester) async {
      mockAccountPreference(enabled: true);
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        DailyApp(home: LedgerHome(repository: MemoryRepository())),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('wallet-add')));
      await tester.pumpAndSettle();
      final amount = find.byKey(const ValueKey('entry-amount'));
      FocusNode amountFocus() => tester
          .widget<EditableText>(
            find.descendant(of: amount, matching: find.byType(EditableText)),
          )
          .focusNode;
      for (final exit in ['close', 'back', 'select', 'barrier']) {
        await tester.ensureVisible(amount);
        await tester.enterText(amount, '12.30');
        await tester.pumpAndSettle();
        expect(amountFocus().hasFocus, isTrue);
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText).first)
              .keyboardType,
          TextInputType.none,
        );
        final account = find.byKey(const ValueKey('entry-field-记入账户'));
        await tester.ensureVisible(account);
        await tester.tap(account);
        await tester.pumpAndSettle();
        expect(find.text('选择账户'), findsOneWidget);
        tester.testTextInput.log.clear();
        switch (exit) {
          case 'close':
            await tester.tap(find.byTooltip('关闭'));
          case 'back':
            await tester.binding.handlePopRoute();
          case 'select':
            await tester.tap(find.text('微信').last);
          case 'barrier':
            await tester.tapAt(const Offset(20, 30));
        }
        await tester.pumpAndSettle();
        expect(find.text('选择账户'), findsNothing, reason: exit);
        expect(
          tester.testTextInput.log.where(
            (call) => call.method == 'TextInput.show',
          ),
          isEmpty,
          reason: exit,
        );
        expect(amountFocus().hasFocus, isFalse, reason: exit);
        expect(tester.testTextInput.isVisible, isFalse, reason: exit);
        expect(tester.widget<TextFormField>(amount).controller!.text, '12.30');
      }
      for (final label in ['日期', '时间']) {
        await tester.ensureVisible(amount);
        await tester.enterText(amount, '12.30');
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('关闭'));
        await tester.pumpAndSettle();
        expect(amountFocus().hasFocus, isFalse, reason: label);
        expect(tester.testTextInput.isVisible, isFalse, reason: label);
      }
      await tester.ensureVisible(amount);
      await tester.tap(amount);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .keyboardType,
        TextInputType.none,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('entry action stays centered on all four tabs', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      DailyApp(home: LedgerHome(repository: MemoryRepository())),
    );
    await tester.pumpAndSettle();
    final add = find.byKey(const ValueKey('wallet-add'));
    final center = tester.getCenter(add);
    expect(center.dx, closeTo(195, .1));
    for (var tab = 0; tab < 4; tab++) {
      await tester.tap(find.byKey(ValueKey('wallet-tab-$tab')));
      await tester.pumpAndSettle();
      expect(tester.getCenter(add), center);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('entry-amount')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('home layout at narrow width and large text', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      DailyApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 720),
            textScaler: TextScaler.linear(1.4),
          ),
          child: RepaintBoundary(
            key: boundaryKey,
            child: LedgerHome(repository: MemoryRepository()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('build/home-preview.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  });
}
