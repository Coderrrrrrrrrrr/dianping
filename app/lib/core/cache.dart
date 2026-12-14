/// Local, per-account cache of versioned GET responses (DESIGN.md §10.4).
///
/// A cacheable request (board / category list, hot places, map markers, latest reviews) is answered from
/// disk at once when a copy exists; in the background the ~200-byte `GET /api/sync/versions` tells whether
/// that copy is still current. If it is, nothing else is downloaded; if not, the real request runs, the
/// copy is replaced and the `cacheRevProvider(key)` counter bumps so whoever displayed the old copy reloads.
/// What is stored is exactly what the server sent to THIS account, so other people's private places are
/// only ever cached in their city-level redacted form.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'auth.dart';

/// Which server-side revision counter covers a cached response.
class CacheScope {
  final String group; // 'all' = every board
  final int? categoryId;
  const CacheScope._(this.group, this.categoryId);
  const CacheScope.category(int id) : this._('all', id);
  const CacheScope.board(String key) : this._(key, null);
  static const all = CacheScope._('all', null);
  static const categories = CacheScope._('cats', null); // the board / category tree

  /// The version this response must be checked against. "All boards" sums the board counters: every change
  /// increments exactly one of them, so the sum only moves when something changed.
  int verOf(Map<String, dynamic> versions) {
    if (group == 'cats') return (versions['categories'] as num?)?.toInt() ?? 0;
    if (categoryId != null) return ((versions['cats'] as Map?)?[categoryId.toString()] as num?)?.toInt() ?? 0;
    final groups = (versions['groups'] as Map?) ?? const {};
    if (group != 'all') return (groups[group] as num?)?.toInt() ?? 0;
    return groups.values.fold<int>(0, (a, b) => a + ((b as num?)?.toInt() ?? 0));
  }
}

/// A list page can only come from the cache when the server would answer it from a whole board / category:
/// anything with a search term, a city, a location or a later page is a one-off request.
bool shopsCacheable({String? q, String? city, double? lat, double? lng, required int page}) =>
    (q ?? '').trim().isEmpty && (city ?? '').trim().isEmpty && lat == null && lng == null && page == 1;

String shopsCacheKey({String? group, int? categoryId, String sort = 'hot'}) => 'shops|g=${group ?? 'all'}|c=${categoryId ?? 0}|s=$sort';
String hotCacheKey({String? group, int? categoryId}) => 'hot|g=${group ?? 'all'}|c=${categoryId ?? 0}';
String mapCacheKey(String? group) => 'map|g=${group ?? 'all'}';
String latestCacheKey(String? group) => 'latest|g=${group ?? 'all'}';

CacheScope listScope({String? group, int? categoryId}) =>
    categoryId != null ? CacheScope.category(categoryId) : (group != null ? CacheScope.board(group) : CacheScope.all);

class CacheEntry {
  final String key;
  final int? ver; // null when the version was unknown when the copy was written -> revalidated on next use
  final int savedAt; // epoch ms
  final dynamic data;
  final int bytes;
  const CacheEntry({required this.key, required this.ver, required this.savedAt, required this.data, this.bytes = 0});

  /// Number of distinct places this response carries (0 for review feeds).
  int get placeCount {
    final d = data;
    if (d is Map && d['items'] is List) return (d['items'] as List).where((e) => e is Map && e['id'] != null).length;
    if (d is List) return d.where((e) => e is! Map || e['kind'] == null || e['kind'] == 'place').length;
    return 0;
  }
}

/// One file per cache key under `<app support>/xz-cache/u<userId>/`.
class CacheStore {
  final Directory root;
  CacheStore(this.root);

  static Future<CacheStore> open() async {
    final base = await getApplicationSupportDirectory();
    return CacheStore(Directory('${base.path}${Platform.pathSeparator}xz-cache'));
  }

  Directory dirFor(int userId) => Directory('${root.path}${Platform.pathSeparator}u$userId');

  static String _safe(String key) => key.replaceAll(RegExp(r'[^A-Za-z0-9._=-]'), '_');

  File _file(int userId, String key) => File('${dirFor(userId).path}${Platform.pathSeparator}${_safe(key)}.json');

  Future<CacheEntry?> read(int userId, String key) async {
    try {
      final f = _file(userId, key);
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      return CacheEntry(
        key: (j['k'] as String?) ?? key,
        ver: (j['v'] as num?)?.toInt(),
        savedAt: (j['t'] as num?)?.toInt() ?? 0,
        data: j['d'],
        bytes: await f.length(),
      );
    } catch (_) {
      return null; // a corrupt or half-written file is simply a cache miss
    }
  }

  Future<void> write(int userId, CacheEntry e) async {
    final f = _file(userId, e.key);
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode({'k': e.key, 'v': e.ver, 't': e.savedAt, 'd': e.data}), flush: true);
    await tmp.rename(f.path);
  }

  Future<List<CacheEntry>> list(int userId) async {
    final dir = dirFor(userId);
    if (!await dir.exists()) return const [];
    final out = <CacheEntry>[];
    await for (final f in dir.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      final key = f.uri.pathSegments.last.replaceFirst(RegExp(r'\.json$'), '');
      final e = await read(userId, key);
      if (e != null) out.add(e);
    }
    return out;
  }

  /// Deletes the entries whose key passes [where] (everything when omitted).
  Future<int> clear(int userId, {bool Function(String key)? where}) async {
    var n = 0;
    for (final e in await list(userId)) {
      if (where != null && !where(e.key)) continue;
      try {
        await _file(userId, e.key).delete();
        n++;
      } catch (_) {}
    }
    return n;
  }
}

class CacheStatus {
  final bool fromCache;
  final bool offline; // the background check failed: what is on screen is the saved copy
  final int? savedAt;
  const CacheStatus({this.fromCache = false, this.offline = false, this.savedAt});
}

class CacheStatusNotifier extends Notifier<CacheStatus> {
  CacheStatusNotifier(this.key);
  final String key;
  @override
  CacheStatus build() => const CacheStatus();
  void set(CacheStatus s) => state = s;
}

/// `cacheStatusProvider(key)`: whether what is on screen for [key] is a saved copy (and whether it is stale
/// because the refresh failed), for the small offline note.
final cacheStatusProvider = NotifierProvider.family<CacheStatusNotifier, CacheStatus, String>(CacheStatusNotifier.new);

class CacheRevNotifier extends Notifier<int> {
  CacheRevNotifier(this.key);
  final String key;
  @override
  int build() => 0;
  void bump() => state++;
}

/// `cacheRevProvider(key)`: bumps when a background refresh replaced the saved copy of [key]. Providers that
/// served that copy watch this and recompute (they read the new copy from disk at once).
final cacheRevProvider = NotifierProvider.family<CacheRevNotifier, int, String>(CacheRevNotifier.new);

class CachePrefs {
  final bool enabled;
  final bool prompted; // the gentle one-time consent question has been shown
  const CachePrefs({this.enabled = false, this.prompted = false});
}

class CacheSettingsNotifier extends AsyncNotifier<CachePrefs> {
  static const _kEnabled = 'xz_cache_enabled';
  static const _kPrompted = 'xz_cache_prompted';

  @override
  Future<CachePrefs> build() async {
    final p = await SharedPreferences.getInstance();
    return CachePrefs(enabled: p.getBool(_kEnabled) ?? false, prompted: p.getBool(_kPrompted) ?? false);
  }

  Future<void> setEnabled(bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kEnabled, v);
    state = AsyncData(CachePrefs(enabled: v, prompted: state.value?.prompted ?? true));
  }

  Future<void> markPrompted() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kPrompted, true);
    state = AsyncData(CachePrefs(enabled: state.value?.enabled ?? false, prompted: true));
  }
}

final cacheSettingsProvider = AsyncNotifierProvider<CacheSettingsNotifier, CachePrefs>(CacheSettingsNotifier.new);
final cacheStoreProvider = FutureProvider<CacheStore>((ref) => CacheStore.open());

class CacheService {
  final Dio _dio;
  final CacheStore store;
  /// Resolves once the saved settings are in memory: at app start they are still loading, and that moment
  /// must not be mistaken for "cache switched off" (it would download everything once more).
  final Future<bool> Function() isEnabled;
  final int? Function() userId;
  final void Function(String key, CacheStatus status) onStatus;
  final void Function(String key) onChanged;
  DateTime? _dirtyUntil;
  Map<String, dynamic>? _probed;
  DateTime? _probedAt;
  Future<Map<String, dynamic>?>? _probeInFlight;

  CacheService({
    required Dio dio,
    required this.store,
    required this.isEnabled,
    required this.userId,
    required this.onStatus,
    required this.onChanged,
  }) : _dio = dio;

  /// After the user's own write (new place, review, favorite...): skip the cache for a few seconds so the
  /// next read goes to the server and overwrites the saved copy.
  void markDirty() => _dirtyUntil = DateTime.now().add(const Duration(seconds: 5));

  /// The version summary, shared by everything that asks within a few seconds (one small request per screen).
  Future<Map<String, dynamic>?> _probe() {
    if (_probeInFlight != null) return _probeInFlight!;
    final now = DateTime.now();
    if (_probed != null && _probedAt != null && now.difference(_probedAt!) < const Duration(seconds: 4)) return Future.value(_probed);
    final f = () async {
      try {
        final r = await _dio.get('/api/sync/versions');
        _probed = r.data as Map<String, dynamic>?;
        _probedAt = DateTime.now();
        return _probed;
      } catch (_) {
        return null; // offline: callers keep showing the saved copy
      } finally {
        _probeInFlight = null;
      }
    }();
    _probeInFlight = f;
    return f;
  }

  Future<dynamic> _fetch(String path, Map<String, dynamic>? query) async => (await _dio.get(path, queryParameters: query)).data;

  /// Returns the saved copy of this request at once when there is one (and revalidates it in the
  /// background), otherwise performs the request and saves the answer.
  Future<dynamic> getJson({
    required String key,
    required CacheScope scope,
    required String path,
    Map<String, dynamic>? query,
    bool revalidateAlways = false, // for feeds whose content can change without a version bump
  }) async {
    final uid = userId();
    final dirty = _dirtyUntil != null && DateTime.now().isBefore(_dirtyUntil!);
    if (uid != null && await isEnabled()) {
      if (!dirty) {
        final entry = await store.read(uid, key);
        if (entry == null) {
          final data = await _fetch(path, query);
          unawaited(_save(uid, key, scope, data, fresh: true));
          return data;
        }
        onStatus(key, CacheStatus(fromCache: true, savedAt: entry.savedAt));
        unawaited(_revalidate(uid, key, scope, path, query, entry, revalidateAlways));
        return entry.data;
      }
      // right after the user's own write: ask the server, and overwrite the saved copy
      final data = await _fetch(path, query);
      unawaited(_save(uid, key, scope, data, fresh: true));
      return data;
    }
    return _fetch(path, query);
  }

  Future<void> _save(int uid, String key, CacheScope scope, dynamic data, {required bool fresh}) async {
    final v = await _probe();
    try {
      await store.write(uid, CacheEntry(key: key, ver: v == null ? null : scope.verOf(v), savedAt: DateTime.now().millisecondsSinceEpoch, data: data));
    } catch (_) {}
    if (fresh) onStatus(key, const CacheStatus());
  }

  Future<void> _revalidate(int uid, String key, CacheScope scope, String path, Map<String, dynamic>? query, CacheEntry entry, bool revalidateAlways) async {
    try {
      int? ver;
      if (!revalidateAlways) {
        final v = await _probe();
        if (v == null) throw const SocketException('offline');
        ver = scope.verOf(v);
        if (ver == entry.ver) return; // still current: zero body traffic
      }
      final data = await _fetch(path, query);
      final changed = jsonEncode(data) != jsonEncode(entry.data);
      var known = ver;
      if (known == null) {
        final v = await _probe();
        known = v == null ? null : scope.verOf(v);
      }
      await store.write(uid, CacheEntry(key: key, ver: known, savedAt: DateTime.now().millisecondsSinceEpoch, data: data));
      onStatus(key, const CacheStatus());
      if (changed) onChanged(key);
    } catch (_) {
      onStatus(key, CacheStatus(fromCache: true, offline: true, savedAt: entry.savedAt));
    }
  }
}

/// Ready once the store's folder is resolved; null only if it cannot be opened (cache silently unused).
final cacheServiceProvider = FutureProvider<CacheService?>((ref) async {
  final store = await ref.watch(cacheStoreProvider.future);
  return CacheService(
    dio: ref.read(apiClientProvider),
    store: store,
    isEnabled: () async {
      final prefs = await ref.read(cacheSettingsProvider.future);
      return prefs.enabled && ref.read(authUserIdProvider) != null;
    },
    userId: () => ref.read(authUserIdProvider),
    onStatus: (key, status) => ref.read(cacheStatusProvider(key).notifier).set(status),
    onChanged: (key) => ref.read(cacheRevProvider(key).notifier).bump(),
  );
});

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}
