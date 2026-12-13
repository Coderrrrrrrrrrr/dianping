import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/models.dart';
import '../core/router.dart';
import '../core/utils.dart';
import 'theme.dart';

class Avatar extends StatelessWidget {
  final String? path;
  final String name;
  final double radius;
  const Avatar({super.key, this.path, required this.name, this.radius = 18});

  @override
  Widget build(BuildContext context) {
    final url = AppConfig.mediaUrl(path);
    if (url.isNotEmpty) {
      return ClipOval(
        child: CachedNetworkImage(
          imageUrl: url,
          width: radius * 2,
          height: radius * 2,
          fit: BoxFit.cover,
          placeholder: (_, __) => CircleAvatar(radius: radius, child: Text(firstChar(name), style: TextStyle(fontSize: radius * 0.9))),
          errorWidget: (_, __, ___) => CircleAvatar(radius: radius, backgroundColor: XZColors.soft, child: Text(firstChar(name), style: TextStyle(fontSize: radius * 0.9, color: XZColors.primary))),
        ),
      );
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: XZColors.soft,
      child: Text(firstChar(name), style: TextStyle(fontSize: radius * 0.9, color: XZColors.primary, fontWeight: FontWeight.w600)),
    );
  }
}

/// Optional score badge: only renders when a score exists (AI scoring is currently deferred).
class ScoreBadge extends StatelessWidget {
  final double? score;
  final String? status;
  final double size;
  const ScoreBadge({super.key, this.score, this.status, this.size = 16});

  @override
  Widget build(BuildContext context) {
    if (score == null) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: XZColors.primary, borderRadius: BorderRadius.circular(7)),
      child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
        Icon(Icons.auto_awesome, size: size * 0.8, color: Colors.amber),
        const SizedBox(width: 2),
        Text(score!.toStringAsFixed(1), style: TextStyle(fontSize: size * 0.9, color: Colors.white, fontWeight: FontWeight.w700, height: 1.1)),
      ]),
    );
  }
}

/// Compact pill marking a private / city-fuzzed place.
class PrivacyBadge extends StatelessWidget {
  final bool fuzzed;
  final bool compact;
  const PrivacyBadge({super.key, this.fuzzed = false, this.compact = true});

  @override
  Widget build(BuildContext context) {
    final label = compact ? (fuzzed ? '仅公开到城市' : '私密') : (fuzzed ? '私密地点 · 仅公开到城市' : '私密地点 · 仅自己可见');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: XZColors.privateSoft,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: XZColors.source.withValues(alpha: 0.35)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.lock_outline, size: 11, color: XZColors.privateInk),
        const SizedBox(width: 3),
        Text(label, style: const TextStyle(fontSize: 10.5, color: XZColors.privateInk, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

/// Small pill with the user's highest title (新手 = grey, 达人 = board colour, 大神 = gold). Hidden when none.
class TitleBadge extends StatelessWidget {
  final String? title;
  final int tier;
  final String? group;
  const TitleBadge({super.key, this.title, this.tier = -1, this.group});

  @override
  Widget build(BuildContext context) {
    final t = (title ?? '').trim();
    if (t.isEmpty) return const SizedBox.shrink();
    final Color bg;
    final Color fg;
    final IconData icon;
    if (tier >= 2) {
      bg = const Color(0xFFFFB703);
      fg = const Color(0xFF5A3A00);
      icon = Icons.emoji_events_outlined;
    } else if (tier == 1) {
      bg = XZColors.forGroup(group);
      fg = Colors.white;
      icon = Icons.verified;
    } else {
      bg = Colors.grey.shade200;
      fg = Colors.grey.shade800;
      icon = Icons.rocket_launch_outlined;
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(5, 1, 5, 1),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(5)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 10, color: fg),
        const SizedBox(width: 2),
        Text(t, style: TextStyle(fontSize: 10, color: fg, fontWeight: FontWeight.w700, height: 1.25)),
      ]),
    );
  }
}

/// Colored board/category tag pill.
class CategoryPill extends StatelessWidget {
  final Category? category;
  final String? group;
  const CategoryPill({super.key, this.category, this.group});

  @override
  Widget build(BuildContext context) {
    final g = category?.group ?? group ?? 'life';
    final color = XZColors.forGroup(g, hex: category?.color);
    final label = category != null ? '${category!.emoji} ${category!.name}' : '${XZColors.emojiForGroup(g)} ${XZColors.nameForGroup(g)}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(label, style: TextStyle(fontSize: 11.5, color: color, fontWeight: FontWeight.w600)),
    );
  }
}

class DimBars extends StatelessWidget {
  final Map<String, dynamic> dims;
  const DimBars({super.key, required this.dims});

  @override
  Widget build(BuildContext context) {
    final entries = dims.entries.where((e) => e.value != null).toList();
    if (entries.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: entries.map((e) {
        final v = ((e.value as num?) ?? 0).toDouble();
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              SizedBox(width: 56, child: Text(e.key, style: const TextStyle(fontSize: 12, color: Colors.black54))),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(value: v / 5, minHeight: 6, backgroundColor: XZColors.soft, valueColor: const AlwaysStoppedAnimation(XZColors.primary)),
                ),
              ),
              SizedBox(width: 36, child: Text(v.toStringAsFixed(1), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class TagChips extends StatelessWidget {
  final List<String> tags;
  final int max;
  final Color? color;
  const TagChips({super.key, required this.tags, this.max = 6, this.color});

  @override
  Widget build(BuildContext context) {
    final shown = tags.take(max).toList();
    final base = color ?? XZColors.primary;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: shown
          .map((t) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: base.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(999)),
                child: Text(t, style: TextStyle(fontSize: 11, color: base)),
              ))
          .toList(),
    );
  }
}

/// Picks up to 2 compact non-sensitive highlight values from shop.meta for list cards.
List<String> shopMetaHighlights(Shop shop) {
  if (shop.meta.isEmpty) return const [];
  const order = ['products', 'stage', 'trade', 'ticket', 'best_time', 'must_try', 'services'];
  final out = <String>[];
  for (final k in order) {
    final v = shop.meta[k]?.trim();
    if (v != null && v.isNotEmpty) {
      out.add(v);
      if (out.length >= 2) break;
    }
  }
  return out;
}

class ShopCard extends StatelessWidget {
  final Shop shop;
  final VoidCallback? onTap;
  const ShopCard({super.key, required this.shop, this.onTap});

  @override
  Widget build(BuildContext context) {
    final thumb = AppConfig.mediaUrl(shop.coverThumb ?? shop.cover);
    final boardColor = XZColors.forGroup(shop.group, hex: shop.category?.color);
    final highlights = shopMetaHighlights(shop);
    final locLine = shop.isFuzzed
        ? '仅公开到城市 · ${shop.city.isEmpty ? '未填写' : shop.city}'
        : shop.address;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: thumb.isEmpty
                  ? Container(
                      width: 84,
                      height: 84,
                      color: boardColor.withValues(alpha: 0.12),
                      child: Icon(XZColors.iconForGroup(shop.group), color: boardColor, size: 30),
                    )
                  : CachedNetworkImage(imageUrl: thumb, width: 84, height: 84, fit: BoxFit.cover),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(shop.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    ),
                    if (shop.isPrivate) ...[
                      const SizedBox(width: 6),
                      PrivacyBadge(fuzzed: shop.isFuzzed, compact: true),
                    ],
                    if (shop.aiScore != null) ...[
                      const SizedBox(width: 6),
                      ScoreBadge(score: shop.aiScore),
                    ],
                  ]),
                  const SizedBox(height: 5),
                  Row(children: [
                    CategoryPill(category: shop.category, group: shop.group),
                    if (!shop.isFuzzed && shop.distanceM != null) ...[
                      const SizedBox(width: 8),
                      Text(fmtDistance(shop.distanceM), style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    ] else if (!shop.isFuzzed && shop.district.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Flexible(child: Text(shop.district, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.black54))),
                    ],
                    const Spacer(),
                    Text('${shop.reviewCount} 条记录', style: const TextStyle(fontSize: 12, color: Colors.black45)),
                  ]),
                  if (locLine.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(children: [
                      if (shop.isFuzzed) ...[
                        const Icon(Icons.lock_outline, size: 12, color: XZColors.privateInk),
                        const SizedBox(width: 3),
                      ],
                      Expanded(
                        child: Text(
                          locLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: shop.isFuzzed ? XZColors.privateInk : Colors.black45),
                        ),
                      ),
                    ]),
                  ],
                  if (highlights.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    TagChips(tags: highlights, max: 3, color: boardColor),
                  ] else if (shop.tags.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    TagChips(tags: shop.tags, max: 4, color: boardColor),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PhotoGrid extends StatelessWidget {
  final List<Map<String, String>> photos;
  final double maxCrossAxis;
  const PhotoGrid({super.key, required this.photos, this.maxCrossAxis = 110});

  @override
  Widget build(BuildContext context) {
    if (photos.isEmpty) return const SizedBox.shrink();
    final width = MediaQuery.sizeOf(context).width;
    final cross = width < 420 ? 3 : 4;
    return GridView.count(
      crossAxisCount: cross,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 4,
      crossAxisSpacing: 4,
      children: [
        for (final p in photos)
          GestureDetector(
            onTap: () => showPhotoViewer(context, photos, photos.indexOf(p)),
            child: CachedNetworkImage(
              imageUrl: AppConfig.mediaUrl(p['thumb']?.isEmpty == true ? p['path'] : p['thumb']),
              fit: BoxFit.cover,
              placeholder: (_, __) => Container(color: XZColors.soft),
              errorWidget: (_, __, ___) => Container(color: Colors.grey.shade200, child: const Icon(Icons.broken_image_outlined)),
            ),
          ),
      ],
    );
  }
}

void showPhotoViewer(BuildContext context, List<Map<String, String>> photos, int index) {
  final urls = photos.map((p) => AppConfig.mediaUrl(p['path'])).toList();
  final controller = PageController(initialPage: index);
  showDialog(
    context: context,
    barrierColor: Colors.black,
    builder: (_) => Dialog(
      insetPadding: EdgeInsets.zero,
      backgroundColor: Colors.transparent,
      child: Stack(
        children: [
          PageView.builder(
            controller: controller,
            itemCount: urls.length,
            itemBuilder: (_, i) => InteractiveViewer(
              maxScale: 4,
              child: Center(child: CachedNetworkImage(imageUrl: urls[i])),
            ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            right: 12,
            child: IconButton(icon: const Icon(Icons.close, color: Colors.white), onPressed: () => Navigator.of(context).pop()),
          ),
        ],
      ),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final Color? accentColor;
  const SectionTitle({super.key, required this.title, this.trailing, this.accentColor});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      child: Row(children: [
        Container(width: 4, height: 16, decoration: BoxDecoration(color: accentColor ?? XZColors.primary, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 8),
        Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const Spacer(),
        ?trailing,
      ]),
    );
  }
}

class EmptyView extends StatelessWidget {
  final String text;
  final IconData icon;
  const EmptyView({super.key, required this.text, this.icon = Icons.inbox_outlined});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 48, color: Colors.grey.shade400),
        const SizedBox(height: 10),
        Text(text, textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade600)),
      ]),
    );
  }
}

class ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const ErrorView({super.key, required this.message, this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off, size: 44, color: Colors.grey),
          const SizedBox(height: 10),
          Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54)),
          const SizedBox(height: 12),
          if (onRetry != null) OutlinedButton(onPressed: onRetry, child: const Text('重试')),
        ]),
      ),
    );
  }
}

class ReviewTile extends StatelessWidget {
  final Review review;
  final String? priceLabelOverride;
  final VoidCallback? onTapShop;
  final VoidCallback? onTapLike;
  final VoidCallback? onTapComment;
  final VoidCallback? onTapAuthor;
  const ReviewTile({super.key, required this.review, this.priceLabelOverride, this.onTapShop, this.onTapLike, this.onTapComment, this.onTapAuthor});

  @override
  Widget build(BuildContext context) {
    final r = review;
    final shopGroup = r.shop?['group'] as String?;
    final shopColor = XZColors.forGroup(shopGroup);
    final isPrivate = r.shop?['visibility'] == 'private';
    final priceLabel = priceLabelOverride ?? (r.shop?['price_label'] as String?) ?? '人均';
    final priceText = r.pricePerPerson == null
        ? null
        : (r.pricePerPerson == 0 ? '$priceLabel 免费' : '$priceLabel ${fmtPrice(r.pricePerPerson)}');

    return Container(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          GestureDetector(onTap: onTapAuthor, child: Avatar(path: r.author.avatar, name: r.author.nickname, radius: 16)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text(r.author.nickname, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                ),
                if (r.author.title.isNotEmpty) ...[const SizedBox(width: 5), TitleBadge(title: r.author.title, tier: r.author.tier, group: r.author.titleGroup)],
              ]),
              Text(fmtTimeAgo(r.createdAt), style: const TextStyle(fontSize: 11, color: Colors.black45)),
            ]),
          ),
          ScoreBadge(score: r.aiScore, status: r.aiStatus),
        ]),
        if (r.shop != null && onTapShop != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: InkWell(
              onTap: onTapShop,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(XZColors.iconForGroup(shopGroup), size: 14, color: shopColor),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    r.shop!['name'].toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: shopColor, fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                ),
                if (isPrivate) ...[
                  const SizedBox(width: 4),
                  const Icon(Icons.lock_outline, size: 12, color: XZColors.privateInk),
                ],
              ]),
            ),
          ),
        if (r.content.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: SelectableText(r.content, style: const TextStyle(fontSize: 14.5, height: 1.45))),
        if (r.photos.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: PhotoGrid(photos: r.photos)),
        if (priceText != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(priceText, style: const TextStyle(fontSize: 12, color: Colors.black54))),
        if (r.aiTags.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: TagChips(tags: r.aiTags, max: 5, color: shopColor)),
        if (r.aiFlags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              const Icon(Icons.flag_outlined, size: 14, color: Colors.orange),
              const SizedBox(width: 4),
              Text(r.aiFlags.join('、'), style: const TextStyle(fontSize: 12, color: Colors.orange)),
            ]),
          ),
        Row(children: [
          TextButton.icon(
            onPressed: onTapLike,
            icon: Icon(r.liked ? Icons.favorite : Icons.favorite_border, size: 18, color: r.liked ? Colors.red : Colors.black54),
            label: Text(r.likeCount > 0 ? '${r.likeCount}' : '赞', style: TextStyle(color: r.liked ? Colors.red : Colors.black54)),
          ),
          TextButton.icon(
            onPressed: onTapComment,
            icon: const Icon(Icons.chat_bubble_outline, size: 18, color: Colors.black54),
            label: Text(r.commentCount > 0 ? '${r.commentCount}' : '评论', style: const TextStyle(color: Colors.black54)),
          ),
          if (r.aiOverridden)
            Padding(padding: const EdgeInsets.only(left: 8), child: Text('人工改分', style: TextStyle(fontSize: 11, color: Colors.grey.shade500))),
        ]),
      ]),
    );
  }
}

void toast(BuildContext context, String message) {
  ScaffoldMessengerState? messenger;
  try {
    messenger = ScaffoldMessenger.maybeOf(context);
  } catch (_) {
    // context no longer active (e.g. right after navigation): fall back to the root messenger
  }
  messenger ??= rootMessengerKey.currentState;
  messenger?.showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating, duration: const Duration(seconds: 2)));
}

Future<bool> confirm(BuildContext context, {required String title, String? message, String ok = '确定'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
      ],
    ),
  );
  return r ?? false;
}
