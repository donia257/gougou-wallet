import 'package:flutter/material.dart';

import 'cloud_sync.dart';
import 'ledger.dart';
import 'ui.dart';

class CloudPage extends StatefulWidget {
  const CloudPage({super.key, required this.sync});
  final CloudSyncController sync;

  @override
  State<CloudPage> createState() => _CloudPageState();
}

class _CloudPageState extends State<CloudPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _password = TextEditingController();
  bool _creating = false;
  bool _obscured = true;

  CloudSyncController get sync => widget.sync;

  @override
  void initState() {
    super.initState();
    _fillBoundName();
    sync.addListener(_fillBoundName);
  }

  void _fillBoundName() {
    final name = sync.username;
    if (name != null && _name.text != name) _name.text = name;
  }

  @override
  void dispose() {
    sync.removeListener(_fillBoundName);
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    await sync.signIn(
      _name.text.trim().toLowerCase(),
      _password.text,
      register: _creating,
    );
    if (mounted && sync.signedIn) _password.clear();
  }

  Future<void> _resolve(bool keepLocal) async {
    final confirmed = await confirmAction(
      context,
      keepLocal ? '以本机账本为准？' : '以云端账本为准？',
      keepLocal ? '本机账本将替换云端版本，原云端版本会保存为本机快照。' : '云端账本将替换本机版本，原本机版本会保存为本机快照。',
    );
    if (confirmed && mounted) await sync.sync(preferLocal: keepLocal);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('账号与云同步')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: sync,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            panel(
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          sync.signedIn
                              ? Icons.cloud_done_outlined
                              : Icons.cloud_outlined,
                          color: forest,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              sync.status,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (sync.signedIn) ...[
                      const SizedBox(height: 12),
                      Text('账号  ${sync.username}'),
                      if (sync.completedAt case final last?)
                        Text('上次同步  ${dayKey(last)} ${timeLabel(last)}'),
                      if (sync.message != null && sync.conflict != null)
                        Text(sync.message!),
                      const SizedBox(height: 16),
                      if (sync.conflict case final conflict?) ...[
                        Text(
                          '本机有 ${conflict.local.entries.length} 笔账单，'
                          '云端有 ${conflict.remote.ledger!.entries.length} 笔。'
                          '请选择保留哪一份账本。可在「数据与备份」查看替换前的快照。',
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: sync.working ? null : () => _resolve(true),
                          child: const Text('保留本机账本'),
                        ),
                        OutlinedButton(
                          onPressed: sync.working
                              ? null
                              : () => _resolve(false),
                          child: const Text('保留云端账本'),
                        ),
                      ] else
                        FilledButton.icon(
                          onPressed: sync.working ? null : () => sync.sync(),
                          icon: const Icon(Icons.sync),
                          label: const Text('立即同步'),
                        ),
                      TextButton(
                        onPressed: sync.working ? null : sync.signOut,
                        child: const Text('退出登录'),
                      ),
                    ] else if (sync.ready) ...[
                      const SizedBox(height: 12),
                      const Text('登录后，账本会同步到服务器。同一账号可在多台手机使用，离线时也能继续记账。'),
                      const SizedBox(height: 20),
                      _credentials(),
                    ],
                    if (sync.working) ...[
                      const SizedBox(height: 12),
                      const LinearProgressIndicator(semanticsLabel: '正在处理'),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _credentials() => AutofillGroup(
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _name,
            readOnly: sync.username != null,
            enabled: !sync.working,
            decoration: const InputDecoration(
              labelText: '账号',
              helperText: '3–32 位字母、数字或 . _ -，以字母或数字开头',
            ),
            autofillHints: const [AutofillHints.username],
            textInputAction: TextInputAction.next,
            autocorrect: false,
            validator: (value) =>
                RegExp(
                  r'^[a-z0-9][a-z0-9._-]{2,31}$',
                ).hasMatch(value?.trim().toLowerCase() ?? '')
                ? null
                : '请输入符合要求的账号',
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _password,
            enabled: !sync.working,
            decoration: InputDecoration(
              labelText: '密码',
              helperText: _creating ? '10–128 个字符' : null,
              suffixIcon: IconButton(
                tooltip: _obscured ? '显示密码' : '隐藏密码',
                icon: Icon(
                  _obscured
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
                onPressed: () => setState(() => _obscured = !_obscured),
              ),
            ),
            obscureText: _obscured,
            autofillHints: [
              _creating ? AutofillHints.newPassword : AutofillHints.password,
            ],
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) {
              if (!sync.working) _submit();
            },
            autocorrect: false,
            enableSuggestions: false,
            validator: (value) {
              final length = value?.runes.length ?? 0;
              return length >= 10 && length <= 128 ? null : '请输入 10–128 个字符的密码';
            },
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: sync.working ? null : _submit,
            child: Text(_creating ? '注册并登录' : '登录'),
          ),
          if (sync.username == null)
            TextButton(
              onPressed: sync.working
                  ? null
                  : () => setState(() => _creating = !_creating),
              child: Text(_creating ? '已有账号，去登录' : '注册新账号'),
            ),
        ],
      ),
    ),
  );
}
