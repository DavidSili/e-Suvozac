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
      137 => switch (schoolPhase(now, entered ?? now)) {
        SchoolPhase.morning => (
          timed: true,
          kmh: 30,
          source: 'Oprez pre 07:00',
        ),
        SchoolPhase.evening => (timed: true, kmh: 30, source: 'Oprez do 21:05'),
        SchoolPhase.regular => (timed: true, kmh: 30, source: 'OSM · 07–21 h'),
        _ => (timed: true, kmh: 50, source: 'OSM · 21–07 h'),
      },
      _ => null,
    };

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
    required double accuracy,
    double? heading,
    DateTime? at,
    DateTime? entered,
  }) {
    final now = at ?? DateTime.now();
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
    if (low == count || _uint(8 + low * 8) != key) return null;
    final start = _uint(12 + low * 8);
    final end = low + 1 < count ? _uint(20 + low * 8) : data.lengthInBytes;
    final x = lon - i * cell, y = lat - j * cell;
    final scale = 1.1132 * math.cos(point.latitude * math.pi / 180);
    final radius = math.max(9.0, accuracy + 4);
    final candidates = <({double distance, RoadLimit? limit})>[];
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
      if (heading == null) {
        code = forward == 255
            ? back
            : back == 255 || back == forward
            ? forward
            : 0;
      } else {
        final bearing = math.atan2(dx, dy) * 180 / math.pi;
        final angle = ((heading - bearing + 180) % 360 - 180).abs();
        if (angle > 45 && angle < 135) continue;
        code = angle <= 45 ? forward : back;
        if (code == 255) continue;
      }
      candidates.add((
        distance: distance,
        limit: decodeLimit(code, now, entered),
      ));
    }
    if (candidates.isEmpty) return null;
    candidates.sort((a, b) => a.distance.compareTo(b.distance));
    final best = candidates.first;
    for (final other in candidates.skip(1)) {
      if (other.distance > best.distance + math.max(4.0, accuracy)) break;
      if (other.limit?.kmh != best.limit?.kmh) return null;
    }
    return best.limit;
  }
}
