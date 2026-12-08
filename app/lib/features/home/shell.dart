import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';

/// Bottom navigation shell shared by the five top-level tabs.
class ShellScaffold extends ConsumerWidget {
  final Widget child;
  const ShellScaffold({super.key, required this.child});

  static const _tabs = [
    (path: '/home', label: '首页', icon: Icons.home_outlined, active: Icons.home),
    (path: '/map', label: '地图', icon: Icons.map_outlined, active: Icons.map),
    (path: '/favorites', label: '想去', icon: Icons.bookmark_border, active: Icons.bookmark),
    (path: '/messages', label: '消息', icon: Icons.notifications_none, active: Icons.notifications),
    (path: '/me', label: '我的', icon: Icons.person_outline, active: Icons.person),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = GoRouterState.of(context).uri.toString();
    var index = _tabs.indexWhere((t) => location == t.path || (t.path == '/home' && location.startsWith('/home/')));
    if (index < 0) index = 0;
    final unread = ref.watch(notificationsProvider).value?['unread_count'] as int? ?? 0;
    return Scaffold(
      body: child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => context.go(_tabs[i].path),
        destinations: [
          for (final t in _tabs)
            NavigationDestination(
              icon: Stack(clipBehavior: Clip.none, children: [
                Icon(t.icon),
                if (t.path == '/messages' && unread > 0)
                  Positioned(
                    right: -4,
                    top: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(color: XZColors.primary, borderRadius: BorderRadius.circular(999)),
                      child: Text(unread > 99 ? '99+' : '$unread', style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold)),
                    ),
                  ),
              ]),
              selectedIcon: Icon(t.active, color: XZColors.primary),
              label: t.label,
            ),
        ],
      ),
    );
  }
}
