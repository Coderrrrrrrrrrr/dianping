import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/widgets.dart';
import 'shop_source.dart';

/// Create or edit a shop. [prefill] carries Baidu POI fields when coming from the picker.
class ShopEditPage extends ConsumerStatefulWidget {
  final int? shopId;
  final Map<String, String> prefill;
  const ShopEditPage({super.key, required this.shopId, this.prefill = const {}});

  @override
  ConsumerState<ShopEditPage> createState() => _ShopEditPageState();
}

class _ShopEditPageState extends ConsumerState<ShopEditPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _address;
  late final TextEditingController _city;
  late final TextEditingController _district;
  late final TextEditingController _lat;
  late final TextEditingController _lng;
  late final TextEditingController _phone;
  late final TextEditingController _hours;
  int? _categoryId;
  bool _saving = false;
  bool _locating = false;
  final List<String> _photos = [];
  String? _baiduUid;
  Shop? _existing;
  final List<String> _nearby = [];

  /// Fills the form from a location fix or a resolved share link (empty values never overwrite what the user typed).
  void _applyPrefill(Map<String, String> p, {List<String> nearby = const []}) {
    setState(() {
      if ((p['name'] ?? '').isNotEmpty) _name.text = p['name']!;
      if ((p['address'] ?? '').isNotEmpty) _address.text = p['address']!;
      if ((p['city'] ?? '').isNotEmpty) _city.text = p['city']!;
      if ((p['district'] ?? '').isNotEmpty) _district.text = p['district']!;
      if ((p['lat'] ?? '').isNotEmpty) _lat.text = p['lat']!;
      if ((p['lng'] ?? '').isNotEmpty) _lng.text = p['lng']!;
      if ((p['phone'] ?? '').isNotEmpty) _phone.text = p['phone']!;
      if ((p['uid'] ?? '').isNotEmpty) _baiduUid = p['uid'];
      _nearby
        ..clear()
        ..addAll(nearby);
    });
  }

  @override
  void initState() {
    super.initState();
    final p = widget.prefill;
    _name = TextEditingController(text: p['name'] ?? '');
    _address = TextEditingController(text: p['address'] ?? '');
    _city = TextEditingController(text: p['city'] ?? '');
    _district = TextEditingController(text: p['district'] ?? '');
    _lat = TextEditingController(text: p['lat'] ?? '');
    _lng = TextEditingController(text: p['lng'] ?? '');
    _phone = TextEditingController(text: p['phone'] ?? '');
    _hours = TextEditingController();
    _baiduUid = (p['uid'] ?? '').isEmpty ? null : p['uid'];
    if (widget.shopId != null) {
      _loadExisting();
    } else if (p['autolocate'] == '1') {
      _locating = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        try {
          final r = await useCurrentLocation(ref.read(apiServiceProvider));
          if (mounted) {
            _applyPrefill(r.prefill, nearby: r.nearby);
            toast(context, '已获取当前位置');
          }
        } catch (e) {
          if (mounted) toast(context, errorMessage(e));
        } finally {
          if (mounted) setState(() => _locating = false);
        }
      });
    }
  }

  Future<void> _loadExisting() async {
    try {
      final s = await ref.read(apiServiceProvider).shopDetail(widget.shopId!);
      if (!mounted) return;
      setState(() {
        _existing = s;
        _categoryId = s.category?.id;
        _name.text = s.name;
        _address.text = s.address;
        _city.text = s.city;
        _district.text = s.district;
        _lat.text = s.lat == 0 ? '' : s.lat.toString();
        _lng.text = s.lng == 0 ? '' : s.lng.toString();
        _phone.text = s.phone ?? '';
        _hours.text = s.businessHours ?? '';
      });
    } catch (e) {
      if (mounted) toast(context, errorMessage(e));
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _address, _city, _district, _lat, _lng, _phone, _hours]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPhotos() async {
    if (_photos.length >= 9) return;
    final picker = ImagePicker();
    final files = await picker.pickMultiImage(maxWidth: 1920, imageQuality: 85, limit: 9 - _photos.length);
    if (files.isNotEmpty) setState(() => _photos.addAll(files.map((f) => f.path)));
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_categoryId == null) {
      toast(context, '请选择品类');
      return;
    }
    setState(() => _saving = true);
    final api = ref.read(apiServiceProvider);
    try {
      int shopId;
      if (_existing != null) {
        await api.updateShop(
          _existing!.id,
          name: _name.text.trim(),
          categoryId: _categoryId!,
          address: _address.text.trim(),
          phone: _phone.text.trim(),
          businessHours: _hours.text.trim(),
        );
        shopId = _existing!.id;
      } else {
        final (shop, existed) = await api.createShop(
          name: _name.text.trim(),
          categoryId: _categoryId!,
          address: _address.text.trim(),
          city: _city.text.trim(),
          district: _district.text.trim(),
          lat: double.tryParse(_lat.text.trim()) ?? 0,
          lng: double.tryParse(_lng.text.trim()) ?? 0,
          baiduUid: _baiduUid,
          phone: _phone.text.trim(),
        );
        shopId = shop.id;
        if (existed && mounted) toast(context, '这家店已经有人添加过了，直接用现有的');
      }
      if (_photos.isNotEmpty) {
        await api.uploadShopPhotos(shopId, _photos);
      }
      invalidateShops(ref);
      ref.invalidate(shopDetailProvider(shopId));
      if (!mounted) return;
      final mode = widget.prefill['mode'];
      if (widget.shopId == null && mode == 'review') {
        context.pushReplacement('/shops/$shopId/review?from=new');
      } else {
        context.pushReplacement('/shops/$shopId');
      }
    } catch (e) {
      if (mounted) toast(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cats = ref.watch(categoriesProvider).value ?? const <Category>[];
    final isNew = widget.shopId == null;
    return Scaffold(
      appBar: AppBar(title: Text(isNew ? '添加店铺' : '编辑店铺')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (isNew) ...[
              ShopSourceButtons(
                locating: _locating,
                onLocated: (p, nearby) async => _applyPrefill(p, nearby: nearby),
                onLink: (p) async => _applyPrefill(p),
              ),
              if (_nearby.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('附近的地方（点一下填成店名）：', style: TextStyle(fontSize: 12, color: Colors.black45)),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final n in _nearby)
                      ActionChip(
                        label: Text(n, style: const TextStyle(fontSize: 12)),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(() => _name.text = n),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
            ],
            TextFormField(controller: _name, decoration: const InputDecoration(labelText: '店铺名称', prefixIcon: Icon(Icons.storefront_outlined)), validator: (v) => (v == null || v.trim().isEmpty) ? '请填写店名' : null),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              key: ValueKey('cat-$_categoryId'),
              initialValue: _categoryId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '品类（决定 AI 评分维度）', prefixIcon: Icon(Icons.category_outlined)),
              items: [
                for (final c in cats)
                  DropdownMenuItem(
                    value: c.id,
                    child: Text('${c.emoji}  ${c.name}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                  ),
              ],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
            if (_categoryId != null)
              Padding(
                padding: const EdgeInsets.only(left: 4, top: 4),
                child: Builder(
                  builder: (_) {
                    final c = cats.where((x) => x.id == _categoryId).firstOrNull;
                    return Text('AI 评分维度：${c?.dims.join('、') ?? ''}', style: const TextStyle(fontSize: 12, color: Colors.black45));
                  },
                ),
              ),
            const SizedBox(height: 12),
            TextFormField(controller: _address, decoration: const InputDecoration(labelText: '地址', prefixIcon: Icon(Icons.place_outlined))),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextFormField(controller: _city, decoration: const InputDecoration(labelText: '城市'))),
              const SizedBox(width: 10),
              Expanded(child: TextFormField(controller: _district, decoration: const InputDecoration(labelText: '区县'))),
            ]),
            if (isNew) ...[
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: TextFormField(controller: _lat, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '纬度（可空）'))),
                const SizedBox(width: 10),
                Expanded(child: TextFormField(controller: _lng, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '经度（可空）'))),
              ]),
            ],
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextFormField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: '电话（可选）'))),
              const SizedBox(width: 10),
              Expanded(child: TextFormField(controller: _hours, decoration: const InputDecoration(labelText: '营业时间（可选）'))),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              const Text('店铺照片', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(width: 8),
              Text('${_photos.length}/9', style: const TextStyle(color: Colors.grey, fontSize: 12)),
              const Spacer(),
              TextButton.icon(onPressed: _pickPhotos, icon: const Icon(Icons.add_photo_alternate_outlined, size: 18), label: const Text('添加')),
            ]),
            if (_photos.isNotEmpty)
              SizedBox(
                height: 84,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _photos.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (_, i) => Stack(children: [
                    ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.file(File(_photos[i]), width: 84, height: 84, fit: BoxFit.cover)),
                    Positioned(
                      right: 0,
                      top: 0,
                      child: InkWell(
                        onTap: () => setState(() => _photos.removeAt(i)),
                        child: Container(
                          decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                          child: const Icon(Icons.close, size: 16, color: Colors.white),
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(isNew ? '添加店铺' : '保存修改'),
            ),
          ],
        ),
      ),
    );
  }
}
