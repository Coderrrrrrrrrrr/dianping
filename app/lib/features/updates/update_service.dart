import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/api.dart';
import '../../core/auth.dart';
import '../../core/apk_installer.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/utils.dart';
import '../../core/widgets.dart';

class UpdateState {
  final bool isLoading;
  final double? progress; // 0..1 while downloading
  final String? message;
  final AppVersion? available;
  const UpdateState({this.isLoading = false, this.progress, this.message, this.available});
}

/// Checks the server for a newer APK, downloads it with progress and hands it to the system installer.
class UpdateController extends Notifier<UpdateState> {
  DateTime? _lastCheck;

  @override
  UpdateState build() => const UpdateState();

  Future<void> checkOnLaunch(BuildContext context) async {
    await _check(context, automatic: true);
  }

  Future<void> checkOnResume(BuildContext context) {
    final last = _lastCheck;
    if (last != null && DateTime.now().difference(last) < const Duration(minutes: 30)) return Future.value();
    return _check(context, automatic: true);
  }

  Future<void> checkManually(BuildContext context) => _check(context, automatic: false);

  Future<void> _check(BuildContext context, {required bool automatic}) async {
    _lastCheck = DateTime.now();
    final auth = ref.read(authControllerProvider);
    if (!auth.isLoggedIn) return;
    state = const UpdateState(isLoading: true);
    try {
      final info = await PackageInfo.fromPlatform();
      final current = int.tryParse(info.buildNumber) ?? 0;
      final v = await ref.read(apiServiceProvider).checkUpdate(current);
      state = UpdateState(isLoading: false, available: v, message: v == null ? '已是最新版本（${info.version}）' : '有新版本 ${v.versionName}');
      if (v != null && context.mounted) {
        await _promptAndInstall(context, v, force: v.isForce);
      }
    } catch (e) {
      state = UpdateState(isLoading: false, message: automatic ? null : errorMessage(e));
      if (!automatic && context.mounted) toast(context, errorMessage(e));
    }
  }

  Future<void> _promptAndInstall(BuildContext context, AppVersion v, {required bool force}) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: !force,
      builder: (ctx) => PopScope(
        canPop: !force,
        child: AlertDialog(
          title: Text('发现新版本 ${v.versionName}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (v.notes.isNotEmpty) Text(v.notes, style: const TextStyle(fontSize: 14, height: 1.5)),
              const SizedBox(height: 8),
              Text('大小 ${fmtBytes(v.size)}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(height: 8),
              const Text('下载后会调用系统安装器；若提示「不允许安装未知应用」，请在设置里允许小众点评安装应用。', style: TextStyle(fontSize: 12, color: Colors.black45)),
            ],
          ),
          actions: [
            if (!force) TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('稍后')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('立即更新')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}xz-update-${v.versionCode}.apk');
      // reuse a previously downloaded package when it matches the published size and checksum
      bool haveIt = false;
      if (await file.exists() && await file.length() == v.size && v.sha256.isNotEmpty) {
        state = UpdateState(isLoading: true, progress: 1, available: v, message: '校验已下载的安装包…');
        haveIt = await _sha256Matches(file, v.sha256);
      }
      if (!haveIt) {
        state = UpdateState(isLoading: true, progress: 0, available: v, message: '正在下载 ${v.versionName}…');
        final tmp = File('${file.path}.part');
        await ref.read(apiClientProvider).download(
              v.url,
              tmp.path,
              onReceiveProgress: (received, total) {
                if (total > 0) {
                  state = UpdateState(isLoading: true, progress: received / total, available: v, message: '正在下载 ${(received / 1024 / 1024).toStringAsFixed(1)} / ${(total / 1024 / 1024).toStringAsFixed(1)} MB');
                }
              },
            );
        if (await file.exists()) await file.delete();
        await tmp.rename(file.path);
      }
      state = UpdateState(isLoading: false, available: v, message: '下载完成，正在安装…');
      final result = await ApkInstaller.install(file.path);
      if (result == 'permission_needed' && context.mounted) {
        toast(context, '请在刚打开的设置页允许「安装未知应用」，然后再点一次检查更新');
      } else if (result.startsWith('error:') && context.mounted) {
        toast(context, '无法打开安装包：${result.substring(6)}');
      }
    } catch (e) {
      state = UpdateState(isLoading: false, available: v, message: errorMessage(e));
      if (context.mounted) toast(context, errorMessage(e));
    }
  }
  /// Streams the file through SHA-256 so a 136 MB package never has to be held in memory.
  Future<bool> _sha256Matches(File file, String expected) async {
    try {
      final digest = await sha256.bind(file.openRead()).first;
      return digest.toString().toLowerCase() == expected.toLowerCase();
    } catch (_) {
      return false;
    }
  }
}

final updateControllerProvider = NotifierProvider<UpdateController, UpdateState>(UpdateController.new);
