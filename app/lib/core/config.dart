/// Build-time configuration.
///
/// Pass with: --dart-define=XZ_API_BASE=https://xz.justbuy.cloud
/// (debug builds default to the production URL; override with the LAN address of a dev server)
class AppConfig {
  static const String apiBase = String.fromEnvironment(
    'XZ_API_BASE',
    defaultValue: 'https://xz.justbuy.cloud',
  );

  static String mediaUrl(String? path) {
    if (path == null || path.isEmpty) return '';
    if (path.startsWith('http')) return path;
    return '$apiBase$path';
  }

  static bool get isDebugBuild => bool.fromEnvironment('dart.vm.product') == false;
}
