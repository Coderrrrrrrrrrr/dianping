import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/cache.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../core/widgets.dart';
import '../me/cache_page.dart';

class HomeTab extends ConsumerStatefulWidget {
  const HomeTab({super.key});

  @override
  ConsumerState<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends ConsumerState<HomeTab> {
  String? _selectedGroup; // null = all boards

  @override
  void initState() {
    super.initState();
    // the gentle one-time question about keeping a local copy of what the app downloads
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) maybeAskCacheConsent(ref, context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final groupsAsync = ref.watch(groupsProvider);
    final groups = groupsAsync.value ?? const <GroupDef>[];
    final activeGroup = findGroup(groups, _selectedGroup);
    final accent = activeGroup != null ? XZColors.forGroup(activeGroup.key, hex: activeGroup.color) : XZColors.primary;
    final hot = ref.watch(hotShopsProvider(_selectedGroup));
    final latest = ref.watch(latestReviewsProvider(_selectedGroup));

    final subCats = activeGroup != null
        ? activeGroup.categories
        : [for (final g in groups) ...g.categories.take(3)];

    final writePath = _selectedGroup == null ? '/poi-picker?mode=review' : '/poi-picker?mode=review&group=$_selectedGroup';
    final browsePath = _selectedGroup == null ? '/home/shops' : '/home/shops?group=$_selectedGroup';

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            ref.read(cacheServiceProvider).value?.markDirty(); // an explicit refresh asks the server
            ref.invalidate(groupsProvider);
            ref.invalidate(categoriesProvider);
            ref.invalidate(hotShopsProvider);
            ref.invalidate(latestReviewsProvider);
            ref.invalidate(notificationsProvider);
            await Future.delayed(const Duration(milliseconds: 500));
          },
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Row(children: [
                    ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.asset('assets/icon/brand.png', width: 36, height: 36)),
                    const SizedBox(width: 10),
                    const Text('小众点评', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: XZColors.ink)),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: () => context.push(writePath),
                      icon: const Icon(Icons.edit_note, size: 20),
                      label: const Text('记一笔'),
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                    ),
                  ]),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => context.push(browsePath),
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.grey.shade300)),
                      child: Row(children: [
                        Icon(Icons.search, color: Colors.grey.shade600),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            activeGroup == null ? '搜索吃喝、玩乐、溯源货源、城市' : '在「${activeGroup.name}」里搜索名称或城市',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: Colors.grey.shade600),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
              // Four-board switcher
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    children: [
                      _BoardTabChip(
                        label: '全部',
                        icon: Icons.apps_rounded,
                        color: XZColors.primary,
                        selected: _selectedGroup == null,
                        onTap: () => setState(() => _selectedGroup = null),
                      ),
                      for (final g in groups)
                        _BoardTabChip(
                          label: g.name,
                          icon: XZColors.iconForGroup(g.key),
                          color: XZColors.forGroup(g.key, hex: g.color),
                          selected: _selectedGroup == g.key,
                          onTap: () => setState(() => _selectedGroup = g.key),
                        ),
                    ],
                  ),
                ),
              ),
              // Quick board cards when viewing "All"
              if (_selectedGroup == null && groups.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                    child: GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 2.5,
                      children: [
                        for (final g in groups)
                          _BoardEntryCard(
                            group: g,
                            onTap: () => setState(() => _selectedGroup = g.key),
                            onTapBrowse: () => context.push('/home/shops?group=${g.key}'),
                          ),
                      ],
                    ),
                  ),
                ),
              // Sub-category strip for the selected board (or featured categories when All)
              if (subCats.isNotEmpty)
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      children: [
                        if (activeGroup != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: ActionChip(
                              label: Text('全部${activeGroup.name}', style: TextStyle(color: accent, fontWeight: FontWeight.w600, fontSize: 12.5)),
                              backgroundColor: accent.withValues(alpha: 0.10),
                              side: BorderSide(color: accent.withValues(alpha: 0.35)),
                              onPressed: () => context.push('/home/shops?group=${activeGroup.key}'),
                            ),
                          ),
                        for (final c in subCats)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: ActionChip(
                              avatar: Text(c.emoji, style: const TextStyle(fontSize: 14)),
                              label: Text(c.name, style: const TextStyle(fontSize: 12.5)),
                              onPressed: () => context.push('/home/shops?group=${c.group}&category_id=${c.id}'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              SliverToBoxAdapter(child: CacheOfflineNote(hotCacheKey(group: _selectedGroup))),
              SliverToBoxAdapter(
                child: SectionTitle(
                  title: activeGroup == null ? '热门地点' : '${activeGroup.emoji} ${activeGroup.name}热门',
                  accentColor: accent,
                  trailing: TextButton(
                    onPressed: () => context.push(browsePath),
                    style: TextButton.styleFrom(
                      foregroundColor: accent,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 32),
                    ),
                    child: const Text('全部地点 →', style: TextStyle(fontSize: 12.5)),
                  ),
                ),
              ),
              hot.when(
                data: (shops) => shops.isEmpty
                    ? SliverToBoxAdapter(
                        child: Container(
                          color: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
                          child: Column(children: [
                            EmptyView(
                              text: activeGroup == null ? '还没有带记录的热门地点，去记下第一处吧' : '「${activeGroup.name}」还没有上榜地点',
                              icon: XZColors.iconForGroup(_selectedGroup),
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton(
                              onPressed: () => context.push(browsePath),
                              style: OutlinedButton.styleFrom(foregroundColor: accent, side: BorderSide(color: accent), minimumSize: const Size(0, 36)),
                              child: Text(activeGroup == null ? '浏览全部地点' : '查看全部${activeGroup.name}地点'),
                            ),
                          ]),
                        ),
                      )
                    : SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, i) {
                            final s = shops[i];
                            final loc = s.isFuzzed ? '🔒 仅公开到城市 · ${s.city}' : (s.district.isNotEmpty ? s.district : s.city);
                            return InkWell(
                              onTap: () => context.push('/shops/${s.id}'),
                              child: Container(
                                color: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                child: Row(children: [
                                  SizedBox(width: 28, child: Text('${i + 1}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: i < 3 ? accent : Colors.grey))),
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Row(children: [
                                        Flexible(
                                          child: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                                        ),
                                        if (s.isPrivate) ...[
                                          const SizedBox(width: 6),
                                          PrivacyBadge(fuzzed: s.isFuzzed, compact: true),
                                        ],
                                      ]),
                                      const SizedBox(height: 3),
                                      Text(
                                        [
                                          if (s.category != null) '${s.category!.emoji} ${s.category!.name}',
                                          if (loc.isNotEmpty) loc,
                                          '${s.reviewCount} 条记录',
                                        ].join(' · '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12, color: Colors.black54),
                                      ),
                                    ]),
                                  ),
                                  ScoreBadge(score: s.aiScore),
                                ]),
                              ),
                            );
                          },
                          childCount: shops.length,
                        ),
                      ),
                loading: () => const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))),
                error: (e, _) => SliverToBoxAdapter(child: ErrorView(message: errorMessage(e), onRetry: () => ref.invalidate(hotShopsProvider(_selectedGroup)))),
              ),
              SliverToBoxAdapter(child: Container(height: 8, color: XZColors.bg)),
              SliverToBoxAdapter(
                child: SectionTitle(
                  title: activeGroup == null ? '最新动态' : '${activeGroup.name} · 最新动态',
                  accentColor: accent,
                ),
              ),
              latest.when(
                data: (reviews) => reviews.isEmpty
                    ? SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: EmptyView(text: activeGroup == null ? '还没有点评记录' : '「${activeGroup.name}」还没有记录'),
                        ),
                      )
                    : SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, i) {
                            final r = reviews[i];
                            return Container(
                              color: Colors.white,
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ReviewTile(
                                review: r,
                                onTapShop: r.shop != null ? () => context.push('/shops/${r.shop!['id']}') : null,
                                onTapLike: () => _like(context, ref, r),
                                onTapComment: () => _comments(context, ref, r),
                              ),
                            );
                          },
                          childCount: reviews.length,
                        ),
                      ),
                loading: () => const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))),
                error: (e, _) => SliverToBoxAdapter(child: ErrorView(message: errorMessage(e), onRetry: () => ref.invalidate(latestReviewsProvider(_selectedGroup)))),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      ),
    );
  }
}

class _BoardTabChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  const _BoardTabChip({required this.label, required this.icon, required this.color, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? color : Colors.white,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? color : Colors.grey.shade300),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 15, color: selected ? Colors.white : color),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: selected ? Colors.white : XZColors.ink)),
          ]),
        ),
      ),
    );
  }
}

class _BoardEntryCard extends StatelessWidget {
  final GroupDef group;
  final VoidCallback onTap;
  final VoidCallback onTapBrowse;
  const _BoardEntryCard({required this.group, required this.onTap, required this.onTapBrowse});

  String _subtitle() {
    switch (group.key) {
      case 'food':
        return '馆子 · 小吃 · 咖啡';
      case 'play':
        return '风光 · 露营 · 展演';
      case 'source':
        return '产地 · 货源 · 私密';
      case 'life':
        return '购物 · 运动 · 服务';
      default:
        return '${group.categories.length} 个类目';
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = XZColors.forGroup(group.key, hex: group.color);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.28)),
        ),
        child: Row(children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(10)),
            child: Icon(XZColors.iconForGroup(group.key), color: color, size: 20),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(group.name, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: color)),
                if (group.defaultVisibility == 'private') ...[
                  const SizedBox(width: 4),
                  Icon(Icons.lock_outline, size: 12, color: color),
                ],
              ]),
              const SizedBox(height: 2),
              Text(_subtitle(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: Colors.black54)),
            ]),
          ),
        ]),
      ),
    );
  }
}

Future<void> _like(BuildContext context, WidgetRef ref, Review r) async {
  try {
    final (liked, _) = await ref.read(apiServiceProvider).toggleLike(r.id, r.liked);
    if (liked && context.mounted) toast(context, '已赞 👍');
    ref.invalidate(latestReviewsProvider);
    ref.invalidate(shopReviewsProvider);
  } catch (e) {
    if (context.mounted) toast(context, errorMessage(e));
  }
}

Future<void> _comments(BuildContext context, WidgetRef ref, Review r) async {
  await showCommentsSheet(context, ref, r.id);
  ref.invalidate(latestReviewsProvider);
}

/// Bottom sheet listing comments of a review with an input to add one.
Future<void> showCommentsSheet(BuildContext context, WidgetRef ref, int reviewId) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (_) => _CommentsSheet(reviewId: reviewId),
  );
}

class _CommentsSheet extends ConsumerStatefulWidget {
  final int reviewId;
  const _CommentsSheet({required this.reviewId});

  @override
  ConsumerState<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<_CommentsSheet> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String? _error;
  final _input = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await ref.read(apiServiceProvider).comments(widget.reviewId);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = errorMessage(e);
        _loading = false;
      });
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    try {
      await ref.read(apiServiceProvider).addComment(widget.reviewId, text);
      _input.clear();
      await _load();
      ref.invalidate(shopReviewsProvider);
      ref.invalidate(latestReviewsProvider);
    } catch (e) {
      if (mounted) toast(context, errorMessage(e));
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewInsets = MediaQuery.viewInsetsOf(context);
    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                const Text('评论', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const Spacer(),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
              ]),
            ),
            const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? ErrorView(message: _error!, onRetry: _load)
                      : _items.isEmpty
                          ? const EmptyView(text: '还没有评论，来说两句', icon: Icons.chat_bubble_outline)
                          : ListView.separated(
                              itemCount: _items.length,
                              separatorBuilder: (_, __) => const Divider(height: 1, indent: 70),
                              itemBuilder: (_, i) {
                                final c = _items[i];
                                final author = c['author'] as Map<String, dynamic>?;
                                final nickname = (author?['nickname'] ?? '用户').toString();
                                final avatar = author?['avatar'] as String?;
                                final content = (c['content'] ?? '').toString();
                                final canDelete = c['can_delete'] == true;
                                final id = (c['id'] as num?)?.toInt() ?? 0;
                                final authorTitle = (author?['title'] ?? '').toString();
                                return ListTile(
                                  leading: Avatar(path: avatar, name: nickname),
                                  title: Row(children: [
                                    Expanded(child: Text(content)),
                                    if (authorTitle.isNotEmpty) ...[
                                      const SizedBox(width: 6),
                                      TitleBadge(title: authorTitle, tier: (author?['tier'] as num?)?.toInt() ?? -1, group: author?['title_group'] as String?),
                                    ],
                                  ]),
                                  subtitle: Text(nickname, style: const TextStyle(fontSize: 12)),
                                  trailing: canDelete
                                      ? IconButton(
                                          icon: const Icon(Icons.delete_outline, size: 18, color: Colors.grey),
                                          onPressed: () async {
                                            if (await confirm(context, title: '删除这条评论？')) {
                                              try {
                                                await ref.read(apiServiceProvider).deleteComment(id);
                                                await _load();
                                              } catch (e) {
                                                if (context.mounted) toast(context, errorMessage(e));
                                              }
                                            }
                                          },
                                        )
                                      : null,
                                );
                              },
                            ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    decoration: const InputDecoration(hintText: '说点什么…', isDense: true),
                    minLines: 1,
                    maxLines: 3,
                    onSubmitted: (_) => _send(),
                  ),
                ),
                IconButton(icon: const Icon(Icons.send, color: XZColors.primary), onPressed: _send),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared helper used by several pages.
String fmtRelative(String? s) => fmtTimeAgo(s);
