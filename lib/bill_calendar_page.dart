import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'ledger.dart';
import 'selection_ui.dart';
import 'ui.dart';
import 'wallet_overview.dart';

const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];
final _firstWeek = DateTime.utc(1899, 12, 25);
final _lastDay = DateTime(2100, 12, 31);
final _firstDay = DateTime(1900);

DateTime _addDays(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);
DateTime _monthOf(DateTime date) => DateTime(date.year, date.month);
int _monthIndex(DateTime date) =>
    (date.year - _firstDay.year) * 12 + date.month - 1;
DateTime _indexedMonth(int index) => DateTime(_firstDay.year, index + 1);
int _weekIndex(DateTime date) =>
    DateTime.utc(
      date.year,
      date.month,
      date.day,
    ).difference(_firstWeek).inDays ~/
    7;
DateTime _weekDay(int index, int weekday) {
  final utc = _firstWeek.add(Duration(days: index * 7 + weekday));
  return DateTime(utc.year, utc.month, utc.day);
}

class BillDayRequest {
  const BillDayRequest(this.date);
  final DateTime date;
}

class BillCalendarPage extends StatefulWidget {
  const BillCalendarPage({
    super.key,
    required this.ledger,
    required this.entries,
    required this.filters,
    required this.allDates,
    required this.range,
    required this.request,
    required this.onDateChanged,
    required this.onBrowseMonth,
    required this.onEdit,
    required this.onSelect,
    required this.showAccounts,
  });

  final Ledger ledger;
  final bool showAccounts;
  final List<LedgerEntry> entries;
  final Widget Function(List<LedgerEntry>) filters;
  final bool allDates;
  final DateTimeRange? range;
  final BillDayRequest? request;
  final ValueChanged<DateTime> onDateChanged;
  final VoidCallback onBrowseMonth;
  final ValueChanged<LedgerEntry>? onEdit;
  final void Function(LedgerEntry, List<LedgerEntry>)? onSelect;

  @override
  State<BillCalendarPage> createState() => _BillCalendarPageState();
}

class _BillCalendarPageState extends State<BillCalendarPage> {
  final _scroll = ScrollController();
  late final _weeks = PageController(initialPage: _weekIndex(_day));
  final _calendarKey = GlobalKey();
  final _filtersKey = GlobalKey();
  late DateTime _day = dayStart(widget.request?.date ?? DateTime.now());
  late DateTime _month = _monthOf(_day);
  DateTime? _placeholder;
  DateTime? _expandedStart;
  late _BillLayout _layout;
  double _weekHeight = 72;
  bool _compact = false;
  bool _seeking = false;
  int _scrollRequest = 0;
  int _shownWeek = -1;

  @override
  void initState() {
    super.initState();
    _shownWeek = _weekIndex(_day);
    _scroll.addListener(_scrollChanged);
    if (widget.request case final request?) _requestAfterBuild(request);
  }

  @override
  void didUpdateWidget(BillCalendarPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.request != null &&
        !identical(oldWidget.request, widget.request)) {
      _requestAfterBuild(widget.request!);
    } else if (widget.range != oldWidget.range && widget.range != null) {
      final range = widget.range!;
      final now = dayStart(DateTime.now());
      final target = now.isBefore(range.start)
          ? dayStart(range.start)
          : now.isAfter(range.end)
          ? dayStart(range.end)
          : now;
      _requestAfterBuild(BillDayRequest(target));
    }
  }

  void _requestAfterBuild(BillDayRequest request) {
    final date = dayStart(request.date);
    _day = date;
    _month = _monthOf(date);
    _placeholder = date;
    _expandedStart = null;
    _compact = true;
    _seeking = true;
    final serial = ++_scrollRequest;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || serial != _scrollRequest) return;
      widget.onDateChanged(_day);
      _moveWeek(_day, animate: false);
      _goToDay(serial, animate: false);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _weeks.dispose();
    super.dispose();
  }

  double get _calendarHeight => _calendarKey.currentContext?.size?.height ?? 0;
  double get _prefixHeight =>
      _calendarHeight + (_filtersKey.currentContext?.size?.height ?? 0);

  void _moveWeek(DateTime date, {required bool animate}) {
    final next = _weekIndex(date);
    if (next == _shownWeek) return;
    final previous = _shownWeek;
    _shownWeek = next;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_weeks.hasClients || next != _shownWeek) return;
      if (animate &&
          (next - previous).abs() == 1 &&
          !MediaQuery.disableAnimationsOf(context)) {
        unawaited(
          _weeks.animateToPage(
            next,
            duration: const Duration(milliseconds: 175),
            curve: Curves.easeOutCubic,
          ),
        );
      } else {
        _weeks.jumpToPage(next);
      }
    });
  }

  void _scrollChanged() {
    if (!mounted || !_scroll.hasClients || _seeking) return;
    final height = _calendarHeight;
    if (height <= 0) return;
    final folded = _scroll.offset >= height - 1;
    final date = folded
        ? _layout.dayAt(_scroll.offset + _weekHeight - _prefixHeight + 3) ??
              _day
        : _day;
    if (folded == _compact && dayKey(date) == dayKey(_day)) return;
    setState(() {
      _compact = folded;
      _day = date;
    });
    _moveWeek(date, animate: folded);
    widget.onDateChanged(date);
  }

  void _chooseDay(DateTime date) {
    final serial = ++_scrollRequest;
    final wasCompact = _compact;
    final nextMonth = _monthOf(date);
    final monthChanged = nextMonth != _month;
    setState(() {
      _day = date;
      _month = nextMonth;
      _placeholder = date;
      _expandedStart = null;
      _compact = true;
      _seeking = true;
    });
    widget.onDateChanged(date);
    _moveWeek(date, animate: wasCompact);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && serial == _scrollRequest) {
        _goToDay(serial, animate: wasCompact && !monthChanged);
      }
    });
  }

  void _chooseHeatmapDay(DateTime date) {
    ++_scrollRequest;
    _seeking = false;
    setState(() {
      _day = date;
      _month = _monthOf(date);
      _placeholder = date;
      _expandedStart = date;
    });
    _moveWeek(date, animate: false);
    widget.onDateChanged(date);
  }

  Future<void> _goToDay(int serial, {required bool animate}) async {
    if (!_scroll.hasClients) {
      _seeking = false;
      return;
    }
    final offset = _layout.offsetFor(_day) ?? 0;
    final target = math
        .max(_calendarHeight, _prefixHeight + offset - _weekHeight)
        .clamp(0.0, _scroll.position.maxScrollExtent)
        .toDouble();
    if (animate &&
        !MediaQuery.disableAnimationsOf(context) &&
        (target - _scroll.offset).abs() <
            _scroll.position.viewportDimension * 1.1) {
      await _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 185),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scroll.jumpTo(target);
    }
    if (mounted && serial == _scrollRequest) _seeking = false;
  }

  void _showMonth(DateTime date) {
    final serial = ++_scrollRequest;
    setState(() {
      _month = _monthOf(date);
      _day = dayStart(date);
      _placeholder = null;
      _expandedStart = null;
      _compact = false;
      _seeking = true;
    });
    widget.onDateChanged(_day);
    _moveWeek(_day, animate: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || serial != _scrollRequest) return;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _seeking = false;
    });
  }

  void _changeMonth(DateTime month) {
    if (month.isBefore(_firstDay) ||
        month.isAfter(_lastDay) ||
        month == _month) {
      return;
    }
    widget.onBrowseMonth();
    final now = dayStart(DateTime.now());
    _showMonth(_monthOf(now) == _monthOf(month) ? now : _monthOf(month));
  }

  Future<void> _pickMonth() async {
    final month = await walletSheet<DateTime>(
      context,
      WalletMonthSheet(initial: _month),
    );
    if (month != null && mounted) _changeMonth(month);
  }

  @override
  Widget build(BuildContext context) {
    final monthEntries = widget.allDates || widget.range != null
        ? widget.entries
        : widget.entries
              .where((entry) => _monthOf(entry.date) == _month)
              .toList();
    final start = _expandedStart;
    final entries = start == null
        ? monthEntries
        : monthEntries
              .where((entry) => !dayStart(entry.date).isAfter(start))
              .toList();
    final totals = dailyExpenses(widget.ledger.entries);
    final maximum = _monthMaximum(totals, _month);
    final weekMaximum = _monthMaximum(totals, _monthOf(_day));
    final scaler = MediaQuery.textScalerOf(context);
    final scale = scaler.scale(14) / 14;
    _weekHeight = 72 + math.max(0, (scale - 1) * 34);
    _layout = _BillLayout(
      entries,
      _placeholder,
      rowExtent: math.max(47, 39 * scale + 9),
    );
    return Column(
      children: [
        WalletTitleBar(
          title: '账单',
          action: TextButton(
            key: const ValueKey('bill-today'),
            onPressed: () {
              widget.onBrowseMonth();
              _chooseDay(dayStart(DateTime.now()));
            },
            child: const Text('今天'),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, viewport) => Stack(
              children: [
                NotificationListener<ScrollStartNotification>(
                  onNotification: (notification) {
                    if (notification.depth == 0 &&
                        notification.dragDetails != null &&
                        _seeking) {
                      _scrollRequest++;
                      _seeking = false;
                    }
                    return false;
                  },
                  child: CustomScrollView(
                    key: const ValueKey('bill-scroll'),
                    controller: _scroll,
                    slivers: [
                      SliverToBoxAdapter(
                        child: _MonthHeatmap(
                          key: _calendarKey,
                          month: _month,
                          selected: _day,
                          totals: totals,
                          maximum: maximum,
                          onPickMonth: _pickMonth,
                          onBrowse: _changeMonth,
                          onStep: (step) => _changeMonth(
                            DateTime(_month.year, _month.month + step),
                          ),
                          onDay: _chooseHeatmapDay,
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: Padding(
                          key: _filtersKey,
                          padding: const EdgeInsets.fromLTRB(
                            walletHSpace,
                            10,
                            walletHSpace,
                            6,
                          ),
                          child: widget.filters(entries),
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: walletHSpace,
                        ),
                        sliver: _layout.lines.isEmpty
                            ? SliverToBoxAdapter(
                                child: emptyState('这里还没有账单', '试试切换月份或调整筛选条件。'),
                              )
                            : SliverVariedExtentList.builder(
                                itemCount: _layout.lines.length,
                                itemExtentBuilder: (index, _) =>
                                    _layout.lines[index].extent,
                                itemBuilder: (context, index) =>
                                    _buildLine(_layout.lines[index], entries),
                              ),
                      ),
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: _layout.lines.isEmpty
                              ? 20
                              : math.max(
                                  20,
                                  viewport.maxHeight -
                                      _weekHeight -
                                      _layout.lastDayHeight +
                                      8,
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Offstage(
                    offstage: !_compact,
                    child: Material(
                      key: const ValueKey('bill-week-strip'),
                      color: paper,
                      elevation: 2,
                      shadowColor: walletLine,
                      child: SizedBox(
                        height: _weekHeight,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            walletHSpace,
                            0,
                            walletHSpace,
                            4,
                          ),
                          child: Column(
                            children: [
                              SizedBox(
                                height: 29 + math.max(0, (scale - 1) * 13),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        _heading(_day),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      key: const ValueKey('bill-expand-month'),
                                      tooltip: '展开月历',
                                      padding: EdgeInsets.zero,
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(
                                        Icons.calendar_month_outlined,
                                        color: forest,
                                        size: 20,
                                      ),
                                      onPressed: () => _showMonth(_day),
                                    ),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: PageView.builder(
                                  key: const ValueKey('bill-week-pages'),
                                  controller: _weeks,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: _weekIndex(_lastDay) + 1,
                                  itemBuilder: (context, index) => Row(
                                    children: [
                                      for (var i = 0; i < 7; i++)
                                        Expanded(
                                          child: Padding(
                                            padding: EdgeInsets.only(
                                              right: i == 6 ? 0 : 4,
                                            ),
                                            child: _HeatDay(
                                              date: _weekDay(index, i),
                                              selected: _day,
                                              cents:
                                                  totals[dayKey(
                                                    _weekDay(index, i),
                                                  )] ??
                                                  0,
                                              maximum: weekMaximum,
                                              weekday: _weekdays[i],
                                              onDay: _chooseDay,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLine(_BillLine line, List<LedgerEntry> entries) {
    if (line.entry case final entry?) {
      return WalletLedgerRow(
        entry: entry,
        ledger: widget.ledger,
        showAccounts: widget.showAccounts,
        onTap: widget.onEdit == null ? null : () => widget.onEdit!(entry),
        onLongPress: widget.onSelect == null
            ? null
            : () => widget.onSelect!(entry, entries),
      );
    }
    if (line.empty) {
      return const Align(
        alignment: Alignment.centerLeft,
        child: Text(
          '当天没有符合条件的账单',
          style: TextStyle(color: muted, fontSize: 12),
        ),
      );
    }
    return Container(
      key: ValueKey('day-${dayKey(line.day)}'),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: walletLine)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _heading(line.day),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
          ),
          Flexible(
            child: Text(
              '支出 ${yuan(line.expense)}',
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: muted),
            ),
          ),
        ],
      ),
    );
  }
}

String _heading(DateTime date) => dayKey(date) == dayKey(DateTime.now())
    ? '${dayLabel(date)} · 今天'
    : date.year != DateTime.now().year
    ? '${date.year}年${dayLabel(date)}'
    : dayLabel(date);

int _monthMaximum(Map<String, int> totals, DateTime month) {
  final days = DateTime(month.year, month.month + 1, 0).day;
  var max = 0;
  for (var i = 1; i <= days; i++) {
    max = math.max(
      max,
      totals[dayKey(DateTime(month.year, month.month, i))] ?? 0,
    );
  }
  return max;
}

class _BillLine {
  const _BillLine(
    this.day,
    this.extent, {
    this.entry,
    this.expense = 0,
    this.empty = false,
  });
  final DateTime day;
  final double extent;
  final LedgerEntry? entry;
  final int expense;
  final bool empty;
}

class _BillLayout {
  _BillLayout(
    List<LedgerEntry> entries,
    DateTime? extra, {
    required double rowExtent,
  }) {
    final groups = <DateTime, List<LedgerEntry>>{};
    for (final entry in entries) {
      (groups[dayStart(entry.date)] ??= []).add(entry);
    }
    if (extra != null) groups.putIfAbsent(dayStart(extra), () => []);
    final dates = groups.keys.toList()..sort((a, b) => b.compareTo(a));
    var offset = 0.0;
    for (final date in dates) {
      final items = groups[date]!;
      _starts.add((date, offset));
      final headerExtent = math.max(38.0, rowExtent * .76);
      lines.add(
        _BillLine(
          date,
          headerExtent,
          expense: items
              .where((entry) => entry.type == EntryType.expense)
              .fold(0, (sum, entry) => sum + entry.cents),
        ),
      );
      if (items.isEmpty) {
        lines.add(_BillLine(date, rowExtent, empty: true));
      } else {
        for (final item in items) {
          lines.add(_BillLine(date, rowExtent, entry: item));
        }
      }
      lastDayHeight = headerExtent + rowExtent * math.max(1, items.length);
      offset += lastDayHeight;
    }
  }

  final lines = <_BillLine>[];
  final _starts = <(DateTime, double)>[];
  double lastDayHeight = 0;

  double? offsetFor(DateTime date) {
    for (final (day, offset) in _starts) {
      if (date == day) return offset;
    }
    return null;
  }

  DateTime? dayAt(double offset) {
    if (_starts.isEmpty) return null;
    var first = 0;
    var last = _starts.length - 1;
    while (first < last) {
      final mid = (first + last + 1) ~/ 2;
      if (_starts[mid].$2 <= offset) {
        first = mid;
      } else {
        last = mid - 1;
      }
    }
    return _starts[first].$1;
  }
}

class _MonthHeatmap extends StatefulWidget {
  const _MonthHeatmap({
    super.key,
    required this.month,
    required this.selected,
    required this.totals,
    required this.maximum,
    required this.onPickMonth,
    required this.onBrowse,
    required this.onStep,
    required this.onDay,
  });
  final DateTime month, selected;
  final Map<String, int> totals;
  final int maximum;
  final VoidCallback onPickMonth;
  final ValueChanged<DateTime> onBrowse;
  final ValueChanged<int> onStep;
  final ValueChanged<DateTime> onDay;

  @override
  State<_MonthHeatmap> createState() => _MonthHeatmapState();
}

class _MonthHeatmapState extends State<_MonthHeatmap> {
  late final _months = PageController(initialPage: _monthIndex(widget.month));

  @override
  void didUpdateWidget(_MonthHeatmap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.month == oldWidget.month) return;
    final target = _monthIndex(widget.month);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_months.hasClients ||
          target != _monthIndex(widget.month)) {
        return;
      }
      final current = _months.page?.round();
      if (current == target) return;
      if (current != null &&
          (current - target).abs() == 1 &&
          !MediaQuery.disableAnimationsOf(context)) {
        unawaited(
          _months.animateToPage(
            target,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
          ),
        );
      } else {
        _months.jumpToPage(target);
      }
    });
  }

  @override
  void dispose() {
    _months.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final month = widget.month;
    final height = math.max(
      36.0,
      MediaQuery.textScalerOf(context).scale(14) + 17,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(walletHSpace, 8, walletHSpace, 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: walletLine)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: widget.onPickMonth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${month.year} 年',
                        style: const TextStyle(color: muted, fontSize: 11),
                      ),
                      Text(
                        '${month.month} 月',
                        style: const TextStyle(
                          height: 1.1,
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              WalletMonthControl(
                month: month,
                onStep: widget.onStep,
                onPick: widget.onPickMonth,
                showLabel: false,
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Divider(height: 1, color: walletLine),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                for (final text in _weekdays)
                  Expanded(
                    child: Center(
                      child: Text(
                        text,
                        style: const TextStyle(color: muted, fontSize: 11),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: height * 6,
            child: PageView.builder(
              key: const ValueKey('bill-month-pages'),
              controller: _months,
              itemCount: _monthIndex(_lastDay) + 1,
              onPageChanged: (index) => widget.onBrowse(_indexedMonth(index)),
              itemBuilder: (context, index) {
                final pageMonth = _indexedMonth(index);
                final first = _addDays(pageMonth, 1 - pageMonth.weekday);
                final maximum = _monthMaximum(widget.totals, pageMonth);
                return Column(
                  children: [
                    for (var week = 0; week < 6; week++)
                      SizedBox(
                        height: height,
                        child: Row(
                          children: [
                            for (var i = 0; i < 7; i++)
                              Expanded(
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    right: i == 6 ? 0 : 4,
                                    bottom: 3,
                                  ),
                                  child: _HeatDay(
                                    date: _addDays(first, week * 7 + i),
                                    selected: widget.selected,
                                    cents:
                                        widget.totals[dayKey(
                                          _addDays(first, week * 7 + i),
                                        )] ??
                                        0,
                                    maximum: maximum,
                                    inMonth:
                                        _addDays(first, week * 7 + i).month ==
                                        pageMonth.month,
                                    onDay: widget.onDay,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              const Expanded(
                child: Text(
                  '每日支出',
                  style: TextStyle(color: muted, fontSize: 11),
                ),
              ),
              const Text('¥0', style: TextStyle(color: muted, fontSize: 10)),
              const SizedBox(width: 4),
              for (final stop in [0.0, .20, .40, .60, .80, 1.0])
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: 2),
                  color: Color.lerp(greenSurface, forest, stop),
                ),
              Flexible(
                child: Text(
                  yuan(widget.maximum),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: muted, fontSize: 10),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeatDay extends StatelessWidget {
  const _HeatDay({
    required this.date,
    required this.selected,
    required this.cents,
    required this.maximum,
    required this.onDay,
    this.inMonth = true,
    this.weekday,
  });
  final DateTime date, selected;
  final int cents, maximum;
  final bool inMonth;
  final String? weekday;
  final ValueChanged<DateTime> onDay;

  @override
  Widget build(BuildContext context) {
    final chosen = date == selected;
    final valid = !date.isBefore(_firstDay) && !date.isAfter(_lastDay);
    final strength = cents == 0 || maximum <= 0
        ? 0.0
        : .14 + .86 * math.sqrt((cents / maximum).clamp(0, 1));
    final color = Color.lerp(
      greenSurface,
      forest,
      inMonth ? strength : strength * .34,
    )!;
    final foreground = color.computeLuminance() < .31
        ? Colors.white
        : inMonth
        ? ink
        : muted;
    return Semantics(
      selected: chosen,
      button: true,
      enabled: valid,
      label: '${dayKey(date)}，支出 ${yuan(cents)}',
      child: Material(
        color: color,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: chosen
              ? BorderSide(
                  color: foreground == Colors.white ? greenSelection : forest,
                  width: 1.5,
                )
              : BorderSide.none,
        ),
        child: InkWell(
          key: ValueKey('${weekday == null ? 'heat' : 'week'}-${dayKey(date)}'),
          onTap: valid ? () => onDay(date) : null,
          borderRadius: BorderRadius.circular(6),
          child: Center(
            child: ExcludeSemantics(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (weekday != null)
                      Text(
                        weekday!,
                        style: TextStyle(
                          fontSize: 9,
                          height: 1.1,
                          color: foreground,
                        ),
                      ),
                    Text(
                      '${date.day}',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.15,
                        color: foreground,
                        fontWeight: chosen ? FontWeight.w900 : FontWeight.w700,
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
