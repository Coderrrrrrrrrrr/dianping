import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/points_ui.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

/// Write (or edit) a review / note for a place. Text + optional price + up to 9 photos.
class WriteReviewPage extends ConsumerStatefulWidget {
  final int shopId;
  final int? reviewId;
  final String initialContent;
  final double? initialPrice;
  final bool fromNewShop; // opened right after creating the place from the picker
  const WriteReviewPage({super.key, required this.shopId, this.reviewId, this.initialContent = '', this.initialPrice, this.fromNewShop = false});

  @override
  ConsumerState<WriteReviewPage> createState() => _WriteReviewPageState();
}

class _WriteReviewPageState extends ConsumerState<WriteReviewPage> {
  final _content = TextEditingController();
  final _price = TextEditingController();
  final _photos = <String>[];
  bool _submitting = false;
  double _uploadProgress = 0;
  Shop? _shop;

  @override
  void initState() {
    super.initState();
    // a place just created from the picker sends its points / title / badge here
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showPendingAward(context);
    });
    _content.text = widget.initialContent;
    if (widget.initialPrice != null) _price.text = widget.initialPrice!.toStringAsFixed(0);
    ref.read(apiServiceProvider).shopDetail(widget.shopId).then((s) {
      if (mounted) setState(() => _shop = s);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _content.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _pickPhotos() async {
    if (_photos.length >= 9) return;
    final picker = ImagePicker();
    final files = await picker.pickMultiImage(maxWidth: 1920, imageQuality: 85, limit: 9 - _photos.length);
    if (files.isNotEmpty) setState(() => _photos.addAll(files.map((f) => f.path)));
  }

  Future<void> _submit() async {
    final text = _content.text.trim();
    if (text.isEmpty) {
      toast(context, '写点什么吧');
      return;
    }
    final price = double.tryParse(_price.text.trim());
    setState(() => _submitting = true);
    final api = ref.read(apiServiceProvider);
    try {
      final Review review;
      PointsAward? award;
      if (widget.reviewId != null) {
        review = await api.updateReview(widget.reviewId!, content: text, pricePerPerson: price);
      } else {
        review = await api.createReview(widget.shopId, content: text, pricePerPerson: price);
        award = review.pointsAward; // set when this is the place's first review (+5)
      }
      if (_photos.isNotEmpty) {
        setState(() => _uploadProgress = 0.01);
        await api.uploadReviewPhotos(review.id, _photos);
      }
      invalidateShops(ref);
      ref.invalidate(shopDetailProvider(widget.shopId));
      ref.invalidate(shopReviewsProvider((widget.shopId, 1)));
      ref.invalidate(latestReviewsProvider);
      ref.invalidate(myReviewsProvider(1));
      if (!mounted) return;
      final earned = award != null && !award.isEmpty;
      if (earned) await refreshAchievements(ref); // while this page is alive; the award is presented where we land
      if (!mounted) return;
      if (!earned) toast(context, widget.reviewId != null ? '已保存修改' : '发布成功！');
      setPendingAward(earned ? award : null); // the place page presents it from its first frame
      if (widget.fromNewShop) {
        final router = GoRouter.of(context);
        router.pop();
        router.pushReplacement('/shops/${widget.shopId}');
      } else {
        context.pop(true);
      }
    } catch (e) {
      if (mounted) toast(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(groupsProvider).value ?? const <GroupDef>[];
    final grp = findGroup(groups, _shop?.group);
    final accent = _shop != null ? XZColors.forGroup(_shop!.group, hex: _shop!.category?.color ?? grp?.color) : XZColors.primary;
    final priceLabel = grp?.priceLabel ?? _shop?.category?.priceLabel ?? '人均';
    final priceHint = grp?.priceHint ?? '如 88';
    final reviewHint = grp?.reviewHint ?? '写下你的真实体验、亮点或避坑提醒';

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.reviewId != null ? '编辑记录' : '写点评 / 记录'),
        actions: [
          if (widget.reviewId != null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (await confirm(context, title: '删除这条记录？', message: '删除后无法恢复。', ok: '删除')) {
                  try {
                    await ref.read(apiServiceProvider).deleteReview(widget.reviewId!);
                    invalidateShops(ref);
                    ref.invalidate(shopDetailProvider(widget.shopId));
                    ref.invalidate(myReviewsProvider(1));
                    if (mounted) context.pop();
                  } catch (e) {
                    if (context.mounted) toast(context, errorMessage(e));
                  }
                }
              },
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: accent.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Icon(XZColors.iconForGroup(_shop?.group), color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(
                      child: Text(_shop?.name ?? '加载地点…', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    if (_shop?.isPrivate == true) ...[
                      const SizedBox(width: 6),
                      const Icon(Icons.lock_outline, size: 14, color: XZColors.privateInk),
                    ],
                  ]),
                  if (_shop?.category != null)
                    Text('${_shop!.category!.emoji} ${_shop!.category!.name}', style: TextStyle(fontSize: 11.5, color: accent)),
                ]),
              ),
              TextButton(
                // keep the board so the picker stays inside it (the place being written about sets it)
                onPressed: () => context.pushReplacement(_shop?.group == null ? '/poi-picker?mode=review' : '/poi-picker?mode=review&group=${_shop!.group}'),
                style: TextButton.styleFrom(foregroundColor: accent),
                child: const Text('换一处'),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          const Text('你的体验与记录', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          TextField(
            controller: _content,
            maxLines: null,
            minLines: 6,
            maxLength: 2000,
            decoration: InputDecoration(
              hintText: '$reviewHint……',
              alignLabelWithHint: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          if (_shop?.isPrivate == true)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(color: XZColors.privateSoft, borderRadius: BorderRadius.circular(10)),
              child: const Row(children: [
                Icon(Icons.lock_outline, size: 15, color: XZColors.privateInk),
                SizedBox(width: 6),
                Expanded(
                  child: Text('这是私密地点：点评正文对好友可见，请勿在正文中写出门牌号或联系方式。', style: TextStyle(fontSize: 12, color: XZColors.privateInk)),
                ),
              ]),
            ),
          const SizedBox(height: 4),
          Row(children: [
            Text('$priceLabel（选填）', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
            const SizedBox(width: 8),
            SizedBox(
              width: 125,
              child: TextField(
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(hintText: priceHint, isDense: true, prefixText: '¥ '),
              ),
            ),
            const Spacer(),
            Text('${_photos.length}/9', style: const TextStyle(color: Colors.grey, fontSize: 12)),
            TextButton.icon(onPressed: _pickPhotos, icon: const Icon(Icons.add_photo_alternate_outlined, size: 18), label: const Text('加图')),
          ]),
          if (_photos.isNotEmpty)
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
              children: [
                for (var i = 0; i < _photos.length; i++)
                  Stack(fit: StackFit.expand, children: [
                    ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.file(File(_photos[i]), fit: BoxFit.cover)),
                    Positioned(
                      right: 4,
                      top: 4,
                      child: InkWell(
                        onTap: () => setState(() => _photos.removeAt(i)),
                        child: Container(
                          decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                          child: const Icon(Icons.close, size: 16, color: Colors.white),
                        ),
                      ),
                    ),
                  ]),
              ],
            ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _submitting ? null : _submit,
            style: FilledButton.styleFrom(backgroundColor: accent),
            child: _submitting
                ? Row(mainAxisSize: MainAxisSize.min, children: [
                    const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                    const SizedBox(width: 10),
                    Text(_photos.isNotEmpty && _uploadProgress > 0 ? '上传图片中…' : '发布中…'),
                  ])
                : Text(widget.reviewId != null ? '保存' : '发布'),
          ),
        ]),
      ),
    );
  }
}
