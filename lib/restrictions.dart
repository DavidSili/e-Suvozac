import 'dart:math' as math;
import 'dart:typed_data';
import 'package:latlong2/latlong.dart';
import 'road_mark.dart';
import 'road_limits.dart';

double _angle(double a, double b) => ((a - b + 180) % 360 - 180).abs();
const _distance = Distance(roundResult: false);

class Junction {
  const Junction(this.point, this.arms);
  final LatLng point;
  final List<int> arms;
  int? arm(double direction) {
    int? closest;
    var error = 23.0;
    for (final arm in arms) {
      final delta = _angle(arm.toDouble(), direction);
      if (delta < error) {
        error = delta;
        closest = arm;
      }
    }
    return closest;
  }
}

class JunctionIndex {
  final ByteData data;
  final _cells = <int, ({int start, int end})>{};
  JunctionIndex(this.data) {
    if (data.getUint32(0) != 0x4a435431) throw const FormatException('JCT1');
    final n = data.getUint32(4, Endian.little);
    var pos = 8;
    for (var i = 0; i < n; i++) {
      final key = data.getUint32(pos, Endian.little);
      final length = data.getUint32(pos + 4, Endian.little);
      pos += 8;
      _cells[key] = (start: pos, end: pos + length);
      pos += length;
    }
    if (pos != data.lengthInBytes) {
      throw const FormatException('Neispravan indeks raskrsnica');
    }
  }

  Iterable<Junction> near(LatLng fix) sync* {
    final x = fix.longitude * 100000, y = fix.latitude * 100000;
    for (
      var i = ((x - 100) / 1000).floor();
      i <= ((x + 100) / 1000).floor();
      i++
    ) {
      for (
        var j = ((y - 100) / 1000).floor();
        j <= ((y + 100) / 1000).floor();
        j++
      ) {
        final cell = _cells[(i << 16) | j];
        if (cell == null) continue;
        for (var p = cell.start; p < cell.end;) {
          final lon = i * 1000 + data.getUint16(p, Endian.little);
          final lat = j * 1000 + data.getUint16(p + 2, Endian.little);
          final n = data.getUint8(p + 4);
          p += 5;
          if ((lon - x).abs() < 100 && (lat - y).abs() < 100) {
            yield Junction(
              LatLng(lat / 100000, lon / 100000),
              List.generate(n, (k) => data.getUint8(p + k) * 2),
            );
          }
          p += n;
        }
      }
    }
  }
}

class Restrictions {
  RoadMark? limit, ban;
  final _before = <RoadMark, ({double along, double lateral})>{};
  final _arrivals = <LatLng, int>{};
  final _reached = <LatLng>{};
  DateTime? _last;
  LatLng? _previous;

  void reset() {
    _before.clear();
    _arrivals.clear();
    _reached.clear();
    _last = null;
    _previous = null;
    limit = ban = null;
  }

  void retain(List<RoadMark> marks) {
    if (!marks.contains(limit)) limit = null;
    if (!marks.contains(ban)) ban = null;
    _before.removeWhere((m, _) => !marks.contains(m));
  }

  void pass(RoadMark m) {
    switch (m.kind) {
      case Kind.limit:
        final value = int.tryParse(m.detail);
        if (value != null && value > 0 && value <= 130) limit = m;
      case Kind.noPassing:
        ban = m;
      case Kind.endLimit:
        if (limit?.detail == m.detail) limit = null;
      case Kind.endPassing:
        ban = null;
      case Kind.endAll:
        limit = ban = null;
      default:
        break;
    }
  }

  RoadLimit? effective(RoadLimit? mapped) {
    final manual = int.tryParse(limit?.detail ?? '');
    if (manual == null) return mapped;
    if (mapped != null && mapped.kmh < manual) return mapped;
    return (kmh: manual, source: 'Sačuvan znak', timed: false);
  }

  void update(
    List<RoadMark> marks,
    Iterable<Junction> junctions,
    LatLng fix,
    DateTime time,
    double accuracy,
  ) {
    final previous = _previous;
    if (!accuracy.isFinite || accuracy > 20) {
      reset();
      return;
    }
    if (_last != null && !time.isAfter(_last!)) return;
    if (previous != null &&
        (time.difference(_last!).inSeconds >= 10 ||
            _distance(previous, fix) > 90)) {
      reset();
    }
    _last = time;
    retain(marks);
    // Order crossings along the path, even when one GPS interval contains
    // both a junction and a new sign on its far side.
    final events = <({double remaining, RoadMark? sign})>[];
    final nearby = <LatLng>{};
    for (final j in junctions) {
      final d = _distance(j.point, fix);
      if (d > 65) continue;
      nearby.add(j.point);
      final arm = j.arm(_distance.bearing(j.point, fix));
      final incoming = _arrivals[j.point];
      if (incoming != null) {
        if (d <= 10) _reached.add(j.point);
        if (d >= 12 && arm != null && arm != incoming) {
          var crossed = _reached.contains(j.point);
          if (!crossed && _previous != null) {
            final a = _distance(j.point, _previous!);
            final b = _distance(_previous!, fix);
            final angle = _angle(
              _distance.bearing(j.point, _previous!),
              _distance.bearing(j.point, fix),
            );
            crossed =
                b > 0 &&
                angle > 120 &&
                a * d * math.sin(angle * math.pi / 180) / b <= 9;
          }
          if (crossed) events.add((remaining: d, sign: null));
          _reached.remove(j.point);
        }
      }
      if (d >= 12 && arm != null) {
        _arrivals[j.point] = arm;
        _reached.remove(j.point);
      }
    }
    _arrivals.removeWhere((p, _) => !nearby.contains(p));
    _reached.removeWhere((p) => !nearby.contains(p));
    for (final m in marks) {
      if (!m.kind.restriction || m.bearing == null) continue;
      final d = _distance(m.point, fix);
      final angle =
          (_distance.bearing(m.point, fix) - m.bearing!) * math.pi / 180;
      final along = d * math.cos(angle), lateral = d * math.sin(angle);
      final threshold = math.max(4.0, accuracy / 2);
      if (d > 65 || lateral.abs() > 12) {
        _before.remove(m);
      } else if (along <= -threshold) {
        _before[m] = (along: along, lateral: lateral);
      } else if (along >= threshold) {
        final start = _before.remove(m);
        if (start != null &&
            (lateral - start.lateral).abs() <= along - start.along) {
          events.add((remaining: along, sign: m));
        }
      }
    }
    events.sort((a, b) => b.remaining.compareTo(a.remaining));
    for (final event in events) {
      if (event.sign == null) {
        limit = ban = null;
      } else {
        pass(event.sign!);
      }
    }
    _previous = fix;
  }
}

class OverspeedWarning {
  int? _limit;
  bool _warned = false;
  int _samples = 0;
  bool update(int? speed, int? limit) {
    if (limit != _limit || speed == null || limit == null || speed <= limit) {
      _samples = 0;
      _warned = false;
      _limit = limit;
    }
    if (speed == null || limit == null || speed <= limit || _warned) {
      return false;
    }
    if (++_samples < 2) return false;
    _warned = true;
    return true;
  }
}
