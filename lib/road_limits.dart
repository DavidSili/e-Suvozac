import 'dart:math' as math;
import 'dart:typed_data';
import 'package:latlong2/latlong.dart';
import 'school.dart';

typedef RoadLimit = ({int kmh, String source, bool timed});

// Codes written by tool/roads.py. These defaults assume a passenger car.
RoadLimit? decodeLimit(int code, DateTime now, DateTime? entered) =>
    switch (code) {
      >= 1 && <= 130 => (timed: false, kmh: code, source: 'OSM · deonica'),
      131 => (timed: false, kmh: 50, source: 'Naselje'),
      132 => (timed: false, kmh: 80, source: 'Van naselja'),
      133 => (timed: false, kmh: 100, source: 'Motoput'),
      134 => (timed: false, kmh: 130, source: 'Auto-put'),
      135 => (timed: false, kmh: 50, source: 'Moguće naselje'),
      136 => (timed: false, kmh: 80, source: 'Moguć otvoren put'),
      >= 137 && <= 143 => _scheduledLimit(code, now, entered),
      >= 144 && <= 149 => _schoolLimit(code, now, entered),
      _ => null,
    };

RoadLimit? _schoolLimit(int code, DateTime now, DateTime? entered) {
  final base = switch (code) {
    144 => 50,
    145 => 40,
    146 => 80,
    147 || 148 => 60,
    _ => null,
  };
  final reduced = code == 146 || code == 147 ? 50 : 30;
  final phase = schoolPhase(now, entered ?? now);
  final speed = phase == null ? base : reduced;
  if (speed == null) return null;
  final caution = switch (phase) {
    SchoolPhase.morning => '\nDodatni oprez od 06:55.',
    SchoolPhase.evening => '\nDodatni oprez zbog ranijeg ulaska do 21:05.',
    _ => '',
  };
  final setting = base == null
      ? 'Položaj naselja nije potvrđen. Procena iz opreza'
      : reduced == 50
      ? 'Van naselja'
      : 'U naselju';
  return (
    kmh: speed,
    timed: true,
    source:
        'Zona škole · član 163 ZOBS-a\n$setting · $reduced km/h svakog dana od 07:00 do 21:00, osim ako znak određuje drugačije.$caution',
  );
}

RoadLimit _scheduledLimit(int code, DateTime now, DateTime? entered) {
  final (base, reduced, start, end, weekdays) = switch (code) {
    137 => (50, 30, 7, 21, false),
    138 => (40, 30, 7, 21, false),
    139 => (80, 50, 7, 21, false),
    140 => (60, 50, 7, 21, false),
    141 => (50, 30, 7, 15, false),
    142 => (50, 30, 7, 21, true),
    143 => (50, 30, 6, 21, true),
    _ => throw ArgumentError.value(code),
  };
  final phase = schoolPhase(
    now,
    entered ?? now,
    startHour: start,
    endHour: end,
    weekdaysOnly: weekdays,
  );
  final days = weekdays ? 'Od ponedeljka do petka' : 'Svakog dana';
  final caution = switch (phase) {
    SchoolPhase.morning => '\nDodatni oprez od 0${start - 1}:55.',
    SchoolPhase.evening => '\nDodatni oprez zbog ranijeg ulaska do $end:05.',
    _ => '',
  };
  return (
    timed: true,
    kmh: phase == null ? base : reduced,
    source:
        'OSM · $days od 0$start:00 do $end:00 važi $reduced km/h, inače $base km/h.$caution',
  );
}

/// Estimate course only after two consistent legs outside the GPS error range.
class RoadCourse {
  static const _distance = Distance(roundResult: false);
  LatLng? _anchor;
  double _error = 0;
  DateTime? _time;
  double? _previous;

  void reset() {
    _anchor = null;
    _time = null;
    _previous = null;
  }

  double? update(
    LatLng point,
    DateTime time,
    double accuracy,
    double speedMps,
  ) {
    if (!accuracy.isFinite ||
        accuracy < 0 ||
        accuracy > 10 ||
        !speedMps.isFinite ||
        speedMps < 1.5) {
      reset();
      return null;
    }
    final anchor = _anchor;
    double? result;
    if (anchor != null) {
      final seconds = time.difference(_time!).inMilliseconds / 1000;
      final meters = _distance(anchor, point);
      if (seconds > 0 &&
          seconds < 10 &&
          meters <= seconds * 55 + _error + accuracy) {
        if (meters < math.max(8, _error + accuracy + 2)) return null;
        final bearing = _distance.bearing(anchor, point) % 360;
        if (_previous != null &&
            ((bearing - _previous! + 180) % 360 - 180).abs() <= 25) {
          result = bearing;
        }
        _previous = bearing;
      } else {
        reset();
      }
    }
    _anchor = point;
    _error = accuracy;
    _time = time;
    return result;
  }
}

typedef _Node = (int, int);
typedef _Candidate = ({
  double distance,
  RoadLimit? limit,
  _Node from,
  _Node to,
  double along,
  double remaining,
});

class RoadTrack {
  static const _distance = Distance(roundResult: false);
  ({_Candidate segment, LatLng point, DateTime time, double accuracy})? _anchor;

  void reset() => _anchor = null;

  RoadLimit? _resolve(
    List<_Candidate> near,
    LatLng point,
    DateTime time,
    double accuracy,
  ) {
    final anchor = _anchor;
    if (anchor != null && time.isBefore(anchor.time)) return null;
    final best = near.first;
    if (near.length == 1) {
      _anchor = (segment: best, point: point, time: time, accuracy: accuracy);
      return best.limit;
    }
    final fallback = near.every((c) => c.limit?.kmh == best.limit?.kmh)
        ? best.limit
        : null;
    if (anchor == null) return fallback;
    final seconds = time.difference(anchor.time).inMilliseconds / 1000;
    final moved = _distance(anchor.point, point);
    final tolerance = accuracy + anchor.accuracy;
    if (seconds > 5 || moved > 55 * seconds + tolerance) {
      reset();
      return fallback;
    }
    // Only a unique fix renews the anchor. Ambiguity cannot sustain itself.
    final prev = anchor.segment;
    final connected = near.where((c) {
      if (prev.from == c.from && prev.to == c.to) {
        return c.along + tolerance >= prev.along;
      }
      return prev.to == c.from &&
          prev.from != c.to &&
          prev.remaining + c.along <= moved * 1.5 + tolerance;
    });
    if (connected.length != 1) return fallback;
    final match = connected.first;
    final limit = match.limit;
    if (limit == null ||
        match.distance > best.distance + 2 ||
        near.any((c) => c.limit == null || c.limit!.kmh < limit.kmh)) {
      return fallback;
    }
    return limit;
  }
}

class RoadIndex {
  RoadIndex(this.data) {
    if (data.getUint32(0) != 0x52533031) {
      throw const FormatException('Format mape');
    }
  }
  final ByteData data;
  static const cell = 2000;
  int _uint(int offset) => data.getUint32(offset, Endian.little);

  // The file has a sorted table of cell offsets followed by 10-byte segments.
  // Read only the current cell. Its edges overlap adjacent cells by 45 units.
  RoadLimit? lookup(
    LatLng point, {
    bool manualSchool = false,
    required double accuracy,
    double? heading,
    DateTime? at,
    DateTime? entered,
    RoadTrack? track,
    DateTime? fixTime,
  }) {
    final now = at ?? DateTime.now();
    if (heading == null ||
        accuracy > 10 ||
        !accuracy.isFinite ||
        accuracy < 0) {
      track?.reset();
      track = null;
    }
    if (!accuracy.isFinite || accuracy < 0 || accuracy > 20) return null;
    final lon = point.longitude * 100000, lat = point.latitude * 100000;
    final i = (lon / cell).floor(), j = (lat / cell).floor();
    final key = (i << 16) | j;
    final count = _uint(4);
    var low = 0, high = count;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (_uint(8 + mid * 8) < key) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    if (low == count || _uint(8 + low * 8) != key) {
      track?.reset();
      return null;
    }
    final start = _uint(12 + low * 8);
    final end = low + 1 < count ? _uint(20 + low * 8) : data.lengthInBytes;
    final x = lon - i * cell, y = lat - j * cell;
    final scale = 1.1132 * math.cos(point.latitude * math.pi / 180);
    final radius = math.max(9.0, accuracy + 4);
    final candidates = <_Candidate>[];
    for (var offset = start; offset < end; offset += 10) {
      final ax = (data.getInt16(offset, Endian.little) - x) * scale;
      final ay = (data.getInt16(offset + 2, Endian.little) - y) * 1.1132;
      final bx = (data.getInt16(offset + 4, Endian.little) - x) * scale;
      final by = (data.getInt16(offset + 6, Endian.little) - y) * 1.1132;
      if (math.min(ax, bx) > radius ||
          math.max(ax, bx) < -radius ||
          math.min(ay, by) > radius ||
          math.max(ay, by) < -radius) {
        continue;
      }
      final dx = bx - ax, dy = by - ay;
      final length2 = dx * dx + dy * dy;
      if (length2 == 0) continue;
      final t = (-(ax * dx + ay * dy) / length2).clamp(0.0, 1.0);
      final px = ax + t * dx, py = ay + t * dy;
      final distance = math.sqrt(px * px + py * py);
      if (distance > radius) continue;
      final forward = data.getUint8(offset + 8),
          back = data.getUint8(offset + 9);
      int code;
      var reverse = false;
      if (heading == null) {
        code = forward == 255
            ? back
            : back == 255 || back == forward
            ? forward
            : 0;
        if (code == 0 && (forward >= 144 || back >= 144)) {
          final f = decodeLimit(forward, now, entered);
          final b = decodeLimit(back, now, entered);
          if (f != null && f.kmh == b?.kmh) {
            code = forward >= 144 ? forward : back;
          }
        }
      } else {
        final bearing = math.atan2(dx, dy) * 180 / math.pi;
        final angle = ((heading - bearing + 180) % 360 - 180).abs();
        if (angle > 45 && angle < 135) continue;
        reverse = angle > 45;
        code = reverse ? back : forward;
        if (code == 255) continue;
      }
      // Absolute index coordinates identify shared endpoints across cells.
      final a = (
        i * cell + data.getInt16(offset, Endian.little),
        j * cell + data.getInt16(offset + 2, Endian.little),
      );
      final b = (
        i * cell + data.getInt16(offset + 4, Endian.little),
        j * cell + data.getInt16(offset + 6, Endian.little),
      );
      final length = math.sqrt(length2);
      candidates.add((
        from: reverse ? b : a,
        to: reverse ? a : b,
        along: (reverse ? 1 - t : t) * length,
        remaining: (reverse ? t : 1 - t) * length,
        distance: distance,
        // The manual tracker applies the school limit and its own entry time.
        limit: decodeLimit(
          manualSchool && code >= 141 && code <= 143 ? 50 : code,
          now,
          entered,
        ),
      ));
    }
    if (candidates.isEmpty) {
      track?.reset();
      return null;
    }
    candidates.sort((a, b) => a.distance.compareTo(b.distance));
    final best = candidates.first;
    final threshold = best.distance + math.max(4.0, accuracy);
    if (track != null) {
      return track._resolve(
        candidates.takeWhile((c) => c.distance <= threshold).toList(),
        point,
        fixTime ?? now,
        accuracy,
      );
    }
    for (final other in candidates.skip(1)) {
      if (other.distance > threshold) break;
      if (other.limit?.kmh != best.limit?.kmh) return null;
    }
    return best.limit;
  }
}
