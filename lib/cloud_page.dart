import 'package:flutter/material.dart';

import 'cloud_password_dialog.dart';
import 'cloud_sync.dart';
import 'ledger.dart';
import 'ui.dart';
import 'wallet_overview.dart';

class CloudPage extends StatefulWidget {
  const CloudPage({super.key, required this.sync});
  final CloudSyncController sync;

  @override
  State<CloudPage> createState() => _CloudPageState();
}

class _CloudPageState extends State<CloudPage> {
  var _form = GlobalKey<FormState>();
  bool? _submittingMode;
  final _name = TextEditingController();
  final _password = TextEditingController();
  bool _creating = false;
  bool _obscured = true;

  CloudSyncController get sync => widget.sync;

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (sync.working || !(_form.currentState?.validate() ?? false)) return;
    final name = _name.text.trim().toLowerCase();
    final password = _password.text;
    final creating = _creating;
    final linked = sync.username;
    FocusScope.of(context).unfocus();
    String? switchFrom;
    if (linked != null && linked != name) {
      final confirmed = await confirmAction(
        context,
        '使用 $name 同步本机账本？',
        '本机账本将与 $name 同步，已关联账号 $linked 的云端账本会保留。'
            '如果 $name 已有不同的账本，App 会先请你选择保留哪一份。',
      );
      if (!confirmed || !mounted) return;
      switchFrom = linked;
    }
    setState(() => _submittingMode = creating);
    await sync.signIn(
      name,
      password,
      register: creating,
      switchFrom: switchFrom,
    );
    if (mounted && sync.signedIn) {
      _name.clear();
      _password.clear();
      setState(() {
        _creating = false;
        _obscured = true;
        _submittingMode = null;
        _form = GlobalKey<FormState>();
      });
    }
  }

  Future<void> _resolve(bool keepLocal) async {
    final confirmed = await confirmAction(
      context,
      keepLocal ? '以本机账本为准？' : '以云端账本为准？',
      keepLocal ? '本机账本将替换云端版本，原云端版本会保存为本机快照。' : '云端账本将替换本机版本，原本机版本会保存为本机快照。',
    );
    if (confirmed && mounted) await sync.sync(preferLocal: keepLocal);
  }

  void _changeMode(bool creating) {
    if (creating == _creating || sync.working) return;
    FocusScope.of(context).unfocus();
    final username = _name.value;
    _form.currentState?.reset();
    _name.value = username;
    _password.clear();
    setState(() {
      _creating = creating;
      _obscured = true;
      _submittingMode = null;
    });
  }

  Future<void> _changePassword() async {
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => CloudPasswordDialog(onSubmit: sync.changePassword),
    );
    if (mounted && changed == true) showMessage(context, '密码已更改');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sync,
    builder: (context, _) {
      final signedIn = sync.signedIn;
      return Scaffold(
        appBar: AppBar(
          centerTitle: false,
          title: Text(signedIn ? '账号与云同步' : '账号'),
        ),
        body: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              if (signedIn)
                _account()
              else if (sync.ready)
                ..._login()
              else
                Semantics(liveRegion: true, child: Text(sync.status)),
              if (sync.working) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(semanticsLabel: '正在处理'),
              ],
            ],
          ),
        ),
      );
    },
  );

  List<Widget> _login() {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 170);
    return [
      Container(
        height: 49,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          border: Border.all(color: walletLine),
          color: greenSurface,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedAlign(
              duration: duration,
              curve: Curves.easeOutCubic,
              alignment: _creating
                  ? Alignment.centerRight
                  : Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: .5,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: forest,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (final mode in [false, true])
                  Expanded(
                    child: Semantics(
                      selected: _creating == mode,
                      child: TextButton(
                        key: ValueKey(mode ? 'auth-register' : 'auth-login'),
                        onPressed: sync.working
                            ? null
                            : () => _changeMode(mode),
                        style: TextButton.styleFrom(
                          foregroundColor: mode == _creating
                              ? Colors.white
                              : forest,
                          padding: EdgeInsets.zero,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        child: Text(
                          mode ? '注册' : '登录',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      AnimatedContainer(
        duration: duration,
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: _creating ? greenSurface : forest,
          border: Border.all(color: _creating ? walletLine : forest),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 42,
              child: _creating
                  ? const DecoratedBox(
                      decoration: BoxDecoration(
                        color: greenSelection,
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                      ),
                      child: Icon(
                        Icons.person_add_alt_1_outlined,
                        color: forest,
                      ),
                    )
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.asset(
                        'assets/brand/wangwang-wallet-logo.png',
                      ),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: AnimatedSwitcher(
                duration: duration,
                switchInCurve: Curves.easeOut,
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    for (final child in previous)
                      ExcludeSemantics(child: child),
                    ?current,
                  ],
                ),
                child: Column(
                  key: ValueKey(_creating),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _creating ? '创建账号' : '登录汪汪钱包',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: _creating ? ink : Colors.white,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _creating ? '注册后即可开启账本云同步。' : '同步已有账本，换设备也能继续记账。',
                      style: TextStyle(
                        fontSize: 13,
                        color: _creating ? muted : greenSelection,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      AnimatedSize(
        duration: duration,
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: _credentials(),
      ),
      if (_submittingMode == _creating && sync.message != null) ...[
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Text(sync.message!, style: const TextStyle(color: coral)),
        ),
      ],
    ];
  }

  Widget _account() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: greenSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: walletLine),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset(
                'assets/brand/wangwang-wallet-logo.png',
                width: 42,
                height: 42,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sync.username ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Text(
                    '当前登录账号',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 19),
      const Text('同步状态', style: TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      Semantics(liveRegion: true, child: Text(sync.status)),
      if (sync.completedAt case final last?)
        Text(
          '上次同步 ${dayKey(last)} ${timeLabel(last)}',
          style: const TextStyle(color: muted),
        ),
      const SizedBox(height: 15),
      if (sync.conflict case final conflict?) ...[
        Text(
          '本机有 ${conflict.local.entries.length} 笔账单，云端有 ${conflict.remote.ledger!.entries.length} 笔。'
          '请选择保留哪一份账本。可在「数据与备份」查看替换前的快照。',
        ),
        const SizedBox(height: 10),
        FilledButton(
          onPressed: sync.working ? null : () => _resolve(true),
          child: const Text('保留本机账本'),
        ),
        OutlinedButton(
          onPressed: sync.working ? null : () => _resolve(false),
          child: const Text('保留云端账本'),
        ),
      ] else
        FilledButton.icon(
          onPressed: sync.working ? null : () => sync.sync(),
          icon: const Icon(Icons.sync_rounded),
          label: const Text('立即同步'),
        ),
      const Divider(height: 25, color: walletLine),
      OutlinedButton.icon(
        onPressed: sync.working ? null : _changePassword,
        icon: const Icon(Icons.lock_outline_rounded),
        label: const Text('更改密码'),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: sync.working
              ? null
              : () async {
                  final confirmed = await confirmAction(
                    context,
                    '退出登录？',
                    '退出后仍可使用本机账本，重新登录同一账号可恢复同步。',
                  );
                  if (confirmed && mounted) await sync.signOut();
                },
          child: const Text('退出登录', style: TextStyle(color: coral)),
        ),
      ),
      const Text(
        '退出后可以继续使用本机账本。',
        style: TextStyle(color: muted, fontSize: 12),
      ),
    ],
  );

  Widget _credentials() => AutofillGroup(
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _name,
            enabled: !sync.working,
            decoration: InputDecoration(
              labelText: _creating ? '设置用户名' : '用户名',
              helperText: _creating ? '3–32 位，支持字母、数字及 . _ -，以字母或数字开头。' : null,
              helperMaxLines: 2,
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
              labelText: _creating ? '设置密码' : '密码',
              helperText: _creating ? '8–16 个字符' : null,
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
              final maxLength = _creating ? 16 : 128;
              return length >= 8 && length <= maxLength
                  ? null
                  : '请输入 8–$maxLength 个字符的密码';
            },
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: sync.working ? null : _submit,
            child: Text(_creating ? '注册并登录' : '登录'),
          ),
        ],
      ),
    ),
  );
}
