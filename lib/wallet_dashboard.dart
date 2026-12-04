import 'package:flutter/material.dart';

import 'ledger.dart';
import 'ui.dart';
import 'wallet_overview.dart';

class WalletDayPage extends StatelessWidget {
  const WalletDayPage({
    super.key,
    required this.ledger,
    required this.onDay,
    required this.onReceipt,
    required this.onEdit,
    required this.onBudget,
    required this.showAccounts,
  });

  final Ledger ledger;
  final bool showAccounts;
  final ValueChanged<DateTime> onDay;
  final VoidCallback? onReceipt, onBudget;
  final ValueChanged<LedgerEntry>? onEdit;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = ledger.selectEntries(start: now, end: now);
    final todaySpend = dailyExpenses(today)[dayKey(now)] ?? 0;
    return Column(
      children: [
        WalletTitleBar(
          title: '汪汪钱包',
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.asset(
              'assets/brand/wangwang-wallet-logo.png',
              width: 26,
              height: 26,
            ),
          ),
          action: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                dayLabel(now),
                style: const TextStyle(color: muted, fontSize: 11),
              ),
              const SizedBox(width: 4),
              TextButton.icon(
                key: const ValueKey('home-ocr'),
                onPressed: onReceipt,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                icon: const Icon(Icons.document_scanner_outlined, size: 16),
                label: const Text('识图'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              ColoredBox(
                color: forest,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              '今日支出',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          Text(
                            '${today.length} 笔流水',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          yuan(todaySpend),
                          style: const TextStyle(
                            fontSize: 45,
                            height: 1.15,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _TodayClock(entries: today),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      key: const ValueKey('today-ledger'),
                      onTap: () => onDay(now),
                      child: const SizedBox(
                        height: 44,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '今天的流水',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                            Icon(Icons.chevron_right_rounded, color: forest),
                          ],
                        ),
                      ),
                    ),
                    if (today.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 12),
                        child: Text(
                          '从今天的第一笔开始',
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                      ),
                    for (final entry in today.take(8))
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 47),
                        child: WalletLedgerRow(
                          showAccounts: showAccounts,
                          entry: entry,
                          ledger: ledger,
                          timeline: true,
                          onTap: onEdit == null ? null : () => onEdit!(entry),
                        ),
                      ),
                    const SizedBox(height: 12),
                    _TotalsLine(
                      values: [
                        ('本月已支出', ledger.total(EntryType.expense, now)),
                        ('本月收入', ledger.total(EntryType.income, now)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    WalletBudget(
                      month: now,
                      expense: ledger.total(EntryType.expense, now),
                      budget: ledger.budgets[monthKey(now)],
                      onTap: onBudget,
                    ),
                    const SizedBox(height: 13),
                    WalletTrend(
                      through: now,
                      entries: ledger.entries,
                      onDay: onDay,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TodayClock extends StatelessWidget {
  const _TodayClock({required this.entries});
  final List<LedgerEntry> entries;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return const Text(
        '今天还没有流水',
        style: TextStyle(color: greenSelection, fontSize: 11),
      );
    }
    final start = entries.last.date.hour;
    final end = entries.first.date.hour + 1;
    String label(int hour) => '${hour.toString().padLeft(2, '0')}:00';
    return Semantics(
      label: '今天的流水时间分布，从 ${label(start)} 到 ${label(end)}',
      excludeSemantics: true,
      child: Column(
        children: [
          SizedBox(
            height: 10,
            child: LayoutBuilder(
              builder: (context, constraints) => Stack(
                children: [
                  const Align(
                    alignment: Alignment.center,
                    child: Divider(height: 1, color: greenSelection),
                  ),
                  for (var i = entries.length - 1; i >= 0; i--)
                    Positioned(
                      left:
                          (constraints.maxWidth - 6) *
                          ((entries[i].date.hour - start) * 60 +
                              entries[i].date.minute) /
                          ((end - start) * 60),
                      top: 2,
                      child: Icon(
                        Icons.circle,
                        size: 6,
                        color: i == 0
                            ? const Color(0xFFDEEDAD)
                            : greenSelection,
                      ),
                    ),
                ],
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label(start),
                style: const TextStyle(color: greenSelection, fontSize: 10),
              ),
              Text(
                label(end),
                style: const TextStyle(color: greenSelection, fontSize: 10),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class WalletStatsPage extends StatelessWidget {
  const WalletStatsPage({
    super.key,
    required this.ledger,
    required this.month,
    required this.onMonthStep,
    required this.onPickMonth,
    required this.onCategory,
    required this.onDay,
    required this.onBudget,
  });
  final Ledger ledger;
  final DateTime month;
  final ValueChanged<int> onMonthStep;
  final VoidCallback onPickMonth;
  final ValueChanged<String> onCategory;
  final ValueChanged<DateTime> onDay;
  final VoidCallback? onBudget;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final end = DateTime(month.year, month.month + 1, 0);
    final entries = ledger.selectEntries(start: month, end: end);
    final spending = <String, int>{};
    var income = 0;
    var count = 0;
    for (final entry in entries) {
      if (entry.type == EntryType.expense) {
        count++;
        spending.update(
          entry.category,
          (value) => value + entry.cents,
          ifAbsent: () => entry.cents,
        );
      } else if (entry.type == EntryType.income) {
        income += entry.cents;
      }
    }
    final sorted = spending.entries.toList()
      ..sort((a, b) {
        final amountOrder = b.value.compareTo(a.value);
        return amountOrder == 0 ? a.key.compareTo(b.key) : amountOrder;
      });
    final total = sorted.fold<int>(0, (sum, entry) => sum + entry.value);
    const tones = [
      Color(0xFFB6D2BC),
      Color(0xFFD6E6BA),
      Color(0xFFB7D9D1),
      Color(0xFFD7DECA),
      Color(0xFFB1CBAC),
      Color(0xFFD9E5CE),
    ];
    String percent(int value) => '${(100 * value / total).toStringAsFixed(1)}%';
    return Column(
      children: [
        WalletTitleBar(
          title: '统计',
          action: WalletMonthControl(
            month: month,
            onStep: onMonthStep,
            onPick: onPickMonth,
          ),
        ),
        Expanded(
          child: ListView(
            key: const PageStorageKey('statistics-scroll'),
            padding: const EdgeInsets.all(16),
            children: [
              const Text('本月支出', style: TextStyle(color: muted, fontSize: 12)),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: FittedBox(
                      alignment: Alignment.centerLeft,
                      fit: BoxFit.scaleDown,
                      child: Text(
                        yuan(total),
                        style: const TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$count 笔',
                    style: const TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              if (sorted.isEmpty)
                emptyState('这个月还没有支出', '支出账单会显示在分类图谱里。')
              else ...[
                _SpendingTreemap(
                  categories: sorted,
                  labelFor: (id) => ledger.categoryById(id).name,
                  percent: percent,
                  tones: tones,
                  onCategory: onCategory,
                ),
                const SizedBox(height: 7),
                const Row(
                  children: [
                    Expanded(
                      child: Text(
                        '支出构成',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    Text(
                      '点分类查看账单',
                      style: TextStyle(color: muted, fontSize: 11),
                    ),
                  ],
                ),
                for (var i = 0; i < sorted.length; i++)
                  InkWell(
                    key: ValueKey('stat-category-${sorted[i].key}'),
                    onTap: () => onCategory(sorted[i].key),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 40),
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          border: Border(bottom: BorderSide(color: walletLine)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: tones[i % tones.length],
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                ledger.categoryById(sorted[i].key).name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                            Flexible(
                              child: Text(
                                yuan(sorted[i].value),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              percent(sorted[i].value),
                              style: const TextStyle(
                                fontSize: 11,
                                color: muted,
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right,
                              size: 16,
                              color: muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              WalletBudget(
                month: month,
                expense: total,
                budget: ledger.budgets[monthKey(month)],
                onTap: onBudget,
              ),
              const SizedBox(height: 12),
              WalletTrend(
                through: monthKey(month) == monthKey(now) ? now : end,
                entries: ledger.entries,
                onDay: onDay,
              ),
              const SizedBox(height: 11),
              _TotalsLine(values: [('本月收入', income), ('收支结余', income - total)]),
            ],
          ),
        ),
      ],
    );
  }
}

class _SpendingTreemap extends StatelessWidget {
  const _SpendingTreemap({
    required this.categories,
    required this.labelFor,
    required this.percent,
    required this.tones,
    required this.onCategory,
  });

  final List<MapEntry<String, int>> categories;
  final String Function(String) labelFor;
  final String Function(int) percent;
  final List<Color> tones;
  final ValueChanged<String> onCategory;
  static const _height = 141.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final bounds = Offset.zero & Size(constraints.maxWidth, _height);
      final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
      final minWidth = 50 * scale;
      final minHeight = 34 * scale;
      final capacity = (bounds.width * bounds.height / (minWidth * minHeight))
          .floor()
          .clamp(1, categories.length);
      final weights = categories
          .take(capacity)
          .map((entry) => entry.value)
          .toList();
      var tiles = _partition(weights, bounds);
      while (tiles.length > 1 &&
          tiles.any(
            (tile) => tile.width < minWidth || tile.height < minHeight,
          )) {
        weights.removeLast();
        tiles = _partition(weights, bounds);
      }
      final omitted = categories
          .skip(tiles.length)
          .fold<int>(0, (sum, entry) => sum + entry.value);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              key: const ValueKey('spending-treemap'),
              height: _height,
              child: Stack(
                children: [
                  for (var i = 0; i < tiles.length; i++)
                    Positioned.fromRect(
                      key: ValueKey('spending-tile-${categories[i].key}'),
                      rect: tiles[i],
                      child: _ChartTile(
                        label: labelFor(categories[i].key),
                        percent: percent(categories[i].value),
                        cents: categories[i].value,
                        color: tones[i % tones.length],
                        lead: i == 0,
                        onTap: () => onCategory(categories[i].key),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (omitted > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '另有 ${categories.length - tiles.length} 类 · ${yuan(omitted)}（${percent(omitted)}），见下方明细',
                style: const TextStyle(color: muted, fontSize: 11),
              ),
            ),
        ],
      );
    },
  );

  // Split along the longer edge, keeping the two sides as close in weight as possible.
  static List<Rect> _partition(List<int> weights, Rect area) {
    if (weights.length == 1) return [area];
    final total = weights.fold<int>(0, (sum, weight) => sum + weight);
    var firstWeight = weights.first;
    var split = 1;
    while (split < weights.length - 1) {
      final nextWeight = firstWeight + weights[split];
      if ((2 * nextWeight - total).abs() >= (2 * firstWeight - total).abs()) {
        break;
      }
      firstWeight = nextWeight;
      split++;
    }
    final fraction = firstWeight / total;
    final Rect first;
    final Rect second;
    if (area.width >= area.height) {
      final edge = area.left + area.width * fraction;
      first = Rect.fromLTRB(area.left, area.top, edge, area.bottom);
      second = Rect.fromLTRB(edge, area.top, area.right, area.bottom);
    } else {
      final edge = area.top + area.height * fraction;
      first = Rect.fromLTRB(area.left, area.top, area.right, edge);
      second = Rect.fromLTRB(area.left, edge, area.right, area.bottom);
    }
    return [
      ..._partition(weights.sublist(0, split), first),
      ..._partition(weights.sublist(split), second),
    ];
  }
}

class _ChartTile extends StatelessWidget {
  const _ChartTile({
    required this.label,
    required this.percent,
    required this.cents,
    required this.color,
    required this.onTap,
    this.lead = false,
  });
  final String label, percent;
  final int cents;
  final Color color;
  final VoidCallback onTap;
  final bool lead;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: '$label ${yuan(cents)}，占比 $percent，查看账单',
    child: Material(
      color: color,
      child: InkWell(
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            if (constraints.maxWidth < 36 * scale ||
                constraints.maxHeight < 22 * scale) {
              return const SizedBox.expand();
            }
            return Padding(
              padding: const EdgeInsets.all(6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: lead
                    ? MainAxisAlignment.spaceBetween
                    : MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (constraints.maxHeight >= 49 * scale)
                    Flexible(
                      child: Text(
                        lead ? '${yuan(cents)} · $percent' : percent,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: lead ? 14 : 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    ),
  );
}

class _TotalsLine extends StatelessWidget {
  const _TotalsLine({required this.values});
  final List<(String, int)> values;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var i = 0; i < values.length; i++) ...[
        if (i > 0)
          Container(
            height: 34,
            width: 1,
            color: walletLine,
            margin: const EdgeInsets.symmetric(horizontal: 9),
          ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                values[i].$1,
                style: const TextStyle(fontSize: 11, color: muted),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  yuan(values[i].$2),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ],
  );
}
