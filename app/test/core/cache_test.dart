import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xiaozhong_dianping/core/cache.dart';

void main() {
  const versions = {'categories': 3, 'groups': {'food': 7, 'play': 2}, 'cats': {'12': 9}};

  group('CacheScope', () {
    test('board, category and all-boards versions', () {
      expect(const CacheScope.board('food').verOf(versions), 7);
      expect(const CacheScope.board('life').verOf(versions), 0); // never changed since the beginning
      expect(const CacheScope.category(12).verOf(versions), 9);
      expect(CacheScope.all.verOf(versions), 9);
      expect(CacheScope.categories.verOf(versions), 3, reason: 'the board / category tree has its own counter');
    });

    test('a change in any board moves the all-boards version', () {
      final after = CacheScope.all.verOf({...versions, 'groups': {'food': 7, 'play': 3}});
      expect(after, CacheScope.all.verOf(versions) + 1);
    });
  });

  test('only whole-board / whole-category first pages are cacheable', () {
    expect(shopsCacheable(page: 1), isTrue);
    expect(shopsCacheable(q: '  ', city: '', page: 1), isTrue);
    expect(shopsCacheable(q: '面', page: 1), isFalse);
    expect(shopsCacheable(city: '昆明', page: 1), isFalse);
    expect(shopsCacheable(page: 2), isFalse);
    expect(shopsCacheable(lat: 25, lng: 102, page: 1), isFalse);
  });

  test('cache keys carry the board so the management page can group them', () {
    expect(shopsCacheKey(group: 'food'), 'shops|g=food|c=0|s=hot');
    expect(shopsCacheKey(categoryId: 12, sort: 'new'), 'shops|g=all|c=12|s=new');
    expect(hotCacheKey(group: 'play'), 'hot|g=play|c=0');
    expect(mapCacheKey(null), 'map|g=all');
    expect(latestCacheKey('life'), 'latest|g=life');
    expect(RegExp(r'\|g=([^|]*)').firstMatch('shops|g=all|c=12|s=new')!.group(1), 'all');
  });

  group('CacheStore', () {
    late Directory tmp;
    late CacheStore store;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('xz-cache-test');
      store = CacheStore(tmp);
    });

    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('write, read, list and clear one board', () async {
      await store.write(5, const CacheEntry(key: 'shops|g=food|c=0|s=hot', ver: 3, savedAt: 10, data: {'items': [{'id': 1}, {'id': 2}], 'total': 2}));
      await store.write(5, const CacheEntry(key: 'map|g=all', ver: null, savedAt: 20, data: [{'kind': 'place', 'id': 1}, {'kind': 'private_city'}]));

      final e = await store.read(5, 'shops|g=food|c=0|s=hot');
      expect(e!.ver, 3);
      expect(e.savedAt, 10);
      expect(e.placeCount, 2);
      expect(e.bytes, greaterThan(0));

      expect(await store.read(5, 'missing'), isNull);
      expect(await store.read(6, 'shops|g=food|c=0|s=hot'), isNull, reason: 'saved copies are per account');

      final keys = (await store.list(5)).map((x) => x.key);
      expect(keys, unorderedEquals(['shops|g=food|c=0|s=hot', 'map|g=all']));
      expect((await store.list(5)).firstWhere((x) => x.key == 'map|g=all').placeCount, 1, reason: 'a private-city cluster marker is not a place');

      final removed = await store.clear(5, where: (k) => RegExp(r'\|g=food(?:\||$)').hasMatch(k));
      expect(removed, 1);
      expect((await store.list(5)).map((x) => x.key), ['map|g=all']);
      expect(await store.clear(5), 1);
      expect(await store.list(5), isEmpty);
    });

    test('a corrupt or half-written file is a cache miss', () async {
      await store.write(5, const CacheEntry(key: 'k', ver: 1, savedAt: 1, data: {'a': 1}));
      await File('${store.dirFor(5).path}${Platform.pathSeparator}k.json').writeAsString('{not json');
      expect(await store.read(5, 'k'), isNull);
    });
  });
}
