import 'dart:math' as math;
import 'dart:typed_data';

typedef Ring = ({int x, int y, int width, int height});

int? readSpeed(String text) {
  final value = text.trim();
  if (!RegExp(r'^(?:[1-9]0|1[0-3]0)$').hasMatch(value)) return null;
  return int.parse(value);
}

// Bound connected red pixels, then check ring coverage and the pale interior.
List<Ring> findRings(({Uint8List pixels, int width, int height}) frame) {
  final (:pixels, :width, :height) = frame;
  var sum = 0, samples = 0;
  for (var i = 0; i + 2 < pixels.length; i += 4 * 251) {
    sum += pixels[i] + 2 * pixels[i + 1] + pixels[i + 2];
    samples++;
  }
  final dim = sum < 4 * 85 * samples;
  final red = Uint8List(width * height);
  for (var i = 0; i < red.length; i++) {
    final r = pixels[4 * i], g = pixels[4 * i + 1], b = pixels[4 * i + 2];
    if ((r > 85 && r > 1.45 * g && r > 1.35 * b) ||
        (dim &&
            r >= 45 &&
            r - g >= 22 &&
            r - b >= 20 &&
            r > 1.65 * g &&
            r > 1.55 * b)) {
      red[i] = 1;
    }
  }
  final rings = <Ring>[];
  final queue = Int32List(red.length);
  for (var start = 0; start < red.length; start++) {
    if (red[start] != 1) continue;
    var left = start % width, right = left, top = start ~/ width, bottom = top;
    queue[0] = start;
    red[start] = 2;
    var count = 1;
    for (var head = 0; head < count; head++) {
      final p = queue[head], x = p % width, y = p ~/ width;
      left = math.min(left, x);
      right = math.max(right, x);
      top = math.min(top, y);
      bottom = math.max(bottom, y);
      for (var j = math.max(0, y - 1); j <= math.min(height - 1, y + 1); j++) {
        for (var k = math.max(0, x - 1); k <= math.min(width - 1, x + 1); k++) {
          final next = j * width + k;
          if (red[next] == 1) {
            red[next] = 2;
            queue[count++] = next;
          }
        }
      }
    }
    final w = right - left + 1, h = bottom - top + 1;
    if (w < 40 ||
        h < 40 ||
        w / h < .78 ||
        w / h > 1.23 ||
        count < w * h * .1 ||
        count > w * h * .52) {
      continue;
    }
    var rim = 0, pale = 0, corners = 0;
    for (var i = 0; i < 32; i++) {
      final angle = math.pi * i / 16;
      int at(double radius) =>
          (top + (h - 1) * (.5 + radius * math.sin(angle))).round() * width +
          (left + (w - 1) * (.5 + radius * math.cos(angle))).round();
      if (red[at(.45)] != 0 || red[at(.41)] != 0) rim++;
      final inner = 4 * at(.29);
      final threshold = dim ? 65 : 120;
      if (pixels[inner] > threshold &&
          pixels[inner + 1] > threshold &&
          pixels[inner + 2] > threshold) {
        pale++;
      }
      if (i % 8 == 4 && red[at(.61)] != 0) corners++;
    }
    if (rim >= 25 && pale >= 15 && corners <= 1) {
      rings.add((x: left, y: top, width: w, height: h));
    }
  }
  rings.sort((a, b) => b.width.compareTo(a.width));
  return rings.take(5).toList();
}
