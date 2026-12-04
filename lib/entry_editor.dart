import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'ledger.dart';
import 'ui.dart';
import 'selection_ui.dart';
import 'ocr_service.dart';
import 'receipt_parser.dart';
import 'receipt_review_page.dart';

class EntryEditor extends StatefulWidget {
  const EntryEditor({
    super.key,
    required this.ledger,
    required this.onSave,
    this.entry,
    this.copy = false,
    this.onDelete,
    this.onCopy,
    this.ocrService,
    this.initialImagePath,
    this.initialDate,
    this.startWithReceipt = false,
    this.onScanningChanged,
    this.showAccounts = true,
  });
  final Ledger ledger;
  final LedgerEntry? entry;
  final bool copy;
  final Future<bool> Function(LedgerEntry) onSave;
  final Future<bool> Function()? onDelete;
  final VoidCallback? onCopy;
  final OcrService? ocrService;
  final String? initialImagePath;
  final DateTime? initialDate;
  final bool startWithReceipt;
  final bool showAccounts;
  final ValueChanged<bool>? onScanningChanged;
  @override
  State<EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends State<EntryEditor> {
  final form = GlobalKey<FormState>();
  final amountFocus = FocusNode(debugLabel: 'entry-amount');
  late final amount = TextEditingController(
    text: widget.entry == null ? '' : money(widget.entry!.cents),
  );
  late final note = TextEditingController(text: widget.entry?.note ?? '');
  late EntryType type = widget.entry?.type ?? EntryType.expense;
  late String category =
      widget.entry?.category ?? widget.ledger.categoriesFor(type).first.id;
  late String account = widget.entry?.accountId ?? widget.ledger.lastAccountId;
  late String destination =
      widget.entry?.toAccountId ??
      widget.ledger.accounts
          .firstWhere(
            (a) => a.id != account,
            orElse: () => widget.ledger.accounts.first,
          )
          .id;
  late DateTime date = initialEntryTime();
  bool saving = false;
  bool saved = false;
  bool scanning = false;
  bool recognized = false;
  bool get locked => saving || scanning;
  bool get editing => widget.entry != null && !widget.copy;

  @override
  void initState() {
    super.initState();
    if (widget.initialImagePath != null || widget.startWithReceipt) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) scanReceipt(imagePath: widget.initialImagePath);
      });
    }
  }

  DateTime initialEntryTime() {
    final now = DateTime.now();
    if (widget.copy) return now;
    if (widget.entry case final entry?) return entry.date;
    final selected = widget.initialDate;
    return selected == null
        ? now
        : DateTime(
            selected.year,
            selected.month,
            selected.day,
            now.hour,
            now.minute,
          );
  }

  @override
  void dispose() {
    amountFocus.dispose();
    amount.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> save({bool continueAdding = false}) async {
    if (locked || !form.currentState!.validate()) return;
    setState(() => saving = true);
    final entry = LedgerEntry(
      id: editing
          ? widget.entry!.id
          : 'e${DateTime.now().microsecondsSinceEpoch}',
      type: type,
      cents: parseMoney(amount.text),
      date: date,
      category: type == EntryType.transfer ? 'transfer' : category,
      accountId: account,
      toAccountId: type == EntryType.transfer ? destination : null,
      note: note.text.trim(),
      importBatchId: editing ? widget.entry!.importBatchId : null,
      sourceKey: editing ? widget.entry!.sourceKey : null,
    );
    var success = false;
    try {
      success = await widget.onSave(entry);
    } catch (_) {
      if (mounted) showMessage(context, '保存失败，请重试');
    }
    if (!mounted) return;
    setState(() => saving = false);
    if (!success) return;
    if (continueAdding) {
      form.currentState!.reset();
      amount.clear();
      note.clear();
      setState(() {
        saved = true;
        recognized = false;
      });
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> pickDate() async {
    final range = await showWalletDateSheet(
      context,
      initial: DateTimeRange(start: dayStart(date), end: dayStart(date)),
      range: false,
    );
    final selected = range?.start;
    if (selected != null && mounted) {
      setState(
        () => date = DateTime(
          selected.year,
          selected.month,
          selected.day,
          date.hour,
          date.minute,
        ),
      );
    }
  }

  Future<void> scanReceipt({String? imagePath}) async {
    if (locked) return;
    FocusManager.instance.primaryFocus?.unfocus(
      disposition: UnfocusDisposition.scope,
    );
    setState(() => scanning = true);
    final onScanningChanged = widget.onScanningChanged;
    onScanningChanged?.call(true);
    try {
      final service = widget.ocrService ?? OcrService();
      final document = imagePath == null
          ? await service.pickAndRecognize()
          : await service.recognizeImage(imagePath);
      if (!mounted ||
          ModalRoute.of(context)?.isCurrent != true ||
          document == null) {
        return;
      }
      final suggestion = parseReceipt(document, widget.ledger);
      final draft = await Navigator.of(context).push<ReceiptDraft>(
        MaterialPageRoute(
          builder: (_) => ReceiptReviewPage(
            document: document,
            ledger: widget.ledger,
            suggestion: suggestion,
            currentDate: date,
            currentNote: note.text,
          ),
        ),
      );
      if (draft == null ||
          !mounted ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      setState(() {
        amount.text = money(draft.cents);
        type = draft.type;
        category = draft.categoryId;
        note.text = draft.note;
        date = draft.date ?? date;
        saved = false;
        recognized = true;
      });
    } on FormatException catch (error) {
      if (mounted) showMessage(context, error.message.toString());
    } on PlatformException catch (error) {
      if (mounted) showMessage(context, error.message ?? '图片识别失败，请重试');
    } catch (_) {
      if (mounted) showMessage(context, '无法识别这张图片，请选择清晰的支付截图或小票');
    } finally {
      if (mounted) setState(() => scanning = false);
      onScanningChanged?.call(false);
    }
  }

  Future<void> pickTime() async {
    final selected = await showWalletTimeSheet(
      context,
      TimeOfDay.fromDateTime(date),
    );
    if (selected != null && mounted) {
      setState(
        () => date = DateTime(
          date.year,
          date.month,
          date.day,
          selected.hour,
          selected.minute,
        ),
      );
    }
  }

  Future<void> pickAccount({bool incoming = false}) async {
    final value = await showWalletChoices<String>(
      context,
      title: incoming ? '选择转入账户' : '选择账户',
      selected: incoming ? destination : account,
      options: [
        for (final item in widget.ledger.accounts)
          if (!incoming || item.id != account)
            WalletOption(
              item.id,
              item.name,
              icon: Icons.account_balance_wallet_outlined,
            ),
      ],
    );
    if (value == null || !mounted) return;
    setState(() {
      if (incoming) {
        destination = value;
      } else {
        account = value;
        if (destination == account) {
          destination = widget.ledger.accounts
              .firstWhere(
                (item) => item.id != account,
                orElse: () => widget.ledger.accounts.first,
              )
              .id;
        }
      }
    });
  }

  void pressKey(String key) {
    if (locked) return;
    final text = amount.text;
    final selection = amount.selection;
    final hasSelection = selection.isValid && selection.end <= text.length;
    var start = hasSelection ? selection.start : text.length;
    final end = hasSelection ? selection.end : text.length;
    var replacement = key;
    if (key == 'backspace') {
      replacement = '';
      if (start == end && start > 0) start--;
    }
    if (replacement == '.' && start == 0) replacement = '0.';
    final next = text.replaceRange(start, end, replacement);
    if (!RegExp(r'^\d{0,9}(\.\d{0,2})?$').hasMatch(next)) return;
    amount.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + replacement.length),
    );
    if (saved) setState(() => saved = false);
  }

  Widget categoryGrid() => LayoutBuilder(
    builder: (context, box) {
      final columns = box.maxWidth >= 520 ? 6 : 4;
      final width = (box.maxWidth - (columns - 1) * 5) / columns;
      return Wrap(
        spacing: 5,
        runSpacing: 5,
        children: [
          for (final item in widget.ledger.categoriesFor(type))
            Semantics(
              selected: category == item.id,
              button: true,
              child: AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 130),
                width: width,
                decoration: BoxDecoration(
                  color: category == item.id ? greenSelection : greenSurface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: category == item.id ? forest : Colors.transparent,
                  ),
                ),
                child: InkWell(
                  key: ValueKey('entry-category-${item.id}'),
                  onTap: locked
                      ? null
                      : () => setState(() => category = item.id),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 5,
                    ),
                    child: Column(
                      children: [
                        Icon(categoryIcon(item.icon), color: forest, size: 19),
                        const SizedBox(height: 2),
                        Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: category == item.id
                                ? FontWeight.w800
                                : FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );

  Widget keypad() {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['.', '0', 'backspace'],
    ];
    return TextFieldTapRegion(
      child: Column(
        children: [
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  for (final key in row)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: TextButton(
                          key: ValueKey('entry-key-$key'),
                          style: TextButton.styleFrom(
                            backgroundColor: greenSurface,
                            minimumSize: const Size(44, 35),
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          onPressed: locked ? null : () => pressKey(key),
                          child: key == 'backspace'
                              ? const Tooltip(
                                  message: '退格',
                                  child: Icon(
                                    Icons.backspace_outlined,
                                    size: 21,
                                  ),
                                )
                              : Text(
                                  key,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: ink,
                                  ),
                                ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !saving,
      child: Scaffold(
        appBar: AppBar(
          centerTitle: false,
          title: Text(
            editing
                ? '编辑账单'
                : widget.copy
                ? '复制记一笔'
                : '记一笔',
          ),
          leading: IconButton(
            tooltip: '返回',
            onPressed: saving ? null : () => Navigator.pop(context),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          actions: [
            if (editing) ...[
              IconButton(
                tooltip: '图片识别',
                onPressed: locked ? null : scanReceipt,
                icon: const Icon(Icons.document_scanner_outlined),
              ),
              TextButton(
                onPressed: locked ? null : widget.onCopy,
                child: const Text('复制'),
              ),
              IconButton(
                tooltip: '删除账单',
                icon: const Icon(Icons.delete_outline),
                onPressed: locked || widget.onDelete == null
                    ? null
                    : () async {
                        setState(() => saving = true);
                        final deleted = await widget.onDelete!();
                        if (!mounted) return;
                        setState(() => saving = false);
                        if (deleted && context.mounted) Navigator.pop(context);
                      },
              ),
            ] else
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: TextButton.icon(
                  key: const ValueKey('entry-ocr'),
                  onPressed: locked ? null : scanReceipt,
                  icon: const Icon(Icons.document_scanner_outlined, size: 17),
                  label: const Text('识图'),
                ),
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Form(
            key: form,
            child: Column(
              children: [
                if (scanning)
                  const LinearProgressIndicator(semanticsLabel: '正在本机识别图片'),
                Expanded(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(14, 5, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        WalletSegments<EntryType>(
                          options: [
                            const WalletOption(EntryType.expense, '支出'),
                            const WalletOption(EntryType.income, '收入'),
                            if (widget.showAccounts ||
                                widget.entry?.type == EntryType.transfer)
                              WalletOption(
                                EntryType.transfer,
                                '转账',
                                enabled: widget.ledger.accounts.length > 1,
                              ),
                          ],
                          selected: type,
                          onChanged: locked
                              ? null
                              : (value) => setState(() {
                                  type = value;
                                  category = type == EntryType.transfer
                                      ? 'transfer'
                                      : widget.ledger
                                            .categoriesFor(type)
                                            .first
                                            .id;
                                }),
                        ),
                        const SizedBox(height: 10),
                        const Center(
                          child: Text(
                            '金额 · 人民币',
                            style: TextStyle(color: muted, fontSize: 12),
                          ),
                        ),
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 360),
                            child: TextFormField(
                              key: const ValueKey('entry-amount'),
                              controller: amount,
                              focusNode: amountFocus,
                              keyboardType: TextInputType.none,
                              textAlign: TextAlign.center,
                              onTapOutside: (_) =>
                                  FocusScope.of(context).unfocus(),
                              enabled: !locked,
                              onChanged: (_) {
                                if (saved) setState(() => saved = false);
                              },
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'[0-9.]'),
                                ),
                              ],
                              style: const TextStyle(
                                fontSize: 39,
                                height: 1.13,
                                fontWeight: FontWeight.w800,
                                color: ink,
                              ),
                              decoration: const InputDecoration(
                                hintText: '¥ 0.00',
                                filled: false,
                                isDense: true,
                                border: InputBorder.none,
                                contentPadding: EdgeInsets.symmetric(
                                  vertical: 8,
                                  horizontal: 8,
                                ),
                              ),
                              validator: (text) {
                                try {
                                  if (parseMoney(text ?? '') <= 0) {
                                    return '金额需要大于零';
                                  }
                                } on FormatException catch (error) {
                                  return error.message;
                                }
                                return null;
                              },
                            ),
                          ),
                        ),
                        if (recognized)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 8),
                            child: Text(
                              '识别结果已填入，请核对后保存',
                              style: TextStyle(color: forest, fontSize: 12),
                            ),
                          ),
                        const SizedBox(height: 6),
                        if (type != EntryType.transfer) categoryGrid(),
                        const SizedBox(height: 7),
                        if (widget.showAccounts) ...[
                          _EntryField(
                            label: type == EntryType.transfer ? '转出账户' : '记入账户',
                            value: widget.ledger.accountName(account),
                            icon: Icons.keyboard_arrow_down_rounded,
                            onTap: locked ? null : pickAccount,
                          ),
                          if (type == EntryType.transfer)
                            _EntryField(
                              label: '转入账户',
                              value: widget.ledger.accountName(destination),
                              icon: Icons.keyboard_arrow_down_rounded,
                              onTap: locked
                                  ? null
                                  : () => pickAccount(incoming: true),
                            ),
                        ],
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: _EntryField(
                                label: '日期',
                                value: dayKey(date),
                                icon: Icons.calendar_today_outlined,
                                onTap: locked ? null : pickDate,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: _EntryField(
                                label: '时间',
                                value: timeLabel(date),
                                onTap: locked ? null : pickTime,
                              ),
                            ),
                          ],
                        ),
                        TextFormField(
                          key: const ValueKey('entry-note'),
                          controller: note,
                          onTapOutside: (_) => FocusScope.of(context).unfocus(),
                          enabled: !locked,
                          maxLength: 120,
                          style: const TextStyle(fontSize: 13),
                          decoration: const InputDecoration(
                            labelText: '备注',
                            hintText: '选填，例如午餐',
                            counterText: '',
                            isDense: true,
                            filled: false,
                            border: UnderlineInputBorder(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (saved)
                  const Text(
                    '已保存，可继续记账',
                    style: TextStyle(color: forest, fontSize: 12),
                  ),
                ColoredBox(
                  color: surfaceCard,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                    child: Column(
                      children: [
                        if (MediaQuery.viewInsetsOf(context).bottom == 0)
                          keypad(),
                        Row(
                          children: [
                            if (!editing) ...[
                              Expanded(
                                child: FilledButton.tonal(
                                  key: const ValueKey('entry-save-again'),
                                  onPressed: locked
                                      ? null
                                      : () => save(continueAdding: true),
                                  child: const Text('再记一笔'),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: FilledButton(
                                key: const ValueKey('entry-save'),
                                onPressed: locked ? null : save,
                                child: Text(saving ? '正在保存…' : '保存'),
                              ),
                            ),
                          ],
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
    );
  }
}

class _EntryField extends StatelessWidget {
  const _EntryField({
    required this.label,
    required this.value,
    this.icon,
    this.onTap,
  });
  final String label, value;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: '$label：$value',
    child: InkWell(
      key: ValueKey('entry-field-$label'),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 43),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0xFFD4E2D3))),
        ),
        child: Row(
          children: [
            Text(
              label,
              maxLines: 1,
              style: const TextStyle(fontSize: 12, color: muted),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (icon != null) ...[
              const SizedBox(width: 3),
              Icon(icon, size: 14, color: forest),
            ],
          ],
        ),
      ),
    ),
  );
}
