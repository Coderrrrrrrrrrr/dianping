/// This installation's identity for the server's device whitelist (DESIGN.md §13) and the state the API
/// reported for it.
///
/// The id is a random value generated once and kept in encrypted storage: it names this installation, not
/// the handset (no IMEI or similar is read). Clearing the app's data or reinstalling gives a new id, which
/// the server treats as a new device that needs approval, exactly like a new phone.
import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class DeviceInfo {
  final String id;
  final String androidId; // what the system reports for this app / user / device combination
  final String model; // "brand model", for the admin to recognise the device
  final String appVersion;
  const DeviceInfo({required this.id, this.androidId = '', this.model = '', this.appVersion = ''});

  Map<String, String> get headers => {
        'X-Device-Id': id,
        if (androidId.isNotEmpty) 'X-Android-Id': androidId,
        if (model.isNotEmpty) 'X-Device-Model': model,
        if (appVersion.isNotEmpty) 'X-App-Version': appVersion,
      };
}

class Device {
  static const _storage = FlutterSecureStorage();
  static DeviceInfo? _info;

  static DeviceInfo? get info => _info;

  /// Must have completed before the first API call (main() awaits it).
  static Future<DeviceInfo> load({String appVersion = ''}) async {
    if (_info != null) return _info!;
    var id = (await _storage.read(key: 'xz_device_id')) ?? '';
    if (id.isEmpty) {
      id = _newId();
      await _storage.write(key: 'xz_device_id', value: id);
    }
    var androidId = '';
    var model = '';
    try {
      final android = await DeviceInfoPlugin().androidInfo;
      androidId = android.id;
      model = '${android.brand} ${android.model}'.trim();
    } catch (_) {
      // no device info (unsupported platform): the installation id alone is enough
    }
    return _info = DeviceInfo(id: id, androidId: androidId, model: model, appVersion: appVersion);
  }

  static String _newId() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40; // uuid v4
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}${h.substring(9, 13)}${h.substring(14, 18)}${h.substring(19, 23)}${h.substring(24, 36)}';
  }
}

enum DeviceStatus { ok, pending, revoked }

class DeviceState {
  final DeviceStatus status;
  final String message;
  const DeviceState({this.status = DeviceStatus.ok, this.message = ''});
  bool get blocked => status != DeviceStatus.ok;
}

class DeviceStateNotifier extends Notifier<DeviceState> {
  @override
  DeviceState build() => const DeviceState();

  void blocked(DeviceStatus status, String message) => state = DeviceState(status: status, message: message);
  void clear() => state = const DeviceState();
}

/// Set by the API client when the server refuses this device; the router shows `/device` while it is blocked.
final deviceStateProvider = NotifierProvider<DeviceStateNotifier, DeviceState>(DeviceStateNotifier.new);

/// The `detail.code` values the server uses when it refuses a device (see server/app/devices.py).
DeviceStatus? deviceErrorOf(dynamic data) {
  final detail = data is Map ? data['detail'] : null;
  if (detail is! Map) return null;
  final code = detail['code'];
  if (code == 'DEVICE_PENDING') return DeviceStatus.pending;
  if (code == 'DEVICE_REVOKED') return DeviceStatus.revoked;
  return null;
}
