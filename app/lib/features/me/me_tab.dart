import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/api.dart';
import '../../core/auth.dart';
import '../../core/config.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../updates/update_service.dart';

class MeTab extends ConsumerWidget {
  const MeTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authControllerProvider).user;
    final myReviews = ref.watch(myReviewsProvider(1));
    final update = ref.watch(updateControllerProvider);
    final wantCount = ref.watch(favoritesProvider(('want', null))).value?.total;
    final beenCount = ref.watch(favoritesProvider(('been', null))).value?.total;
    if (user == null) return const SizedBox.shrink();
    final reviewCount = myReviews.value?.total ?? user.reviewCount;
    return Scaffold(
      appBar: AppBar(
        title: const Text('我的'),
        actions: [
          IconButton(icon: const Icon(Icons.edit_outlined), tooltip: '编辑资料', onPressed: () => context.push('/me/edit')),
        ],
      ),
      body: ListView(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.all(20),
            child: Row(children: [
              Avatar(path: user.avatar, name: user.nickname, radius: 32),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(user.nickname, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  if (user.bio.isNotEmpty) Text(user.bio, style: const TextStyle(fontSize: 13, color: Colors.black54)),
                  const SizedBox(height: 4),
                  Text('@${user.username ?? ''}', style: const TextStyle(fontSize: 12, color: Colors.black38)),
                ]),
              ),
            ]),
          ),
          Container(
            color: Colors.white,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              _Stat(label: '点评', value: '$reviewCount', onTap: () => context.push('/me/reviews')),
              _Stat(label: '想去', value: wantCount?.toString(), onTap: () => context.push('/favorites')),
              _Stat(label: '去过', value: beenCount?.toString(), onTap: () => context.push('/favorites')),
            ]),
          ),
          const SizedBox(height: 8),
          Container(
            color: Colors.white,
            child: Column(children: [
              ListTile(
                leading: const Icon(Icons.rate_review_outlined, color: XZColors.primary),
                title: const Text('我的点评'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/me/reviews'),
              ),
              const Divider(height: 1, indent: 56),
              ListTile(
                leading: const Icon(Icons.bookmark_border, color: XZColors.primary),
                title: const Text('想去 / 去过'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/favorites'),
              ),
              const Divider(height: 1, indent: 56),
              ListTile(
                leading: const Icon(Icons.person_outline, color: XZColors.primary),
                title: const Text('编辑资料'),
                subtitle: const Text('头像、昵称、真实姓名、手机、微信', style: TextStyle(fontSize: 12)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/me/edit'),
              ),
              const Divider(height: 1, indent: 56),
              ListTile(
                leading: const Icon(Icons.lock_reset, color: XZColors.primary),
                title: const Text('修改密码'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _changePassword(context, ref),
              ),
            ]),
          ),
          const SizedBox(height: 8),
          Container(
            color: Colors.white,
            child: Column(children: [
              ListTile(
                leading: update.isLoading
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.system_update_alt, color: XZColors.primary),
                title: const Text('检查更新'),
                subtitle: update.message == null ? null : Text(update.message!, style: const TextStyle(fontSize: 12)),
                trailing: update.progress != null
                    ? SizedBox(width: 80, child: LinearProgressIndicator(value: update.progress))
                    : const Icon(Icons.chevron_right),
                onTap: update.isLoading ? null : () => ref.read(updateControllerProvider.notifier).checkManually(context),
              ),
              const Divider(height: 1, indent: 56),
              ListTile(
                leading: const Icon(Icons.info_outline, color: XZColors.primary),
                title: const Text('关于小众点评'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showAbout(context),
              ),
              const Divider(height: 1, indent: 56),
              ListTile(
                leading: const Icon(Icons.logout, color: Colors.red),
                title: const Text('退出登录', style: TextStyle(color: Colors.red)),
                onTap: () async {
                  if (await confirm(context, title: '退出登录？')) {
                    await ref.read(authControllerProvider.notifier).logout();
                    if (context.mounted) context.go('/login');
                  }
                },
              ),
            ]),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Future<void> _changePassword(BuildContext context, WidgetRef ref) async {
    final oldC = TextEditingController();
    final newC = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('修改密码'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: oldC, obscureText: true, decoration: const InputDecoration(labelText: '当前密码')),
          const SizedBox(height: 10),
          TextField(controller: newC, obscureText: true, decoration: const InputDecoration(labelText: '新密码（至少 6 位）')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('保存')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(apiServiceProvider).changePassword(oldC.text, newC.text);
      if (context.mounted) toast(context, '密码已修改，下次登录请使用新密码');
    } catch (e) {
      if (context.mounted) toast(context, errorMessage(e));
    }
  }

  Future<void> showAbout(BuildContext context) async {
    final info = await PackageInfo.fromPlatform();
    if (!context.mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('小众点评'),
        content: Text('版本 ${info.version} (${info.buildNumber})\n吃喝 · 玩乐 · 溯源 · 实用，朋友间的真实地图。\n服务器：${AppConfig.apiBase}', style: const TextStyle(fontSize: 13, height: 1.5)),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('好的'))],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String? value;
  final VoidCallback onTap;
  const _Stat({required this.label, required this.value, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(children: [
            Text(value ?? '—', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontSize: 12, color: Colors.black54)),
          ]),
        ),
      ),
    );
  }
}
