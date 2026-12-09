/// Plain data classes mirroring the server's JSON (see server/app/schemas.py).
class User {
  final int id;
  final String nickname;
  final String? avatar;
  final String bio;
  final String? createdAt;
  // private fields (only present for the current user)
  final String? username;
  final String? realName;
  final String? phone;
  final String? wechat;
  final bool isAdmin;
  final int reviewCount;

  const User({
    required this.id,
    required this.nickname,
    this.avatar,
    this.bio = '',
    this.createdAt,
    this.username,
    this.realName,
    this.phone,
    this.wechat,
    this.isAdmin = false,
    this.reviewCount = 0,
  });

  factory User.fromJson(Map<String, dynamic> j) => User(
        id: j['id'] as int,
        nickname: (j['nickname'] as String?) ?? '用户',
        avatar: j['avatar'] as String?,
        bio: (j['bio'] as String?) ?? '',
        createdAt: j['created_at'] as String?,
        username: j['username'] as String?,
        realName: j['real_name'] as String?,
        phone: j['phone'] as String?,
        wechat: j['wechat'] as String?,
        isAdmin: (j['is_admin'] as bool?) ?? false,
        reviewCount: (j['review_count'] as int?) ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'nickname': nickname,
        'avatar': avatar,
        'bio': bio,
        'created_at': createdAt,
        'username': username,
        'real_name': realName,
        'phone': phone,
        'wechat': wechat,
        'is_admin': isAdmin,
        'review_count': reviewCount,
      };
}

class Category {
  final int id;
  final String name;
  final String emoji;
  final List<String> dims;

  const Category({required this.id, required this.name, required this.emoji, required this.dims});

  factory Category.fromJson(Map<String, dynamic> j) => Category(
        id: j['id'] as int,
        name: j['name'] as String,
        emoji: (j['emoji'] as String?) ?? '📍',
        dims: ((j['dims'] as List?) ?? []).cast<String>(),
      );
}

class Shop {
  final int id;
  final String name;
  final String? cover;
  final String? coverThumb;
  final Category? category;
  final String address;
  final String city;
  final String district;
  final double lat;
  final double lng;
  final double? aiScore;
  final Map<String, dynamic> aiDims;
  final List<String> tags;
  final int reviewCount;
  final int favoriteCount;
  final int? distanceM;
  // detail only
  final String? phone;
  final String? businessHours;
  final List<Map<String, String>> photos;
  final String? favorited; // want | been | null
  final int? myReviewId;
  final List<String> allTags;
  final List<String>? sharedTags; // similar-shops response
  final int aiPending; // detail only: reviews still waiting for the AI score

  const Shop({
    required this.id,
    required this.name,
    this.cover,
    this.coverThumb,
    this.category,
    this.address = '',
    this.city = '',
    this.district = '',
    this.lat = 0,
    this.lng = 0,
    this.aiScore,
    this.aiDims = const {},
    this.tags = const [],
    this.reviewCount = 0,
    this.favoriteCount = 0,
    this.distanceM,
    this.phone,
    this.businessHours,
    this.photos = const [],
    this.favorited,
    this.myReviewId,
    this.allTags = const [],
    this.sharedTags,
    this.aiPending = 0,
  });

  factory Shop.fromJson(Map<String, dynamic> j) {
    final dims = (j['ai_dims'] as Map?) ?? const {};
    return Shop(
      id: j['id'] as int,
      name: j['name'] as String,
      cover: j['cover'] as String?,
      coverThumb: j['cover_thumb'] as String?,
      category: j['category'] == null ? null : Category.fromJson(j['category'] as Map<String, dynamic>),
      address: (j['address'] as String?) ?? '',
      city: (j['city'] as String?) ?? '',
      district: (j['district'] as String?) ?? '',
      lat: ((j['lat'] as num?) ?? 0).toDouble(),
      lng: ((j['lng'] as num?) ?? 0).toDouble(),
      aiScore: (j['ai_score'] as num?)?.toDouble(),
      aiDims: dims.map((k, v) => MapEntry(k.toString(), v)),
      tags: ((j['tags'] as List?) ?? []).cast<String>(),
      reviewCount: (j['review_count'] as int?) ?? 0,
      favoriteCount: (j['favorite_count'] as int?) ?? 0,
      distanceM: (j['distance_m'] as num?)?.toInt(),
      phone: j['phone'] as String?,
      businessHours: j['business_hours'] as String?,
      photos: ((j['photos'] as List?) ?? [])
          .map((e) => {'path': (e['path'] ?? '').toString(), 'thumb': (e['thumb'] ?? '').toString()})
          .toList(),
      favorited: j['favorited'] as String?,
      myReviewId: j['my_review_id'] as int?,
      allTags: ((j['all_tags'] as List?) ?? []).cast<String>(),
      sharedTags: (j['shared_tags'] as List?)?.cast<String>(),
      aiPending: (j['ai_pending'] as int?) ?? 0,
    );
  }

  Shop copyWith({int? distanceM}) => Shop(
        id: id,
        name: name,
        cover: cover,
        coverThumb: coverThumb,
        category: category,
        address: address,
        city: city,
        district: district,
        lat: lat,
        lng: lng,
        aiScore: aiScore,
        aiDims: aiDims,
        tags: tags,
        reviewCount: reviewCount,
        favoriteCount: favoriteCount,
        distanceM: distanceM ?? this.distanceM,
        phone: phone,
        businessHours: businessHours,
        photos: photos,
        favorited: favorited,
        myReviewId: myReviewId,
        allTags: allTags,
        sharedTags: sharedTags,
        aiPending: aiPending,
      );
}

class MapMarker {
  final int id;
  final String name;
  final double lat;
  final double lng;
  final double? aiScore;
  final int reviewCount;
  final String district;
  final String address;

  const MapMarker({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    this.aiScore,
    this.reviewCount = 0,
    this.district = '',
    this.address = '',
  });

  factory MapMarker.fromJson(Map<String, dynamic> j) => MapMarker(
        id: j['id'] as int,
        name: j['name'] as String,
        lat: ((j['lat'] as num?) ?? 0).toDouble(),
        lng: ((j['lng'] as num?) ?? 0).toDouble(),
        aiScore: (j['ai_score'] as num?)?.toDouble(),
        reviewCount: (j['review_count'] as int?) ?? 0,
        district: (j['district'] as String?) ?? '',
        address: (j['address'] as String?) ?? '',
      );
}

class Review {
  final int id;
  final Map<String, dynamic>? shop;
  final User author;
  final String content;
  final double? pricePerPerson;
  final List<Map<String, String>> photos;
  final String aiStatus; // pending | done | failed
  final double? aiScore;
  final Map<String, dynamic> aiDims;
  final List<String> aiTags;
  final double? aiPrice;
  final List<String> aiFlags;
  final bool aiOverridden;
  final int likeCount;
  final int commentCount;
  final bool liked;
  final bool canEdit;
  final String createdAt;

  const Review({
    required this.id,
    this.shop,
    required this.author,
    required this.content,
    this.pricePerPerson,
    this.photos = const [],
    this.aiStatus = 'pending',
    this.aiScore,
    this.aiDims = const {},
    this.aiTags = const [],
    this.aiPrice,
    this.aiFlags = const [],
    this.aiOverridden = false,
    this.likeCount = 0,
    this.commentCount = 0,
    this.liked = false,
    this.canEdit = false,
    this.createdAt = '',
  });

  factory Review.fromJson(Map<String, dynamic> j) => Review(
        id: j['id'] as int,
        shop: j['shop'] == null ? null : Map<String, dynamic>.from(j['shop'] as Map),
        author: User.fromJson(j['author'] as Map<String, dynamic>),
        content: (j['content'] as String?) ?? '',
        pricePerPerson: (j['price_per_person'] as num?)?.toDouble(),
        photos: ((j['photos'] as List?) ?? [])
            .map((e) => {'path': (e['path'] ?? '').toString(), 'thumb': (e['thumb'] ?? '').toString()})
            .toList(),
        aiStatus: (j['ai_status'] as String?) ?? 'pending',
        aiScore: (j['ai_score'] as num?)?.toDouble(),
        aiDims: ((j['ai_dims'] as Map?) ?? const {}).map((k, v) => MapEntry(k.toString(), v)),
        aiTags: ((j['ai_tags'] as List?) ?? []).cast<String>(),
        aiPrice: (j['ai_price'] as num?)?.toDouble(),
        aiFlags: ((j['ai_flags'] as List?) ?? []).cast<String>(),
        aiOverridden: (j['ai_overridden'] as bool?) ?? false,
        likeCount: (j['like_count'] as int?) ?? 0,
        commentCount: (j['comment_count'] as int?) ?? 0,
        liked: (j['liked'] as bool?) ?? false,
        canEdit: (j['can_edit'] as bool?) ?? false,
        createdAt: (j['created_at'] as String?) ?? '',
      );

  Review copyWith({String? aiStatus, double? aiScore, Map<String, dynamic>? aiDims, List<String>? aiTags, int? likeCount, bool? liked, int? commentCount, String? content}) =>
      Review(
        id: id,
        shop: shop,
        author: author,
        content: content ?? this.content,
        pricePerPerson: pricePerPerson,
        photos: photos,
        aiStatus: aiStatus ?? this.aiStatus,
        aiScore: aiScore ?? this.aiScore,
        aiDims: aiDims ?? this.aiDims,
        aiTags: aiTags ?? this.aiTags,
        aiPrice: aiPrice,
        aiFlags: aiFlags,
        aiOverridden: aiOverridden,
        likeCount: likeCount ?? this.likeCount,
        commentCount: commentCount ?? this.commentCount,
        liked: liked ?? this.liked,
        canEdit: canEdit,
        createdAt: createdAt,
      );
}

class Paged<T> {
  final List<T> items;
  final int total;
  final int page;
  final int pageSize;
  final bool hasMore;

  const Paged({required this.items, required this.total, required this.page, required this.pageSize, required this.hasMore});

  factory Paged.fromJson(Map<String, dynamic> j, T Function(Map<String, dynamic>) fromJson) => Paged(
        items: ((j['items'] as List?) ?? []).map((e) => fromJson(e as Map<String, dynamic>)).toList(),
        total: (j['total'] as int?) ?? 0,
        page: (j['page'] as int?) ?? 1,
        pageSize: (j['page_size'] as int?) ?? 20,
        hasMore: (j['has_more'] as bool?) ?? false,
      );
}

class AppNotification {
  final int id;
  final String type;
  final User? actor;
  final int reviewId;
  final Map<String, dynamic>? shop;
  final String preview;
  final bool isRead;
  final String createdAt;

  const AppNotification({
    required this.id,
    required this.type,
    this.actor,
    required this.reviewId,
    this.shop,
    this.preview = '',
    this.isRead = false,
    this.createdAt = '',
  });

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
        id: j['id'] as int,
        type: (j['type'] as String?) ?? 'like',
        actor: j['actor'] == null ? null : User.fromJson(j['actor'] as Map<String, dynamic>),
        reviewId: (j['review_id'] as int?) ?? 0,
        shop: j['shop'] == null ? null : Map<String, dynamic>.from(j['shop'] as Map),
        preview: (j['preview'] as String?) ?? '',
        isRead: (j['is_read'] as bool?) ?? false,
        createdAt: (j['created_at'] as String?) ?? '',
      );
}

class Poi {
  final String name;
  final String address;
  final String city;
  final String district;
  final double? lat;
  final double? lng;
  final String? uid;
  final String? phone;

  const Poi({
    required this.name,
    this.address = '',
    this.city = '',
    this.district = '',
    this.lat,
    this.lng,
    this.uid,
    this.phone,
  });

  factory Poi.fromJson(Map<String, dynamic> j) => Poi(
        name: (j['name'] ?? '').toString(),
        address: (j['address'] ?? '').toString(),
        city: (j['city'] ?? '').toString(),
        district: (j['district'] ?? '').toString(),
        lat: (j['lat'] as num?)?.toDouble(),
        lng: (j['lng'] as num?)?.toDouble(),
        uid: j['uid']?.toString(),
        phone: j['phone']?.toString(),
      );
}

class AppVersion {
  final String versionName;
  final int versionCode;
  final String notes;
  final String url;
  final int size;
  final String sha256;
  final bool isForce;

  const AppVersion({
    required this.versionName,
    required this.versionCode,
    required this.notes,
    required this.url,
    required this.size,
    this.sha256 = '',
    required this.isForce,
  });

  factory AppVersion.fromJson(Map<String, dynamic> j) => AppVersion(
        versionName: (j['version_name'] ?? '').toString(),
        versionCode: (j['version_code'] as int?) ?? 0,
        notes: (j['notes'] ?? '').toString(),
        url: (j['url'] ?? '').toString(),
        size: (j['size'] as int?) ?? 0,
        sha256: (j['sha256'] ?? '').toString(),
        isForce: (j['is_force'] as bool?) ?? false,
      );
}
