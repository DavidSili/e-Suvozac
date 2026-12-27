import 'package:latlong2/latlong.dart';
import 'road_mark.dart';

typedef DistanceAlert = ({RoadMark mark, int meters});

class ApproachTracker {
  static const _distance = Distance(roundResult: false);
  LatLng? _anchor;
  LatLng? _last;
  DateTime? _time;
  List<DistanceAlert> alerts = [];

  void reset() {
    _anchor = _last = null;
    _time = null;
    alerts = [];
  }

  void update(
    List<RoadMark> marks,
    LatLng fix,
    DateTime time, {
    required double accuracy,
    double? heading,
    double? speedMps,
  }) {
    if (_time != null && !time.isAfter(_time!)) return;
    if (!accuracy.isFinite || accuracy > 20) {
      reset();
      return;
    }
    final previous = _last;
    final anchor = _anchor;
    final stationary = speedMps != null && speedMps >= 0 && speedMps < 0.5;
    if (anchor == null ||
        previous == null ||
        stationary ||
        time.difference(_time!) >= const Duration(seconds: 10) ||
        _distance(previous, fix) > 100) {
      alerts = [];
      _anchor = _last = fix;
      _time = time;
      return;
    }
    _last = fix;
    _time = time;
    // Accumulate small steps before inferring a bearing from noisy GPS fixes.
    final moved = _distance(anchor, fix) >= (accuracy / 2).clamp(2.0, 6.0);
    final course = heading ?? (moved ? _distance.bearing(anchor, fix) : null);
    final visible = alerts.map((a) => a.mark).toSet();
    alerts = nearby(fix, marks, heading: course).where((item) {
      final m = item.mark;
      final d = _distance(fix, m.point);
      if (d < 1 || d > _distance(previous, m.point)) return false;
      // One GPS step can cross the sign but end closer than it started.
      if (course != null &&
          ((_distance.bearing(fix, m.point) - course + 180) % 360 - 180)
                  .abs() >=
              90) {
        return false;
      }
      return moved ? d < _distance(anchor, m.point) : visible.contains(m);
    }).toList();
    if (moved) _anchor = fix;
  }
}
