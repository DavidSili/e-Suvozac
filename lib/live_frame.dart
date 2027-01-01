import 'dart:typed_data';
import 'sign_reader.dart';

typedef PlaneData = ({Uint8List bytes, int row, int step});
typedef LiveFrame = ({
  int width,
  int height,
  Uint8List pixels,
  List<Ring> rings,
});

// Android YUV_420_888 can have padded rows and interleaved chroma.
typedef YuvFrame = ({int w, int h, int rotation, List<PlaneData> planes});
LiveFrame convertFrame(YuvFrame input) => _convert(input, true);
LiveFrame convertPixels(YuvFrame input) => _convert(input, false);
LiveFrame _convert(YuvFrame input, bool rings) {
  final (:w, :h, :rotation, :planes) = input;
  final [y, u, v] = planes;
  final width = rotation % 180 == 0 ? w : h;
  final height = rotation % 180 == 0 ? h : w;
  final pixels = Uint8List(w * h * 4);
  for (var j = 0; j < h; j++) {
    for (var i = 0; i < w; i++) {
      final l = 298 * (y.bytes[j * y.row + i * y.step] - 16);
      final a = u.bytes[(j ~/ 2) * u.row + (i ~/ 2) * u.step] - 128;
      final b = v.bytes[(j ~/ 2) * v.row + (i ~/ 2) * v.step] - 128;
      final pos =
          4 *
          switch (rotation) {
            0 => j * w + i,
            90 => i * h + h - 1 - j,
            180 => (h - 1 - j) * w + w - 1 - i,
            270 => (w - 1 - i) * h + j,
            _ => throw ArgumentError.value(rotation),
          };
      pixels[pos] = ((l + 409 * b + 128) >> 8).clamp(0, 255);
      pixels[pos + 1] = ((l - 100 * a - 208 * b + 128) >> 8).clamp(0, 255);
      pixels[pos + 2] = ((l + 516 * a + 128) >> 8).clamp(0, 255);
      pixels[pos + 3] = 255;
    }
  }
  return (
    pixels: pixels,
    width: width,
    height: height,
    rings: rings
        ? findRings((pixels: pixels, width: width, height: height))
        : <Ring>[],
  );
}

// Match by geometry even when OCR changes its mind about the number.
enum CaptureReason { interval, detection }

class RouteSampler {
  static const limit = Duration(minutes: 15);
  final _passes = LivePasses();
  int _last = -2000;

  bool due(int ms) => ms < limit.inMilliseconds && ms - _last >= 2000;

  CaptureReason? observe(List<Ring> rings, int ms, {bool newSign = false}) {
    if (ms >= limit.inMilliseconds) return null;
    // Track every frame, even when a periodic capture is already due.
    final detected = _passes.observe(rings, ms) || newSign;
    if (!detected && !due(ms)) return null;
    _last = ms;
    return detected ? CaptureReason.detection : CaptureReason.interval;
  }
}

class LivePasses {
  final _tracks = <_Track>[];
  bool observe(List<Ring> rings, int ms) {
    _tracks.removeWhere((t) => ms - t.last > 1600);
    final available = _tracks.toList();
    var capture = false;
    for (final ring in rings) {
      final x = ring.x + ring.width / 2, y = ring.y + ring.height / 2;
      _Track? best;
      var nearest = double.infinity;
      for (final t in available) {
        final dx = x - t.x, dy = y - t.y;
        final distance = dx * dx + dy * dy;
        final radius = (t.size + ring.width) * .65;
        if (distance <= radius * radius && distance < nearest) {
          nearest = distance;
          best = t;
        }
      }
      if (best == null) {
        _tracks.add(_Track(x, y, ring.width, ms));
      } else {
        available.remove(best);
        best
          ..x = x
          ..y = y
          ..size = ring.width
          ..last = ms;
        if (!best.saved) capture = true;
      }
    }
    if (capture) {
      for (final t in _tracks) {
        if (t.last == ms) t.saved = true;
      }
    }
    return capture;
  }
}

class _Track {
  _Track(this.x, this.y, this.size, this.last);
  double x, y;
  int size, last;
  bool saved = false;
}
