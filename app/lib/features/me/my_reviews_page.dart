import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/providers.dart';
import '../../core/widgets.dart';
import '../home/home_tab.dart';

class MyReviewsPage extends ConsumerWidget {
  const MyReviewsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reviews = ref.watch(myReviewsProvider(1));
    return Scaffold(
      appBar: AppBar(title: const Text('我的点评')),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(myReviewsProvider(1));
          await Future.delayed(const Duration(milliseconds: 500));
        },
        child: reviews.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ErrorView(message: errorMessage(e), onRetry: () => ref.invalidate(myReviewsProvider(1))),
          data: (paged) => paged.items.isEmpty
              ? ListView(children: const [SizedBox(height: 80), EmptyView(text: '你还没有写过点评', icon: Icons.rate_review_outlined)])
              : ListView.separated(
                  itemCount: paged.items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final r = paged.items[i];
                    return Container(
                      color: Colors.white,
                      margin: const EdgeInsets.symmetric(horizontal: 0),
                      child: Column(children: [
                        ReviewTile(
                          review: r,
                          onTapShop: r.shop != null ? () => context.push('/shops/${r.shop!['id']}') : null,
                          onTapLike: null,
                          onTapComment: () async {
                            await showCommentsSheet(context, ref, r.id);
                          },
                        ),
                        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                          TextButton.icon(
                            icon: const Icon(Icons.edit_outlined, size: 16),
                            label: const Text('编辑'),
                            onPressed: () async {
                              await context.push('/reviews/${r.id}/edit?shop_id=${r.shop?['id'] ?? 0}&content=${Uri.encodeComponent(r.content)}&price=${r.pricePerPerson ?? ''}');
                              ref.invalidate(myReviewsProvider(1));
                            },
                          ),
                          TextButton.icon(
                            icon: const Icon(Icons.delete_outline, size: 16, color: Colors.red),
                            label: const Text('删除', style: TextStyle(color: Colors.red)),
                            onPressed: () async {
                              if (await confirm(context, title: '删除这条点评？', message: '删除后无法恢复。', ok: '删除')) {
                                try {
                                  await ref.read(apiServiceProvider).deleteReview(r.id);
                                  ref.invalidate(myReviewsProvider(1));
                                  if (r.shop != null) ref.invalidate(shopDetailProvider(r.shop!['id'] as int));
                                  if (context.mounted) toast(context, '已删除');
                                } catch (e) {
                                  if (context.mounted) toast(context, errorMessage(e));
                                }
                              }
                            },
                          ),
                        ]),
                      ]),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
