import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

String fmtScore(double? s) => s == null ? '—' : s.toStringAsFixed(1);

String fmtDistance(int? m) {
  if (m == null) return '';
  if (m < 1000) return '$m m';
  return '${(m / 1000).toStringAsFixed(1)} km';
}

String fmtPrice(double? p) => p == null ? '' : '¥${p.toStringAsFixed(0)}';

String fmtBytes(int b) {
  if (b < 1024) return '$b B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
}

DateTime? parseDate(String? s) {
  if (s == null || s.isEmpty) return null;
  return DateTime.tryParse(s);
}

/// "刚刚 / 5分钟前 / 昨天 / 03-12 / 2025-03-12"
String fmtTimeAgo(String? s) {
  final d = parseDate(s);
  if (d == null) return '';
  final now = DateTime.now();
  final local = d.toLocal();
  final diff = now.difference(local);
  if (diff.inMinutes < 1) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes}分钟前';
  if (diff.inHours < 24 && local.day == now.day) return '${diff.inHours}小时前';
  final yesterday = now.subtract(const Duration(days: 1));
  if (local.year == yesterday.year && local.month == yesterday.month && local.day == yesterday.day) return '昨天';
  if (local.year == now.year) return DateFormat('MM-dd').format(local);
  return DateFormat('yyyy-MM-dd').format(local);
}

String fmtDateTime(String? s) {
  final d = parseDate(s);
  if (d == null) return '';
  return DateFormat('yyyy-MM-dd HH:mm').format(d.toLocal());
}

String firstChar(String name) {
  if (name.trim().isEmpty) return '?';
  return String.fromCharCode(name.trim().runes.first);
}

/// Opens Baidu Maps app for navigation (falls back to the web map).
Future<void> openBaiduNav({required double lat, required double lng, required String name}) async {
  final n = Uri.encodeComponent(name);
  final uri = Uri.parse('baidumap://map/direction?destination=latlng:$lat,$lng|name:$n&coord_type=bd09ll&mode=driving');
  final web = Uri.parse('https://api.map.baidu.com/direction?destination=latlng:$lat,$lng|name:$n&coord_type=bd09ll&mode=driving&output=html');
  try {
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      return;
    }
  } catch (_) {}
  if (await canLaunchUrl(web)) {
    await launchUrl(web, mode: LaunchMode.externalApplication);
  }
}
