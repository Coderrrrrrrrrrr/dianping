import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

  @override
  bool operator ==(Object other) => other is ShopsFilter && other.categoryId == categoryId && other.q == q && other.sort == sort;

  @override
  int get hashCode => Object.hash(categoryId, q, sort);
}

class ShopsPage extends ConsumerStatefulWidget {
  const ShopsPage({super.key});

  @override
  ConsumerState<ShopsPage> createState() => _ShopsPageState();
}

class _ShopsPageState extends ConsumerState<ShopsPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final List<Shop> _items = [];
  ShopsFilter _filter = const ShopsFilter();
  int _page = 1;
  int _reqGen = 0;
  bool _hasMore = true;
  bool _loadingMore = false;
  bool _firstLoaded = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300 && _hasMore && !_loadingMore) _loadMore(_reqGen);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final extra = GoRouterState.of(context).uri.queryParameters;
    _filter = ShopsFilter(
      categoryId: int.tryParse(extra['category_id'] ?? ''),
      q: extra['q'] ?? '',
      sort: extra['sort'] ?? 'hot',
    );
    _search.text = _filter.q;
    Future.microtask(_reset);
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _setFilter(ShopsFilter next) {
    if (next == _filter) return;
    setState(() => _filter = next);
    _reset();
  }

  Future<void> _reset() async {
    final gen = ++_reqGen;
    setState(() {
      _items.clear();
      _page = 1;
      _hasMore = true;
      _firstLoaded = false;
    });
    await _loadMore(gen);
  }

  Future<void> _loadMore(int gen) async {
    final f = _filter;
    if (_items.isEmpty && f.q.trim().length == 1) return; // avoid searching on a single char
    final page = _page;
    setState(() => _loadingMore = true);
    try {
      final result = await ref.read(apiServiceProvider).shops(categoryId: f.categoryId, q: f.q, sort: f.sort, page: page, pageSize: 20);
      if (!mounted || gen != _reqGen) return;
      setState(() {
        if (page == 1) {
          _items
            ..clear()
            ..addAll(result.items);
        } else {
          final seen = _items.map((e) => e.id).toSet();
          _items.addAll(result.items.where((e) => !seen.contains(e.id)));
        }
        _hasMore = result.hasMore;
        _page = page + 1;
        _loadingMore = false;
        _firstLoaded = true;
      });
    } catch (e) {
      if (mounted && gen == _reqGen) {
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
    final filter = _filter;
    final cats = ref.watch(categoriesProvider).value ?? const <Category>[];
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _search,
          decoration: const InputDecoration(hintText: '搜索店铺、地址、地区', isDense: true, prefixIcon: Icon(Icons.search, size: 20)),
          textInputAction: TextInputAction.search,
          onSubmitted: (v) => _setFilter(filter.copyWith(q: v.trim())),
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
                  child: ChoiceChip(label: const Text('全部'), selected: filter.categoryId == null, onSelected: (_) => _setFilter(filter.copyWith(clearCategory: true))),
                ),
                for (final c in cats)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text('${c.emoji} ${c.name}'),
                      selected: filter.categoryId == c.id,
                      onSelected: (_) => _setFilter(filter.copyWith(categoryId: c.id)),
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
                    onSelected: (_) => _setFilter(filter.copyWith(sort: s.$1)),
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
