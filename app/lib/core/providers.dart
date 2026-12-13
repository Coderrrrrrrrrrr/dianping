import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api.dart';
import 'auth.dart';
import 'models.dart';

final apiClientProvider = Provider<Dio>((ref) => createApiClient(ref));

/// Typed wrappers over the REST API.
class ApiService {
  final Dio _dio;
  ApiService(this._dio);

  // ---- auth ----
  Future<Map<String, dynamic>> register({
    required String username,
    required String password,
    required String realName,
    String? phone,
    String? wechat,
  }) async {
    final r = await _dio.post('/api/auth/register', data: {
      'username': username,
      'password': password,
      'real_name': realName,
      if (phone != null && phone.isNotEmpty) 'phone': phone,
      if (wechat != null && wechat.isNotEmpty) 'wechat': wechat,
    });
    return r.data as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> login(String username, String password) async {
    final r = await _dio.post('/api/auth/login', data: {'username': username, 'password': password});
    return r.data as Map<String, dynamic>;
  }

  Future<User> updateProfile({String? nickname, String? bio, String? realName, String? phone, String? wechat}) async {
    final r = await _dio.put('/api/auth/me', data: {
      if (nickname != null) 'nickname': nickname,
      if (bio != null) 'bio': bio,
      if (realName != null) 'real_name': realName,
      if (phone != null) 'phone': phone,
      if (wechat != null) 'wechat': wechat,
    });
    return User.fromJson(r.data as Map<String, dynamic>);
  }

  Future<User> uploadAvatar(String filePath) async {
    final form = FormData.fromMap({'file': await MultipartFile.fromFile(filePath)});
    final r = await _dio.post('/api/auth/avatar', data: form);
    return User.fromJson(r.data as Map<String, dynamic>);
  }

  Future<void> changePassword(String oldPassword, String newPassword) async {
    await _dio.post('/api/auth/change-password', data: {'old_password': oldPassword, 'new_password': newPassword});
  }

  // ---- groups & categories ----
  Future<List<GroupDef>> groups() async {
    final r = await _dio.get('/api/groups');
    final j = r.data as Map<String, dynamic>;
    return ((j['groups'] as List?) ?? const []).map((e) => GroupDef.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<Category>> categories({String? group}) async {
    final r = await _dio.get('/api/categories', queryParameters: {if (group != null && group.isNotEmpty) 'group': group});
    return (r.data as List).map((e) => Category.fromJson(e as Map<String, dynamic>)).toList();
  }

  // ---- shops ----
  Future<Paged<Shop>> shops({
    String? group,
    int? categoryId,
    String? q,
    String? city,
    String sort = 'hot',
    double? lat,
    double? lng,
    int page = 1,
    int pageSize = 20,
  }) async {
    final r = await _dio.get('/api/shops', queryParameters: {
      if (group != null && group.isNotEmpty) 'group': group,
      if (categoryId != null) 'category_id': categoryId,
      if (q != null && q.isNotEmpty) 'q': q,
      if (city != null && city.isNotEmpty) 'city': city,
      'sort': sort,
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
      'page': page,
      'page_size': pageSize,
    });
    return Paged.fromJson(r.data as Map<String, dynamic>, (j) => Shop.fromJson(j));
  }

  Future<List<Shop>> hotShops({String? group, int? categoryId, int limit = 10}) async {
    final r = await _dio.get('/api/shops/hot', queryParameters: {
      'limit': limit,
      if (group != null && group.isNotEmpty) 'group': group,
      if (categoryId != null) 'category_id': categoryId,
    });
    return (r.data as List).map((e) => Shop.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<MapMarker>> mapMarkers({String? group, int? categoryId}) async {
    final r = await _dio.get('/api/shops/map', queryParameters: {
      if (group != null && group.isNotEmpty) 'group': group,
      if (categoryId != null) 'category_id': categoryId,
    });
    return (r.data as List).map((e) => MapMarker.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Shop> shopDetail(int id) async {
    final r = await _dio.get('/api/shops/$id');
    return Shop.fromJson(r.data as Map<String, dynamic>);
  }

  Future<List<Shop>> similarShops(int id) async {
    final r = await _dio.get('/api/shops/$id/similar');
    return (r.data as List).map((e) => Shop.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Returns (shop, existing, pointsEarned) — the server answers with the existing shop when the Baidu POI
  /// was already added (then nothing is earned); a new place reports the points it just awarded.
  Future<(Shop, bool, PointsAward?)> createShop({
    required String name,
    required int categoryId,
    String address = '',
    String city = '',
    String district = '',
    double lat = 0,
    double lng = 0,
    String? baiduUid,
    String phone = '',
    String businessHours = '',
    String? visibility,
    Map<String, String>? meta,
  }) async {
    final r = await _dio.post('/api/shops', data: {
      'name': name,
      'category_id': categoryId,
      'address': address,
      'city': city,
      'district': district,
      'lat': lat,
      'lng': lng,
      'baidu_uid': baiduUid,
      'phone': phone,
      'business_hours': businessHours,
      if (visibility != null) 'visibility': visibility,
      if (meta != null) 'meta': meta,
    });
    final j = r.data as Map<String, dynamic>;
    return (Shop.fromJson(j['shop'] as Map<String, dynamic>), j['existing'] == true, PointsAward.fromJson(j['points']));
  }

  Future<void> updateShop(
    int id, {
    required String name,
    required int categoryId,
    String address = '',
    String? city,
    String? district,
    String phone = '',
    String businessHours = '',
    String? visibility,
    Map<String, String>? meta,
  }) async {
    await _dio.put('/api/shops/$id', data: {
      'name': name,
      'category_id': categoryId,
      'address': address,
      if (city != null) 'city': city,
      if (district != null) 'district': district,
      'phone': phone,
      'business_hours': businessHours,
      if (visibility != null) 'visibility': visibility,
      if (meta != null) 'meta': meta,
    });
  }

  Future<List<Map<String, String>>> uploadShopPhotos(int shopId, List<String> paths) async {
    final form = FormData.fromMap({'files': [for (final p in paths) await MultipartFile.fromFile(p)]});
    final r = await _dio.post('/api/shops/$shopId/photos', data: form);
    return (r.data as List).map((e) => {'path': e['path'].toString(), 'thumb': e['thumb'].toString()}).toList();
  }

  // ---- reviews ----
  Future<Paged<Review>> shopReviews(int shopId, {int page = 1, int pageSize = 20}) async {
    final r = await _dio.get('/api/shops/$shopId/reviews', queryParameters: {'page': page, 'page_size': pageSize});
    return Paged.fromJson(r.data as Map<String, dynamic>, (j) => Review.fromJson(j));
  }

  Future<List<Review>> latestReviews({String? group, int limit = 10}) async {
    final r = await _dio.get('/api/reviews/latest', queryParameters: {
      'limit': limit,
      if (group != null && group.isNotEmpty) 'group': group,
    });
    return (r.data as List).map((e) => Review.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Review> createReview(int shopId, {required String content, double? pricePerPerson}) async {
    final r = await _dio.post('/api/shops/$shopId/reviews', data: {'content': content, 'price_per_person': pricePerPerson});
    return Review.fromJson(r.data as Map<String, dynamic>);
  }

  Future<Review> updateReview(int id, {required String content, double? pricePerPerson}) async {
    final r = await _dio.put('/api/reviews/$id', data: {'content': content, 'price_per_person': pricePerPerson});
    return Review.fromJson(r.data as Map<String, dynamic>);
  }

  Future<void> deleteReview(int id) async {
    await _dio.delete('/api/reviews/$id');
  }

  Future<Review> uploadReviewPhotos(int reviewId, List<String> paths) async {
    final form = FormData.fromMap({'files': [for (final p in paths) await MultipartFile.fromFile(p)]});
    final r = await _dio.post('/api/reviews/$reviewId/photos', data: form);
    return Review.fromJson(r.data as Map<String, dynamic>);
  }

  Future<(bool, int)> toggleLike(int reviewId, bool currentlyLiked) async {
    final r = currentlyLiked ? await _dio.delete('/api/reviews/$reviewId/like') : await _dio.put('/api/reviews/$reviewId/like');
    final j = r.data as Map<String, dynamic>;
    return (j['liked'] == true, (j['like_count'] as int?) ?? 0);
  }

  Future<List<Map<String, dynamic>>> comments(int reviewId) async => ((await _dio.get('/api/reviews/$reviewId/comments')).data as List).cast<Map<String, dynamic>>();

  Future<Map<String, dynamic>> addComment(int reviewId, String content) async =>
      (await _dio.post('/api/reviews/$reviewId/comments', data: {'content': content})).data as Map<String, dynamic>;

  Future<void> deleteComment(int id) async => _dio.delete('/api/comments/$id');

  Future<Paged<Review>> userReviews(int userId, {int page = 1}) async {
    final r = await _dio.get('/api/users/$userId/reviews', queryParameters: {'page': page});
    return Paged.fromJson(r.data as Map<String, dynamic>, (j) => Review.fromJson(j));
  }

  // ---- favorites ----
  Future<String?> setFavorite(int shopId, String kind) async {
    final r = await _dio.put('/api/me/favorites/$shopId', data: {'kind': kind});
    return (r.data as Map<String, dynamic>)['favorited'] as String?;
  }

  Future<Paged<Shop>> favorites(String kind, {String? group}) async {
    final r = await _dio.get('/api/me/favorites', queryParameters: {
      'kind': kind,
      if (group != null && group.isNotEmpty) 'group': group,
      'page_size': 100,
    });
    return Paged.fromJson(r.data as Map<String, dynamic>, (j) => Shop.fromJson(j));
  }

  // ---- achievements ----
  Future<AchievementSummary> myAchievements() async => AchievementSummary.fromJson((await _dio.get('/api/me/achievements')).data as Map<String, dynamic>);

  Future<Leaderboard> leaderboard({int limit = 20}) async =>
      Leaderboard.fromJson((await _dio.get('/api/achievements/leaderboard', queryParameters: {'limit': limit})).data as Map<String, dynamic>);

  // ---- notifications ----
  Future<Map<String, dynamic>> notifications() async => (await _dio.get('/api/notifications')).data as Map<String, dynamic>;

  Future<void> markNotificationsRead([List<int>? ids]) async =>
      await _dio.post('/api/notifications/read', data: {'ids': ids});

  // ---- baidu ----
  Future<List<Poi>> searchPoi(String q, {String? city, double? lat, double? lng}) async {
    final r = await _dio.get('/api/baidu/place_search', queryParameters: {'q': q, if (city != null) 'city': city, if (lat != null) 'lat': lat, if (lng != null) 'lng': lng});
    final j = r.data as Map<String, dynamic>;
    return ((j['items'] as List?) ?? []).map((e) => Poi.fromJson(e as Map<String, dynamic>)).toList();
  }

  // ---- geo / share links ----
  /// Resolves an Amap / Baidu Maps share link; may return `pending` + `candidates` (Baidu POIs) for place-page links.
  Future<Map<String, dynamic>> importLink(String url) async =>
      (await _dio.post('/api/geo/import_link', data: {'url': url})).data as Map<String, dynamic>;

  /// Phone GPS (WGS-84) or Amap/Tencent (GCJ-02) coordinates -> BD-09 (what the app and Baidu map use).
  Future<({double lat, double lng})> convertCoords(double lat, double lng, {String coord = 'wgs84'}) async {
    final j = (await _dio.get('/api/geo/convert', queryParameters: {'lat': lat, 'lng': lng, 'coord': coord})).data as Map<String, dynamic>;
    return (lat: (j['lat'] as num).toDouble(), lng: (j['lng'] as num).toDouble());
  }

  Future<Map<String, dynamic>> reverseGeocode(double lat, double lng) async =>
      (await _dio.get('/api/geo/reverse_geocode', queryParameters: {'lat': lat, 'lng': lng})).data as Map<String, dynamic>;

  // ---- app updates ----
  Future<AppVersion?> checkUpdate(int versionCode) async {
    final r = await _dio.get('/api/app/latest', queryParameters: {'platform': 'android', 'version_code': versionCode});
    final j = r.data as Map<String, dynamic>;
    if (j['update_available'] != true || j['latest'] == null) return null;
    return AppVersion.fromJson(j['latest'] as Map<String, dynamic>);
  }
}

final apiServiceProvider = Provider<ApiService>((ref) => ApiService(ref.watch(apiClientProvider)));

// ---------------- read providers ----------------

final groupsProvider = FutureProvider<List<GroupDef>>((ref) => ref.watch(apiServiceProvider).groups());
final categoriesProvider = FutureProvider<List<Category>>((ref) => ref.watch(apiServiceProvider).categories());

GroupDef? findGroup(List<GroupDef>? groups, String? key) {
  if (groups == null || key == null) return null;
  for (final g in groups) {
    if (g.key == key) return g;
  }
  return null;
}

class ShopQuery {
  final String? group;
  final int? categoryId;
  final String q;
  final String city;
  final String sort;
  final int page;
  const ShopQuery({this.group, this.categoryId, this.q = '', this.city = '', this.sort = 'hot', this.page = 1});
  ShopQuery copyWith({
    String? group,
    bool clearGroup = false,
    int? categoryId,
    bool clearCategory = false,
    String? q,
    String? city,
    String? sort,
    int? page,
  }) =>
      ShopQuery(
        group: clearGroup ? null : (group ?? this.group),
        categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
        q: q ?? this.q,
        city: city ?? this.city,
        sort: sort ?? this.sort,
        page: page ?? this.page,
      );

  @override
  bool operator ==(Object other) =>
      other is ShopQuery && other.group == group && other.categoryId == categoryId && other.q == q && other.city == city && other.sort == sort && other.page == page;
  @override
  int get hashCode => Object.hash(group, categoryId, q, city, sort, page);
}

final shopsProvider = FutureProvider.autoDispose.family<Paged<Shop>, ShopQuery>((ref, query) => ref.watch(apiServiceProvider).shops(
      group: query.group,
      categoryId: query.categoryId,
      q: query.q,
      city: query.city,
      sort: query.sort,
      page: query.page,
    ));

/// group == null means all boards.
final hotShopsProvider = FutureProvider.autoDispose.family<List<Shop>, String?>((ref, group) => ref.watch(apiServiceProvider).hotShops(group: group));
final latestReviewsProvider = FutureProvider.autoDispose.family<List<Review>, String?>((ref, group) => ref.watch(apiServiceProvider).latestReviews(group: group));
final mapMarkersProvider = FutureProvider.autoDispose.family<List<MapMarker>, String?>((ref, group) => ref.watch(apiServiceProvider).mapMarkers(group: group));
final shopDetailProvider = FutureProvider.autoDispose.family<Shop, int>((ref, id) => ref.watch(apiServiceProvider).shopDetail(id));
final shopReviewsProvider = FutureProvider.autoDispose.family<Paged<Review>, (int, int)>((ref, key) => ref.watch(apiServiceProvider).shopReviews(key.$1, page: key.$2));
final similarProvider = FutureProvider.autoDispose.family<List<Shop>, int>((ref, id) => ref.watch(apiServiceProvider).similarShops(id));

// ---- auth-scoped providers: return empty data while logged out (never fire anonymous requests) ----
Map<String, dynamic> _emptyNotifications() => {"items": [], "unread_count": 0, "total": 0, "page": 1, "page_size": 30, "has_more": false};

final favoritesProvider = FutureProvider.autoDispose.family<Paged<Shop>, (String, String?)>((ref, key) async {
  if (!ref.watch(authControllerProvider).isLoggedIn) return const Paged(items: [], total: 0, page: 1, pageSize: 50, hasMore: false);
  return ref.watch(apiServiceProvider).favorites(key.$1, group: key.$2);
});
final myReviewsProvider = FutureProvider.autoDispose.family<Paged<Review>, int>((ref, page) async {
  if (!ref.watch(authControllerProvider).isLoggedIn) return const Paged(items: [], total: 0, page: 1, pageSize: 20, hasMore: false);
  return ref.watch(apiServiceProvider).userReviews(ref.watch(authUserIdProvider) ?? 0, page: page);
});
final notificationsProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  if (!ref.watch(authControllerProvider).isLoggedIn) return _emptyNotifications();
  return ref.watch(apiServiceProvider).notifications();
});

// ---- achievements (auth-scoped: an empty summary while logged out, never an anonymous request) ----
final achievementsProvider = FutureProvider.autoDispose<AchievementSummary>((ref) async {
  if (!ref.watch(authControllerProvider).isLoggedIn) return AchievementSummary.empty;
  return ref.watch(apiServiceProvider).myAchievements();
});
final leaderboardProvider = FutureProvider.autoDispose<Leaderboard>((ref) async {
  if (!ref.watch(authControllerProvider).isLoggedIn) return Leaderboard.empty;
  return ref.watch(apiServiceProvider).leaderboard();
});

/// Call after anything that can change points or titles: refreshes the achievements and the cached profile.
Future<void> refreshAchievements(WidgetRef ref) async {
  ref.invalidate(achievementsProvider);
  ref.invalidate(leaderboardProvider);
  ref.invalidate(notificationsProvider);
  try {
    await ref.read(authControllerProvider.notifier).refreshProfile();
  } catch (_) {
    // the profile cache is refreshed on the next launch anyway
  }
}

final authUserIdProvider = Provider<int?>((ref) => ref.watch(authControllerProvider.select((s) => s.user?.id)));

void invalidateShops(WidgetRef ref) {
  ref.invalidate(shopsProvider);
  ref.invalidate(hotShopsProvider);
  ref.invalidate(mapMarkersProvider);
  ref.invalidate(favoritesProvider);
}
