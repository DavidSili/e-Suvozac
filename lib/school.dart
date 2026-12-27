import 'dart:math';
import 'package:latlong2/latlong.dart';
import 'package:timezone/timezone.dart' as tz;
import 'road_mark.dart';

enum SchoolPhase { morning, regular, evening }

SchoolPhase? schoolPhase(
  DateTime now,
  DateTime entered, {
  int startHour = 7,
  int endHour = 21,
  bool weekdaysOnly = false,
}) {
  final zone = tz.getLocation('Europe/Belgrade');
  final local = tz.TZDateTime.from(now, zone);
  final minutes = local.hour * 60 + local.minute;
  if (weekdaysOnly && local.weekday > DateTime.friday) return null;
  final start = startHour * 60, end = endHour * 60;
  if (minutes < start - 5 || minutes >= end + 5 || entered.isAfter(now)) {
    return null;
  }
  if (minutes < start) return SchoolPhase.morning;
  if (minutes < end) return SchoolPhase.regular;
  final cutoff = tz.TZDateTime(
    zone,
    local.year,
    local.month,
    local.day,
    endHour,
  );
  return entered.isBefore(cutoff) ? SchoolPhase.evening : null;
}

class SchoolTracker {
  static const defaultRadiusKm = 2.0;
  double radiusKm = defaultRadiusKm;
  static const _distance = Distance(roundResult: false);
  ({RoadMark mark, DateTime entered})? active;
  bool get inSchoolZone => active != null;

  void observeSign(RoadMark sign, DateTime time) {
    if (sign.sign == SchoolSign.exit) {
      active = null;
    } else if (sign.sign == SchoolSign.entry && sign.schoolSpeed != null) {
      active ??= (mark: sign, entered: time);
    }
  }

  final _approaches = <RoadMark, ({double along, double lateral})>{};
  final _anchors = <RoadMark, ({double along, DateTime time})>{};
  DateTime? _last;
  void resetMotion() {
    _approaches.clear();
    _anchors.clear();
    _last = null;
  }

  void update(
    List<RoadMark> marks,
    LatLng fix,
    DateTime time,
    double accuracy,
  ) {
    if (_last != null &&
        time.difference(_last!) >= const Duration(seconds: 10)) {
      resetMotion();
    }
    if (accuracy > 20) {
      resetMotion();
      return;
    }
    _last = time;
    if (!marks.contains(active?.mark)) active = null;
    _approaches.removeWhere((m, _) => !marks.contains(m));
    for (final m in marks) {
      if (m.sign != null && m.bearing != null) {
        _checkSign(m, fix, time, accuracy);
        continue;
      }
      // Legacy straight segments keep their original boundaries.
      if (m.schoolSpeed == null || m.end == null) continue;
      final origin = m.point;
      final scale = 111320 * cos(origin.latitude * pi / 180);
      final dx = (m.end!.longitude - origin.longitude) * scale;
      final dy = (m.end!.latitude - origin.latitude) * 111320;
      final length = sqrt(dx * dx + dy * dy);
      if (length < 20) continue;
      final x = (fix.longitude - origin.longitude) * scale;
      final y = (fix.latitude - origin.latitude) * 111320;
      final along = (x * dx + y * dy) / length;
      final lateral = (x * dy - y * dx).abs() / length;
      final anchor = _anchors[m];
      if (lateral > 18 || along >= length || along < -40) {
        if (active?.mark == m) active = null;
        _anchors.remove(m);
        continue;
      }
      if (along < 0 && active?.mark == m) active = null;
      if (anchor == null ||
          along < anchor.along - 8 ||
          (along < 0 && along < anchor.along)) {
        if (active?.mark == m) active = null;
        _anchors[m] = (along: along, time: time);
      } else if (along >= 0 && along - anchor.along >= max(8, accuracy)) {
        active ??= (mark: m, entered: anchor.along >= 0 ? anchor.time : time);
        _anchors[m] = (along: along, time: time);
      }
    }
    final entry = active;
    if (entry != null && _distance(entry.mark.point, fix) >= radiusKm * 1000) {
      active = null;
    }
  }

  void _checkSign(RoadMark m, LatLng fix, DateTime time, double accuracy) {
    final angle = m.bearing! * pi / 180;
    final x =
        (fix.longitude - m.point.longitude) *
        111320 *
        cos(m.point.latitude * pi / 180);
    final y = (fix.latitude - m.point.latitude) * 111320;
    final along = x * sin(angle) + y * cos(angle);
    final lateral = x * cos(angle) - y * sin(angle);
    if (lateral.abs() > 15 || along.abs() > 60) {
      _approaches.remove(m);
      return;
    }
    // Require observations on both sides, moving in the signed direction.
    final threshold = max(4.0, accuracy / 2);
    if (along <= -threshold) {
      _approaches[m] = (along: along, lateral: lateral);
      return;
    }
    if (along < threshold) return;
    final before = _approaches.remove(m);
    if (before == null ||
        (lateral - before.lateral).abs() > along - before.along) {
      return;
    }
    observeSign(m, time);
  }
}
