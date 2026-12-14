import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/api.dart';
import '../../core/auth.dart';
import '../../core/cache.dart';
import '../../core/config.dart';
import '../../core/models.dart';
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
    final cachePrefs = ref.watch(cacheSettingsProvider);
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
                  Row(children: [
                    Flexible(child: Text(user.nickname, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
                    if (user.title.isNotEmpty) ...[const SizedBox(width: 6), TitleBadge(title: user.title, tier: user.tier, group: user.titleGroup)],
                  ]),
                  if (user.bio.isNotEmpty) Text(user.bio, style: const TextStyle(fontSize: 13, color: Colors.black54)),
                  const SizedBox(height: 4),
                  Text('@${user.username ?? ''}', style: const TextStyle(fontSize: 12, color: Colors.black38)),
                ]),
              ),
            ]),
          ),
          const _AchievementsCard(),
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
                leading: const Icon(Icons.emoji_events_outlined, color: Color(0xFFF2A900)),
                title: const Text('我的成就'),
                subtitle: const Text('积分、称号、徽章与好友榜', style: TextStyle(fontSize: 12)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/me/achievements'),
              ),
              const Divider(height: 1, indent: 56),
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
                leading: const Icon(Icons.offline_pin_outlined, color: XZColors.primary),
                title: const Text('缓存与离线'),
                subtitle: Text(
                  cachePrefs.when(data: (p) => p.enabled ? '已开启 · 按板块查看占用并清空' : '未开启 · 开启后秒开、省流量', loading: () => '按板块查看占用并清空', error: (_, __) => '按板块查看占用并清空'),
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/me/cache'),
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

/// Points / title / four-board progress strip on the profile page; taps through to the achievements page.
class _AchievementsCard extends ConsumerWidget {
  const _AchievementsCard();

  static const _order = ['food', 'play', 'source', 'life'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(authControllerProvider).user;
    final s = ref.watch(achievementsProvider).value;
    final points = s?.points ?? me?.points ?? 0;
    final title = s?.title ?? me?.title ?? '';
    final tier = s?.tier ?? me?.tier ?? -1;
    final group = s?.titleGroup ?? me?.titleGroup;
    return InkWell(
      onTap: () => context.push('/me/achievements'),
      child: Container(
        color: Colors.white,
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.emoji_events_outlined, size: 20, color: title.isEmpty ? Colors.grey.shade400 : (tier >= 2 ? const Color(0xFFF2A900) : XZColors.forGroup(group))),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title.isEmpty ? '还没有称号，录入第一处地点即可获得「新手」' : '当前称号',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: title.isEmpty ? Colors.black45 : Colors.black87),
              ),
            ),
            if (title.isNotEmpty) TitleBadge(title: title, tier: tier, group: group),
            const SizedBox(width: 10),
            Text('$points', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: XZColors.primary)),
            const Text(' 分', style: TextStyle(fontSize: 12, color: Colors.black54)),
            const Icon(Icons.chevron_right, size: 18, color: Colors.black38),
          ]),
          if (s != null && s.boards.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                for (final key in _order)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: _MiniBoard(board: s.boards[key] ?? BoardProgress(key: key, name: XZColors.nameForGroup(key))),
                    ),
                  ),
              ],
            ),
          ],
        ]),
      ),
    );
  }
}

class _MiniBoard extends StatelessWidget {
  final BoardProgress board;
  const _MiniBoard({required this.board});

  @override
  Widget build(BuildContext context) {
    final color = XZColors.forGroup(board.key, hex: board.color);
    final progress = board.nextAt == null ? (board.points > 0 ? 1.0 : 0.0) : (board.points / board.nextAt!).clamp(0.0, 1.0);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(XZColors.iconForGroup(board.key), size: 13, color: color),
        const SizedBox(width: 3),
        Expanded(child: Text(board.name, maxLines: 1, style: const TextStyle(fontSize: 11.5, color: Colors.black54))),
        Text('${board.points}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color)),
      ]),
      const SizedBox(height: 4),
      ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: LinearProgressIndicator(value: progress, minHeight: 5, backgroundColor: color.withValues(alpha: 0.12), valueColor: AlwaysStoppedAnimation(color)),
      ),
    ]);
  }
}
