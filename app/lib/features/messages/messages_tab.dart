import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../core/widgets.dart';

class MessagesTab extends ConsumerWidget {
  const MessagesTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(notificationsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('消息'),
        actions: [
          TextButton(
            onPressed: () async {
              try {
                await ref.read(apiServiceProvider).markNotificationsRead();
                ref.invalidate(notificationsProvider);
              } catch (e) {
                if (context.mounted) toast(context, errorMessage(e));
              }
            },
            child: const Text('全部已读'),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(notificationsProvider);
          await Future.delayed(const Duration(milliseconds: 500));
        },
        child: n.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ErrorView(message: errorMessage(e), onRetry: () => ref.invalidate(notificationsProvider)),
          data: (data) {
            final items = ((data['items'] as List?) ?? []).map((e) => AppNotification.fromJson(e as Map<String, dynamic>)).toList();
            if (items.isEmpty) {
              return ListView(children: const [SizedBox(height: 80), EmptyView(text: '还没有消息。有人赞或评论你的点评、你获得新称号或徽章时会出现在这里', icon: Icons.notifications_none)]);
            }
            return ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, __) => const Divider(height: 1, indent: 70),
              itemBuilder: (context, i) {
                final m = items[i];
                final shopId = m.shop?['id'] as int?;
                final shopName = (m.shop?['name'] ?? '').toString();
                return InkWell(
                  onTap: () async {
                    try {
                      await ref.read(apiServiceProvider).markNotificationsRead([m.id]);
                      ref.invalidate(notificationsProvider);
                    } catch (_) {}
                    if (!context.mounted) return;
                    if (m.isAchievement) {
                      // title / badge notices from the achievement system lead to the achievements page
                      context.push('/me/achievements');
                      return;
                    }
                    if (shopId != null) context.push('/shops/$shopId');
                  },
                  child: Container(
                    color: m.isRead ? Colors.white : XZColors.soft.withValues(alpha: 0.45),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (m.isAchievement)
                        Container(
                          width: 36,
                          height: 36,
                          decoration: const BoxDecoration(color: XZColors.soft, shape: BoxShape.circle),
                          child: Center(child: Text(m.type == 'achievement' ? '🏆' : '🏅', style: const TextStyle(fontSize: 18))),
                        )
                      else
                        Avatar(path: m.actor?.avatar, name: m.actor?.nickname ?? '用户', radius: 18),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          if (m.isAchievement)
                            Text(m.text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: XZColors.primaryDark, height: 1.35))
                          else
                            RichText(
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              text: TextSpan(
                                style: const TextStyle(fontSize: 14, color: XZColors.ink, height: 1.35),
                                children: [
                                  TextSpan(text: m.actor?.nickname ?? '有人', style: const TextStyle(fontWeight: FontWeight.w700)),
                                  TextSpan(text: m.type == 'like' ? ' 赞了你在「$shopName」的点评' : ' 评论了你在「$shopName」的点评'),
                                ],
                              ),
                            ),
                          if (!m.isAchievement && m.preview.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(m.preview, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
                            ),
                          const SizedBox(height: 4),
                          Text(fmtTimeAgo(m.createdAt), style: const TextStyle(fontSize: 11, color: Colors.black38)),
                        ]),
                      ),
                      if (!m.isRead)
                        Container(
                          margin: const EdgeInsets.only(left: 8, top: 6),
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(color: XZColors.primary, shape: BoxShape.circle),
                        ),
                    ]),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
