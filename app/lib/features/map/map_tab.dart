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
import 'sized_baidu_map.dart';
import 'marker_shim.dart';

/// Baidu map with every shop as a marker; tapping a marker shows a summary card.
class MapTab extends ConsumerStatefulWidget {
  const MapTab({super.key});

  @override
  ConsumerState<MapTab> createState() => _MapTabState();
}

class _MapTabState extends ConsumerState<MapTab> {
  BMFMapController? _controller;
  bool _mapReady = false;
  MapMarker? _selected;
  final Map<int, BMFMarker> _markers = {};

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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.listen(mapMarkersProvider, (prev, next) {
        final markers = next.value;
        if (markers != null && (prev?.value?.length != markers.length || prev?.value == null)) {
          _applyMarkers(markers);
        }
      });
    });
  }

  void _onMapCreated(BMFMapController controller) {
    _controller = controller;
    controller.setMapDidLoadCallback(callback: () {
      _mapReady = true;
      final markers = ref.read(mapMarkersProvider).value;
      if (markers != null) _applyMarkers(markers);
    });
    controller.setMapClickedMarkerCallback(callback: (BMFMarker marker) {
      final all = ref.read(mapMarkersProvider).value;
      if (all == null || all.isEmpty) return;
      final id = int.tryParse(marker.identifier ?? '');
      MapMarker? m;
      if (id != null) m = all.where((x) => x.id == id).firstOrNull;
      // some native map modes do not echo the identifier: fall back to the title, then the nearest position
      m ??= all.where((x) => x.name == marker.title).firstOrNull;
      if (m == null && marker.position != null) {
        m = all.reduce((a, b) {
          final da = (a.lat - marker.position!.latitude) * (a.lat - marker.position!.latitude) + (a.lng - marker.position!.longitude) * (a.lng - marker.position!.longitude);
          final db = (b.lat - marker.position!.latitude) * (b.lat - marker.position!.latitude) + (b.lng - marker.position!.longitude) * (b.lng - marker.position!.longitude);
          return da <= db ? a : b;
        });
      }
      if (m != null) setState(() => _selected = m);
    });
    controller.setMapOnClickedMapBlankCallback(callback: (BMFCoordinate coord) {
      if (_selected != null) setState(() => _selected = null);
    });
  }

  void _applyMarkers(List<MapMarker> markers) {
    final c = _controller;
    if (c == null || !_mapReady) return;
    if (_markers.isNotEmpty) c.removeMarkers(_markers.values.toList());
    _markers.clear();
    final list = <BMFMarker>[];
    for (final m in markers) {
      final mk = BFMarkerShim.marker(m.lat, m.lng, m.name, identifier: '${m.id}', scale: 0.7);
      _markers[m.id] = mk;
      list.add(mk);
    }
    if (list.isEmpty) return;
    c.addMarkers(list);
    // frame all markers on first load
    final latAvg = markers.map((m) => m.lat).reduce((a, b) => a + b) / markers.length;
    final lngAvg = markers.map((m) => m.lng).reduce((a, b) => a + b) / markers.length;
    c.setCenterCoordinate(BMFCoordinate(latAvg, lngAvg), true, animateDurationMs: 400);
    c.setZoomTo(markers.length > 30 ? 6 : 9, animateDurationMs: 400);
  }

  @override
  Widget build(BuildContext context) {
    final markers = ref.watch(mapMarkersProvider);
    // Pages pushed over this tab keep it alive in the shell navigator; a native platform view would
    // stay on top of them, so only host the map while this route is the current one.
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    return Scaffold(
      body: Stack(
        // loose stacks shrink to their non-positioned children (the search pill row); the map needs the whole body
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: isCurrent ? SizedBaiduMap(onCreated: _onMapCreated, mapOptions: _options) : const ColoredBox(color: Color(0xFFE8EEF2)),
          ),
          // only the pill row is interactive; keep it pinned to the top so it never covers the map
          Positioned(
            left: 12,
            right: 12,
            top: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(children: [
                InkWell(
                  onTap: () => context.push('/home/shops'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 8)]),
                    child: Row(children: [
                      const Icon(Icons.search, size: 18, color: XZColors.primary),
                      const SizedBox(width: 6),
                      Text(markers.hasValue ? '共 ${markers.value!.length} 家店铺 · 搜索' : '搜索店铺', style: const TextStyle(fontSize: 13)),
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
            ),
          ),
          ),
          if (markers.hasError)
            Positioned(
              left: 12,
              right: 12,
              top: 70,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                child: ErrorView(message: errorMessage(markers.error!), onRetry: () => ref.invalidate(mapMarkersProvider)),
              ),
            ),
          if (kDebugMode && markers.hasValue)
            Positioned(
              left: 12,
              right: 12,
              top: 70,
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
              child: _SelectedCard(
                marker: _selected!,
                onClose: () => setState(() => _selected = null),
              ),
            ),
        ],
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
              Text(marker.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
              const Spacer(),
              const ScoreBadge(score: null),
            ]),
            error: (e, _) => Text(errorMessage(e)),
            data: (shop) => Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(shop.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                    ScoreBadge(score: shop.aiScore),
                  ]),
                  const SizedBox(height: 4),
                  Text(
                    [if (shop.category != null) '${shop.category!.emoji} ${shop.category!.name}', if (shop.district.isNotEmpty) shop.district, '${shop.reviewCount} 条点评'].join(' · '),
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  if (shop.address.isNotEmpty) Text(shop.address, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.black45)),
                ]),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: () => context.push('/shops/${shop.id}'), child: const Text('查看')),
            ]),
          ),
        ),
      ),
    );
  }
}
