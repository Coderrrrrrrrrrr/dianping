import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_baidu_mapapi_base/flutter_baidu_mapapi_base.dart' show BMFCoordinate;
import 'package:flutter_baidu_mapapi_map/flutter_baidu_mapapi_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/auth.dart';
import '../../core/config.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../core/widgets.dart';
import '../home/home_tab.dart';
import '../map/marker_shim.dart';
import '../map/map_nav.dart';
import '../map/sized_baidu_map.dart';

class ShopDetailPage extends ConsumerStatefulWidget {
  final int shopId;
  const ShopDetailPage({super.key, required this.shopId});

  @override
  ConsumerState<ShopDetailPage> createState() => _ShopDetailPageState();
}

class _ShopDetailPageState extends ConsumerState<ShopDetailPage> {
  Timer? _poll;
  final List<Review> _reviews = [];
  int _page = 1;
  bool _hasMore = true;
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    _loadReviews();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _loadReviews({bool reset = true}) async {
    if (reset) {
      _page = 1;
      _hasMore = true;
    }
    setState(() => _loadingMore = true);
    try {
      final r = await ref.read(apiServiceProvider).shopReviews(widget.shopId, page: _page);
      if (!mounted) return;
      setState(() {
        if (reset) _reviews.clear();
        _reviews.addAll(r.items);
        _hasMore = r.hasMore;
        _page += 1;
        _loadingMore = false;
      });
      _schedulePollIfNeeded();
    } catch (e) {
      if (mounted) {
        setState(() => _loadingMore = false);
        toast(context, errorMessage(e));
      }
    }
  }

  /// While any review is still being scored by the AI, refresh every few seconds.
  void _schedulePollIfNeeded() {
    _poll?.cancel();
    final pending = _reviews.any((r) => r.aiStatus == 'pending');
    if (!pending) return;
    var tries = 0;
    _poll = Timer.periodic(const Duration(seconds: 3), (t) {
      tries += 1;
      if (tries > 15 || !mounted) {
        t.cancel();
        return;
      }
      _loadReviews();
      ref.invalidate(shopDetailProvider(widget.shopId));
      ref.invalidate(similarProvider(widget.shopId));
    });
  }

  Future<void> _toggleFavorite(Shop shop, String kind) async {
    final current = shop.favorited;
    final next = current == kind ? 'none' : kind;
    try {
      await ref.read(apiServiceProvider).setFavorite(shop.id, next);
      ref.invalidate(shopDetailProvider(shop.id));
      ref.invalidate(favoritesProvider);
      ref.invalidate(shopsProvider);
      if (mounted) {
        toast(context, next == 'none' ? '已从清单移除' : next == 'want' ? '已加入想去 ⭐' : '已标记为去过 ✅');
      }
    } catch (e) {
      if (mounted) toast(context, errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final shopAsync = ref.watch(shopDetailProvider(widget.shopId));
    final similar = ref.watch(similarProvider(widget.shopId));
    final me = ref.watch(authControllerProvider).user;
    return Scaffold(
      body: shopAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Scaffold(appBar: AppBar(), body: ErrorView(message: errorMessage(e), onRetry: () => ref.invalidate(shopDetailProvider(widget.shopId)))),
        data: (shop) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(shopDetailProvider(widget.shopId));
            ref.invalidate(similarProvider(widget.shopId));
            await _loadReviews();
          },
          child: CustomScrollView(
            slivers: [
              SliverAppBar(
                expandedHeight: 230,
                pinned: true,
                title: Text(shop.name, style: const TextStyle(fontSize: 16)),
                actions: [
                  if (shop.myReviewId != null || (me?.isAdmin ?? false))
                    IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      tooltip: '编辑店铺',
                      onPressed: () => context.push('/shops/${shop.id}/edit'),
                    ),
                ],
                flexibleSpace: FlexibleSpaceBar(background: _PhotoHeader(photos: shop.photos, name: shop.name)),
              ),
              SliverToBoxAdapter(
                child: Container(
                  color: Colors.white,
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(shop.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
                      ScoreBadge(score: shop.aiScore, status: shop.aiPending > 0 ? 'pending' : null, size: 22),
                    ]),
                    const SizedBox(height: 4),
                    Row(children: [
                      if (shop.category != null) Text('${shop.category!.emoji} ${shop.category!.name}', style: const TextStyle(fontSize: 13, color: Colors.black54)),
                      if (shop.district.isNotEmpty) Text('  ·  ${shop.city} ${shop.district}', style: const TextStyle(fontSize: 13, color: Colors.black54)),
                      const Spacer(),
                      Text('${shop.reviewCount} 条点评 · ${shop.favoriteCount} 人想去', style: const TextStyle(fontSize: 12, color: Colors.black45)),
                    ]),
                    if (shop.aiDims.isNotEmpty) ...[const SizedBox(height: 12), DimBars(dims: shop.aiDims)],
                    if (shop.allTags.isNotEmpty) ...[const SizedBox(height: 10), TagChips(tags: shop.allTags)],
                    const SizedBox(height: 14),
                    Row(children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _toggleFavorite(shop, 'want'),
                          icon: Icon(shop.favorited == 'want' ? Icons.bookmark : Icons.bookmark_border, size: 18),
                          label: Text(shop.favorited == 'want' ? '已在想去' : '加入想去'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _toggleFavorite(shop, 'been'),
                          icon: Icon(shop.favorited == 'been' ? Icons.check_circle : Icons.check_circle_outline, size: 18),
                          label: Text(shop.favorited == 'been' ? '已去过' : '标记去过'),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () async {
                        await context.push('/shops/${shop.id}/review');
                        _loadReviews();
                        ref.invalidate(shopDetailProvider(widget.shopId));
                      },
                      icon: const Icon(Icons.edit_note),
                      label: Text(shop.myReviewId != null ? '再写一条点评' : '写点评'),
                    ),
                  ]),
                ),
              ),
              SliverToBoxAdapter(child: Container(height: 8, color: XZColors.bg)),
              SliverToBoxAdapter(
                child: Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      const Icon(Icons.place_outlined, size: 18, color: XZColors.primary),
                      const SizedBox(width: 6),
                      Expanded(child: Text(shop.address.isEmpty ? '暂无地址' : shop.address, style: const TextStyle(fontSize: 14))),
                      TextButton.icon(
                        onPressed: shop.lat != 0 && shop.lng != 0
                            ? () => chooseMapNav(context, lat: shop.lat, lng: shop.lng, name: shop.name, address: shop.address)
                            : null,
                        icon: const Icon(Icons.near_me_outlined, size: 16),
                        label: const Text('导航'),
                      ),
                    ]),
                    if (shop.phone != null && shop.phone!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 24, top: 2),
                        child: Text('电话 ${shop.phone}', style: const TextStyle(fontSize: 13, color: Colors.black54)),
                      ),
                    if (shop.businessHours != null && shop.businessHours!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 24, top: 2),
                        child: Text('营业时间 ${shop.businessHours}', style: const TextStyle(fontSize: 13, color: Colors.black54)),
                      ),
                    if (shop.lat != 0 && shop.lng != 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(
                            height: 150,
                            // The platform view is drawn on top; if the map SDK cannot start (no key),
                            // the placeholder underneath stays visible instead of a blank box.
                            child: Stack(children: [
                              Container(
                                color: XZColors.soft,
                                child: Center(
                                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                                    const Icon(Icons.map_outlined, size: 32, color: XZColors.primary),
                                    const SizedBox(height: 4),
                                    Text(shop.district.isEmpty ? '地图' : shop.district, style: const TextStyle(fontSize: 12, color: XZColors.primaryDark)),
                                  ]),
                                ),
                              ),
                              Positioned.fill(
                                child: SizedBaiduMap(
                                  onCreated: (c) {
                                    c.addMarker(BFMarkerShim.marker(shop.lat, shop.lng, shop.name));
                                  },
                                  mapOptions: BMFMapOptions(
                                    center: BMFCoordinate(shop.lat, shop.lng),
                                    zoomLevel: 16,
                                    gesturesEnabled: false,
                                    showZoomControl: false,
                                    showMapScaleBar: false,
                                    compassEnabled: false,
                                  ),
                                ),
                              ),
                            ]),
                          ),
                        ),
                      ),
                  ]),
                ),
              ),
              SliverToBoxAdapter(child: Container(height: 8, color: XZColors.bg)),
              const SliverToBoxAdapter(child: SectionTitle(title: '点评', trailing: Text('AI 自动打分', style: TextStyle(fontSize: 11, color: Colors.grey)))),
              if (_reviews.isEmpty && !_loadingMore)
                SliverToBoxAdapter(
                  child: Container(
                    color: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: EmptyView(text: '还没有点评，来写第一条吧', icon: Icons.rate_review_outlined),
                  ),
                )
              else
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, i) {
                      final r = _reviews[i];
                      return Container(
                        color: Colors.white,
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ReviewTile(
                          review: r,
                          onTapAuthor: () => context.push('/me'),
                          onTapLike: () async {
                            try {
                              await ref.read(apiServiceProvider).toggleLike(r.id, r.liked);
                              _loadReviews();
                              if (r.liked) ref.invalidate(notificationsProvider);
                            } catch (e) {
                              if (context.mounted) toast(context, errorMessage(e));
                            }
                          },
                          onTapComment: () async {
                            await showCommentsSheet(context, ref, r.id);
                            _loadReviews();
                          },
                        ),
                      );
                    },
                    childCount: _reviews.length,
                  ),
                ),
              if (_hasMore)
                SliverToBoxAdapter(
                  child: Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(12),
                    child: Center(
                      child: _loadingMore
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : TextButton(onPressed: () => _loadReviews(reset: false), child: const Text('加载更多')),
                    ),
                  ),
                ),
              SliverToBoxAdapter(child: Container(height: 8, color: XZColors.bg)),
              similar.when(
                data: (list) => list.isEmpty
                    ? const SliverToBoxAdapter(child: SizedBox.shrink())
                    : SliverToBoxAdapter(
                        child: Container(
                          color: Colors.white,
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const SectionTitle(title: '同地区的相似店铺', trailing: Text('AI 根据口味标签推荐', style: TextStyle(fontSize: 11, color: Colors.grey))),
                            SizedBox(
                              height: 150,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                itemCount: list.length,
                                separatorBuilder: (_, __) => const SizedBox(width: 10),
                                itemBuilder: (context, i) => _SimilarCard(shop: list[i]),
                              ),
                            ),
                          ]),
                        ),
                      ),
                loading: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
                error: (e, _) => const SliverToBoxAdapter(child: SizedBox.shrink()),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhotoHeader extends StatelessWidget {
  final List<Map<String, String>> photos;
  final String name;
  const _PhotoHeader({required this.photos, required this.name});

  @override
  Widget build(BuildContext context) {
    if (photos.isEmpty) {
      return Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFF8A50), Color(0xFFE24A12)]),
        ),
        child: Center(child: Text(firstChar(name), style: const TextStyle(fontSize: 96, color: Colors.white, fontWeight: FontWeight.w800))),
      );
    }
    return PageView.builder(
      itemCount: photos.length,
      itemBuilder: (_, i) => CachedNetworkImage(
        imageUrl: AppConfig.mediaUrl(photos[i]['path']),
        fit: BoxFit.cover,
        placeholder: (_, __) => Container(color: XZColors.soft),
      ),
    );
  }
}

class _SimilarCard extends ConsumerWidget {
  final Shop shop;
  const _SimilarCard({required this.shop});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final thumb = AppConfig.mediaUrl(shop.coverThumb ?? shop.cover);
    return InkWell(
      onTap: () => context.push('/shops/${shop.id}'),
      child: Container(
        width: 200,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: XZColors.bg, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: thumb.isEmpty
                  ? Container(width: 44, height: 44, color: XZColors.soft, child: const Icon(Icons.storefront, color: XZColors.primary, size: 22))
                  : CachedNetworkImage(imageUrl: thumb, width: 44, height: 44, fit: BoxFit.cover),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(shop.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                const SizedBox(height: 3),
                ScoreBadge(score: shop.aiScore, size: 14),
              ]),
            ),
          ]),
          if ((shop.sharedTags ?? shop.tags).isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('相似：${(shop.sharedTags ?? shop.tags).take(3).join('、')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.black54)),
          ],
          const Spacer(),
          Row(children: [
            if (shop.distanceM != null) Text(fmtDistance(shop.distanceM), style: const TextStyle(fontSize: 11, color: Colors.black45)),
            const Spacer(),
            SizedBox(
              height: 30,
              child: TextButton.icon(
                onPressed: () async {
                  try {
                    await ref.read(apiServiceProvider).setFavorite(shop.id, 'want');
                    ref.invalidate(favoritesProvider);
                    if (context.mounted) toast(context, '已加入想去 ⭐');
                  } catch (e) {
                    if (context.mounted) toast(context, errorMessage(e));
                  }
                },
                icon: const Icon(Icons.bookmark_add_outlined, size: 15),
                label: const Text('想去', style: TextStyle(fontSize: 12)),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}
