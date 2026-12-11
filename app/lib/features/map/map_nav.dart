import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

/// BD-09 (Baidu) -> GCJ-02 (Amap / Tencent). Our shops store BD-09 because the in-app map is Baidu's.
(double lat, double lng) bd09ToGcj02(double lat, double lng) {
  final x = lng - 0.0065;
  final y = lat - 0.006;
  final z = math.sqrt(x * x + y * y) - 0.00002 * math.sin(y * math.pi * 3000 / 180);
  final theta = math.atan2(y, x) - 0.000003 * math.cos(x * math.pi * 3000 / 180);
  return (z * math.sin(theta), z * math.cos(theta));
}

class _MapApp {
  final String label;
  final Uri uri;
  const _MapApp(this.label, this.uri);
}

/// Lets the user navigate with whichever map app they prefer (whichever is installed).
/// Baidu gets BD-09, Amap / Tencent get GCJ-02; the web fallback is Baidu's mobile page.
Future<void> chooseMapNav(BuildContext context, {required double lat, required double lng, required String name, String address = ''}) async {
  final n = Uri.encodeComponent(name);
  final (glat, glng) = bd09ToGcj02(lat, lng);
  final candidates = [
    _MapApp('百度地图', Uri.parse('baidumap://map/direction?destination=latlng:$lat,$lng|name:$n&coord_type=bd09ll&mode=driving&src=com.xiaozhong.dianping')),
    _MapApp('高德地图', Uri.parse('amapuri://route/plan/?sourceApplication=xiaozhong&dlat=$glat&dlon=$glng&dname=$n&dev=0&t=0')),
    _MapApp('腾讯地图', Uri.parse('qqmap://map/routeplan?type=drive&tocoord=$glat,$glng&to=$n&policy=0&referer=xiaozhong')),
  ];
  final installed = <_MapApp>[];
  for (final a in candidates) {
    try {
      if (await canLaunchUrl(a.uri)) installed.add(a);
    } catch (_) {}
  }
  if (!context.mounted) return;
  final picked = await showModalBottomSheet<_MapApp>(
    context: context,
    showDragHandle: true,
    builder: (_) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Text('用哪个地图导航到「$name」', style: const TextStyle(fontSize: 13, color: Colors.black54)),
        ),
        for (final a in installed)
          ListTile(
            leading: const Icon(Icons.map_outlined, color: XZColors.primary),
            title: Text(a.label),
            trailing: const Icon(Icons.chevron_right, color: Colors.grey),
            onTap: () => Navigator.pop(context, a),
          ),
        if (installed.isEmpty)
          const Padding(padding: EdgeInsets.fromLTRB(16, 4, 16, 10), child: Text('没有检测到地图 App（或未授权检测），可用下面的网页版', style: TextStyle(fontSize: 12, color: Colors.black45))),
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.language, color: XZColors.primary),
          title: const Text('在浏览器里打开百度地图网页版'),
          onTap: () => Navigator.pop(context, _MapApp('web', Uri.parse('https://api.map.baidu.com/direction?destination=latlng:$lat,$lng|name:$n&coord_type=bd09ll&mode=driving&output=html&src=com.xiaozhong.dianping'))),
        ),
        ListTile(
          leading: const Icon(Icons.copy_all_outlined, color: XZColors.primary),
          title: const Text('复制店名和地址'),
          onTap: () {
            Navigator.pop(context);
            final text = address.isEmpty ? name : '$name\n$address';
            Clipboard.setData(ClipboardData(text: text));
            toast(context, '已复制');
          },
        ),
      ]),
    ),
  );
  if (picked == null) return;
  try {
    final ok = await launchUrl(picked.uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) toast(context, '没有可以打开${picked.label}的应用');
  } catch (e) {
    if (context.mounted) toast(context, errorMessage(e));
  }
}
