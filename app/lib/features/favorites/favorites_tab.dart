import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

final favKindProvider = StateProvider<String>((ref) => 'want');

class FavoritesTab extends ConsumerWidget {
  const FavoritesTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = ref.watch(favKindProvider);
    final favs = ref.watch(favoritesProvider(kind));
    return Scaffold(
      appBar: AppBar(
        title: const Text('想去 · 去过'),
        actions: [
          IconButton(icon: const Icon(Icons.add_location_alt_outlined), tooltip: '添加店铺', onPressed: () => context.push('/poi-picker?mode=new')),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'want', label: Text('想去'), icon: Icon(Icons.bookmark_border)),
              ButtonSegment(value: 'been', label: Text('去过'), icon: Icon(Icons.check_circle_outline)),
            ],
            selected: {kind},
            onSelectionChanged: (s) => ref.read(favKindProvider.notifier).state = s.first,
            showSelectedIcon: false,
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(favoritesProvider(kind));
              await Future.delayed(const Duration(milliseconds: 500));
            },
            child: favs.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorView(message: errorMessage(e), onRetry: () => ref.invalidate(favoritesProvider(kind))),
              data: (paged) => paged.items.isEmpty
                  ? ListView(children: [
                      const SizedBox(height: 60),
                      EmptyView(text: kind == 'want' ? '还没有想去的店，看到喜欢的就加入吧' : '还没有标记去过的店', icon: kind == 'want' ? Icons.bookmark_border : Icons.check_circle_outline),
                    ])
                  : ListView.separated(
                      itemCount: paged.items.length,
                      separatorBuilder: (_, __) => const Divider(height: 1, indent: 110),
                      itemBuilder: (context, i) {
                        final s = paged.items[i];
                        return Dismissible(
                          key: ValueKey('fav-${s.id}'),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            color: Colors.red,
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 20),
                            child: const Icon(Icons.delete_outline, color: Colors.white),
                          ),
                          onDismissed: (_) async {
                            try {
                              await ref.read(apiServiceProvider).setFavorite(s.id, 'none');
                              ref.invalidate(shopDetailProvider(s.id));
                              ref.invalidate(shopsProvider);
                              if (context.mounted) toast(context, '已移除');
                            } catch (e) {
                              if (context.mounted) toast(context, errorMessage(e));
                            }
                          },
                          child: Container(color: Colors.white, child: ShopCard(shop: s, onTap: () => context.push('/shops/${s.id}'))),
                        );
                      },
                    ),
            ),
          ),
        ),
      ]),
    );
  }
}
