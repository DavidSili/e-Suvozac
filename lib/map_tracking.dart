import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

class MapTracking {
  bool enabled = true;
  MapCamera? _multiStart;
  bool _scaledOrRotated = false;

  void setEnabled(bool value) {
    enabled = value;
    _multiStart = null;
  }

  void followPosition(MapController map, LatLng position) {
    if (enabled && _multiStart == null) map.move(position, map.camera.zoom);
  }

  // Zooming around a cursor or a pinch focal point also changes the center.
  // Wait for the whole two-finger gesture before treating it as a pan.
  void handle(MapEvent event) {
    if (!enabled) return;
    if (event.source == MapEventSource.dragStart ||
        event.source == MapEventSource.onDrag) {
      setEnabled(false);
      return;
    }
    if (event is MapEventMoveStart &&
        event.source == MapEventSource.multiFingerGestureStart &&
        _multiStart == null) {
      _multiStart = event.camera;
      _scaledOrRotated = false;
    }
    final start = _multiStart;
    if (start == null) return;
    final camera = event.camera;
    _scaledOrRotated |=
        (camera.zoom - start.zoom).abs() > 0.04 ||
        (camera.rotation - start.rotation).abs() > 2;
    if (event is MapEventMoveEnd) {
      final distance =
          (start.latLngToScreenOffset(camera.center) -
                  start.latLngToScreenOffset(start.center))
              .distance;
      if (!_scaledOrRotated && distance > 12) enabled = false;
      _multiStart = null;
    }
  }

  bool needsCenter(MapCamera camera, LatLng position) {
    if (!enabled || _multiStart != null) return false;
    final size = camera.nonRotatedSize;
    final point = camera.latLngToScreenOffset(position);
    return !(Offset.zero & size).deflate(15).contains(point);
  }
}

class MapFollowButton extends StatelessWidget {
  const MapFollowButton({
    super.key,
    required this.active,
    required this.onPressed,
  });
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Material(
    shape: const CircleBorder(),
    color: active ? Colors.blue.shade700 : Colors.white,
    elevation: 3,
    child: Semantics(
      toggled: active,
      child: IconButton(
        tooltip: active ? 'Isključi praćenje' : 'Centriraj i prati lokaciju',
        onPressed: onPressed,
        icon: Icon(
          active ? Icons.my_location : Icons.location_searching,
          color: active ? Colors.white : Colors.teal.shade800,
        ),
      ),
    ),
  );
}
