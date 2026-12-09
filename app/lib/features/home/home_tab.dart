import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/router.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../core/widgets.dart';

class HomeTab extends ConsumerWidget {
  const HomeTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hot = ref.watch(hotShopsProvider(0));
    final latest = ref.watch(latestReviewsProvider);
    final cats = ref.watch(categoriesProvider);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(hotShopsProvider);
            ref.invalidate(latestReviewsProvider);
            ref.invalidate(categoriesProvider);
            ref.invalidate(notificationsProvider);
            await Future.delayed(const Duration(milliseconds: 600));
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
                      onPressed: () => context.push('/poi-picker?mode=review'),
                      icon: const Icon(Icons.edit_note, size: 20),
                      label: const Text('写点评'),
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 14)),
                    ),
                  ]),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => context.push('/home/shops'),
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.grey.shade300)),
                      child: Row(children: [
                        Icon(Icons.search, color: Colors.grey.shade600),
                        const SizedBox(width: 8),
                        Text('搜索店铺、地区', style: TextStyle(color: Colors.grey.shade600)),
                      ]),
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    children: [
                      for (final c in cats.value ?? const <Category>[])
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: ActionChip(
                            avatar: Text(c.emoji, style: const TextStyle(fontSize: 14)),
                            label: Text(c.name),
                            onPressed: () => context.push('/home/shops?category_id=${c.id}'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SectionTitle(title: '热门榜', trailing: Text('AI 综合评分 × 热度', style: TextStyle(fontSize: 11, color: Colors.grey)))),
              hot.when(
                data: (shops) => shops.isEmpty
                    ? const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(24), child: EmptyView(text: '还没有店铺上榜，去写第一条点评吧', icon: Icons.local_fire_department_outlined)))
                    : SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, i) {
                            final s = shops[i];
                            return InkWell(
                              onTap: () => context.push('/shops/${s.id}'),
                              child: Container(
                                color: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                child: Row(children: [
                                  SizedBox(width: 28, child: Text('${i + 1}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: i < 3 ? XZColors.primary : Colors.grey))),
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                                      const SizedBox(height: 2),
                                      Text(
                                        [if (s.category != null) '${s.category!.emoji} ${s.category!.name}', if (s.district.isNotEmpty) s.district, '${s.reviewCount} 条点评'].join(' · '),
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
                error: (e, _) => SliverToBoxAdapter(child: ErrorView(message: errorMessage(e), onRetry: () => ref.invalidate(hotShopsProvider))),
              ),
              SliverToBoxAdapter(child: Container(height: 8, color: XZColors.bg)),
              const SliverToBoxAdapter(child: SectionTitle(title: '最新点评')),
              latest.when(
                data: (reviews) => reviews.isEmpty
                    ? const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(24), child: EmptyView(text: '还没有点评')))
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
                error: (e, _) => SliverToBoxAdapter(child: ErrorView(message: errorMessage(e), onRetry: () => ref.invalidate(latestReviewsProvider))),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _like(BuildContext context, WidgetRef ref, Review r) async {
  try {
    final (liked, count) = await ref.read(apiServiceProvider).toggleLike(r.id, r.liked);
    if (liked) toast(context, '已赞 👍');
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
                                final author = c['comment']['author'] as Map<String, dynamic>?;
                                final nickname = (author?['nickname'] ?? '用户').toString();
                                final avatar = author?['avatar'] as String?;
                                final content = (c['comment']['content'] ?? '').toString();
                                final canDelete = c['can_delete'] == true;
                                final id = (c['comment']['id'] as num?)?.toInt() ?? 0;
                                return ListTile(
                                  leading: Avatar(path: avatar, name: nickname),
                                  title: Text(content),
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
