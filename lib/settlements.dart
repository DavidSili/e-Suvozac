import 'dart:math' as math;
import 'package:latlong2/latlong.dart';
import 'road_limits.dart';

typedef _Sign = ({LatLng point, double bearing, bool inside});

class SettlementTracker {
  static const _distance = Distance(roundResult: false);
  final _cells = <(int, int), List<_Sign>>{};
  final _before = <_Sign, ({LatLng point, DateTime time})>{};
  LatLng? _last;
  DateTime? _time;
  _Sign? _recent;
  bool? get inside => _recent?.inside;

  SettlementTracker(String data) {
    for (final row in data.split('\n')) {
      if (row.trim().isEmpty) continue;
      final fields = row.trim().split(',');
      final p = LatLng(double.parse(fields[0]), double.parse(fields[1]));
      (_cells[_key(p)] ??= []).add((
        point: p,
        bearing: double.parse(fields[2]),
        inside: fields[3] == '1',
      ));
    }
  }

  (int, int) _key(LatLng p) =>
      ((p.latitude * 100).floor(), (p.longitude * 100).floor());

  void reset() {
    _last = null;
    _time = null;
    _recent = null;
    _before.clear();
  }

  void update(LatLng point, DateTime time, double accuracy) {
    if (!accuracy.isFinite || accuracy < 0 || accuracy > 10) {
      reset();
      return;
    }
    if (_time != null) {
      final dt = time.difference(_time!).inMilliseconds / 1000;
      if (dt <= 0) return;
      if (dt >= 10 || _distance(_last!, point) > 55 * dt + 15) reset();
    }
    _last = point;
    _time = time;
    if (_recent != null && _distance(_recent!.point, point) > 300) {
      _recent = null;
    }
    _before.removeWhere(
      (s, a) =>
          time.difference(a.time).inSeconds >= 8 ||
          _distance(s.point, point) > 80,
    );
    final (x, y) = _key(point);
    final crossed = <_Sign>[];
    for (var i = x - 1; i <= x + 1; i++) {
      for (var j = y - 1; j <= y + 1; j++) {
        for (final s in _cells[(i, j)] ?? const <_Sign>[]) {
          final d = _distance(s.point, point);
          if (d > 80) continue;
          final angle =
              (_distance.bearing(s.point, point) - s.bearing) * math.pi / 180;
          if ((d * math.sin(angle)).abs() > 8) {
            _before.remove(s);
            continue;
          }
          final along = d * math.cos(angle);
          final threshold = math.max(5.0, accuracy);
          if (along <= -threshold) _before[s] = (point: point, time: time);
          if (along < threshold) continue;
          final from = _before.remove(s);
          if (from == null) continue;
          final delta =
              (_distance.bearing(from.point, point) - s.bearing + 180) % 360 -
              180;
          if (delta.abs() <= 25) crossed.add(s);
        }
      }
    }
    if (crossed.isNotEmpty) {
      _recent = crossed.every((s) => s.inside == crossed.first.inside)
          ? crossed.first
          : null;
    }
  }

  RoadLimit? apply(RoadLimit? road) {
    if (inside == true &&
        (road?.source == 'Moguć otvoren put' ||
            road?.source == 'Moguće naselje')) {
      return (kmh: 50, source: 'OSM · ulazak u naselje', timed: false);
    }
    return road;
  }
}
