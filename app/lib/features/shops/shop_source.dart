import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_baidu_mapapi_base/flutter_baidu_mapapi_base.dart' show BMFCoordinate;
import 'package:flutter_bmflocation/flutter_bmflocation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

/// One fix from the Baidu location SDK (network + GPS; works without Google services, BD-09 like the map).
Future<BaiduLocation> locateOnce() async {
  var status = await Permission.location.status.timeout(const Duration(seconds: 8), onTimeout: () => PermissionStatus.granted);
  if (!status.isGranted) {
    status = await Permission.location.request();
    if (!status.isGranted) throw ApiException('没有定位权限，请在系统设置里允许小众点评定位');
  }
  final plugin = LocationFlutterPlugin();
  // The native side applies the privacy flag synchronously but never replies to this call (plugin bug), so don't await it.
  unawaited(plugin.setAgreePrivacy(true).timeout(const Duration(seconds: 2)).catchError((_) => false));
  await plugin.prepareLoc(
    BaiduLocationAndroidOption(
      coordType: BMFLocationCoordType.bd09ll,
      openGps: true,
      isNeedAddress: true,
      isNeedLocationDescribe: true,
      isNeedLocationPoiList: true,
      isNeedNewVersionRgc: true,
      scanspan: 1000,
    ).getMap(),
    BaiduLocationIOSOption(coordType: BMFLocationCoordType.bd09ll).getMap(),
  );
  final completer = Completer<BaiduLocation>();
  BaiduLocation? lastFailure;
  plugin.singleLocationCallback(callback: (BaiduLocation result) {
    // Android plugin puts BDLocation.getLocType() into errorCode on success:
    // 61 = GPS, 161 = Network, 66 = Offline; iOS uses null / 0.
    // Baidu SDK also uses Double.MIN_VALUE (4.9e-324) as an invalid-coordinate sentinel.
    final code = result.errorCode ?? result.locType;
    final okCode = code == null || code == 0 || code == 61 || code == 161 || code == 66;
    final lat = result.latitude;
    final lng = result.longitude;
    final validCoord = lat != null && lng != null && lat.abs() > 0.0001 && lng.abs() > 0.0001 && lat.abs() <= 90 && lng.abs() <= 180;
    if (okCode && validCoord) {
      if (!completer.isCompleted) completer.complete(result);
    } else {
      lastFailure = result;
    }
  });
  await plugin.singleLocation({});
  try {
    return await completer.future.timeout(const Duration(seconds: 25), onTimeout: () {
      final code = lastFailure?.errorCode ?? lastFailure?.locType;
      if (code == 162) throw ApiException('定位鉴权失败（162）：请检查百度地图 Android AK 是否已勾选「定位」服务');
      if (code == 62 || code == 63 || code == 68) throw ApiException('暂时拿不到位置（$code）：请打开 Wi-Fi/移动网络，或到窗边再试');
      throw ApiException('定位超时（${code ?? '无响应'}），请稍后重试');
    });
  } finally {
    await plugin.stopLocation();
  }
}

/// "Use my current location": Baidu fix -> reverse-geocoded address + nearby POI names to use as the shop name.
Future<({Map<String, String> prefill, List<String> nearby})> useCurrentLocation(ApiService api) async {
  final loc = await locateOnce();
  Map<String, dynamic> geo = const {};
  try {
    geo = await api.reverseGeocode(loc.latitude!, loc.longitude!);
  } catch (_) {
    // Fall back to the address / POI list returned directly by the Baidu location SDK.
  }
  final formatted = (geo['address'] ?? '').toString();
  return (
    prefill: {
      'lat': loc.latitude!.toStringAsFixed(6),
      'lng': loc.longitude!.toStringAsFixed(6),
      'address': formatted.isNotEmpty ? formatted : (loc.address ?? ''),
      'city': (geo['city'] ?? loc.city ?? '').toString(),
      'district': (geo['district'] ?? loc.district ?? '').toString(),
    },
    nearby: _poiNames(loc.pois, (geo['nearby_pois'] as List?) ?? const []),
  );
}

List<String> _poiNames(List<BaiduPoiList>? pois, List<dynamic> fallback) {
  final names = <String>[];
  void add(String? s) {
    final v = (s ?? '').trim();
    if (v.isNotEmpty && !names.contains(v)) names.add(v);
  }
  if (pois != null) {
    for (final p in pois) {
      add(p.name);
    }
  }
  for (final n in fallback) {
    add(n?.toString());
  }
  return names.take(8).toList();
}

/// Nearby POIs around a BD-09 coordinate (used by the map tab's "create a shop here" flow).
Future<({Map<String, String> prefill, List<String> nearby})> describeLocation(ApiService api, BMFCoordinate c) async {
  final geo = await api.reverseGeocode(c.latitude, c.longitude);
  return (
    prefill: {
      'lat': c.latitude.toStringAsFixed(6),
      'lng': c.longitude.toStringAsFixed(6),
      'address': (geo['address'] ?? '').toString(),
      'city': (geo['city'] ?? '').toString(),
      'district': (geo['district'] ?? '').toString(),
    },
    nearby: ((geo['nearby_pois'] as List?) ?? const []).cast<String>(),
  );
}

/// Fields used to prefill the shop form. Keys match `ShopEditPage.prefill`.
Map<String, String> prefillFromPoi(Poi p) => {
      'name': p.name,
      'address': p.address,
      'city': p.city,
      'district': p.district,
      'lat': p.lat?.toString() ?? '',
      'lng': p.lng?.toString() ?? '',
      'uid': p.uid ?? '',
      'phone': p.phone ?? '',
    };

String queryFromPrefill(Map<String, String> p, {String? mode}) => p.entries
    .where((e) => e.value.isNotEmpty)
    .map((e) => '${e.key}=${Uri.encodeComponent(e.value)}')
    .followedBy([if (mode != null) 'mode=$mode'])
    .join('&');

/// Resolves a pasted Amap / Baidu share link. Amap place pages (no Amap key) come back as Baidu POI
/// candidates, one of which the user picks. Returns null when cancelled.
Future<Map<String, String>?> resolveShareLink(BuildContext context, ApiService api, String url) async {
  final j = await api.importLink(url);
  if (!context.mounted) return null;
  if (j['pending'] == true) {
    final cands = ((j['candidates'] as List?) ?? []).map((e) => Poi.fromJson(e as Map<String, dynamic>)).toList();
    if (cands.isEmpty) {
      toast(context, '链接里的地点「${j['name']}」在百度地图里没找到，请手动录入');
      return {'name': (j['name'] ?? '').toString()};
    }
    final picked = await showModalBottomSheet<Poi>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('链接指向的地点需要你确认一下：', style: TextStyle(fontSize: 13, color: Colors.black54)),
          ),
          for (final p in cands)
            ListTile(
              leading: const Icon(Icons.place_outlined, color: XZColors.primary),
              title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text([p.district, p.address].where((x) => x.isNotEmpty).join(' '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
              onTap: () => Navigator.pop(context, p),
            ),
        ]),
      ),
    );
    return picked == null ? null : prefillFromPoi(picked);
  }
  return {
    'name': (j['name'] ?? '').toString(),
    'address': (j['address'] ?? '').toString(),
    'city': (j['city'] ?? '').toString(),
    'district': (j['district'] ?? '').toString(),
    'lat': (j['lat'] as num?)?.toStringAsFixed(6) ?? '',
    'lng': (j['lng'] as num?)?.toStringAsFixed(6) ?? '',
    'uid': (j['uid'] ?? '').toString(),
    'phone': (j['phone'] ?? '').toString(),
  };
}

/// Asks for a share link (or the whole share text the map apps copy), resolves it, returns the prefill
/// (or null when cancelled / on error).
Future<Map<String, String>?> promptShareLink(BuildContext context, ApiService api) async {
  final ctl = TextEditingController();
  final url = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('粘贴分享链接'),
      content: TextField(
        controller: ctl,
        autofocus: true,
        maxLines: 4,
        minLines: 2,
        keyboardType: TextInputType.multiline,
        decoration: const InputDecoration(
          // the map apps copy "name / type / address / link" as several lines: the server finds the link in it
          hintText: '直接粘贴高德 / 百度 / 腾讯地图分享出来的整段文字或链接',
          isDense: true,
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text.trim()), child: const Text('解析')),
      ],
    ),
  );
  if (url == null || url.isEmpty) return null;
  try {
    return await resolveShareLink(context, api, url);
  } catch (e) {
    if (context.mounted) toast(context, errorMessage(e));
    return null;
  }
}

/// The two "where does this shop come from" actions: current location, or a pasted share link.
class ShopSourceButtons extends StatefulWidget {
  final Future<void> Function(Map<String, String> prefill, List<String> nearby) onLocated;
  final Future<void> Function(Map<String, String> prefill) onLink;
  final bool locating;
  const ShopSourceButtons({super.key, required this.onLocated, required this.onLink, this.locating = false});

  @override
  State<ShopSourceButtons> createState() => _ShopSourceButtonsState();
}

class _ShopSourceButtonsState extends State<ShopSourceButtons> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final locating = widget.locating || _busy;
    return Row(children: [
      Expanded(
        child: OutlinedButton.icon(
          icon: locating
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.my_location, size: 18),
          label: Text(locating ? '定位中…' : '使用当前位置', style: const TextStyle(fontSize: 13)),
          onPressed: locating
              ? null
              : () async {
                  setState(() => _busy = true);
                  try {
                    final r = await useCurrentLocation(ProviderScope.containerOf(context, listen: false).read(apiServiceProvider));
                    await widget.onLocated(r.prefill, r.nearby);
                  } catch (e) {
                    if (mounted) toast(this.context, errorMessage(e));
                  } finally {
                    if (mounted) setState(() => _busy = false);
                  }
                },
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: OutlinedButton.icon(
          icon: const Icon(Icons.link, size: 18),
          label: const Text('分享链接导入', style: TextStyle(fontSize: 13)),
          onPressed: () async {
            final p = await promptShareLink(context, ProviderScope.containerOf(context, listen: false).read(apiServiceProvider));
            if (p != null) await widget.onLink(p);
          },
        ),
      ),
    ]);
  }
}
