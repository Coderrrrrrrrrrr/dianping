import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/router.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../core/widgets.dart';

/// Write (or edit) a review for a shop. Text + optional price + up to 9 photos; the AI score arrives a few seconds later.
class WriteReviewPage extends ConsumerStatefulWidget {
  final int shopId;
  final int? reviewId;
  final String initialContent;
  final double? initialPrice;
  final bool fromNewShop; // opened right after creating the shop from the picker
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
  String? _shopName;

  @override
  void initState() {
    super.initState();
    _content.text = widget.initialContent;
    if (widget.initialPrice != null) _price.text = widget.initialPrice!.toStringAsFixed(0);
    ref.read(apiServiceProvider).shopDetail(widget.shopId).then((s) {
      if (mounted) setState(() => _shopName = s.name);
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
      if (widget.reviewId != null) {
        review = await api.updateReview(widget.reviewId!, content: text, pricePerPerson: price);
      } else {
        review = await api.createReview(widget.shopId, content: text, pricePerPerson: price);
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
      toast(context, '发布成功！AI 正在打分，几秒后刷新可见');
      if (widget.fromNewShop) {
        // stack is [..., picker, this page]: drop the picker too and land on the new shop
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
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.reviewId != null ? '编辑点评' : '写点评'),
        actions: [
          if (widget.reviewId != null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (await confirm(context, title: '删除这条点评？', message: '删除后无法恢复。', ok: '删除')) {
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
            decoration: BoxDecoration(color: XZColors.soft, borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              const Icon(Icons.storefront, color: XZColors.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(_shopName ?? '加载店铺…', style: const TextStyle(fontWeight: FontWeight.w600))),
              TextButton(onPressed: () => context.pushReplacement('/poi-picker?mode=review'), child: const Text('换一家')),
            ]),
          ),
          const SizedBox(height: 14),
          const Text('你的体验', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          TextField(
            controller: _content,
            maxLines: null,
            minLines: 6,
            maxLength: 2000,
            decoration: InputDecoration(
              hintText: '吃了什么、环境如何、服务怎么样、值不值……\n不用打分，AI 会根据你的描述按口味/环境/服务/性价比打分。',
              alignLabelWithHint: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 6),
          Row(children: [
            const Text('人均（选填）', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(width: 10),
            SizedBox(
              width: 110,
              child: TextField(
                controller: _price,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(hintText: '如 88', isDense: true, prefixText: '¥ '),
              ),
            ),
            const Spacer(),
            Text('${_photos.length}/9', style: const TextStyle(color: Colors.grey, fontSize: 12)),
            TextButton.icon(onPressed: _pickPhotos, icon: const Icon(Icons.add_photo_alternate_outlined, size: 18), label: const Text('添加图片')),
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
            child: _submitting
                ? Row(mainAxisSize: MainAxisSize.min, children: [
                    const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                    const SizedBox(width: 10),
                    Text(_photos.isNotEmpty && _uploadProgress > 0 ? '上传图片中…' : '发布中…'),
                  ])
                : Text(widget.reviewId != null ? '保存' : '发布点评'),
          ),
          const SizedBox(height: 10),
          const Text('提示：发布后 AI 会在几秒内给出分数；如果分数不合理，管理员可以在后台调整评分规则并重新打分。', style: TextStyle(fontSize: 12, color: Colors.black45)),
        ]),
      ),
    );
  }
}
