import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'shop_source.dart';

/// Pick an existing place (server search) or a Baidu POI (to create it) before writing a review.
/// Baidu returns city aggregates for nationwide brand queries, so a city is always sent.
class PoiPickerPage extends ConsumerStatefulWidget {
  final String mode; // review | new
  final String? initialGroup;
  const PoiPickerPage({super.key, required this.mode, this.initialGroup});

  @override
  ConsumerState<PoiPickerPage> createState() => _PoiPickerPageState();
}

class _PoiPickerPageState extends ConsumerState<PoiPickerPage> {
  final _search = TextEditingController();
  final _city = TextEditingController();
  final _focus = FocusNode();
  bool _searching = false;
  List<Shop> _shops = [];
  List<Poi> _pois = [];
  String? _error;
  String? _queriedCity;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) _city.text = p.getString('xz_city') ?? '昆明';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _search.dispose();
    _city.dispose();
    _focus.dispose();
    super.dispose();
  }

  String _groupSuffix() => (widget.initialGroup != null && widget.initialGroup!.isNotEmpty) ? '&group=${Uri.encodeComponent(widget.initialGroup!)}' : '';

  Future<void> _searchNow() async {
    final q = _search.text.trim();
    final city = _city.text.trim();
    if (q.isEmpty) return;
    if (city.isNotEmpty) {
      final p = await SharedPreferences.getInstance();
      await p.setString('xz_city', city);
    }
    setState(() {
      _searching = true;
      _error = null;
      _queriedCity = city;
    });
    final api = ref.read(apiServiceProvider);
    const empty = Paged<Shop>(items: [], total: 0, page: 1, pageSize: 20, hasMore: false);
    final results = await Future.wait([
      api.shops(q: q, pageSize: 20).catchError((e) => empty),
      api.searchPoi(q, city: city.isEmpty ? null : city).catchError((e) => <Poi>[]),
    ]);
    if (!mounted) return;
    setState(() {
      _shops = (results[0] as Paged<Shop>).items;
      _pois = results[1] as List<Poi>;
      _searching = false;
      if (_shops.isEmpty && _pois.isEmpty) _error = '没有找到相关地点。换个关键词或城市再试，或点下方「手动录入地点信息」';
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
      appBar: AppBar(title: Text(widget.mode == 'review' ? '记录哪个地点？' : '添加 / 查找地点')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 110,
                child: TextField(
                  controller: _city,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(hintText: '城市', isDense: true, prefixIcon: Icon(Icons.location_city_outlined, size: 18)),
                  onSubmitted: (_) => _searchNow(),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _search,
                  focusNode: _focus,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: '馆子、露营地、产地或货源名',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(_search.clear)),
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _searchNow(),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.my_location, size: 18),
                  label: const Text('当前位置新建', style: TextStyle(fontSize: 13)),
                  onPressed: () => context.push('/shops/new?autolocate=1&mode=${widget.mode}${_groupSuffix()}'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.link, size: 18),
                  label: const Text('分享链接导入', style: TextStyle(fontSize: 13)),
                  onPressed: () async {
                    final p = await promptShareLink(context, ref.read(apiServiceProvider));
                    if (p != null && mounted) context.push('/shops/new?${queryFromPrefill(p, mode: widget.mode)}${_groupSuffix()}');
                  },
                ),
              ),
            ]),
          ),
          Expanded(
            child: _searching
                ? const Center(child: CircularProgressIndicator())
                : _shops.isEmpty && _pois.isEmpty
                    ? ListView(children: [
                        const SizedBox(height: 40),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 32),
                          child: EmptyView(text: '输入名称搜索：先在小众点评里找，找不到可用百度地图地点、当前位置或手动录入新建', icon: Icons.search),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('手动录入地点信息'),
                            onPressed: () => context.push('/shops/new?mode=${widget.mode}${_groupSuffix()}'),
                          ),
                        ),
                      ])
                    : ListView(
                        children: [
                          if (_shops.isNotEmpty) ...[
                            const SectionTitle(title: '已有地点', trailing: Text('直接进入')),
                            Container(
                              color: Colors.white,
                              child: Column(children: [for (final s in _shops) ShopCard(shop: s, onTap: () => _openReview(s.id))]),
                            ),
                          ],
                          if (_pois.isNotEmpty) ...[
                            SectionTitle(title: '百度地图地点${_queriedCity == null ? '' : ' · $_queriedCity'}', trailing: const Text('选中后新建地点')),
                            Container(
                              color: Colors.white,
                              child: Column(
                                children: [
                                  for (final p in _pois)
                                    ListTile(
                                      leading: const Icon(Icons.place_outlined, color: XZColors.primary),
                                      title: Text(p.name),
                                      subtitle: Text(
                                        [if (_queriedCity == null && p.city.isNotEmpty) p.city, p.district, p.address].where((x) => x.isNotEmpty).join(' '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                                      onTap: () => context.push(
                                        '/shops/new?name=${Uri.encodeComponent(p.name)}&address=${Uri.encodeComponent(p.address)}&city=${Uri.encodeComponent(p.city)}&district=${Uri.encodeComponent(p.district)}&lat=${p.lat ?? ''}&lng=${p.lng ?? ''}&uid=${Uri.encodeComponent(p.uid ?? '')}&phone=${Uri.encodeComponent(p.phone ?? '')}&mode=${widget.mode}${_groupSuffix()}',
                                      ),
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
