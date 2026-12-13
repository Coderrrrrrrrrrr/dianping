import 'package:flutter/material.dart';

class XZColors {
  static const primary = Color(0xFFE8491B);
  static const primaryDark = Color(0xFFB8350F);
  static const soft = Color(0xFFFFEEE6);
  static const accent = Color(0xFFFFB703);
  static const bg = Color(0xFFF7F7F8);
  static const ink = Color(0xFF1F2430);
  // Board theme colors (mirror server/app/groups.py)
  static const food = Color(0xFFF0623A);
  static const play = Color(0xFF2E9E6B);
  static const source = Color(0xFF8E6BD6);
  static const life = Color(0xFF2F86C9);
  static const privateSoft = Color(0xFFF3EEFD);
  static const privateInk = Color(0xFF6B46C1);

  static Color parseHex(String? hex, {Color fallback = primary}) {
    if (hex == null || hex.isEmpty) return fallback;
    final clean = hex.replaceFirst('#', '').trim();
    if (clean.length == 6) {
      final v = int.tryParse('FF$clean', radix: 16);
      if (v != null) return Color(v);
    }
    return fallback;
  }

  static Color forGroup(String? group, {String? hex}) {
    if (hex != null && hex.isNotEmpty) return parseHex(hex, fallback: forGroup(group));
    switch (group) {
      case 'food':
        return food;
      case 'play':
        return play;
      case 'source':
        return source;
      case 'life':
        return life;
      default:
        return primary;
    }
  }

  static IconData iconForGroup(String? group) {
    switch (group) {
      case 'food':
        return Icons.restaurant_outlined;
      case 'play':
        return Icons.explore_outlined;
      case 'source':
        return Icons.eco_outlined;
      case 'life':
        return Icons.handyman_outlined;
      default:
        return Icons.place_outlined;
    }
  }

  static String emojiForGroup(String? group) {
    switch (group) {
      case 'food':
        return '🍽️';
      case 'play':
        return '🎡';
      case 'source':
        return '🌿';
      case 'life':
        return '🔧';
      default:
        return '📍';
    }
  }

  static String nameForGroup(String? group) {
    switch (group) {
      case 'food':
        return '吃喝';
      case 'play':
        return '玩乐';
      case 'source':
        return '溯源';
      case 'life':
        return '实用';
      default:
        return '地点';
    }
  }
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: XZColors.primary,
    primary: XZColors.primary,
    brightness: Brightness.light,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: XZColors.bg,
    fontFamily: 'sans-serif',
    appBarTheme: const AppBarTheme(
      backgroundColor: XZColors.bg,
      foregroundColor: XZColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      centerTitle: true,
      titleTextStyle: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: XZColors.ink),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: XZColors.soft,
      height: 62,
      labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 11)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: XZColors.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 46),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: XZColors.primary,
        side: const BorderSide(color: XZColors.primary),
        minimumSize: const Size(48, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: XZColors.primary)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: XZColors.primary, width: 1.5)),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: Colors.grey.shade200)),
      margin: EdgeInsets.zero,
    ),
    dividerTheme: DividerThemeData(color: Colors.grey.shade200, thickness: 1, space: 1),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: XZColors.soft,
      disabledColor: Colors.grey.shade200,
      labelStyle: const TextStyle(fontSize: 13, color: XZColors.ink),
      secondaryLabelStyle: const TextStyle(fontSize: 13, color: XZColors.primaryDark),
      side: BorderSide(color: Colors.grey.shade300),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
