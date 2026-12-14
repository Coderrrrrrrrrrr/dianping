import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth.dart';
import '../../core/cache.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

/// Turns the cache on and reloads whatever is on screen so that a copy gets saved right away.
Future<void> enableCache(WidgetRef ref) async {
  await ref.read(cacheSettingsProvider.notifier).setEnabled(true);
  ref.invalidate(shopsProvider);
  ref.invalidate(hotShopsProvider);
  ref.invalidate(mapMarkersProvider);
  ref.invalidate(latestReviewsProvider);
}

/// The one-time, gentle question on the home screen: may the app keep a local copy of what it downloaded
/// (opens at once, less traffic)? "暂不" only turns it off; it can be switched on any time in 我的 → 缓存与离线.
Future<void> maybeAskCacheConsent(WidgetRef ref, BuildContext context) async {
  if (!ref.read(authControllerProvider).isLoggedIn) return;
  final prefs = await ref.read(cacheSettingsProvider.future); // at first launch the settings are still loading
  if (!context.mounted || prefs.prompted) return;
  await ref.read(cacheSettingsProvider.notifier).markPrompted();
  if (!context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('允许本机缓存？'),
      content: const Text(
        '把你看过的板块和地图数据存一份在本机：再次打开秒开、更省流量，没有信号时也能看。'
        '缓存按账号分开存放，别人设为私密的地点只会保存城市级的脱敏信息。你可以随时在「我的 → 缓存与离线」里关闭或清空。',
        style: TextStyle(fontSize: 14, height: 1.45),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('暂不')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('允许')),
      ],
    ),
  );
  if (ok == true) await enableCache(ref);
}

String _ago(int? ms) {
  if (ms == null) return '之前';
  final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  if (d.inMinutes < 1) return '刚刚';
  if (d.inMinutes < 60) return '${d.inMinutes} 分钟前';
  if (d.inHours < 24) return '${d.inHours} 小时前';
  return '${d.inDays} 天前';
}

/// Thin note shown above a feed while its saved copy is on screen because the refresh failed (no network).
class CacheOfflineNote extends ConsumerWidget {
  final String cacheKey;
  const CacheOfflineNote(this.cacheKey, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(cacheStatusProvider(cacheKey));
    if (!st.offline || !st.fromCache) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      color: const Color(0xFFFFF3E0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Row(children: [
        const Icon(Icons.wifi_off, size: 15, color: Color(0xFF8D5A2B)),
        const SizedBox(width: 8),
        Expanded(child: Text('当前离线 · 显示的是${_ago(st.savedAt)}缓存的地点', style: const TextStyle(fontSize: 12.5, color: Color(0xFF8D5A2B)))),
      ]),
    );
  }
}

class CachePage extends ConsumerWidget {
  const CachePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(cacheSettingsProvider);
    final enabled = prefs.value?.enabled ?? false;
    final stats = ref.watch(cacheStatsProvider);
    final rows = stats.value ?? const <CacheBoardStat>[];
    return Scaffold(
      appBar: AppBar(title: const Text('缓存与离线')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Container(
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
            child: SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
              title: const Text('允许本机缓存地点与地图数据', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('再次打开秒开、更省流量，没有信号时也能看。关闭后只实时在线请求，不再保存。', style: TextStyle(fontSize: 12, height: 1.35)),
              value: enabled,
              onChanged: (v) => v ? enableCache(ref) : ref.read(cacheSettingsProvider.notifier).setEnabled(false),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 10, 4, 14),
            child: Text(
              '缓存按账号分开存放，退出登录后别的账号看不到。别人设为私密的地点，本机只保存城市级的脱敏信息。'
              '清空某个板块后，下次浏览时会自动重新拉取最新数据。',
              style: TextStyle(fontSize: 12, color: Colors.black54, height: 1.45),
            ),
          ),
          Row(children: [
            const Expanded(child: Text('已缓存', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
            Text('共 ${rows.fold<int>(0, (n, r) => n + r.bytes) > 0 ? formatBytes(rows.fold<int>(0, (n, r) => n + r.bytes)) : '0 B'}', style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
          ]),
          const SizedBox(height: 6),
          if (stats.isLoading)
            const Padding(padding: EdgeInsets.symmetric(vertical: 18), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
          else if (rows.isEmpty)
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
              child: Text(
                enabled ? '还没有缓存。打开某个板块、列表或地图后，看过的数据会自动存一份。' : '本机缓存已关闭，不会保存任何数据。',
                style: const TextStyle(fontSize: 13, color: Colors.black54),
              ),
            )
          else ...[
            for (final r in rows)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                child: ListTile(
                  leading: Icon(XZColors.iconForGroup(r.group), color: XZColors.forGroup(r.group)),
                  title: Text(r.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    [
                      '${r.places} 处地点',
                      formatBytes(r.bytes),
                      if (r.savedAt != null) '更新于 ${_ago(r.savedAt)}',
                    ].join(' · '),
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: TextButton(
                    onPressed: () => _clear(context, ref, r),
                    child: const Text('清空'),
                  ),
                ),
              ),
            const SizedBox(height: 4),
            OutlinedButton.icon(
              onPressed: () => _clearAll(context, ref),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('清空全部缓存'),
            ),
          ],
        ],
      ),
    );
  }

  static bool _belongs(String key, CacheBoardStat r) {
    final g = RegExp(r'\|g=([^|]*)').firstMatch(key)?.group(1) ?? 'all';
    if (r.group == null) return g == 'all' || g.startsWith('cat');
    return g == r.group;
  }

  Future<void> _clear(BuildContext context, WidgetRef ref, CacheBoardStat r) async {
    if (!await confirm(context, title: '清空「${r.title}」的缓存？')) return;
    final uid = ref.read(authUserIdProvider);
    final store = ref.read(cacheStoreProvider).value;
    if (uid != null && store != null) await store.clear(uid, where: (k) => _belongs(k, r));
    _reload(ref);
  }

  Future<void> _clearAll(BuildContext context, WidgetRef ref) async {
    if (!await confirm(context, title: '清空全部缓存？', message: '下次浏览时会重新从服务器拉取。')) return;
    final uid = ref.read(authUserIdProvider);
    final store = ref.read(cacheStoreProvider).value;
    if (uid != null && store != null) await store.clear(uid);
    _reload(ref);
  }

  void _reload(WidgetRef ref) {
    ref.invalidate(cacheStatsProvider);
    // a cleared board that is still on screen would otherwise keep showing its (now deleted) copy
    ref.invalidate(shopsProvider);
    ref.invalidate(hotShopsProvider);
    ref.invalidate(mapMarkersProvider);
    ref.invalidate(latestReviewsProvider);
  }
}
