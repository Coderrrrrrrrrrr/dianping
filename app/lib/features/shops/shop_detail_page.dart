import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_baidu_mapapi_base/flutter_baidu_mapapi_base.dart' show BMFCoordinate;
import 'package:flutter_baidu_mapapi_map/flutter_baidu_mapapi_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/models.dart';
import '../../core/points_ui.dart';
import 'share_shop.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../core/widgets.dart';
import '../home/home_tab.dart';
import '../map/map_nav.dart';
import '../map/marker_shim.dart';
import '../map/sized_baidu_map.dart';

class ShopDetailPage extends ConsumerStatefulWidget {
  final int shopId;
  const ShopDetailPage({super.key, required this.shopId});

  @override
  ConsumerState<ShopDetailPage> createState() => _ShopDetailPageState();
}

class _ShopDetailPageState extends ConsumerState<ShopDetailPage> {
  final List<Review> _reviews = [];
  int _page = 1;
  bool _hasMore = true;
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    _loadReviews();
    // a place just saved by its creator sends its points / title / badge here
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showPendingAward(context);
    });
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
    } catch (e) {
      if (mounted) {
        setState(() => _loadingMore = false);
        toast(context, errorMessage(e));
      }
    }
  }

  Future<void> _toggleFavorite(Shop shop, String kind, String wantLabel, String beenLabel) async {
    final current = shop.favorited;
    final next = current == kind ? 'none' : kind;
    try {
      await ref.read(apiServiceProvider).setFavorite(shop.id, next);
      ref.invalidate(shopDetailProvider(shop.id));
      ref.invalidate(favoritesProvider);
      ref.invalidate(shopsProvider);
      if (mounted) {
        toast(context, next == 'none' ? '已从清单移除' : next == 'want' ? '已加入$wantLabel ⭐' : '已标记为$beenLabel ✅');
      }
    } catch (e) {
      if (mounted) toast(context, errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final shopAsync = ref.watch(shopDetailProvider(widget.shopId));
    final similar = ref.watch(similarProvider(widget.shopId));
    final groups = ref.watch(groupsProvider).value ?? const <GroupDef>[];

    return Scaffold(
      body: shopAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Scaffold(appBar: AppBar(), body: ErrorView(message: errorMessage(e), onRetry: () => ref.invalidate(shopDetailProvider(widget.shopId)))),
        data: (shop) {
          final grp = findGroup(groups, shop.group);
          final boardColor = XZColors.forGroup(shop.group, hex: shop.category?.color ?? grp?.color);
          final wantLabel = grp?.wantLabel ?? (shop.group == 'source' ? '关注货源' : '想去');
          final beenLabel = grp?.beenLabel ?? (shop.group == 'source' ? '实地验过' : '去过');
          final priceLabel = grp?.priceLabel ?? shop.category?.priceLabel ?? '人均';
          final metaEntries = _orderedMetaEntries(shop, grp);

          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(shopDetailProvider(widget.shopId));
              ref.invalidate(similarProvider(widget.shopId));
              await _loadReviews();
            },
            child: CustomScrollView(
              slivers: [
                SliverAppBar(
                  expandedHeight: 220,
                  pinned: true,
                  title: Text(shop.name, style: const TextStyle(fontSize: 16)),
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.ios_share),
                      tooltip: '分享',
                      onPressed: () => shareShop(context, ref, shop),
                    ),
                    if (shop.canEdit)
                      IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        tooltip: '编辑地点',
                        onPressed: () async {
                          await context.push('/shops/${shop.id}/edit');
                          ref.invalidate(shopDetailProvider(widget.shopId));
                        },
                      ),
                  ],
                  flexibleSpace: FlexibleSpaceBar(background: _PhotoHeader(photos: shop.photos, name: shop.name, color: boardColor)),
                ),
                // Privacy status banner (both for fuzzed viewer and owner of a private place)
                if (shop.isPrivate)
                  SliverToBoxAdapter(
                    child: Container(
                      color: XZColors.privateSoft,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Row(children: [
                        const Icon(Icons.lock_outline, size: 17, color: XZColors.privateInk),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            shop.isFuzzed
                                ? '私密地点 · 仅公开到城市（${shop.city.isEmpty ? '未填写' : shop.city}），精确位置与联系方式已隐藏'
                                : '私密地点 · 精确坐标、地址与联系方式仅你自己和后台可见',
                            style: const TextStyle(fontSize: 12.5, color: XZColors.privateInk, height: 1.35),
                          ),
                        ),
                        if (!shop.isFuzzed && shop.canEdit)
                          TextButton(
                            onPressed: () async {
                              await context.push('/shops/${shop.id}/edit');
                              ref.invalidate(shopDetailProvider(widget.shopId));
                            },
                            style: TextButton.styleFrom(foregroundColor: XZColors.privateInk, minimumSize: const Size(0, 30), padding: const EdgeInsets.symmetric(horizontal: 8)),
                            child: const Text('管理', style: TextStyle(fontSize: 12.5)),
                          ),
                      ]),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(child: Text(shop.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
                        if (shop.aiScore != null) ...[
                          const SizedBox(width: 8),
                          ScoreBadge(score: shop.aiScore, size: 22),
                        ],
                      ]),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          CategoryPill(category: shop.category, group: shop.group),
                          if (shop.isPrivate) PrivacyBadge(fuzzed: shop.isFuzzed, compact: true),
                          if (!shop.isFuzzed && (shop.city.isNotEmpty || shop.district.isNotEmpty))
                            Text([shop.city, shop.district].where((x) => x.isNotEmpty).join(' '), style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
                          Text('${shop.reviewCount} 条记录 · ${shop.favoriteCount} 人$wantLabel', style: const TextStyle(fontSize: 12, color: Colors.black45)),
                        ],
                      ),
                      if (shop.aiDims.isNotEmpty) ...[const SizedBox(height: 12), DimBars(dims: shop.aiDims)],
                      if (shop.allTags.isNotEmpty) ...[const SizedBox(height: 10), TagChips(tags: shop.allTags, color: boardColor)],
                      const SizedBox(height: 14),
                      Row(children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _toggleFavorite(shop, 'want', wantLabel, beenLabel),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: boardColor,
                              side: BorderSide(color: boardColor),
                              backgroundColor: shop.favorited == 'want' ? boardColor.withValues(alpha: 0.10) : null,
                            ),
                            icon: Icon(shop.favorited == 'want' ? Icons.bookmark : Icons.bookmark_border, size: 18),
                            label: Text(shop.favorited == 'want' ? '已$wantLabel' : wantLabel),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _toggleFavorite(shop, 'been', wantLabel, beenLabel),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: boardColor,
                              side: BorderSide(color: boardColor),
                              backgroundColor: shop.favorited == 'been' ? boardColor.withValues(alpha: 0.10) : null,
                            ),
                            icon: Icon(shop.favorited == 'been' ? Icons.check_circle : Icons.check_circle_outline, size: 18),
                            label: Text(shop.favorited == 'been' ? '已$beenLabel' : beenLabel),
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
                        style: FilledButton.styleFrom(backgroundColor: boardColor),
                        icon: const Icon(Icons.edit_note),
                        label: Text(shop.myReviewId != null ? '再写一条记录' : '写点评 / 记录'),
                      ),
                    ]),
                  ),
                ),
                // Board-specific structured metadata card
                if (metaEntries.isNotEmpty || (shop.isFuzzed && shop.group == 'source')) ...[
                  SliverToBoxAdapter(child: Container(height: 8, color: XZColors.bg)),
                  SliverToBoxAdapter(
                    child: Container(
                      color: Colors.white,
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Text('${XZColors.emojiForGroup(shop.group)} ${grp?.name ?? XZColors.nameForGroup(shop.group)}信息',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: boardColor)),
                        ]),
                        const SizedBox(height: 10),
                        for (final item in metaEntries)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              SizedBox(
                                width: 92,
                                child: Row(children: [
                                  if (item.sensitive) ...[
                                    const Icon(Icons.lock_outline, size: 13, color: XZColors.privateInk),
                                    const SizedBox(width: 3),
                                  ],
                                  Expanded(
                                    child: Text(item.label, style: TextStyle(fontSize: 13, color: item.sensitive ? XZColors.privateInk : Colors.black54)),
                                  ),
                                ]),
                              ),
                              Expanded(
                                child: SelectableText(item.value, style: const TextStyle(fontSize: 13.5, color: XZColors.ink, height: 1.35)),
                              ),
                            ]),
                          ),
                        if (shop.isFuzzed && shop.group == 'source')
                          const Padding(
                            padding: EdgeInsets.only(top: 2),
                            child: Row(children: [
                              Icon(Icons.lock_outline, size: 13, color: Colors.black45),
                              SizedBox(width: 4),
                              Expanded(child: Text('联系人、电话与微信等敏感信息仅发布者可见', style: TextStyle(fontSize: 12, color: Colors.black45))),
                            ]),
                          ),
                      ]),
                    ),
                  ),
                ],
                SliverToBoxAdapter(child: Container(height: 8, color: XZColors.bg)),
                // Location & navigation section (strictly respects privacy fuzzing)
                SliverToBoxAdapter(
                  child: Container(
                    color: Colors.white,
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                    child: shop.isFuzzed
                        ? Row(children: [
                            const Icon(Icons.location_city_outlined, size: 19, color: XZColors.privateInk),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(
                                  shop.city.isEmpty ? '仅公开到城市' : '所在城市：${shop.city}',
                                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: XZColors.privateInk),
                                ),
                                const SizedBox(height: 2),
                                const Text('发布者设为私密，不提供精确地址、坐标与导航', style: TextStyle(fontSize: 12, color: Colors.black45)),
                              ]),
                            ),
                          ])
                        : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Icon(Icons.place_outlined, size: 18, color: boardColor),
                              const SizedBox(width: 6),
                              Expanded(child: Text(shop.address.isEmpty ? '暂无地址' : shop.address, style: const TextStyle(fontSize: 14))),
                              TextButton.icon(
                                onPressed: shop.hasCoords
                                    ? () => chooseMapNav(context, lat: shop.lat!, lng: shop.lng!, name: shop.name, address: shop.address)
                                    : null,
                                style: TextButton.styleFrom(foregroundColor: boardColor),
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
                            if (shop.hasCoords)
                              Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: SizedBox(
                                    height: 150,
                                    child: Stack(children: [
                                      Container(
                                        color: boardColor.withValues(alpha: 0.1),
                                        child: Center(
                                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                                            Icon(Icons.map_outlined, size: 32, color: boardColor),
                                            const SizedBox(height: 4),
                                            Text(shop.district.isEmpty ? '地图' : shop.district, style: TextStyle(fontSize: 12, color: boardColor)),
                                          ]),
                                        ),
                                      ),
                                      Positioned.fill(
                                        child: SizedBaiduMap(
                                          onCreated: (c) {
                                            c.addMarker(BFMarkerShim.marker(
                                              shop.lat!,
                                              shop.lng!,
                                              shop.name,
                                              group: shop.group,
                                              isPrivate: shop.isPrivate,
                                              showTitle: false,
                                              scale: 0.85,
                                            ));
                                          },
                                          mapOptions: BMFMapOptions(
                                            center: BMFCoordinate(shop.lat!, shop.lng!),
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
                SliverToBoxAdapter(child: SectionTitle(title: '点评与记录', accentColor: boardColor)),
                if (_reviews.isEmpty && !_loadingMore)
                  SliverToBoxAdapter(
                    child: Container(
                      color: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 32),
                      child: const EmptyView(text: '还没有记录，来写第一条吧', icon: Icons.rate_review_outlined),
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
                            priceLabelOverride: priceLabel,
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
                              SectionTitle(title: '同城相近地点', accentColor: boardColor),
                              SizedBox(
                                height: 150,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  itemCount: list.length,
                                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                                  itemBuilder: (context, i) => _SimilarCard(shop: list[i], wantLabel: wantLabel),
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
          );
        },
      ),
    );
  }

  List<({String label, String value, bool sensitive})> _orderedMetaEntries(Shop shop, GroupDef? grp) {
    if (shop.meta.isEmpty) return const [];
    final out = <({String label, String value, bool sensitive})>[];
    final used = <String>{};
    if (grp != null) {
      for (final f in grp.fields) {
        final v = shop.meta[f.key]?.trim();
        if (v != null && v.isNotEmpty) {
          out.add((label: f.label, value: v, sensitive: f.sensitive));
          used.add(f.key);
        }
      }
    }
    for (final e in shop.meta.entries) {
      if (!used.contains(e.key) && e.value.trim().isNotEmpty) {
        out.add((label: e.key, value: e.value.trim(), sensitive: false));
      }
    }
    return out;
  }
}

class _PhotoHeader extends StatelessWidget {
  final List<Map<String, String>> photos;
  final String name;
  final Color color;
  const _PhotoHeader({required this.photos, required this.name, required this.color});

  @override
  Widget build(BuildContext context) {
    if (photos.isEmpty) {
      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [color.withValues(alpha: 0.78), color],
          ),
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
  final String wantLabel;
  const _SimilarCard({required this.shop, required this.wantLabel});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final thumb = AppConfig.mediaUrl(shop.coverThumb ?? shop.cover);
    final color = XZColors.forGroup(shop.group, hex: shop.category?.color);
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
                  ? Container(width: 44, height: 44, color: color.withValues(alpha: 0.14), child: Icon(XZColors.iconForGroup(shop.group), color: color, size: 22))
                  : CachedNetworkImage(imageUrl: thumb, width: 44, height: 44, fit: BoxFit.cover),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(shop.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                const SizedBox(height: 3),
                if (shop.aiScore != null) ScoreBadge(score: shop.aiScore, size: 14) else if (shop.isPrivate) PrivacyBadge(fuzzed: shop.isFuzzed, compact: true),
              ]),
            ),
          ]),
          if ((shop.sharedTags ?? shop.tags).isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('相近：${(shop.sharedTags ?? shop.tags).take(3).join('、')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.black54)),
          ],
          const Spacer(),
          Row(children: [
            if (!shop.isFuzzed && shop.distanceM != null)
              Text(fmtDistance(shop.distanceM), style: const TextStyle(fontSize: 11, color: Colors.black45))
            else if (shop.city.isNotEmpty)
              Text(shop.city, style: const TextStyle(fontSize: 11, color: Colors.black45)),
            const Spacer(),
            SizedBox(
              height: 30,
              child: TextButton.icon(
                onPressed: () async {
                  try {
                    await ref.read(apiServiceProvider).setFavorite(shop.id, 'want');
                    ref.invalidate(favoritesProvider);
                    if (context.mounted) toast(context, '已加入$wantLabel ⭐');
                  } catch (e) {
                    if (context.mounted) toast(context, errorMessage(e));
                  }
                },
                icon: const Icon(Icons.bookmark_add_outlined, size: 15),
                label: Text(wantLabel, style: const TextStyle(fontSize: 12)),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}
