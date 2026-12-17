import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/auth.dart';
import '../../core/device.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

/// Shown instead of the app while the server refuses this device (DESIGN.md §13): it is waiting for the
/// administrator's approval, or the administrator has unbound it.
class DevicePage extends ConsumerWidget {
  const DevicePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(deviceStateProvider);
    final user = ref.watch(authControllerProvider).user;
    final info = Device.info;
    final pending = state.status == DeviceStatus.pending;
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(title: const Text('本机设备'), automaticallyImplyLeading: false),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const SizedBox(height: 28),
              Icon(pending ? Icons.phonelink_setup_outlined : Icons.phonelink_erase_outlined, size: 72, color: pending ? XZColors.primary : Colors.red),
              const SizedBox(height: 18),
              Text(pending ? '设备待批准' : '设备已被解绑', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: XZColors.ink)),
              const SizedBox(height: 10),
              Text(
                state.message.isEmpty ? (pending ? '这台设备还没被管理员批准，批准后即可使用。' : '请联系管理员重新批准这台设备。') : state.message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14.5, color: Colors.black87, height: 1.5),
              ),
              const SizedBox(height: 22),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _line('账号', user == null ? '—' : '${user.nickname}（${user.realName}）'),
                  const SizedBox(height: 8),
                  _line('设备', info == null || info.model.isEmpty ? '这台手机' : info.model),
                  const SizedBox(height: 8),
                  _line('设备码', info == null ? '—' : info.id.substring(0, 12)),
                ]),
              ),
              const SizedBox(height: 10),
              const Text(
                '小众点评只允许在管理员批准的设备上使用，每个账号绑定一台设备。把上面的账号和设备告诉管理员即可。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: Colors.black54, height: 1.5),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: () => _recheck(context, ref),
                icon: const Icon(Icons.refresh),
                label: const Text('我已被批准，重新检查'),
              ),
              const SizedBox(height: 6),
              TextButton(onPressed: () => _logout(context, ref), child: const Text('退出登录')),
            ],
          ),
        ),
      ),
    );
  }

  Widget _line(String k, String v) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 52, child: Text(k, style: const TextStyle(fontSize: 13, color: Colors.black54))),
          Expanded(child: Text(v, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
        ],
      );

  Future<void> _recheck(BuildContext context, WidgetRef ref) async {
    // any authenticated call tells: it goes through once the administrator has approved this device
    try {
      await ref.read(authControllerProvider.notifier).refreshProfile();
      ref.read(deviceStateProvider.notifier).clear(); // the router sends us back to the app
    } catch (e) {
      if (context.mounted) toast(context, errorMessage(e));
    }
  }

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    await ref.read(authControllerProvider.notifier).logout();
    ref.read(deviceStateProvider.notifier).clear();
    if (context.mounted) context.go('/login');
  }
}
