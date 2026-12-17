import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/auth.dart';
import '../core/device.dart';
import '../features/auth/login_page.dart';
import '../features/auth/splash_page.dart';
import '../features/favorites/favorites_tab.dart';
import '../features/home/home_tab.dart';
import '../features/home/shell.dart';
import '../features/map/map_tab.dart';
import '../features/me/achievements_page.dart';
import '../features/me/cache_page.dart';
import '../features/me/device_page.dart';
import '../features/me/edit_profile_page.dart';
import '../features/me/me_tab.dart';
import '../features/me/my_reviews_page.dart';
import '../features/messages/messages_tab.dart';
import '../features/reviews/write_review_page.dart';
import '../features/shops/poi_picker_page.dart';
import '../features/shops/shop_detail_page.dart';
import '../features/shops/shop_edit_page.dart';
import '../features/shops/shops_page.dart';

/// Navigator of the root router; `rootNavigatorKey.currentContext` stays valid across page changes
/// (used to show an award dialog on top of whatever page a save just navigated to).
final rootNavigatorKey = GlobalKey<NavigatorState>();
final _shellKey = GlobalKey<NavigatorState>();
final rootMessengerKey = GlobalKey<ScaffoldMessengerState>();

final routerProvider = Provider<GoRouter>((ref) {
  // Deliberately NOT watching authControllerProvider here: the router only needs to re-run its redirect
  // when login/logout happens (see _AuthRefresh). Watching the whole state would build a brand-new router
  // on every profile refresh (token refresh, saved profile, updated points) and reset the navigation stack.
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/home',
    refreshListenable: _AuthRefresh(ref),
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final loc = state.matchedLocation;
      final isPublic = loc == '/login' || loc == '/loading';
      if (!auth.initialized) return isPublic ? null : '/loading';
      if (loc == '/loading') return auth.isLoggedIn ? '/home' : '/login';
      if (!auth.isLoggedIn && !isPublic) return '/login';
      if (auth.isLoggedIn && loc == '/login') return '/home';
      // the server refused this device (not approved / unbound): only the device page is usable
      final device = ref.read(deviceStateProvider);
      if (auth.isLoggedIn && device.blocked) return loc == '/device' ? null : '/device';
      if (loc == '/device') return '/home';
      return null;
    },
    routes: [
      GoRoute(path: '/loading', builder: (_, __) => const SplashPage()),
      GoRoute(path: '/login', builder: (_, __) => const LoginPage()),
      ShellRoute(
        navigatorKey: _shellKey,
        builder: (_, __, child) => ShellScaffold(child: child),
        routes: [
          GoRoute(path: '/home', builder: (_, __) => const HomeTab(), routes: [
            GoRoute(path: 'shops', builder: (_, __) => const ShopsPage()),
          ]),
          GoRoute(path: '/map', builder: (_, __) => const MapTab()),
          GoRoute(path: '/favorites', builder: (_, __) => const FavoritesTab()),
          GoRoute(path: '/messages', builder: (_, __) => const MessagesTab()),
          GoRoute(path: '/me', builder: (_, __) => const MeTab(), routes: [
            GoRoute(path: 'reviews', builder: (_, __) => const MyReviewsPage()),
          ]),
        ],
      ),
      // static routes must precede the dynamic /shops/:id
      GoRoute(path: '/shops/new', builder: (_, s) => ShopEditPage(shopId: null, prefill: s.uri.queryParameters)),
      GoRoute(path: '/shops/:id', builder: (_, s) => ShopDetailPage(shopId: int.parse(s.pathParameters['id']!)), routes: [
        GoRoute(path: 'edit', builder: (_, s) => ShopEditPage(shopId: int.parse(s.pathParameters['id']!))),
        GoRoute(path: 'review', builder: (_, s) => WriteReviewPage(shopId: int.parse(s.pathParameters['id']!), fromNewShop: s.uri.queryParameters['from'] == 'new')),
      ]),
      GoRoute(path: '/reviews/:id/edit', builder: (_, s) {
        final q = s.uri.queryParameters;
        return WriteReviewPage(
          shopId: int.parse(q['shop_id'] ?? '0'),
          reviewId: int.parse(s.pathParameters['id']!),
          initialContent: q['content'] ?? '',
          initialPrice: double.tryParse(q['price'] ?? ''),
        );
      }),
      GoRoute(
        path: '/poi-picker',
        builder: (_, s) => PoiPickerPage(
          mode: s.uri.queryParameters['mode'] ?? 'review',
          initialGroup: s.uri.queryParameters['group'],
        ),
      ),
      GoRoute(path: '/me/edit', builder: (_, __) => const EditProfilePage()),
      GoRoute(path: '/me/achievements', builder: (_, __) => const AchievementsPage()),
      GoRoute(path: '/me/cache', builder: (_, __) => const CachePage()),
      GoRoute(path: '/device', builder: (_, __) => const DevicePage()),
    ],
  );
});

/// Lets go_router react to auth state changes and to the server refusing this device.
class _AuthRefresh extends ChangeNotifier {
  _AuthRefresh(Ref ref) {
    final subs = ref.listen(authControllerProvider.select((s) => (s.isLoggedIn, s.initialized)), (_, __) => notifyListeners());
    ref.onDispose(subs.close);
    final device = ref.listen(deviceStateProvider.select((s) => s.blocked), (_, __) => notifyListeners());
    ref.onDispose(device.close);
  }
}
