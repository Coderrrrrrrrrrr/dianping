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
import 'shop_source.dart';

/// Create or edit a place across all four boards with board-specific fields and privacy control.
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

  // Dynamic per-board metadata controllers & choice values
  final Map<String, TextEditingController> _metaText = {};
  final Map<String, String> _metaChoice = {};

  String _selectedGroup = 'food';
  int? _categoryId;
  String _visibility = 'public';
  bool _visibilityTouched = false;
  bool _groupInitialized = false;

  bool _saving = false;
  bool _locating = false;
  final List<String> _photos = [];
  String? _baiduUid;
  Shop? _existing;
  final List<String> _nearby = [];

  TextEditingController _metaController(String key) {
    return _metaText.putIfAbsent(key, () => TextEditingController());
  }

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

    final prefGroup = p['group'];
    if (prefGroup != null && prefGroup.isNotEmpty) {
      _selectedGroup = prefGroup;
      if (prefGroup == 'source') _visibility = 'private';
    }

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
        _selectedGroup = s.group;
        _categoryId = s.category?.id;
        _visibility = s.visibility;
        _visibilityTouched = true;
        _groupInitialized = true;
        _name.text = s.name;
        _address.text = s.address;
        _city.text = s.city;
        _district.text = s.district;
        _lat.text = (s.lat == null || s.lat == 0) ? '' : s.lat.toString();
        _lng.text = (s.lng == null || s.lng == 0) ? '' : s.lng.toString();
        _phone.text = s.phone ?? '';
        _hours.text = s.businessHours ?? '';
        for (final entry in s.meta.entries) {
          _metaController(entry.key).text = entry.value;
          _metaChoice[entry.key] = entry.value;
        }
      });
    } catch (e) {
      if (mounted) toast(context, errorMessage(e));
    }
  }

  void _ensureInitialGroupSelection(List<GroupDef> groups) {
    if (_groupInitialized || groups.isEmpty || widget.shopId != null) return;
    _groupInitialized = true;
    final grp = findGroup(groups, _selectedGroup) ?? groups.first;
    _selectedGroup = grp.key;
    if (_categoryId == null && grp.categories.isNotEmpty) {
      _categoryId = grp.categories.first.id;
    }
    if (!_visibilityTouched) {
      _visibility = grp.defaultVisibility;
    }
  }

  void _selectGroup(GroupDef grp) {
    setState(() {
      _selectedGroup = grp.key;
      final validCat = grp.categories.any((c) => c.id == _categoryId);
      if (!validCat) {
        _categoryId = grp.categories.isNotEmpty ? grp.categories.first.id : null;
      }
      if (widget.shopId == null && !_visibilityTouched) {
        _visibility = grp.defaultVisibility;
      }
    });
  }

  Map<String, String> _collectMeta(GroupDef? grp) {
    if (grp == null) return const {};
    final out = <String, String>{};
    for (final f in grp.fields) {
      final raw = f.type == 'choice' ? (_metaChoice[f.key] ?? '') : (_metaText[f.key]?.text ?? '');
      final v = raw.trim();
      if (v.isNotEmpty) out[f.key] = v;
    }
    return out;
  }

  String _nameLabel(String groupKey) {
    switch (groupKey) {
      case 'source':
        return '货源 / 产地名称';
      case 'play':
        return '地点名称';
      case 'life':
        return '店铺 / 服务名称';
      default:
        return '店铺 / 地点名称';
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _address, _city, _district, _lat, _lng, _phone, _hours]) {
      c.dispose();
    }
    for (final c in _metaText.values) {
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

  Future<void> _save(GroupDef? activeGroup) async {
    if (!_formKey.currentState!.validate()) return;
    if (_categoryId == null) {
      toast(context, '请选择二级类目');
      return;
    }
    if (_visibility == 'private' && _city.text.trim().isEmpty) {
      toast(context, '私密地点需要填写「城市」，用于对外展示城市级标记');
      return;
    }
    setState(() => _saving = true);
    final api = ref.read(apiServiceProvider);
    final meta = _collectMeta(activeGroup);
    try {
      int shopId;
      PointsAward? award;
      if (_existing != null) {
        await api.updateShop(
          _existing!.id,
          name: _name.text.trim(),
          categoryId: _categoryId!,
          address: _address.text.trim(),
          city: _city.text.trim(),
          district: _district.text.trim(),
          phone: _phone.text.trim(),
          businessHours: _hours.text.trim(),
          visibility: _visibility,
          meta: meta,
        );
        shopId = _existing!.id;
      } else {
        final (shop, existed, earned) = await api.createShop(
          name: _name.text.trim(),
          categoryId: _categoryId!,
          address: _address.text.trim(),
          city: _city.text.trim(),
          district: _district.text.trim(),
          lat: double.tryParse(_lat.text.trim()) ?? 0,
          lng: double.tryParse(_lng.text.trim()) ?? 0,
          baiduUid: _baiduUid,
          phone: _phone.text.trim(),
          businessHours: _hours.text.trim(),
          visibility: _visibility,
          meta: meta,
        );
        shopId = shop.id;
        award = earned;
        if (existed && mounted) toast(context, '这个地点已经有人添加过了，直接用现有的');
      }
      if (_photos.isNotEmpty) {
        // The photo endpoint keeps its list shape for older apps: the first-photo bonus (+5) is read back
        // from the points summary instead, so it can be shown together with the points of a new place.
        final before = (await api.myAchievements()).points;
        await api.uploadShopPhotos(shopId, _photos);
        final after = await api.myAchievements();
        final gain = after.points - before;
        if (gain > 0) {
          award = (award ?? const PointsAward()).copyWith(
            granted: (award?.granted ?? 0) + gain,
            total: after.points,
            events: [...?award?.events, {'delta': gain, 'reason': 'place_photos', 'text': '地点首次有照片'}],
          );
        }
      }
      invalidateShops(ref);
      ref.invalidate(shopDetailProvider(shopId));
      if (!mounted) return;
      // refresh the cached points while this widget is alive, park the award, navigate: the destination
      // page presents the award from its first frame (a dialog pushed here would be removed with this page)
      if (widget.shopId == null) {
        await refreshAchievements(ref);
        setPendingAward(award);
      }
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
    final groups = ref.watch(groupsProvider).value ?? const <GroupDef>[];
    _ensureInitialGroupSelection(groups);
    final activeGroup = findGroup(groups, _selectedGroup) ?? (groups.isNotEmpty ? groups.first : null);
    final accent = activeGroup != null ? XZColors.forGroup(activeGroup.key, hex: activeGroup.color) : XZColors.primary;
    final isNew = widget.shopId == null;
    final publicFields = activeGroup?.fields.where((f) => !f.sensitive).toList() ?? const <GroupField>[];
    final sensitiveFields = activeGroup?.fields.where((f) => f.sensitive).toList() ?? const <GroupField>[];

    return Scaffold(
      appBar: AppBar(title: Text(isNew ? '添加地点' : '编辑地点')),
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
                const Text('附近的地方（点一下填成名称）：', style: TextStyle(fontSize: 12, color: Colors.black45)),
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
            // Board & sub-category selector
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('板块与类目', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final g in groups)
                      ChoiceChip(
                        label: Text('${g.emoji} ${g.name}'),
                        selected: activeGroup?.key == g.key,
                        selectedColor: XZColors.forGroup(g.key, hex: g.color).withValues(alpha: 0.16),
                        labelStyle: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: activeGroup?.key == g.key ? XZColors.forGroup(g.key, hex: g.color) : XZColors.ink,
                        ),
                        onSelected: (_) => _selectGroup(g),
                      ),
                  ],
                ),
                if (activeGroup != null && activeGroup.categories.isNotEmpty) ...[
                  const Divider(height: 20),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final c in activeGroup.categories)
                        ChoiceChip(
                          label: Text('${c.emoji} ${c.name}', style: const TextStyle(fontSize: 12.5)),
                          selected: _categoryId == c.id,
                          selectedColor: accent.withValues(alpha: 0.15),
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => setState(() => _categoryId = c.id),
                        ),
                    ],
                  ),
                ],
              ]),
            ),
            const SizedBox(height: 12),
            // Visibility / privacy card
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _visibility == 'private' ? XZColors.privateSoft : Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _visibility == 'private' ? XZColors.source.withValues(alpha: 0.4) : Colors.grey.shade200),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(_visibility == 'private' ? Icons.lock_outline : Icons.public, size: 18, color: _visibility == 'private' ? XZColors.privateInk : Colors.black54),
                  const SizedBox(width: 6),
                  const Text('可见范围', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  const Spacer(),
                  if (activeGroup?.key == 'source')
                    const Text('溯源默认私密', style: TextStyle(fontSize: 11.5, color: XZColors.privateInk)),
                ]),
                const SizedBox(height: 10),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'public', label: Text('公开'), icon: Icon(Icons.public, size: 16)),
                    ButtonSegment(value: 'private', label: Text('私密（仅城市公开）'), icon: Icon(Icons.lock_outline, size: 16)),
                  ],
                  selected: {_visibility},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setState(() {
                    _visibility = s.first;
                    _visibilityTouched = true;
                  }),
                ),
                const SizedBox(height: 8),
                if (_visibility == 'private')
                  const Text(
                    '🔒 朋友只能看到所在城市与非敏感信息，地图上显示为城市级 🔒 标记；精确坐标、详细地址、区县、电话与联系人仅你自己和后台可见。\n提示：请勿在名称或非敏感说明里写入门牌号或手机号。',
                    style: TextStyle(fontSize: 12, color: XZColors.privateInk, height: 1.45),
                  )
                else
                  const Text(
                    '所有好友均可见完整地址、坐标与导航，适合分享好吃好玩的去处。',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
              ]),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _name,
              decoration: InputDecoration(labelText: _nameLabel(_selectedGroup), prefixIcon: Icon(XZColors.iconForGroup(_selectedGroup))),
              validator: (v) => (v == null || v.trim().isEmpty) ? '请填写名称' : null,
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _city,
                  decoration: InputDecoration(labelText: _visibility == 'private' ? '城市（必填，用于模糊展示）' : '城市'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: TextFormField(controller: _district, decoration: const InputDecoration(labelText: '区县'))),
            ]),
            const SizedBox(height: 12),
            TextFormField(
              controller: _address,
              decoration: InputDecoration(
                labelText: _visibility == 'private' ? '详细地址（私密时仅自己可见）' : '地址',
                prefixIcon: const Icon(Icons.place_outlined),
              ),
            ),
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
              Expanded(
                child: TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(labelText: _visibility == 'private' ? '电话（仅自己可见）' : '电话（可选）'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: TextFormField(controller: _hours, decoration: const InputDecoration(labelText: '营业时间（可选）'))),
            ]),
            // Board-specific non-sensitive fields
            if (publicFields.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${activeGroup!.emoji} ${activeGroup.name}专属信息（选填）', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: accent)),
                  const SizedBox(height: 10),
                  for (final f in publicFields) ...[
                    _buildMetaField(f, accent),
                    const SizedBox(height: 10),
                  ],
                ]),
              ),
            ],
            // Board-specific sensitive fields (e.g. source contacts)
            if (sensitiveFields.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _visibility == 'private' ? XZColors.privateSoft.withValues(alpha: 0.6) : Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _visibility == 'private' ? XZColors.source.withValues(alpha: 0.35) : Colors.grey.shade200),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.lock_outline, size: 15, color: XZColors.privateInk),
                    const SizedBox(width: 5),
                    const Text('联系方式（敏感信息 · 选填）', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: XZColors.privateInk)),
                  ]),
                  const SizedBox(height: 4),
                  Text(
                    _visibility == 'private' ? '私密模式下仅你自己和后台可见，不会对其他好友展示。' : '当前为公开模式，填写的联系方式将对好友可见。',
                    style: const TextStyle(fontSize: 11.5, color: Colors.black54),
                  ),
                  const SizedBox(height: 10),
                  for (final f in sensitiveFields) ...[
                    _buildMetaField(f, XZColors.privateInk),
                    const SizedBox(height: 10),
                  ],
                ]),
              ),
            ],
            const SizedBox(height: 16),
            Row(children: [
              const Text('地点照片', style: TextStyle(fontWeight: FontWeight.w600)),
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
              onPressed: _saving ? null : () => _save(activeGroup),
              style: FilledButton.styleFrom(backgroundColor: accent),
              child: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(isNew ? '保存地点' : '保存修改'),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildMetaField(GroupField f, Color accent) {
    if (f.type == 'choice' && f.options.isNotEmpty) {
      final current = _metaChoice[f.key];
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(f.label, style: const TextStyle(fontSize: 12.5, color: Colors.black54, fontWeight: FontWeight.w500)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final opt in f.options)
              ChoiceChip(
                label: Text(opt, style: const TextStyle(fontSize: 12.5)),
                selected: current == opt,
                selectedColor: accent.withValues(alpha: 0.16),
                visualDensity: VisualDensity.compact,
                onSelected: (sel) => setState(() {
                  if (sel) {
                    _metaChoice[f.key] = opt;
                  } else {
                    _metaChoice.remove(f.key);
                  }
                }),
              ),
          ],
        ),
      ]);
    }
    return TextFormField(
      controller: _metaController(f.key),
      decoration: InputDecoration(
        labelText: f.label,
        hintText: f.placeholder.isEmpty ? null : f.placeholder,
        isDense: true,
        prefixIcon: f.sensitive ? const Icon(Icons.lock_outline, size: 18, color: XZColors.privateInk) : null,
      ),
    );
  }
}
