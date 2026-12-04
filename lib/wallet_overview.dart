import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'ledger.dart';
import 'ui.dart';

const walletLine = Color(0xFFD4E2D3);
const walletHSpace = 16.0;

List<DateTime> daysEnding(DateTime date, int length) => [
  for (var i = length - 1; i >= 0; i--)
    DateTime(date.year, date.month, date.day - i),
];

Map<String, int> dailyExpenses(Iterable<LedgerEntry> entries) {
  final totals = <String, int>{};
  for (final entry in entries) {
    if (entry.type != EntryType.expense) continue;
    totals.update(
      dayKey(entry.date),
      (total) => total + entry.cents,
      ifAbsent: () => entry.cents,
    );
  }
  return totals;
}

String yuan(int cents) => cents < 0 ? '−¥${money(-cents)}' : '¥${money(cents)}';

class WalletTabBar extends StatelessWidget {
  const WalletTabBar({
    super.key,
    required this.index,
    required this.onSelect,
    required this.onAdd,
  });

  final int index;
  final ValueChanged<int> onSelect;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    const labels = ['日常', '账单', '统计', '我的'];
    const icons = [
      Icons.home_outlined,
      Icons.receipt_long_outlined,
      Icons.bar_chart_rounded,
      Icons.person_outline_rounded,
    ];
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Material(
      color: paper,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: walletLine)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
            child: SizedBox(
              height: 56,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AnimatedAlign(
                    duration: reduce
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment(const [-1.0, -.5, .5, 1.0][index], 0),
                    child: FractionallySizedBox(
                      widthFactor: .2,
                      heightFactor: .95,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: greenSelection,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < 4; i++) ...[
                        if (i == 2)
                          Expanded(
                            child: Center(
                              child: IconButton.filled(
                                key: const ValueKey('wallet-add'),
                                tooltip: '记一笔',
                                style: IconButton.styleFrom(
                                  backgroundColor: forest,
                                  foregroundColor: Colors.white,
                                  fixedSize: const Size(48, 48),
                                ),
                                onPressed: onAdd,
                                icon: const Icon(Icons.add_rounded, size: 27),
                              ),
                            ),
                          ),
                        Expanded(
                          child: Semantics(
                            selected: i == index,
                            child: InkWell(
                              key: ValueKey('wallet-tab-$i'),
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => onSelect(i),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    icons[i],
                                    color: i == index ? forest : muted,
                                    size: 20,
                                  ),
                                  const SizedBox(height: 1),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                    ),
                                    child: Text(
                                      labels[i],
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: i == index ? forest : muted,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class WalletTitleBar extends StatelessWidget {
  const WalletTitleBar({
    super.key,
    required this.title,
    this.leading,
    this.action,
  });
  final String title;
  final Widget? leading, action;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 52),
    padding: const EdgeInsets.symmetric(horizontal: walletHSpace),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: walletLine)),
    ),
    child: Row(
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 8)],
        Expanded(
          child: Semantics(
            header: true,
            child: FittedBox(
              alignment: Alignment.centerLeft,
              fit: BoxFit.scaleDown,
              child: Text(
                title,
                maxLines: 1,
                style: TextStyle(
                  fontSize: leading == null ? 21 : 16,
                  color: ink,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
        ?action,
      ],
    ),
  );
}

class WalletMonthControl extends StatelessWidget {
  const WalletMonthControl({
    super.key,
    required this.month,
    required this.onStep,
    required this.onPick,
    this.showLabel = true,
  });
  final DateTime month;
  final ValueChanged<int> onStep;
  final VoidCallback onPick;
  final bool showLabel;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: '上个月',
        onPressed: month.year == 1900 && month.month == 1
            ? null
            : () => onStep(-1),
        icon: const Icon(Icons.chevron_left_rounded, size: 22),
      ),
      if (showLabel)
        TextButton(
          onPressed: onPick,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 3),
          ),
          child: Text(
            '${month.year} 年 ${month.month} 月',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
      IconButton(
        tooltip: '下个月',
        onPressed: month.year == 2100 && month.month == 12
            ? null
            : () => onStep(1),
        icon: const Icon(Icons.chevron_right_rounded, size: 22),
      ),
    ],
  );
}

class WalletTrend extends StatelessWidget {
  const WalletTrend({
    super.key,
    required this.through,
    required this.entries,
    required this.onDay,
  });
  final DateTime through;
  final Iterable<LedgerEntry> entries;
  final ValueChanged<DateTime> onDay;

  @override
  Widget build(BuildContext context) {
    final dates = daysEnding(through, 7);
    final totals = dailyExpenses(entries);
    final values = [for (final day in dates) totals[dayKey(day)] ?? 0];
    final maximum = values.fold<int>(1, math.max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '近 7 日支出',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            Text(
              '合计 ${yuan(values.fold(0, (int a, b) => a + b))}',
              style: const TextStyle(color: muted, fontSize: 11),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (var i = 0; i < dates.length; i++)
              Expanded(
                child: Tooltip(
                  message: '${dayLabel(dates[i])}支出 ${yuan(values[i])}，查看账单',
                  child: InkWell(
                    key: ValueKey('trend-${dayKey(dates[i])}'),
                    onTap: () => onDay(dates[i]),
                    borderRadius: BorderRadius.circular(6),
                    child: Column(
                      children: [
                        SizedBox(
                          height: 51,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Container(
                              width: 20,
                              height: math.max(1, 49 * values[i] / maximum),
                              decoration: BoxDecoration(
                                color: i == dates.length - 1
                                    ? forest
                                    : const Color(0xFF82A594),
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(3),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const Divider(height: 3, color: walletLine),
                        Text(
                          '${dates[i].day}日',
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: const TextStyle(fontSize: 10, color: muted),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

String entryAmount(LedgerEntry entry) => switch (entry.type) {
  EntryType.expense => '−${yuan(entry.cents)}',
  EntryType.income => '+${yuan(entry.cents)}',
  EntryType.transfer => yuan(entry.cents),
};

class WalletLedgerRow extends StatelessWidget {
  const WalletLedgerRow({
    super.key,
    required this.entry,
    required this.ledger,
    required this.onTap,
    this.onLongPress,
    this.timeline = false,
    required this.showAccounts,
  });
  final LedgerEntry entry;
  final Ledger ledger;
  final VoidCallback? onTap, onLongPress;
  final bool timeline;
  final bool showAccounts;

  @override
  Widget build(BuildContext context) {
    final category = ledger.categoryName(entry);
    final destination = entry.toAccountId;
    final details = [
      category,
      if (showAccounts)
        '${ledger.accountName(entry.accountId)}'
            '${destination == null ? '' : ' → ${ledger.accountName(destination)}'}',
    ].join(' · ');
    return InkWell(
      key: ValueKey('entry-${entry.id}'),
      onTap: onTap,
      onLongPress: onLongPress,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: walletLine)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Expanded(
                flex: 2,
                child: Text(
                  timeLabel(entry.date),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: muted,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                  ),
                ),
              ),
              if (timeline) ...[
                const Icon(Icons.circle, size: 6, color: forest),
                const SizedBox(width: 6),
              ] else
                const SizedBox(width: 4),
              Expanded(
                flex: 6,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.note.isEmpty ? category : entry.note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      details,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10.5, color: muted),
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 4,
                child: FittedBox(
                  alignment: Alignment.centerRight,
                  fit: BoxFit.scaleDown,
                  child: Text(
                    entryAmount(entry),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: entry.type == EntryType.income ? forest : ink,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class WalletBudget extends StatelessWidget {
  const WalletBudget({
    super.key,
    required this.month,
    required this.expense,
    required this.budget,
    required this.onTap,
  });
  final DateTime month;
  final int expense;
  final int? budget;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final plan = budget;
    final balance = plan == null ? 0 : plan - expense;
    final remaining = budgetDaysRemaining(month, DateTime.now());
    return panel(
      InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      plan == null
                          ? '月预算'
                          : balance < 0
                          ? '已超出预算'
                          : '预算剩余',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (plan != null)
                    Flexible(
                      child: Text(
                        yuan(balance),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: balance < 0 ? coral : ink,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    )
                  else
                    const Text(
                      '设置预算',
                      style: TextStyle(color: forest, fontSize: 12),
                    ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: muted,
                  ),
                ],
              ),
              if (plan != null) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: (expense / plan).clamp(0.0, 1.0),
                  minHeight: 4,
                  color: balance < 0 ? coral : forest,
                  backgroundColor: greenSurface,
                ),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 12,
                  runSpacing: 3,
                  children: [
                    Text(
                      '预算 ${yuan(plan)}',
                      style: const TextStyle(fontSize: 11, color: muted),
                    ),
                    Text(
                      remaining == 0
                          ? '本月已结束'
                          : '日均可用 ${yuan(dailyDisposableCents(plan, expense, remaining))} · 剩 $remaining 天',
                      style: const TextStyle(fontSize: 11, color: muted),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
