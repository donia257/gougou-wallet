import 'package:flutter/services.dart';

typedef RecycleBiometricStatus = ({
  bool supported,
  bool available,
  bool enabled,
});

class RecycleBiometrics {
  const RecycleBiometrics();
  static const _channel = MethodChannel('wangwang_wallet/recycle_biometrics');

  Future<RecycleBiometricStatus> status() async {
    try {
      final info = await _channel.invokeMapMethod<String, bool>('status');
      return (
        supported: info?['supported'] ?? false,
        available: info?['available'] ?? false,
        enabled: info?['enabled'] ?? false,
      );
    } on MissingPluginException {
      return (supported: false, available: false, enabled: false);
    }
  }

  Future<bool> authenticate({required bool enroll}) async =>
      await _channel.invokeMethod<bool>(enroll ? 'enable' : 'unlock') ?? false;

  Future<void> disable() => _channel.invokeMethod<void>('disable');
  Future<void> openSettings() => _channel.invokeMethod<void>('settings');
  Future<void> cancel() => _channel.invokeMethod<void>('cancel');
}
