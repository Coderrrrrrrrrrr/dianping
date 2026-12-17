import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'core/device.dart';
import 'core/router.dart';
import 'core/theme.dart';
import 'features/updates/update_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // the installation id must exist before the first API call (device whitelist, DESIGN.md §13)
  var version = '';
  try {
    version = (await PackageInfo.fromPlatform()).version;
  } catch (_) {}
  await Device.load(appVersion: version);
  runApp(const ProviderScope(child: XiaoZhongApp()));
}

class XiaoZhongApp extends ConsumerStatefulWidget {
  const XiaoZhongApp({super.key});

  @override
  ConsumerState<XiaoZhongApp> createState() => _XiaoZhongAppState();
}

class _XiaoZhongAppState extends ConsumerState<XiaoZhongApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(updateControllerProvider.notifier).checkOnLaunch(context);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(updateControllerProvider.notifier).checkOnResume(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: '小众点评',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      routerConfig: router,
      scaffoldMessengerKey: rootMessengerKey,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}
