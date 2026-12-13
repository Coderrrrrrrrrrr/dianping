import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

final favKindProvider = StateProvider<String>((ref) => 'want');
final favGroupProvider = StateProvider<String?>((ref) => null);

class FavoritesTab extends ConsumerWidget {
  const FavoritesTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = ref.watch(favKindProvider);
    final group = ref.watch(favGroupProvider);
    final groups = ref.watch(groupsProvider).value ?? const <GroupDef>[];
    final activeGroup = findGroup(groups, group);
    final favs = ref.watch(favoritesProvider((kind, group)));

    final wantText = activeGroup != null ? activeGroup.wantLabel : '想去 / 关注';
    final beenText = activeGroup != null ? activeGroup.beenLabel : '去过 / 验过';

    return Scaffold(
      appBar: AppBar(
        title: const Text('我的清单'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_location_alt_outlined),
            tooltip: '添加地点',
            onPressed: () => context.push(group == null ? '/poi-picker?mode=new' : '/poi-picker?mode=new&group=$group'),
          ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'want', label: Text(wantText), icon: const Icon(Icons.bookmark_border)),
              ButtonSegment(value: 'been', label: Text(beenText), icon: const Icon(Icons.check_circle_outline)),
            ],
            selected: {kind},
            onSelectionChanged: (s) => ref.read(favKindProvider.notifier).state = s.first,
            showSelectedIcon: false,
          ),
        ),
        SizedBox(
          height: 42,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  label: const Text('全部'),
                  selected: group == null,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => ref.read(favGroupProvider.notifier).state = null,
                ),
              ),
              for (final g in groups)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    label: Text('${g.emoji} ${g.name}'),
                    selected: group == g.key,
                    selectedColor: XZColors.forGroup(g.key, hex: g.color).withValues(alpha: 0.16),
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => ref.read(favGroupProvider.notifier).state = g.key,
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(favoritesProvider((kind, group)));
              await Future.delayed(const Duration(milliseconds: 500));
            },
            child: favs.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorView(message: errorMessage(e), onRetry: () => ref.invalidate(favoritesProvider((kind, group)))),
              data: (paged) => paged.items.isEmpty
                  ? ListView(children: [
                      const SizedBox(height: 60),
                      EmptyView(
                        text: kind == 'want' ? '还没有加入「$wantText」的地点' : '还没有标记「$beenText」的地点',
                        icon: kind == 'want' ? Icons.bookmark_border : Icons.check_circle_outline,
                      ),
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
