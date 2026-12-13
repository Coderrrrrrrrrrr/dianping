import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../core/widgets.dart';

const _boardOrder = ['food', 'play', 'source', 'life'];
const _ruleHelp = {
  'place_new': '录入一个新地点（每个地点只计一次）',
  'place_meta': '地点的板块专属信息填写完整',
  'place_photos': '地点第一次有照片',
  'first_review': '给还没人点评的地点写第一条点评',
};

/// 我的成就: points, per-board titles and progress, badges, points history and the friends leaderboard.
class AchievementsPage extends StatelessWidget {
  const AchievementsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('我的成就'),
          bottom: const TabBar(
            labelColor: XZColors.primary,
            unselectedLabelColor: Colors.black54,
            indicatorColor: XZColors.primary,
            labelStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            tabs: [Tab(text: '成就与积分'), Tab(text: '好友榜')],
          ),
        ),
        body: const TabBarView(children: [_AchievementsTab(), _LeaderboardTab()]),
      ),
    );
  }
}

class _AchievementsTab extends ConsumerWidget {
  const _AchievementsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(achievementsProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorView(message: errorMessage(e), onRetry: () => ref.invalidate(achievementsProvider)),
      data: (s) => RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(achievementsProvider);
          ref.invalidate(leaderboardProvider);
          await Future.delayed(const Duration(milliseconds: 400));
        },
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            _HeaderCard(summary: s),
            const SizedBox(height: 10),
            for (final key in _boardOrder) ...[
              _BoardCard(board: s.boards[key] ?? BoardProgress(key: key, name: XZColors.nameForGroup(key))),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 2),
            _BadgesCard(badges: s.badges),
            const SizedBox(height: 10),
            _RulesCard(rules: s.rules),
            const SizedBox(height: 10),
            _LedgerCard(events: s.recent),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final Widget child;
  final Color? tint;
  final Color? border;
  const _Card({required this.child, this.tint, this.border});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tint ?? Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border ?? Colors.grey.shade200),
      ),
      child: child,
    );
  }
}

Color _titleColor(int tier, String? group) {
  if (tier >= 2) return const Color(0xFFB87900);
  if (tier == 1) return XZColors.forGroup(group);
  return Colors.grey.shade700;
}

class _HeaderCard extends StatelessWidget {
  final AchievementSummary summary;
  const _HeaderCard({required this.summary});

  @override
  Widget build(BuildContext context) {
    final places = summary.boards.values.fold<int>(0, (acc, b) => acc + b.places);
    final color = _titleColor(summary.tier, summary.titleGroup);
    return _Card(
      tint: XZColors.soft.withValues(alpha: 0.45),
      border: XZColors.primary.withValues(alpha: 0.18),
      child: Column(children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(summary.title.isEmpty ? '还没有称号' : summary.title, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: summary.title.isEmpty ? Colors.black38 : color)),
              const SizedBox(height: 4),
              Text(
                [
                  '已录入 $places 处地点',
                  if (summary.rank != null) '好友榜第 ${summary.rank} 名',
                ].join(' · '),
                style: const TextStyle(fontSize: 12.5, color: Colors.black54),
              ),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${summary.points}', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: XZColors.primary, height: 1.05)),
            const Text('积分', style: TextStyle(fontSize: 12, color: Colors.black54)),
          ]),
        ]),
      ]),
    );
  }
}

class _BoardCard extends StatelessWidget {
  final BoardProgress board;
  const _BoardCard({required this.board});

  @override
  Widget build(BuildContext context) {
    final color = XZColors.forGroup(board.key, hex: board.color);
    final progress = board.nextAt == null ? 1.0 : (board.points / board.nextAt!).clamp(0.0, 1.0);
    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(10)),
            child: Icon(XZColors.iconForGroup(board.key), color: color, size: 19),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(board.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(width: 8),
                if (board.title.isNotEmpty) TitleBadge(title: board.title, tier: board.tier, group: board.key),
              ]),
              Text('${board.points} 分 · 已录入 ${board.places} 处', style: const TextStyle(fontSize: 12, color: Colors.black54)),
            ]),
          ),
        ]),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(value: progress, minHeight: 8, backgroundColor: color.withValues(alpha: 0.12), valueColor: AlwaysStoppedAnimation(color)),
        ),
        const SizedBox(height: 6),
        Text(
          board.nextTitle == null && board.points > 0 ? '已是最高称号' : '还差 ${board.need} 分获得「${board.nextTitle}」',
          style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600),
        ),
      ]),
    );
  }
}

class _BadgesCard extends StatelessWidget {
  final List<BadgeDef> badges;
  const _BadgesCard({required this.badges});

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('成就徽章', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        Row(
          children: [
            for (final b in badges)
              Expanded(
                child: Opacity(
                  opacity: b.earned ? 1 : 0.38,
                  child: Column(children: [
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(color: b.earned ? XZColors.soft : Colors.grey.shade100, shape: BoxShape.circle),
                      child: Center(child: Text(b.emoji, style: const TextStyle(fontSize: 24))),
                    ),
                    const SizedBox(height: 6),
                    Text(b.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(b.note.isNotEmpty && b.earned ? b.note : b.desc, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: Colors.black54)),
                  ]),
                ),
              ),
          ],
        ),
      ]),
    );
  }
}

class _RulesCard extends StatelessWidget {
  final Map<String, dynamic> rules;
  const _RulesCard({required this.rules});

  @override
  Widget build(BuildContext context) {
    final lines = ((rules['points'] as List?) ?? const []).cast<Map>();
    final tiers = ((rules['tiers'] as List?) ?? const []).cast<Map>();
    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('怎么得分', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              SizedBox(width: 46, child: Text('+${l['delta']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: XZColors.primary))),
              Expanded(child: Text(_ruleHelp[l['reason']] ?? l['text'].toString(), style: const TextStyle(fontSize: 13))),
            ]),
          ),
        if (tiers.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            '每个板块按自己的积分授予称号：${tiers.map((t) => '≥${t['at']} ${t['name']}').join(' · ')}。地点被删除或合并、点评被删除时，相应积分会扣回。',
            style: const TextStyle(fontSize: 12, color: Colors.black54, height: 1.45),
          ),
        ],
      ]),
    );
  }
}

class _LedgerCard extends StatelessWidget {
  final List<PointEventInfo> events;
  const _LedgerCard({required this.events});

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('积分明细', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        if (events.isEmpty)
          const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Text('还没有积分记录，去录入第一个地点吧', style: TextStyle(fontSize: 13, color: Colors.black45)))
        else
          for (final e in events)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.text, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                    if (e.note.isNotEmpty)
                      Text(e.note, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.black45)),
                    Text(fmtTimeAgo(e.createdAt), style: const TextStyle(fontSize: 11, color: Colors.black38)),
                  ]),
                ),
                const SizedBox(width: 8),
                Text(
                  e.delta > 0 ? '+${e.delta}' : '${e.delta}',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: e.delta >= 0 ? const Color(0xFF2E9E6B) : Colors.red),
                ),
              ]),
            ),
      ]),
    );
  }
}

class _LeaderboardTab extends ConsumerWidget {
  const _LeaderboardTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(leaderboardProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorView(message: errorMessage(e), onRetry: () => ref.invalidate(leaderboardProvider)),
      data: (lb) => RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(leaderboardProvider);
          await Future.delayed(const Duration(milliseconds: 400));
        },
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            if (lb.items.isEmpty)
              Container(
                color: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
                child: const EmptyView(text: '还没有人获得积分\n录入第一个地点就能登上好友榜', icon: Icons.emoji_events_outlined),
              )
            else ...[
              _Card(
                tint: XZColors.soft.withValues(alpha: 0.45),
                border: XZColors.primary.withValues(alpha: 0.18),
                child: Row(children: [
                  Avatar(path: lb.me.avatar, name: lb.me.nickname, radius: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Text(lb.me.nickname, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                        const SizedBox(width: 6),
                        TitleBadge(title: lb.me.title, tier: lb.me.tier, group: lb.me.titleGroup),
                      ]),
                      Text('已录入 ${lb.myPlaces} 处地点', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    ]),
                  ),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(lb.myRank == null ? '未上榜' : '第 ${lb.myRank} 名', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    Text('${lb.me.points} 分', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: XZColors.primary)),
                  ]),
                ]),
              ),
              const SizedBox(height: 10),
              Container(
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.grey.shade200)),
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  for (final e in lb.items)
                    Container(
                      color: e.isMe ? XZColors.soft.withValues(alpha: 0.5) : null,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Row(children: [
                        SizedBox(width: 30, child: _rankWidget(e.rank)),
                        Avatar(path: e.user.avatar, name: e.user.nickname, radius: 17),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Flexible(child: Text(e.user.nickname, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5))),
                              if (e.isMe) ...[
                                const SizedBox(width: 4),
                                Text('(我)', style: const TextStyle(fontSize: 11, color: XZColors.primary)),
                              ],
                              const SizedBox(width: 5),
                              TitleBadge(title: e.user.title, tier: e.user.tier, group: e.user.titleGroup),
                            ]),
                            Text('${e.places} 处地点', style: const TextStyle(fontSize: 11.5, color: Colors.black45)),
                          ]),
                        ),
                        Text('${e.user.points} 分', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                      ]),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              Text('共 ${lb.totalPlayers} 位朋友上榜 · 积分来自录入新地点、补全信息、传图和首条点评', textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5, color: Colors.black45)),
            ],
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

Widget _rankWidget(int rank) {
  if (rank == 1) return const Text('🥇', style: TextStyle(fontSize: 18));
  if (rank == 2) return const Text('🥈', style: TextStyle(fontSize: 18));
  if (rank == 3) return const Text('🥉', style: TextStyle(fontSize: 18));
  return Text('$rank', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.black54));
}
