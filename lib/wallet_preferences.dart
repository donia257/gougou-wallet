import 'package:flutter/services.dart';

class WalletPreferences {
  static const _channel = MethodChannel('wangwang_wallet/preferences');

  static Future<bool> readAccountBreakdown() async {
    try {
      return await _channel.invokeMethod<bool>('readAccountBreakdown') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<void> writeAccountBreakdown(bool enabled) =>
      _channel.invokeMethod<void>('writeAccountBreakdown', enabled);
}
