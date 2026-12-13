import 'package:flutter/material.dart';
import 'package:flutter_baidu_mapapi_base/flutter_baidu_mapapi_base.dart' show BMFCoordinate;
import 'package:flutter_baidu_mapapi_map/flutter_baidu_mapapi_map.dart';

import '../../core/theme.dart';

/// Builds board-colored and privacy-aware Baidu map markers with required PNG icon assets.
/// Note: flutter_baidu_mapapi_map drops markers silently on Android when both `icon` and `iconData` are empty.
class BFMarkerShim {
  static String assetFor({String? group, bool isPrivate = false}) {
    if (isPrivate) return 'assets/markers/pin_private.png';
    switch (group) {
      case 'food':
        return 'assets/markers/pin_food.png';
      case 'play':
        return 'assets/markers/pin_play.png';
      case 'source':
        return 'assets/markers/pin_source.png';
      case 'life':
        return 'assets/markers/pin_life.png';
      default:
        return 'assets/markers/pin_food.png';
    }
  }

  static BMFMarker marker(
    double lat,
    double lng,
    String title, {
    String? identifier,
    String? group,
    bool isPrivate = false,
    bool showTitle = true,
    double scale = 1.0,
  }) {
    final shortTitle = title.length > 12 ? '${title.substring(0, 12)}…' : title;
    final accent = isPrivate ? XZColors.privateInk : XZColors.forGroup(group);
    return BMFMarker.icon(
      position: BMFCoordinate(lat, lng),
      icon: assetFor(group: group, isPrivate: isPrivate),
      title: title,
      identifier: identifier,
      scaleX: scale,
      scaleY: scale,
      anchorX: 0.5,
      anchorY: 1.0,
      titleOptions: showTitle
          ? BMFTitleOptions(
              text: shortTitle,
              fontSize: 30,
              fontColor: Colors.white,
              bgColor: accent.withValues(alpha: 0.90),
              titleAnchorX: 0.5,
              titleAnchorY: 1.0,
              titleXOffset: 0,
              titleYOffset: -8,
            )
          : null,
    );
  }
}
