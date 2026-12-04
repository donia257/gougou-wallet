import 'package:flutter/material.dart';

import 'ledger.dart';
import 'ui.dart';

class BillSelectionPage extends StatefulWidget {
  const BillSelectionPage({
    super.key,
    required this.ledger,
    required this.entries,
    required this.initialId,
    required this.onDelete,
    this.showAccounts = true,
  });

  final Ledger ledger;
  final List<LedgerEntry> entries;
  final String initialId;
  final bool showAccounts;
  final Future<bool> Function(Set<String>) onDelete;

  @override
  State<BillSelectionPage> createState() => _BillSelectionPageState();
}

class _BillSelectionPageState extends State<BillSelectionPage> {
  late final selected = {widget.initialId};
  bool saving = false;

  Future<void> deleteSelection() async {
    final ids = Set<String>.of(selected);
    final confirmed = await confirmAction(
      context,
      '将 ${ids.length} 笔账单移到回收站？',
      '账单会从当前账本移除，可在「我的 → 回收站」恢复。',
    );
    if (!mounted || !confirmed) return;
    setState(() => saving = true);
    final success = await widget.onDelete(ids);
    if (!mounted) return;
    setState(() => saving = false);
    if (success) Navigator.pop(context, ids.length);
  }

  @override
  Widget build(BuildContext context) {
    final allSelected = selected.length == widget.entries.length;
    return PopScope(
      canPop: !saving,
      child: Scaffold(
        appBar: AppBar(
          title: Text('已选择 ${selected.length} 笔'),
          actions: [
            TextButton(
              onPressed: saving
                  ? null
                  : () => setState(() {
                      selected.clear();
                      if (!allSelected) {
                        selected.addAll(
                          widget.entries.map((entry) => entry.id),
                        );
                      }
                    }),
              child: Text(allSelected ? '取消全选' : '全选'),
            ),
          ],
        ),
        body: ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: widget.entries.length,
          itemBuilder: (context, index) {
            final entry = widget.entries[index];
            final ledger = widget.ledger;
            final label = ledger.categoryName(entry);
            return CheckboxListTile(
              key: ValueKey('select-${entry.id}'),
              value: selected.contains(entry.id),
              selected: selected.contains(entry.id),
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(
                entry.note.isEmpty ? label : entry.note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                [
                  dayKey(entry.date),
                  label,
                  if (widget.showAccounts) ledger.accountName(entry.accountId),
                ].join(' · '),
              ),
              secondary: Text('¥ ${money(entry.cents)}'),
              onChanged: saving
                  ? null
                  : (checked) => setState(() {
                      if (checked == true) {
                        selected.add(entry.id);
                      } else {
                        selected.remove(entry.id);
                      }
                    }),
            );
          },
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: selected.isEmpty || saving ? null : deleteSelection,
            icon: const Icon(Icons.delete_outline),
            label: Text(saving ? '正在移入…' : '移到回收站'),
          ),
        ),
      ),
    );
  }
}
