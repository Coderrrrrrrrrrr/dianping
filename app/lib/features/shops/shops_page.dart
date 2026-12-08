import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

/// Keeps the search/filter state for the shops list page.
class ShopsFilter {
  final int? categoryId;
  final String q;
  final String sort;
  const ShopsFilter({this.categoryId, this.q = '', this.sort = 'hot'});
  ShopsFilter copyWith({int? categoryId, bool clearCategory = false, String? q, String? sort}) =>
      ShopsFilter(categoryId: clearCategory ? null : (categoryId ?? this.categoryId), q: q ?? this.q, sort: sort ?? this.sort);
}

final shopsFilterProvider = StateProvider.autoDispose<ShopsFilter>((ref) {
  final q = ref.watch(_initialQueryProvider);
  return ShopsFilter(categoryId: q['category_id'], q: q['q'] ?? '', sort: q['sort'] ?? 'hot');
});

final _initialQueryProvider = StateProvider<Map<String, dynamic>>((ref) => const {});

class ShopsPage extends ConsumerStatefulWidget {
  const ShopsPage({super.key});

  @override
  ConsumerState<ShopsPage> createState() => _ShopsPageState();
}

class _ShopsPageState extends ConsumerState<ShopsPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final List<Shop> _items = [];
  int _page = 1;
  bool _hasMore = true;
  bool _loadingMore = false;
  bool _firstLoaded = false;

  @override
  void initState() {
    super.initState();
    final extra = GoRouterState.of(context).uri.queryParameters;
    Future.microtask(() {
      ref.read(_initialQueryProvider.notifier).state = {
        'category_id': int.tryParse(extra['category_id'] ?? ''),
        'q': extra['q'],
        'sort': extra['sort'],
      };
      _search.text = extra['q'] ?? '';
    });
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300 && _hasMore && !_loadingMore) _loadMore();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reset() async {
    _items.clear();
    _page = 1;
    _hasMore = true;
    _firstLoaded = false;
    await _loadMore();
  }

  Future<void> _loadMore() async {
    final f = ref.read(shopsFilterProvider);
    if (_items.isEmpty && f.q.trim().length == 1) return; // avoid searching on a single char
    setState(() => _loadingMore = true);
    try {
      final result = await ref.read(apiServiceProvider).shops(categoryId: f.categoryId, q: f.q, sort: f.sort, page: _page, pageSize: 20);
      if (!mounted) return;
      setState(() {
        _items.addAll(result.items);
        _hasMore = result.hasMore;
        _page += 1;
        _loadingMore = false;
        _firstLoaded = true;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingMore = false;
          _firstLoaded = true;
        });
        toast(context, errorMessage(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(shopsFilterProvider);
    final cats = ref.watch(categoriesProvider).value ?? const <Category>[];
    ref.listen<ShopsFilter>(shopsFilterProvider, (prev, next) {
      if (prev != next) _reset();
    });
    if (!_firstLoaded && !_loadingMore) {
      Future.microtask(_reset);
    }
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _search,
          decoration: const InputDecoration(hintText: '搜索店铺、地址、地区', isDense: true, prefixIcon: Icon(Icons.search, size: 20)),
          textInputAction: TextInputAction.search,
          onSubmitted: (v) => ref.read(shopsFilterProvider.notifier).state = filter.copyWith(q: v.trim()),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.my_location, color: XZColors.primary),
            tooltip: '地图',
            onPressed: () => context.push('/map'),
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(label: const Text('全部'), selected: filter.categoryId == null, onSelected: (_) => ref.read(shopsFilterProvider.notifier).state = filter.copyWith(clearCategory: true)),
                ),
                for (final c in cats)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text('${c.emoji} ${c.name}'),
                      selected: filter.categoryId == c.id,
                      onSelected: (_) => ref.read(shopsFilterProvider.notifier).state = filter.copyWith(categoryId: c.id),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Row(children: [
              const Text('排序', style: TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(width: 6),
              for (final s in const [('hot', '热门'), ('score', '评分'), ('new', '最新'), ('reviews', '点评数')])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(s.$2),
                    selected: filter.sort == s.$1,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => ref.read(shopsFilterProvider.notifier).state = filter.copyWith(sort: s.$1),
                  ),
                ),
            ]),
          ),
          Expanded(
            child: _firstLoaded && _items.isEmpty
                ? EmptyView(text: filter.q.isEmpty ? '还没有店铺，点右上角「写点评」添加第一家' : '没有找到「${filter.q}」相关的店铺', icon: Icons.storefront)
                : ListView.separated(
                    controller: _scroll,
                    itemCount: _items.length + (_hasMore ? 1 : 0) + (_firstLoaded ? 0 : 1),
                    separatorBuilder: (_, __) => const Divider(height: 1, indent: 110),
                    itemBuilder: (context, i) {
                      if (!_firstLoaded) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
                      if (i >= _items.length) return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
                      final s = _items[i];
                      return Container(
                        color: Colors.white,
                        child: ShopCard(shop: s, onTap: () async {
                          await context.push('/shops/${s.id}');
                          _reset();
                        }),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
