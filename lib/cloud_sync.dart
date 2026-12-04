import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'cloud_api.dart';
import 'ledger.dart';
import 'ledger_merge.dart';
import 'repository.dart';

typedef CloudConflict = ({Ledger local, CloudVersion remote});

class CloudSyncController extends ChangeNotifier {
  CloudSyncController({
    required this.repository,
    required this.currentLedger,
    required this.canSync,
    required this.apply,
    CloudApi? api,
    CloudSessionStore? store,
  }) : api = api ?? CloudApi(),
       store = store ?? CloudSessionStore();

  final LedgerRepository repository;
  final Ledger? Function() currentLedger;
  final bool Function() canSync;
  final Future<bool> Function(String, Ledger, Ledger, DateTime) apply;
  final CloudApi api;
  final CloudSessionStore store;
  String? username;
  String? _token;
  Ledger? _baseline;
  CloudVersion? _lastRemote;
  DateTime? completedAt;
  CloudConflict? conflict;
  String? message;
  bool ready = false;
  bool working = false;
  bool _disposed = false;
  bool _foreground = true;
  Timer? _retry;
  Timer? _scheduled;

  bool get signedIn => _token != null;
  bool get pending {
    final local = currentLedger();
    final baseline = _baseline;
    return local != null && (baseline == null || !sameLedger(local, baseline));
  }

  String get status {
    if (!ready) return '正在读取登录状态';
    if (working) return signedIn ? '正在同步' : '请稍候';
    if (conflict != null) return '同步冲突待处理';
    if (message != null) return message!;
    if (!signedIn) return '登录后自动同步账本';
    if (pending) return '本机改动等待同步';
    return '账本已同步';
  }

  Future<void> start() async {
    if (ready || working) return;
    working = true;
    try {
      final sync = await repository.readSyncState();
      username = sync?.username;
      _baseline = sync?.baseline;
      completedAt = sync?.completedAt;
      if (username != null) _token = await store.read();
    } catch (_) {
      message = '读取登录状态失败，请重新登录';
    } finally {
      ready = true;
      working = false;
      _notify();
    }
    _updateRetryTimer();
    schedule();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _updateRetryTimer() {
    if (_disposed || !signedIn || !_foreground) {
      _retry?.cancel();
      _retry = null;
    } else {
      _retry ??= Timer.periodic(const Duration(seconds: 30), (_) => sync());
    }
  }

  void schedule() {
    if (_disposed || !_foreground || !signedIn) return;
    _scheduled?.cancel();
    _scheduled = Timer(const Duration(seconds: 1), () => sync());
  }

  void localChanged() {
    _notify();
    schedule();
  }

  void foreground(bool value) {
    _foreground = value;
    _updateRetryTimer();
    if (value) schedule();
  }

  Future<void> signIn(
    String name,
    String password, {
    required bool register,
    String? switchFrom,
  }) async {
    if (!ready || working || signedIn) return;
    final linked = username;
    final switching = linked != null && name != linked;
    if (switching && switchFrom != linked) {
      message = '确认新的同步账号后再继续';
      _notify();
      return;
    }
    await _run(() async {
      final token = await api.signIn(name, password, register: register);
      // Clear any old stored token before changing which account owns the
      // sync state, so restarting mid-switch never pairs it with the new name.
      if (switching) await store.write(null);
      await repository.bindSyncAccount(name, replaceFrom: switchFrom);
      username = name;
      if (switching) {
        _baseline = null;
        _lastRemote = null;
        completedAt = null;
        conflict = null;
      }
      await store.write(token);
      _token = token;
    }, authenticating: true);
    schedule();
  }

  Future<void> signOut() async {
    final token = _token;
    if (working || token == null) return;
    await _run(() async {
      try {
        await api.signOut(token);
      } on CloudException catch (error) {
        if (error.status != 401) rethrow;
      }
      await store.write(null);
      _token = null;
      conflict = null;
    });
  }

  Future<String?> changePassword(String current, String replacement) async {
    final token = _token;
    if (token == null) return '登录已过期，请重新登录';
    if (working) return '云端操作正在进行，请稍后重试';
    await _run(
      () => api.changePassword(token, current, replacement),
      changingPassword: true,
    );
    final error = message;
    if (error == null) schedule();
    return error;
  }

  Future<void> sync({bool? preferLocal}) async {
    final token = _token;
    final user = username;
    final local = currentLedger();
    if (_disposed ||
        !_foreground ||
        working ||
        token == null ||
        user == null ||
        local == null ||
        !canSync()) {
      return;
    }
    final previousConflict = conflict;
    if (preferLocal != null && previousConflict == null) return;
    await _run(() async {
      for (var attempt = 0; attempt < 3; attempt++) {
        final remote = await api.read(token, cached: _lastRemote);
        _lastRemote = remote;
        if (_disposed ||
            !_foreground ||
            !canSync() ||
            !identical(local, currentLedger())) {
          schedule();
          return;
        }
        var next = mergeLedgers(_baseline, local, remote.ledger);
        var archive = false;
        if (next == null) {
          if (preferLocal == null ||
              previousConflict!.remote.revision != remote.revision ||
              !sameLedger(previousConflict.local, local)) {
            conflict = (local: local, remote: remote);
            return;
          }
          next = preferLocal ? local : remote.ledger!;
          archive = preferLocal;
        }
        if (remote.ledger == null || !sameLedger(remote.ledger!, next)) {
          if (archive) await repository.archiveCloudLedger(remote.ledger!);
          try {
            await api.write(token, remote, next);
            _lastRemote = (revision: remote.revision + 1, ledger: next);
          } on CloudException catch (error) {
            if (error.status != 409) rethrow;
            continue;
          }
        }
        if (_disposed || !canSync() || !identical(local, currentLedger())) {
          schedule();
          return;
        }
        final now = DateTime.now();
        if (await apply(user, local, next, now)) {
          _baseline = next;
          completedAt = now;
          conflict = null;
        } else {
          schedule();
        }
        return;
      }
      message = '云端正在更新，稍后自动重试';
    });
  }

  Future<void> _run(
    Future<void> Function() job, {
    bool authenticating = false,
    bool changingPassword = false,
  }) async {
    working = true;
    message = null;
    _notify();
    try {
      await job();
    } on CloudException catch (error) {
      if (error.status == 401 && !authenticating) {
        _token = null;
        conflict = null;
        try {
          await store.write(null);
        } catch (_) {
          // The expired token cannot authorize future requests.
        }
      }
      message = switch (error.status) {
        401 => authenticating ? '账号或密码不正确' : '登录已过期，请重新登录',
        403 when changingPassword => '当前密码不正确',
        404 when changingPassword => '云端暂未开通更改密码',
        409 when changingPassword => '密码已在别处修改，请确认当前密码后重试',
        409 when authenticating => '这个账号已存在，请直接登录',
        413 => '账本超过云端同步大小限制',
        422 when changingPassword => '请使用与当前密码不同的 8–16 个字符作为新密码',
        422 => authenticating ? '账号或密码格式有误' : '云端无法接受此账本',
        429 => '请求过于频繁，请稍后再试',
        _ => '云端暂不可用，请稍后再试',
      };
    } on HandshakeException {
      message = '云端证书校验失败，请稍后再试';
    } on SocketException {
      message = '无法连接云端，请检查网络';
    } on TimeoutException {
      message = '云端连接超时，将自动重试';
    } catch (_) {
      message = '操作未完成，请重试';
    } finally {
      working = false;
      _updateRetryTimer();
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _scheduled?.cancel();
    super.dispose();
  }
}
