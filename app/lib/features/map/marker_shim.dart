import 'package:flutter_baidu_mapapi_base/flutter_baidu_mapapi_base.dart' show BMFCoordinate;
import 'package:flutter_baidu_mapapi_map/flutter_baidu_mapapi_map.dart';

/// Small helper so call sites don't need the deprecated BMFMarker constructor.
class BFMarkerShim {
  static BMFMarker marker(double lat, double lng, String title, {String? identifier, double scale = 1}) {
    return BMFMarker( // ignore: deprecated_member_use
      position: BMFCoordinate(lat, lng),
      title: title,
      identifier: identifier,
      scaleX: scale,
      scaleY: scale,
      anchorX: 0.5,
      anchorY: 1.0,
    );
  }
}
