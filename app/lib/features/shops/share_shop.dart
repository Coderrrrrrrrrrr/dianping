import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/widgets.dart';

/// Shares a place through the system share sheet, then reports it (the creator's 被分享 points). A private
/// place of somebody else is only known by its city here, so that is all the message carries.
Future<void> shareShop(BuildContext context, WidgetRef ref, Shop shop) async {
  final cat = shop.category;
  final full = !shop.isFuzzed; // own places and public places: the address is already visible to this user
  final lines = [
    '「${shop.name}」',
    if (cat != null) '${cat.emoji} ${cat.name}',
    if (full)
      [shop.city, shop.district, shop.address].where((x) => x.trim().isNotEmpty).join(' ')
    else if (shop.city.isNotEmpty)
      '${shop.city}（私密地点，仅显示城市）',
    if (full && (shop.phone ?? '').trim().isNotEmpty) '电话 ${(shop.phone ?? '').trim()}',
    '—— 来自小众点评',
  ];
  try {
    final result = await SharePlus.instance.share(ShareParams(text: lines.join('\n'), title: shop.name));
    if (result.status == ShareResultStatus.success) {
      try {
        await ref.read(apiServiceProvider).shareShop(shop.id);
      } catch (_) {
        // the share itself worked; only the points report failed
      }
    }
  } catch (e) {
    if (context.mounted) toast(context, '分享失败：$e');
  }
}
