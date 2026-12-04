import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'backup_page.dart';
import 'bill_calendar_page.dart';
import 'bill_selection_page.dart';
import 'category_page.dart';
import 'cloud_page.dart';
import 'cloud_sync.dart';
import 'entry_editor.dart';
import 'import_page.dart';
import 'ledger.dart';
import 'ledger_merge.dart';
import 'my_page.dart';
import 'recycle_bin_page.dart';
import 'repository.dart';
import 'ui.dart';
import 'selection_ui.dart';
import 'update_page.dart';
import 'image_share_service.dart';
import 'ocr_service.dart';
import 'wallet_dashboard.dart';
import 'wallet_overview.dart';
import 'wallet_preferences.dart';

final walletRouteObserver = RouteObserver<ModalRoute<dynamic>>();

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const DailyApp());
}

class DailyApp extends StatelessWidget {
  const DailyApp({super.key, this.home});
  final Widget? home;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '汪汪钱包',
    debugShowCheckedModeBanner: false,
    navigatorObservers: [walletRouteObserver],
    scrollBehavior: const MaterialScrollBehavior().copyWith(
      overscroll: false,
      physics: const ClampingScrollPhysics(),
    ),
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: paper,
      colorScheme: ColorScheme.fromSeed(
        seedColor: forest,
        primary: forest,
        surface: paper,
        onSurface: ink,
      ),
      fontFamily: 'DailySans',
      fontFamilyFallback: const ['DailyChinese'],
      appBarTheme: const AppBarTheme(
        backgroundColor: paper,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        systemOverlayStyle: walletOverlay,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: forest,
          minimumSize: const Size(48, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        side: BorderSide.none,
        backgroundColor: surfaceCard,
        selectedColor: greenSelection,
        labelStyle: const TextStyle(
          color: ink,
          fontFamily: 'DailySans',
          fontFamilyFallback: ['DailyChinese'],
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: forest,
        foregroundColor: Colors.white,
        elevation: 0,
        highlightElevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceCard,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
    ),
    home: home ?? const LedgerHome(),
  );
}

class LedgerHome extends StatefulWidget {
  const LedgerHome({
    super.key,
    this.repository,
    this.imageShares,
    this.ocrService,
  });
  final LedgerRepository? repository;
  final ImageShareService? imageShares;
  final OcrService? ocrService;
  @override
  State<LedgerHome> createState() => _LedgerHomeState();
}

class _LedgerHomeState extends State<LedgerHome>
    with RouteAware, WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final repository = widget.repository ?? LedgerRepository();
  late final imageShares = widget.imageShares ?? ImageShareService();
  late final cloud = CloudSyncController(
    repository: repository,
    currentLedger: () => ledger,
    canSync: () =>
        mounted &&
        !busy &&
        !loading &&
        !loadFailed &&
        (homeRoute?.isCurrent == true || cloudRoute?.isCurrent == true),
    apply: applyCloudLedger,
  );
  ModalRoute<dynamic>? homeRoute;
  ModalRoute<dynamic>? cloudRoute;
  bool openingSharedReceipt = false;
  int scansInProgress = 0;
  Ledger? ledger;
  bool loading = true;
  bool busy = false;
  bool loadFailed = false;
  int page = 0;
  late final tabMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 185),
    value: 1,
  );
  double tabDirection = 1;
  DateTime billDay = dayStart(DateTime.now());
  BillDayRequest? billRequest;
  bool allBillDates = false;
  bool billSearchOpen = false;
  bool showAccounts = false;
  bool savingAccountPreference = false;
  bool _accountPreferenceChanged = false;
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTimeRange? range;
  EntryType? filter;
  String? filterAccount;
  String? filterCategory;
  final search = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    imageShares.start(checkSharedImage);
    load();
    unawaited(_loadAccountBreakdown());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != homeRoute) {
      walletRouteObserver.unsubscribe(this);
      homeRoute = route;
      if (route != null) walletRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPopNext() {
    checkSharedImage();
    cloud.schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    cloud.foreground(state == AppLifecycleState.resumed);
  }

  void checkSharedImage() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) openSharedImage();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> openSharedImage() async {
    if (openingSharedReceipt ||
        scansInProgress > 0 ||
        loading ||
        busy ||
        ledger == null ||
        loadFailed ||
        homeRoute?.isCurrent != true) {
      return;
    }
    openingSharedReceipt = true;
    SharedReceiptImage? image;
    var returned = false;
    try {
      image = await imageShares.takeNext();
      if (image == null) return;
      if (!mounted || homeRoute?.isCurrent != true || busy) {
        await imageShares.putBack(image);
        returned = true;
        return;
      }
      if (image.error != null || image.path == null) {
        showMessage(context, image.error ?? '分享图片无法读取，请重新分享');
      } else {
        await editEntry(null, sharedImagePath: image.path);
      }
    } on PlatformException catch (error) {
      if (mounted) showMessage(context, error.message ?? '读取分享图片失败，请重新分享');
    } finally {
      try {
        if (image != null && !returned) await imageShares.release(image);
      } on PlatformException {
        /* Private cache expires if the engine is gone. */
      }
      openingSharedReceipt = false;
      if (mounted && image != null && !returned) checkSharedImage();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    walletRouteObserver.unsubscribe(this);
    cloud.dispose();
    imageShares.dispose();
    tabMotion.dispose();
    search.dispose();
    super.dispose();
  }

  void selectTab(int next) {
    if (next == page) return;
    tabDirection = next > page ? 1 : -1;
    setState(() => page = next);
    if (!MediaQuery.disableAnimationsOf(context)) tabMotion.forward(from: 0);
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      loadFailed = false;
    });
    try {
      final result = await repository.open();
      if (mounted) {
        setState(() {
          ledger = result;
          loading = false;
        });
        checkSharedImage();
        unawaited(cloud.start());
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          loadFailed = true;
          loading = false;
        });
      }
    }
  }

  Future<void> _loadAccountBreakdown() async {
    final enabled = await WalletPreferences.readAccountBreakdown();
    if (mounted && !_accountPreferenceChanged && showAccounts != enabled) {
      setState(() => showAccounts = enabled);
    }
  }

  Future<void> setAccountBreakdown(bool enabled) async {
    if (savingAccountPreference) return;
    _accountPreferenceChanged = true;
    setState(() => savingAccountPreference = true);
    try {
      await WalletPreferences.writeAccountBreakdown(enabled);
      if (mounted) {
        setState(() {
          showAccounts = enabled;
          if (!enabled) filterAccount = null;
        });
      }
    } on PlatformException {
      if (mounted) showMessage(context, '设置未保存，请重试');
    } finally {
      if (mounted) setState(() => savingAccountPreference = false);
    }
  }

  Future<bool> commit(Ledger next, {String? snapshotReason}) async {
    if (busy) return false;
    setState(() => busy = true);
    try {
      await repository.save(next, snapshotReason: snapshotReason);
      if (mounted) {
        setState(() => showLedger(next));
        cloud.localChanged();
      }
      return true;
    } catch (_) {
      if (mounted) showMessage(context, '保存失败，请检查存储空间后重试');
      return false;
    } finally {
      if (mounted) {
        setState(() => busy = false);
        checkSharedImage();
      }
    }
  }

  void showLedger(Ledger next) {
    ledger = next;
    loadFailed = false;
    if (!next.categories.any((c) => c.id == filterCategory)) {
      filterCategory = null;
    }
    if (!next.accounts.any((a) => a.id == filterAccount)) {
      filterAccount = null;
    }
  }

  Future<bool> applyCloudLedger(
    String username,
    Ledger expected,
    Ledger next,
    DateTime completedAt,
  ) async {
    if (busy || !identical(ledger, expected)) return false;
    final changing = !sameLedger(expected, next);
    if (changing) setState(() => busy = true);
    try {
      final saved = await repository.applySync(
        username: username,
        expected: expected,
        next: changing ? next : expected,
        completedAt: completedAt,
      );
      if (mounted && saved && changing) setState(() => showLedger(next));
      return saved;
    } finally {
      if (mounted && changing) {
        setState(() => busy = false);
        checkSharedImage();
      }
    }
  }

  Future<void> openCloud() async {
    final route = MaterialPageRoute<void>(
      builder: (context) => CloudPage(sync: cloud),
    );
    cloudRoute = route;
    try {
      await Navigator.of(context).push(route);
    } finally {
      cloudRoute = null;
      cloud.schedule();
    }
  }

  Future<bool> changeRecycleBin(
    Future<Ledger> Function(Ledger) operation,
  ) async {
    final current = ledger;
    if (busy || current == null) return false;
    setState(() => busy = true);
    try {
      final next = await operation(current);
      if (mounted) {
        setState(() => showLedger(next));
        cloud.localChanged();
      }
      return true;
    } on FormatException catch (error) {
      if (mounted) showMessage(context, error.message);
      return false;
    } catch (_) {
      if (mounted) showMessage(context, '回收站保存失败，请检查存储空间后重试');
      return false;
    } finally {
      if (mounted) {
        setState(() => busy = false);
        checkSharedImage();
        cloud.schedule();
      }
    }
  }

  Future<void> selectBills(LedgerEntry first, List<LedgerEntry> visible) async {
    if (busy || ledger == null) return;
    final initialLedger = ledger!;
    final entries = visible;
    if (!entries.any((entry) => entry.id == first.id)) return;
    final count = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (context) => BillSelectionPage(
          ledger: initialLedger,
          entries: entries,
          showAccounts: showAccounts,
          initialId: first.id,
          onDelete: (ids) => changeRecycleBin(
            (_) => repository.moveToRecycleBin(initialLedger, ids),
          ),
        ),
      ),
    );
    if (mounted && count != null) showMessage(context, '已将 $count 笔账单移到回收站');
  }

  Future<void> openRecycleBin() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) => RecycleBinPage(
        repository: repository,
        showAccounts: showAccounts,
        onRestore: (access, id) => changeRecycleBin(
          (current) => repository.restoreRecycledEntry(access, current, id),
        ),
      ),
    ),
  );

  Future<void> editEntry(
    LedgerEntry? entry, {
    bool copy = false,
    String? sharedImagePath,
    bool startWithReceipt = false,
  }) async {
    if (busy) return;
    final fromBills = page == 1;
    final originalDay = billDay;
    DateTime? savedDay;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => EntryEditor(
          ledger: ledger!,
          showAccounts: showAccounts,
          entry: entry,
          copy: copy,
          initialDate: fromBills ? originalDay : null,
          startWithReceipt: startWithReceipt,
          initialImagePath: sharedImagePath,
          ocrService: widget.ocrService,
          onScanningChanged: (scanning) {
            scansInProgress += scanning ? 1 : -1;
            if (!scanning && mounted) checkSharedImage();
          },
          onSave: (value) async {
            final success = await commit(
              ledger!.copyWith(
                lastAccountId: value.accountId,
                entries: [
                  ...ledger!.entries.where((e) => e.id != value.id),
                  value,
                ],
              ),
            );
            if (success) savedDay = value.date;
            return success;
          },
          onCopy: entry == null ? null : () => editEntry(entry, copy: true),
          onDelete: entry == null
              ? null
              : () async {
                  if (!await confirmAction(
                    this.context,
                    '删除这笔账单？',
                    '账单会移到「我的 → 回收站」，并重新计算收支和余额。',
                  )) {
                    return false;
                  }
                  return changeRecycleBin(
                    (current) =>
                        repository.moveToRecycleBin(current, {entry.id}),
                  );
                },
        ),
      ),
    );
    if (mounted && fromBills) {
      setState(() {
        if (savedDay != null) resetBillFilters();
        billRequest = BillDayRequest(savedDay ?? originalDay);
      });
    }
  }

  Future<void> openBackup() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) => BackupPage(
        repository: repository,
        currentLedger: () => ledger,
        onRestore: (next, reason) => commit(next, snapshotReason: reason),
      ),
    ),
  );

  Future<void> openBillImport() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) => BillImportPage(
        currentLedger: () => ledger!,
        showAccounts: showAccounts,
        onCommit: (next, reason) => commit(next, snapshotReason: reason),
      ),
    ),
  );

  Future<void> setBudget({DateTime? forMonth}) async {
    final target = forMonth ?? month;
    final key = monthKey(target);
    final result = await showDialog<String>(
      context: context,
      builder: (context) =>
          BudgetDialog(month: target, cents: ledger!.budgets[key]),
    );
    if (result == null || !mounted) return;
    final budgets = Map<String, int>.from(ledger!.budgets);
    if (result.isEmpty) {
      budgets.remove(key);
    } else {
      budgets[key] = parseMoney(result);
    }
    await commit(ledger!.copyWith(budgets: budgets));
  }

  List<LedgerEntry> get filteredEntries => ledger!.selectEntries(
    start: range?.start ?? DateTime(1900),
    end: range?.end ?? DateTime(2100, 12, 31),
    type: filter,
    accountId: filterAccount,
    categoryId: filterCategory,
    query: search.text,
    searchAccounts: showAccounts,
  );
  void clearFilters() => setState(resetBillFilters);

  void resetBillFilters() {
    range = null;
    allBillDates = false;
    filter = null;
    filterAccount = null;
    filterCategory = null;
    search.clear();
    billSearchOpen = false;
  }

  Future<void> pickRange() async {
    final selected = await showWalletDateSheet(
      context,
      initial:
          range ??
          (allBillDates
              ? walletAllDates()
              : DateTimeRange(
                  start: DateTime(billDay.year, billDay.month),
                  end: DateTime(billDay.year, billDay.month + 1, 0),
                )),
    );
    if (selected != null && mounted) {
      setState(() {
        allBillDates = isWalletAllDates(selected);
        range = allBillDates ? null : selected;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (loadFailed || ledger == null) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.storage_rounded, size: 48, color: forest),
                  const SizedBox(height: 18),
                  const Text(
                    '账本暂时无法打开',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '可重试读取，或选择本机快照、外部备份恢复账本。',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  FilledButton(onPressed: load, child: const Text('重新打开')),
                  TextButton(onPressed: openBackup, child: const Text('恢复账本')),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final data = ledger!;
    final motion = tabMotion.drive(CurveTween(curve: Curves.easeOutCubic));
    return Scaffold(
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: walletOverlay,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              if (busy) const LinearProgressIndicator(minHeight: 2),
              Expanded(
                child: FadeTransition(
                  opacity: motion.drive(Tween(begin: .72, end: 1.0)),
                  child: SlideTransition(
                    position: motion.drive(
                      Tween(
                        begin: Offset(.026 * tabDirection, 0),
                        end: Offset.zero,
                      ),
                    ),
                    child: IndexedStack(
                      index: page,
                      sizing: StackFit.expand,
                      children: [
                        WalletDayPage(
                          ledger: data,
                          showAccounts: showAccounts,
                          onDay: (day) => openBills(day),
                          onReceipt: busy
                              ? null
                              : () => editEntry(null, startWithReceipt: true),
                          onEdit: busy ? null : (entry) => editEntry(entry),
                          onBudget: busy
                              ? null
                              : () => setBudget(forMonth: DateTime.now()),
                        ),
                        BillCalendarPage(
                          ledger: data,
                          showAccounts: showAccounts,
                          entries: filteredEntries,
                          filters: billControls,
                          range: range,
                          allDates: allBillDates,
                          request: billRequest,
                          onDateChanged: (date) => billDay = date,
                          onBrowseMonth: () {
                            if (range != null || allBillDates) {
                              setState(() {
                                range = null;
                                allBillDates = false;
                              });
                            }
                          },
                          onEdit: busy ? null : (entry) => editEntry(entry),
                          onSelect: busy ? null : selectBills,
                        ),
                        WalletStatsPage(
                          ledger: data,
                          month: month,
                          onMonthStep: (step) => setState(
                            () => month = DateTime(
                              month.year,
                              month.month + step,
                            ),
                          ),
                          onPickMonth: pickStatisticsMonth,
                          onCategory: openCategoryBills,
                          onDay: (day) => openBills(day),
                          onBudget: busy ? null : setBudget,
                        ),
                        Column(
                          children: [
                            const WalletTitleBar(title: '我的'),
                            Expanded(
                              child: ListView(
                                padding: const EdgeInsets.all(walletHSpace),
                                children: [myContent()],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: WalletTabBar(
        index: page,
        onSelect: selectTab,
        onAdd: busy ? null : () => editEntry(null),
      ),
    );
  }

  Future<void> pickStatisticsMonth() async {
    final selected = await walletSheet<DateTime>(
      context,
      WalletMonthSheet(initial: month),
    );
    if (selected != null && mounted) setState(() => month = selected);
  }

  void openBills(DateTime day, {String? expenseCategory}) {
    setState(() {
      resetBillFilters();
      filter = expenseCategory == null ? null : EntryType.expense;
      filterCategory = expenseCategory;
      billRequest = BillDayRequest(day);
    });
    selectTab(1);
  }

  void openCategoryBills(String category) {
    final entries = ledger!.selectEntries(
      start: month,
      end: DateTime(month.year, month.month + 1, 0),
      type: EntryType.expense,
      categoryId: category,
    );
    openBills(entries.firstOrNull?.date ?? month, expenseCategory: category);
  }

  Widget billControls(List<LedgerEntry> bills) {
    final income = bills
        .where((e) => e.type == EntryType.income)
        .fold(0, (sum, e) => sum + e.cents);
    final expense = bills
        .where((e) => e.type == EntryType.expense)
        .fold(0, (sum, e) => sum + e.cents);
    Future<void> pickType() async {
      final value = await showWalletChoices<String>(
        context,
        title: '收支类型',
        selected: filter?.name ?? '',
        options: const [
          WalletOption('', '全部类型', icon: Icons.receipt_long_rounded),
          WalletOption('expense', '支出', icon: Icons.north_east_rounded),
          WalletOption('income', '收入', icon: Icons.south_west_rounded),
          WalletOption('transfer', '转账', icon: Icons.swap_horiz_rounded),
        ],
      );
      if (value == null || !mounted) return;
      setState(() {
        filter = value.isEmpty ? null : EntryType.values.byName(value);
        if (filter == EntryType.transfer ||
            (filterCategory != null &&
                filter != null &&
                ledger!.categoryById(filterCategory!).type != filter)) {
          filterCategory = null;
        }
      });
    }

    Future<void> pickAccount() async {
      final value = await showWalletChoices<String>(
        context,
        title: '筛选账户',
        selected: filterAccount ?? '',
        options: [
          const WalletOption(
            '',
            '全部账户',
            icon: Icons.account_balance_wallet_outlined,
          ),
          ...ledger!.accounts.map(
            (a) => WalletOption(
              a.id,
              a.name,
              icon: Icons.account_balance_wallet_outlined,
            ),
          ),
        ],
      );
      if (value != null && mounted) {
        setState(() => filterAccount = value.isEmpty ? null : value);
      }
    }

    Future<void> pickCategory() async {
      final value = await showWalletChoices<String>(
        context,
        title: '筛选分类',
        selected: filterCategory ?? '',
        options: [
          const WalletOption('', '全部分类', icon: Icons.grid_view_rounded),
          ...ledger!.categories
              .where((c) => filter == null || c.type == filter)
              .map(
                (c) => WalletOption(
                  c.id,
                  '${c.type == EntryType.expense ? '支出' : '收入'} · ${c.name}',
                  icon: categoryIcon(c.icon),
                ),
              ),
        ],
      );
      if (value != null && mounted) {
        setState(() => filterCategory = value.isEmpty ? null : value);
      }
    }

    final active =
        range != null ||
        allBillDates ||
        filter != null ||
        filterAccount != null ||
        filterCategory != null ||
        search.text.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          key: const ValueKey('bill-filter-bar'),
          children: [
            Expanded(
              child: WalletFilterCell(
                label: '类型',
                icon: Icons.tune_rounded,
                value: filter == null
                    ? '全部类型'
                    : switch (filter!) {
                        EntryType.expense => '支出',
                        EntryType.income => '收入',
                        EntryType.transfer => '转账',
                      },
                active: filter != null,
                onTap: pickType,
              ),
            ),
            if (showAccounts) ...[
              const SizedBox(width: 5),
              Expanded(
                child: WalletFilterCell(
                  label: '账户',
                  icon: Icons.account_balance_wallet_outlined,
                  value: filterAccount == null
                      ? '全部账户'
                      : ledger!.accountName(filterAccount!),
                  active: filterAccount != null,
                  onTap: pickAccount,
                ),
              ),
            ],
            const SizedBox(width: 5),
            Expanded(
              child: WalletFilterCell(
                label: '分类',
                icon: Icons.category_outlined,
                value: filterCategory == null
                    ? '全部分类'
                    : ledger!.categoryById(filterCategory!).name,
                active: filterCategory != null,
                onTap: filter == EntryType.transfer ? null : pickCategory,
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: WalletFilterCell(
                key: const ValueKey('bill-date-filter'),
                label: '日期',
                icon: Icons.calendar_today_outlined,
                value: allBillDates
                    ? '全部日期'
                    : range == null
                    ? '本月'
                    : walletRangeLabel(range!, DateTime.now()),
                active: range != null || allBillDates,
                onTap: pickRange,
              ),
            ),
            const SizedBox(width: 5),
            IconButton.filledTonal(
              key: const ValueKey('bill-search-toggle'),
              isSelected: billSearchOpen,
              tooltip: billSearchOpen ? '关闭搜索' : '搜索账单',
              onPressed: () => setState(() {
                billSearchOpen = !billSearchOpen;
                if (!billSearchOpen) search.clear();
              }),
              style: IconButton.styleFrom(
                minimumSize: const Size(44, 46),
                backgroundColor: billSearchOpen ? forest : greenSurface,
                foregroundColor: billSearchOpen ? Colors.white : forest,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              icon: const Icon(Icons.search_rounded, size: 20),
              selectedIcon: const Icon(Icons.close_rounded, size: 20),
            ),
          ],
        ),
        if (billSearchOpen)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextField(
              controller: search,
              decoration: InputDecoration(
                hintText: showAccounts ? '搜索备注、分类或账户' : '搜索备注或分类',
                prefixIcon: const Icon(Icons.search_rounded),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  children: [
                    Text(
                      '共 ${bills.length} 笔',
                      style: const TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      '支出 ${yuan(expense)} · 收入 ${yuan(income)}',
                      style: const TextStyle(color: muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ),
            if (active)
              TextButton(onPressed: clearFilters, child: const Text('清除筛选')),
          ],
        ),
      ],
    );
  }

  Widget myContent() {
    final now = DateTime.now();
    final currentMonth = DateTime(now.year, now.month);
    return MyPageContent(
      cloud: cloud,
      budgetMonth: currentMonth,
      budgetCents: ledger!.budgets[monthKey(currentMonth)],
      showAccounts: showAccounts,
      onAccountBreakdown: savingAccountPreference ? null : setAccountBreakdown,
      onAccount: busy ? null : openCloud,
      onCategories: busy
          ? null
          : () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (context) =>
                    CategoryPage(ledger: ledger!, onSave: commit),
              ),
            ),
      onBudget: busy ? null : () => setBudget(forMonth: currentMonth),
      onImport: busy ? null : openBillImport,
      onBackup: busy ? null : openBackup,
      onRecycleBin: busy ? null : openRecycleBin,
      onUpdate: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (context) => const UpdatePage())),
      onAbout: () => showAboutDialog(
        context: context,
        applicationName: '汪汪钱包',
        applicationVersion: 'v$appVersion · 构建 $appBuild',
        applicationIcon: Image.asset(
          'assets/brand/wangwang-wallet-logo.png',
          width: 48,
          height: 48,
        ),
        children: const [Text('账本支持离线使用、云同步和 JSON 完整备份。')],
      ),
    );
  }
}

class BudgetDialog extends StatefulWidget {
  const BudgetDialog({super.key, required this.month, this.cents});
  final DateTime month;
  final int? cents;
  @override
  State<BudgetDialog> createState() => _BudgetDialogState();
}

class _BudgetDialogState extends State<BudgetDialog> {
  final form = GlobalKey<FormState>();
  late final controller = TextEditingController(
    text: widget.cents == null ? '' : money(widget.cents!),
  );
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${widget.month.month} 月生活预算'),
    content: Form(
      key: form,
      child: TextFormField(
        controller: controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(hintText: '输入金额，留空移除预算'),
        validator: (value) {
          if (value == null || value.trim().isEmpty) return null;
          try {
            if (parseMoney(value) <= 0) return '预算应大于零';
          } on FormatException catch (error) {
            return error.message;
          }
          return null;
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () {
          if (form.currentState!.validate()) {
            Navigator.pop(context, controller.text.trim());
          }
        },
        child: const Text('保存预算'),
      ),
    ],
  );
}
