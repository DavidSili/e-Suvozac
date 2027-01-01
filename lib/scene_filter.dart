import 'dart:typed_data';
import 'live_frame.dart';
import 'sign_samples.dart';

// Keep a small brightness grid, never a reference to the previous camera buffer.
class SceneFilter {
  Uint8List? _last;
  Object? _view;
  List<SignCandidate> _signs = const [];

  bool hasNewSign(Iterable<SignCandidate> signs) {
    final available = _signs.toList();
    for (final sign in signs) {
      final index = available.indexWhere(
        (old) =>
            old.code == sign.code &&
            old.attributes['kmh'] == sign.attributes['kmh'] &&
            old.box.inflate(5).overlaps(sign.box),
      );
      if (index == -1) return true;
      available.removeAt(index);
    }
    return false;
  }

  // Called only for eligible writes. Keep the last accepted reference so
  // small camera movements accumulate instead of masking a slow departure.
  bool accept(
    LiveFrame frame,
    int orientation,
    List<SignCandidate> signs, {
    required num? speed,
    required bool newSign,
  }) {
    final view = (frame.width, frame.height, orientation);
    final next = _grid(frame);
    final last = _last;
    if (!newSign && view == _view && last != null) {
      final tolerance = speed == null
          ? 5
          : speed <= 3
          ? 9
          : 2;
      var shift = 0;
      for (var i = 0; i < next.length; i++) {
        shift += next[i] - last[i];
      }
      final offset = (shift / next.length).round().clamp(-10, 10);
      var difference = 0;
      for (var i = 0; i < next.length; i++) {
        difference += (next[i] - last[i] - offset).abs();
      }
      if (difference <= tolerance * next.length) return false;
    }
    _last = next;
    _view = view;
    _signs = signs.toList();
    return true;
  }

  static Uint8List _grid(LiveFrame f) {
    const cols = 32, rows = 24;
    final sums = Uint32List(cols * rows);
    final pixels = f.pixels;
    for (var y = 0; y < rows * 4; y++) {
      final line = ((y * 2 + 1) * f.height ~/ (rows * 8)) * f.width;
      for (var x = 0; x < cols * 4; x++) {
        final pos = (line + (x * 2 + 1) * f.width ~/ (cols * 8)) * 4;
        sums[(y ~/ 4) * cols + x ~/ 4] +=
            77 * pixels[pos] + 150 * pixels[pos + 1] + 29 * pixels[pos + 2];
      }
    }
    final result = Uint8List(sums.length);
    for (var i = 0; i < sums.length; i++) {
      result[i] = sums[i] >> 12;
    }
    return result;
  }
}
