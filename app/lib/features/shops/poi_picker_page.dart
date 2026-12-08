import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

/// Pick an existing shop (server search) or a Baidu POI (to create it) before writing a review.
class PoiPickerPage extends ConsumerStatefulWidget {
  final String mode; // review | new
  const PoiPickerPage({super.key, required this.mode});

  @override
  ConsumerState<PoiPickerPage> createState() => _PoiPickerPageState();
}

class _PoiPickerPageState extends ConsumerState<PoiPickerPage> {
  final _search = TextEditingController();
  final _focus = FocusNode();
  bool _searching = false;
  List<Shop> _shops = [];
  List<Poi> _pois = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _searchNow() async {
    final q = _search.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    final api = ref.read(apiServiceProvider);
    final results = await Future.wait([
      api.shops(q: q, pageSize: 20).catchError((e) => Paged<Shop>(items: [], total: 0, page: 1, pageSize: 20, hasMore: false)),
      api.searchPoi(q).catchError((e) => <Poi>[]),
    ]);
    if (!mounted) return;
    setState(() {
      _shops = (results[0] as Paged<Shop>).items;
      _pois = results[1] as List<Poi>;
      _searching = false;
      if (_shops.isEmpty && _pois.isEmpty) _error = '没有找到相关地点。若百度地图也没结果，可以点下方「手动录入」';
    });
  }

  void _openReview(int shopId) {
    if (widget.mode == 'review') {
      context.pushReplacement('/shops/$shopId/review');
    } else {
      context.pushReplacement('/shops/$shopId');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.mode == 'review' ? '点评哪家店？' : '查找店铺')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: TextField(
              controller: _search,
              focusNode: _focus,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: '输入店名，例如「老王牛肉面」',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(_search.clear)),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _searchNow(),
            ),
          ),
          Expanded(
            child: _searching
                ? const Center(child: CircularProgressIndicator())
                : _shops.isEmpty && _pois.isEmpty
                    ? ListView(children: [
                        const SizedBox(height: 40),
                        const EmptyView(text: '输入店名搜索：先在小众点评里找，找不到再用百度地图的地点新建', icon: Icons.search),
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('手动录入店铺信息'),
                            onPressed: () => context.push('/shops/new'),
                          ),
                        ),
                      ])
                    : ListView(
                        children: [
                          if (_shops.isNotEmpty) ...[
                            const SectionTitle(title: '已有店铺', trailing: Text('直接点评')),
                            Container(
                              color: Colors.white,
                              child: Column(
                                children: [
                                  for (final s in _shops)
                                    ShopCard(shop: s, onTap: () => _openReview(s.id)),
                                ],
                              ),
                            ),
                          ],
                          if (_pois.isNotEmpty) ...[
                            const SectionTitle(title: '百度地图地点', trailing: Text('选中后新建店铺')),
                            Container(
                              color: Colors.white,
                              child: Column(
                                children: [
                                  for (final p in _pois)
                                    ListTile(
                                      leading: const Icon(Icons.place_outlined, color: XZColors.primary),
                                      title: Text(p.name),
                                      subtitle: Text([p.city, p.district, p.address].where((x) => x.isNotEmpty).join(' '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                                      trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                                      onTap: () => context.push('/shops/new?name=${Uri.encodeComponent(p.name)}&address=${Uri.encodeComponent(p.address)}&city=${Uri.encodeComponent(p.city)}&district=${Uri.encodeComponent(p.district)}&lat=${p.lat ?? ''}&lng=${p.lng ?? ''}&uid=${Uri.encodeComponent(p.uid ?? '')}&phone=${Uri.encodeComponent(p.phone ?? '')}&mode=${widget.mode}'),
                                    ),
                                ],
                              ),
                            ),
                          ],
                          if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: const TextStyle(color: Colors.black54))),
                        ],
                      ),
          ),
        ],
      ),
    );
  }
}
