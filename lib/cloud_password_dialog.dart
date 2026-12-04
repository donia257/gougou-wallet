import 'package:flutter/material.dart';

class CloudPasswordDialog extends StatefulWidget {
  const CloudPasswordDialog({super.key, required this.onSubmit});
  final Future<String?> Function(String current, String replacement) onSubmit;

  @override
  State<CloudPasswordDialog> createState() => _CloudPasswordDialogState();
}

class _CloudPasswordDialogState extends State<CloudPasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _replacement = TextEditingController();
  final _confirmation = TextEditingController();
  bool _busy = false;
  bool _obscured = true;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _replacement.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.onSubmit(_current.text, _replacement.text);
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: const Text('更改密码'),
      scrollable: true,
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('更改后，其他设备需要重新登录。'),
            const SizedBox(height: 12),
            _field(_current, '当前密码', (value) {
              final length = value?.runes.length ?? 0;
              return length < 8 || length > 128 ? '请输入当前密码' : null;
            }),
            const SizedBox(height: 10),
            _field(_replacement, '新密码', (value) {
              final length = value?.runes.length ?? 0;
              if (length < 8 || length > 16) return '请输入 8–16 个字符的新密码';
              return value == _current.text ? '新密码须与当前密码不同' : null;
            }, helper: '8–16 个字符'),
            const SizedBox(height: 10),
            _field(
              _confirmation,
              '确认新密码',
              (value) => value == _replacement.text ? null : '两次输入的密码不一致',
              last: true,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? '正在保存…' : '保存新密码'),
        ),
      ],
    ),
  );

  Widget _field(
    TextEditingController controller,
    String label,
    String? Function(String?) validator, {
    String? helper,
    bool last = false,
  }) => TextFormField(
    controller: controller,
    enabled: !_busy,
    obscureText: _obscured,
    autocorrect: false,
    enableSuggestions: false,
    textInputAction: last ? TextInputAction.done : TextInputAction.next,
    onFieldSubmitted: last ? (_) => _submit() : null,
    decoration: InputDecoration(
      labelText: label,
      helperText: helper,
      suffixIcon: last
          ? IconButton(
              tooltip: _obscured ? '显示密码' : '隐藏密码',
              icon: Icon(
                _obscured
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              onPressed: () => setState(() => _obscured = !_obscured),
            )
          : null,
    ),
    validator: validator,
  );
}
