import 'package:flutter/services.dart';

/// Installs a downloaded APK through the system installer (Android 8+ asks for
/// "install unknown apps" permission once). Implemented natively in MainActivity.kt.
class ApkInstaller {
  static const _channel = MethodChannel('xz/installer');

  /// Returns one of: installed | permission_needed | error:<msg>
  static Future<String> install(String filePath) async {
    try {
      return await _channel.invokeMethod<String>('installApk', {'path': filePath}) ?? 'error:empty';
    } on PlatformException catch (e) {
      return 'error:${e.message}';
    }
  }
}
