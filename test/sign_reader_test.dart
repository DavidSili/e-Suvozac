import 'dart:typed_data';
import 'package:e_suvozac/sign_reader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Taman obod sa svetlijim centrom prolazi, crvena svetla ne', () {
    final pixels = Uint8List(100 * 100 * 4);
    for (final center in [92, 15]) {
      for (var i = 0; i < 10000; i++) {
        final x = i % 100 - 50, y = i ~/ 100 - 50, d = x * x + y * y;
        final ring = d <= 1600 && d >= 900;
        final background = d < 900 ? center : 12;
        pixels[4 * i] = ring ? 64 : background;
        pixels[4 * i + 1] = pixels[4 * i + 2] = ring ? 21 : background;
        pixels[4 * i + 3] = 255;
      }
      expect(
        findRings((pixels: pixels, width: 100, height: 100)).length,
        center == 92 ? 1 : 0,
      );
    }
  });
  test('Prihvata samo jednu podržanu brzinu', () {
    for (var speed = 10; speed <= 130; speed += 10) {
      expect(readSpeed(' $speed\n'), speed);
    }
    for (final value in [
      '0',
      '140',
      '30 50',
      '5O',
      '-30',
      '30 km',
      '3',
      '030',
      '',
    ]) {
      expect(readSpeed(value), isNull);
    }
  });
  test('Prepoznaje prsten, odbacuje kvadrat i pun krug', () {
    final pixels = Uint8List(300 * 100 * 4)..fillRange(0, 300 * 100 * 4, 255);
    for (var x = 0; x < 300; x++) {
      for (var y = 0; y < 100; y++) {
        final dx = (x % 100 - 50).abs(), dy = (y - 50).abs();
        final r2 = dx * dx + dy * dy;
        final red = x < 100
            ? r2 <= 1600 && r2 >= 900
            : x < 200
            ? dx <= 40 && dy <= 40 && (dx >= 30 || dy >= 30)
            : r2 <= 1600;
        if (red) {
          final offset = (y * 300 + x) * 4;
          pixels[offset + 1] = pixels[offset + 2] = 0;
        }
      }
    }
    expect(findRings((pixels: pixels, width: 300, height: 100)), [
      (x: 10, y: 10, width: 81, height: 81),
    ]);
  });
}
