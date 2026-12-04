import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ledger.dart';
import 'recycle_biometrics.dart';
import 'repository.dart';
import 'ui.dart';

class RecycleBinPage extends StatefulWidget {
  const RecycleBinPage({
    super.key,
    required this.repository,
    required this.onRestore,
    this.showAccounts = true,
  });

  final LedgerRepository repository;
  final Future<bool> Function(RecycleBinAccess, int) onRestore;
  final bool showAccounts;

  @override
  State<RecycleBinPage> createState() => _RecycleBinPageState();
}

class _RecycleBinPageState extends State<RecycleBinPage>
    with WidgetsBindingObserver {
  final password = TextEditingController();
  final confirmation = TextEditingController();
  final form = GlobalKey<FormState>();
  late Future<bool> configured = widget.repository.hasRecycleBinPassword();
  RecycleBinAccess? access;
  List<DeletedEntry> entries = [];
  bool busy = false;
  bool obscured = true;
  bool prompting = false;
  String? error;
  RecycleBiometricStatus? biometrics;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(refreshBiometrics());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(refreshBiometrics());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (prompting) {
      unawaited(
        widget.repository.recycleBiometrics.cancel().catchError((Object _) {}),
      );
    }
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  Future<void> unlock(bool create) async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.repository.unlockRecycleBin(
        password.text,
        create: create,
      );
      if (!mounted) return;
      if (result == null) {
        setState(() {
          if (create) configured = widget.repository.hasRecycleBinPassword();
          error = create ? '密码已设置，请使用密码解锁' : '密码不正确';
        });
        return;
      }
      await open(result);
    } catch (_) {
      if (mounted) setState(() => error = '暂时无法打开回收站，请重试');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> open(RecycleBinAccess session) async {
    final records = await widget.repository.readRecycleBin(session);
    if (!mounted) return;
    password.clear();
    confirmation.clear();
    FocusScope.of(context).unfocus();
    setState(() {
      access = session;
      entries = records;
    });
  }

  Future<void> refreshBiometrics() async {
    try {
      final status = await widget.repository.recycleBiometrics.status();
      if (mounted) setState(() => biometrics = status);
    } on PlatformException {
      // The password remains available while Android's biometric service is unavailable.
    }
  }

  Future<void> unlockWithFingerprint() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      prompting = true;
      error = null;
    });
    try {
      final session = await widget.repository.unlockRecycleBinWithFingerprint();
      if (mounted && session != null) {
        await open(session);
      } else if (mounted) {
        setState(() => error = '指纹验证未完成，也可使用回收站密码解锁');
      }
    } on PlatformException catch (failure) {
      if (mounted) setState(() => error = failure.message ?? '请使用回收站密码解锁');
    } catch (_) {
      if (mounted) setState(() => error = '暂时无法打开回收站，请重试');
    } finally {
      prompting = false;
      if (mounted) {
        setState(() => busy = false);
        unawaited(refreshBiometrics());
      }
    }
  }

  Future<void> changeFingerprint(bool enable) async {
    final session = access;
    if (busy || session == null) return;
    setState(() {
      busy = true;
      prompting = enable;
    });
    try {
      final changed = await widget.repository.changeRecycleBinFingerprint(
        session,
        enable: enable,
      );
      if (mounted && changed) {
        showMessage(context, enable ? '已启用指纹解锁' : '已关闭指纹解锁');
      }
    } on PlatformException catch (failure) {
      if (mounted) showMessage(context, failure.message ?? '暂时无法设置指纹');
    } finally {
      prompting = false;
      if (mounted) {
        setState(() => busy = false);
        unawaited(refreshBiometrics());
      }
    }
  }

  Future<void> openFingerprintSettings() async {
    try {
      await widget.repository.recycleBiometrics.openSettings();
    } on PlatformException {
      if (mounted) showMessage(context, '请在手机设置中录入指纹后重试');
    }
  }

  Future<void> restore(DeletedEntry record) async {
    final session = access;
    if (busy || session == null) return;
    setState(() => busy = true);
    try {
      final restored = await widget.onRestore(session, record.id);
      if (mounted && restored) {
        setState(() => entries.remove(record));
        showMessage(context, '账单已恢复');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('回收站')),
    body: access != null
        ? recycledList()
        : FutureBuilder<bool>(
            future: configured,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: TextButton(
                    onPressed: () => setState(
                      () => configured = widget.repository
                          .hasRecycleBinPassword(),
                    ),
                    child: const Text('读取失败，重试'),
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              return passwordForm(create: !snapshot.data!);
            },
          ),
  );

  Widget recycledList() {
    final status = biometrics;
    final showSettings =
        access?.passwordVerified == true && status?.supported == true;
    final headerIndex = showSettings ? 1 : 0;
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: entries.length + headerIndex + 1,
      itemBuilder: (context, index) {
        if (showSettings && index == 0) {
          return ListTile(
            key: const ValueKey('recycle-fingerprint-settings'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.fingerprint, color: forest),
            title: Text(status!.enabled ? '关闭指纹解锁' : '设置指纹解锁'),
            subtitle: Text(
              status.enabled
                  ? '下次可以用指纹打开回收站'
                  : status.available
                  ? '使用手机已录入的指纹'
                  : '先在手机设置中录入指纹',
            ),
            trailing: const Icon(Icons.chevron_right_rounded, color: muted),
            onTap: busy
                ? null
                : status.enabled || status.available
                ? () => changeFingerprint(!status.enabled)
                : openFingerprintSettings,
          );
        }
        if (index == headerIndex) {
          return entries.isEmpty
              ? emptyState('回收站为空', '从账单删除的记录会保存在这里。')
              : const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text('仅保存在本机', style: TextStyle(color: muted)),
                );
        }
        final record = entries[index - headerIndex - 1];
        return ListTile(
          key: ValueKey('recycled-${record.id}'),
          leading: const Icon(Icons.receipt_long_outlined, color: forest),
          title: Text(
            record.entry.note.isEmpty ? record.category : record.entry.note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            '¥ ${money(record.entry.cents)}${widget.showAccounts ? ' · ${record.account}' : ''}\n'
            '记账 ${dayKey(record.entry.date)} · 删除 ${dayKey(record.removedAt)}',
          ),
          trailing: TextButton(
            onPressed: busy ? null : () => restore(record),
            child: const Text('恢复'),
          ),
        );
      },
    );
  }

  Widget passwordForm({required bool create}) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      Icon(
        create ? Icons.lock_outline : Icons.lock_rounded,
        size: 38,
        color: forest,
      ),
      const SizedBox(height: 16),
      Text(
        create ? '设置回收站密码' : '输入回收站密码',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 8),
      if (create)
        const Text(
          '密码仅在此设备上使用。请妥善保存，忘记密码后无法打开回收站。',
          textAlign: TextAlign.center,
          style: TextStyle(color: muted),
        ),
      const SizedBox(height: 20),
      Form(
        key: form,
        child: Column(
          children: [
            TextFormField(
              controller: password,
              enabled: !busy,
              obscureText: obscured,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: create
                  ? TextInputAction.next
                  : TextInputAction.done,
              decoration: InputDecoration(
                labelText: '回收站密码',
                helperText: create ? '6–64 个字符' : null,
                suffixIcon: IconButton(
                  tooltip: obscured ? '显示密码' : '隐藏密码',
                  onPressed: () => setState(() => obscured = !obscured),
                  icon: Icon(
                    obscured
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
              validator: (value) {
                final length = value?.runes.length ?? 0;
                return length < 6 || length > 64 ? '请输入 6–64 个字符' : null;
              },
              onFieldSubmitted: create ? null : (_) => unlock(false),
            ),
            if (create) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: confirmation,
                enabled: !busy,
                obscureText: obscured,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(labelText: '确认回收站密码'),
                validator: (value) =>
                    value == password.text ? null : '两次输入的密码不一致',
                onFieldSubmitted: (_) => unlock(true),
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: busy ? null : () => unlock(create),
                child: Text(
                  busy
                      ? '正在验证…'
                      : create
                      ? '设置并打开'
                      : '解锁',
                ),
              ),
            ),
            if (!create &&
                biometrics?.enabled == true &&
                biometrics?.available == true) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: busy ? null : unlockWithFingerprint,
                icon: const Icon(Icons.fingerprint),
                label: const Text('指纹解锁'),
              ),
            ],
          ],
        ),
      ),
    ],
  );
}
