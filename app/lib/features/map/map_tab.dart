import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_baidu_mapapi_base/flutter_baidu_mapapi_base.dart' show BMFCoordinate;
import 'package:flutter_baidu_mapapi_map/flutter_baidu_mapapi_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'marker_shim.dart';
import 'sized_baidu_map.dart';

/// Baidu map with board filtering and privacy-safe city-level 🔒 markers for others' private places.
class MapTab extends ConsumerStatefulWidget {
  const MapTab({super.key});

  @override
  ConsumerState<MapTab> createState() => _MapTabState();
}

class _MapTabState extends ConsumerState<MapTab> {
  BMFMapController? _controller;
  bool _mapReady = false;
  String? _selectedGroup; // null = all boards
  MapMarker? _selected;
  final Map<String, BMFMarker> _markers = {};
  List<MapMarker> _latestMarkers = const [];

  static final BMFCoordinate _defaultCenter = BMFCoordinate(34.0, 108.9); // roughly the middle of China
  late final BMFMapOptions _options = BMFMapOptions(
    center: _defaultCenter,
    zoomLevel: 5,
    minZoomLevel: 4,
    maxZoomLevel: 19,
    showZoomControl: false,
    showMapScaleBar: true,
    compassEnabled: true,
    rotateEnabled: false,
    overlooking: 0,
  );

  void _onMapCreated(BMFMapController controller) {
    _controller = controller;
    _mapReady = false;
    _markers.clear();
    controller.setMapDidLoadCallback(callback: () {
      _mapReady = true;
      final markers = ref.read(mapMarkersProvider(_selectedGroup)).value;
      if (markers != null) _applyMarkers(markers);
    });
    controller.setMapClickedMarkerCallback(callback: (BMFMarker marker) {
      final all = _latestMarkers;
      if (all.isEmpty) return;
      final ident = marker.identifier ?? '';
      MapMarker? m;
      if (ident.isNotEmpty) {
        m = all.where((x) => x.markerKey == ident).firstOrNull;
      }
      // some native map modes do not echo the identifier: fall back to title, then nearest position
      m ??= all.where((x) => x.name == marker.title || '${x.city} · ${x.count}私密' == marker.title).firstOrNull;
      if (m == null) {
        final pos = marker.position;
        m = all.reduce((a, b) {
          final da = (a.lat - pos.latitude) * (a.lat - pos.latitude) + (a.lng - pos.longitude) * (a.lng - pos.longitude);
          final db = (b.lat - pos.latitude) * (b.lat - pos.latitude) + (b.lng - pos.longitude) * (b.lng - pos.longitude);
          return da <= db ? a : b;
        });
      }
      setState(() => _selected = m);
    });
    controller.setMapOnClickedMapBlankCallback(callback: (BMFCoordinate coord) {
      if (_selected != null) setState(() => _selected = null);
    });
  }

  void _applyMarkers(List<MapMarker> markers) {
    _latestMarkers = markers;
    final c = _controller;
    if (c == null || !_mapReady) return;
    if (_markers.isNotEmpty) c.removeMarkers(_markers.values.toList());
    _markers.clear();
    final list = <BMFMarker>[];
    for (final m in markers) {
      if (m.lat == 0 && m.lng == 0) continue;
      final label = m.isPrivateCity ? '${m.city} · ${m.count}私密' : m.name;
      final mk = BFMarkerShim.marker(
        m.lat,
        m.lng,
        label,
        identifier: m.markerKey,
        group: m.group,
        isPrivate: m.isPrivateCity || m.isPrivate,
        scale: m.isPrivateCity ? 0.95 : 0.85,
      );
      _markers[m.markerKey] = mk;
      list.add(mk);
    }
    if (list.isEmpty) return;
    c.addMarkers(list);
    final valid = markers.where((m) => m.lat != 0 || m.lng != 0).toList();
    if (valid.isEmpty) return;
    final latAvg = valid.map((m) => m.lat).reduce((a, b) => a + b) / valid.length;
    final lngAvg = valid.map((m) => m.lng).reduce((a, b) => a + b) / valid.length;
    c.setCenterCoordinate(BMFCoordinate(latAvg, lngAvg), true, animateDurationMs: 400);
    c.setZoomTo(valid.length > 30 ? 6 : 10, animateDurationMs: 400);
  }

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(groupsProvider).value ?? const <GroupDef>[];
    final markersAsync = ref.watch(mapMarkersProvider(_selectedGroup));
    ref.listen<AsyncValue<List<MapMarker>>>(mapMarkersProvider(_selectedGroup), (prev, next) {
      final list = next.value;
      if (list != null) _applyMarkers(list);
    });

    final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final totalPlaces = (markersAsync.value ?? const <MapMarker>[]).fold<int>(0, (acc, m) => acc + (m.isPrivateCity ? m.count : 1));
    final privateCityCount = (markersAsync.value ?? const <MapMarker>[]).where((m) => m.isPrivateCity).fold<int>(0, (acc, m) => acc + m.count);

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: isCurrent ? SizedBaiduMap(onCreated: _onMapCreated, mapOptions: _options) : const ColoredBox(color: Color(0xFFE8EEF2)),
          ),
          // Top search pill + board layer filter bar
          Positioned(
            left: 12,
            right: 12,
            top: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      InkWell(
                        onTap: () => context.push(_selectedGroup == null ? '/home/shops' : '/home/shops?group=$_selectedGroup'),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(999),
                            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 8)],
                          ),
                          child: Row(children: [
                            const Icon(Icons.search, size: 18, color: XZColors.primary),
                            const SizedBox(width: 6),
                            Text(
                              markersAsync.hasValue
                                  ? (privateCityCount > 0 ? '共 $totalPlaces 处（含 $privateCityCount 处城市级🔒）· 搜索' : '共 $totalPlaces 处 · 搜索')
                                  : '搜索地点',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ]),
                        ),
                      ),
                      const Spacer(),
                      if (_selected != null)
                        FloatingActionButton.small(
                          heroTag: 'closeCard',
                          onPressed: () => setState(() => _selected = null),
                          child: const Icon(Icons.close),
                        ),
                    ]),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 36,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          _MapFilterPill(
                            label: '全部',
                            icon: Icons.apps_rounded,
                            color: XZColors.primary,
                            selected: _selectedGroup == null,
                            onTap: () => setState(() {
                              _selectedGroup = null;
                              _selected = null;
                            }),
                          ),
                          for (final g in groups)
                            _MapFilterPill(
                              label: g.name,
                              icon: XZColors.iconForGroup(g.key),
                              color: XZColors.forGroup(g.key, hex: g.color),
                              selected: _selectedGroup == g.key,
                              onTap: () => setState(() {
                                _selectedGroup = g.key;
                                _selected = null;
                              }),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (markersAsync.hasError)
            Positioned(
              left: 12,
              right: 12,
              top: 112,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                child: ErrorView(message: errorMessage(markersAsync.error!), onRetry: () => ref.invalidate(mapMarkersProvider(_selectedGroup))),
              ),
            ),
          if (kDebugMode && markersAsync.hasValue)
            Positioned(
              left: 12,
              right: 12,
              top: 112,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.92), borderRadius: BorderRadius.circular(10)),
                child: const Text('调试包：地图需要配置百度地图 Android 端 AK（app/android/baidu.properties），否则为空白', style: TextStyle(fontSize: 12, color: Colors.black54)),
              ),
            ),
          if (_selected != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: _selected!.isPrivateCity
                  ? _PrivateCityCard(
                      marker: _selected!,
                      selectedGroup: _selectedGroup,
                      onClose: () => setState(() => _selected = null),
                    )
                  : _SelectedCard(
                      marker: _selected!,
                      onClose: () => setState(() => _selected = null),
                    ),
            ),
        ],
      ),
    );
  }
}

class _MapFilterPill extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  const _MapFilterPill({required this.label, required this.icon, required this.color, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Material(
        color: selected ? color : Colors.white.withValues(alpha: 0.95),
        elevation: 2,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 14, color: selected ? Colors.white : color),
              const SizedBox(width: 4),
              Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: selected ? Colors.white : XZColors.ink)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _PrivateCityCard extends StatelessWidget {
  final MapMarker marker;
  final String? selectedGroup;
  final VoidCallback onClose;
  const _PrivateCityCard({required this.marker, required this.selectedGroup, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final qs = <String>[
      if (marker.city.isNotEmpty) 'city=${Uri.encodeComponent(marker.city)}',
      if (selectedGroup != null) 'group=$selectedGroup',
    ].join('&');
    return Material(
      elevation: 8,
      borderRadius: BorderRadius.circular(16),
      color: Colors.white,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push('/home/shops${qs.isEmpty ? '' : '?$qs'}'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: XZColors.privateSoft, borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.lock_outline, color: XZColors.privateInk, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(marker.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5, color: XZColors.privateInk)),
                const SizedBox(height: 3),
                if (marker.products.isNotEmpty)
                  Text('涉及：${marker.products.join('、')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.black87))
                else
                  const Text('仅定位到城市中心，精确地址已隐藏', style: TextStyle(fontSize: 12, color: Colors.black54)),
              ]),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () => context.push('/home/shops${qs.isEmpty ? '' : '?$qs'}'),
              style: FilledButton.styleFrom(backgroundColor: XZColors.source, minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 14)),
              child: const Text('看列表'),
            ),
          ]),
        ),
      ),
    );
  }
}

class _SelectedCard extends ConsumerWidget {
  final MapMarker marker;
  final VoidCallback onClose;
  const _SelectedCard({required this.marker, required this.onClose});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(shopDetailProvider(marker.id));
    final color = XZColors.forGroup(marker.group, hex: marker.color);
    return Material(
      elevation: 8,
      borderRadius: BorderRadius.circular(16),
      color: Colors.white,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push('/shops/${marker.id}'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: detail.when(
            loading: () => Row(children: [
              const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 12),
              Expanded(child: Text(marker.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16))),
            ]),
            error: (e, _) => Text(errorMessage(e)),
            data: (shop) => Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(shop.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                    if (shop.isPrivate) ...[
                      const SizedBox(width: 6),
                      PrivacyBadge(fuzzed: shop.isFuzzed, compact: true),
                    ],
                    if (shop.aiScore != null) ...[
                      const SizedBox(width: 6),
                      ScoreBadge(score: shop.aiScore),
                    ],
                  ]),
                  const SizedBox(height: 4),
                  Row(children: [
                    CategoryPill(category: shop.category, group: shop.group),
                    const SizedBox(width: 6),
                    Text('${shop.reviewCount} 条记录', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                  ]),
                  if (shop.address.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(shop.address, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.black45)),
                  ],
                ]),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => context.push('/shops/${shop.id}'),
                style: FilledButton.styleFrom(backgroundColor: color, minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 14)),
                child: const Text('查看'),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
