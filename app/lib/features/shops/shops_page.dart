import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/cache.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../me/cache_page.dart';

/// Keeps the search/filter state for the places list page.
class ShopsFilter {
  final String? group;
  final int? categoryId;
  final String city;
  final String q;
  final String sort;
  const ShopsFilter({this.group, this.categoryId, this.city = '', this.q = '', this.sort = 'hot'});

  ShopsFilter copyWith({
    String? group,
    bool clearGroup = false,
    int? categoryId,
    bool clearCategory = false,
    String? city,
    String? q,
    String? sort,
  }) =>
      ShopsFilter(
        group: clearGroup ? null : (group ?? this.group),
        categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
        city: city ?? this.city,
        q: q ?? this.q,
        sort: sort ?? this.sort,
      );

  @override
  bool operator ==(Object other) =>
      other is ShopsFilter && other.group == group && other.categoryId == categoryId && other.city == city && other.q == q && other.sort == sort;

  @override
  int get hashCode => Object.hash(group, categoryId, city, q, sort);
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
  String? _loadError; // why the list is empty when a load failed (offline on a query that was never cached)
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
    final grp = extra['group'];
    _filter = ShopsFilter(
      group: (grp != null && grp.isNotEmpty) ? grp : null,
      categoryId: int.tryParse(extra['category_id'] ?? ''),
      city: extra['city'] ?? '',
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
      final result = await ref.read(apiServiceProvider).shops(
            group: f.group,
            categoryId: f.categoryId,
            city: f.city,
            q: f.q,
            sort: f.sort,
            page: page,
            pageSize: 20,
          );
      if (!mounted || gen != _reqGen) return;
      setState(() {
        _loadError = null;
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
          // nothing on screen and nothing saved for this query (e.g. offline on a first visit): say why
          _loadError = _items.isEmpty ? errorMessage(e) : null;
        });
        if (_items.isNotEmpty) toast(context, errorMessage(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final filter = _filter;
    final groups = ref.watch(groupsProvider).value ?? const <GroupDef>[];
    final activeGroup = findGroup(groups, filter.group);
    // A cached list is reloaded when a background refresh replaced its saved copy, and says so when it is on
    // screen because the network is down.
    final cacheKey = shopsCacheable(q: filter.q, city: filter.city, page: 1) ? shopsCacheKey(group: filter.group, categoryId: filter.categoryId, sort: filter.sort) : null;
    if (cacheKey != null) {
      ref.listen(cacheRevProvider(cacheKey), (prev, next) {
        if (prev != next) _reset();
      });
    }
    final subCats = activeGroup != null ? activeGroup.categories : const <Category>[];
    final accent = activeGroup != null ? XZColors.forGroup(activeGroup.key, hex: activeGroup.color) : XZColors.primary;

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _search,
          decoration: InputDecoration(
            hintText: activeGroup == null ? '搜索名称、城市、地区' : '在「${activeGroup.name}」里搜索',
            isDense: true,
            prefixIcon: const Icon(Icons.search, size: 20),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () {
                      _search.clear();
                      _setFilter(filter.copyWith(q: ''));
                    },
                  ),
          ),
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(() {}),
          onSubmitted: (v) => _setFilter(filter.copyWith(q: v.trim())),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.add_location_alt_outlined, color: accent),
            tooltip: '添加地点',
            onPressed: () {
              final q = filter.group != null ? '?mode=new&group=${filter.group}' : '?mode=new';
              context.push('/poi-picker$q');
            },
          ),
          IconButton(
            icon: Icon(Icons.map_outlined, color: accent),
            tooltip: '地图',
            onPressed: () => context.go('/map'),
          ),
        ],
      ),
      body: Column(
        children: [
          if (cacheKey != null) CacheOfflineNote(cacheKey),
          // Level 1: four boards
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    label: const Text('全部'),
                    selected: filter.group == null,
                    onSelected: (_) => _setFilter(filter.copyWith(clearGroup: true, clearCategory: true)),
                  ),
                ),
                for (final g in groups)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text('${g.emoji} ${g.name}'),
                      selected: filter.group == g.key,
                      selectedColor: XZColors.forGroup(g.key, hex: g.color).withValues(alpha: 0.16),
                      onSelected: (_) => _setFilter(filter.copyWith(group: g.key, clearCategory: true)),
                    ),
                  ),
              ],
            ),
          ),
          // Level 2: sub-categories of the active board
          if (subCats.isNotEmpty)
            SizedBox(
              height: 42,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text('全部${activeGroup!.name}'),
                      selected: filter.categoryId == null,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => _setFilter(filter.copyWith(clearCategory: true)),
                    ),
                  ),
                  for (final c in subCats)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: ChoiceChip(
                        label: Text('${c.emoji} ${c.name}'),
                        selected: filter.categoryId == c.id,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => _setFilter(filter.copyWith(categoryId: c.id)),
                      ),
                    ),
                ],
              ),
            ),
          // City filter chip (when navigating from a private city marker or city search)
          if (filter.city.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 4),
              child: Row(children: [
                InputChip(
                  avatar: const Icon(Icons.location_city, size: 15),
                  label: Text('城市：${filter.city}', style: const TextStyle(fontSize: 12)),
                  onDeleted: () => _setFilter(filter.copyWith(city: '')),
                  visualDensity: VisualDensity.compact,
                ),
              ]),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
            child: Row(children: [
              const Text('排序', style: TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(width: 6),
              for (final s in const [('hot', '热门'), ('new', '最新'), ('reviews', '记录数'), ('score', '评分')])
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
                ? (_loadError != null
                    ? ErrorView(message: _loadError!, onRetry: () => _reset())
                    : EmptyView(
                        text: filter.q.isEmpty
                            ? (activeGroup == null ? '还没有地点，点右上角「+」添加第一处' : '「${activeGroup.name}」里还没有地点，点右上角「+」添加')
                            : '没有找到「${filter.q}」相关的地点',
                        icon: XZColors.iconForGroup(filter.group),
                      ))
                : RefreshIndicator(
                    onRefresh: _reset,
                    child: ListView.separated(
                      controller: _scroll,
                      itemCount: _items.length + (_hasMore ? 1 : 0) + (_firstLoaded ? 0 : 1),
                      separatorBuilder: (_, __) => const Divider(height: 1, indent: 110),
                      itemBuilder: (context, i) {
                        if (!_firstLoaded) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
                        if (i >= _items.length) return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
                        final s = _items[i];
                        return Container(
                          color: Colors.white,
                          child: ShopCard(
                            shop: s,
                            onTap: () async {
                              await context.push('/shops/${s.id}');
                              _reset();
                            },
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
