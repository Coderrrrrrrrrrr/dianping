import 'package:flutter/material.dart';
import 'package:flutter_baidu_mapapi_map/flutter_baidu_mapapi_map.dart';

/// Hosts a [BMFMapWidget] with an explicit size taken from the layout.
///
/// The native texture view is created at the size of its first frame and does not
/// reliably re-layout afterwards on Android 8/9, which left a 270px strip of map at the
/// top of the screen. Creating it one frame late with the final size fixes that; a
/// size change recreates the view.
class SizedBaiduMap extends StatefulWidget {
  final BMFMapOptions mapOptions;
  final void Function(BMFMapController controller) onCreated;

  const SizedBaiduMap({super.key, required this.mapOptions, required this.onCreated});

  @override
  State<SizedBaiduMap> createState() => _SizedBaiduMapState();
}

class _SizedBaiduMapState extends State<SizedBaiduMap> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    // Keep the plugin's default TextureMapView (its SurfaceMapView path did not deliver any touches on a Galaxy S8).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth.isFinite ? c.maxWidth : MediaQuery.sizeOf(context).width;
        final h = c.maxHeight.isFinite ? c.maxHeight : MediaQuery.sizeOf(context).height;
        if (!_ready) return const SizedBox.expand();
        return SizedBox(
          key: ValueKey('bmf-${w.round()}x${h.round()}'),
          width: w,
          height: h,
          child: BMFMapWidget(onBMFMapCreated: widget.onCreated, mapOptions: widget.mapOptions),
        );
      },
    );
  }
}
