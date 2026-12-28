import 'dart:typed_data';
import 'package:e_suvozac/live_frame.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Rotacije zadnje kamere i dopuna na kraju reda', () {
    for (final (rotation, offset) in [(0, 0), (90, 1), (180, 7), (270, 6)]) {
      final f = convertFrame((
        w: 4,
        h: 2,
        rotation: rotation,
        planes: [
          (
            bytes: Uint8List.fromList([
              235,
              16,
              16,
              16,
              235,
              16,
              16,
              16,
              16,
              235,
            ]),
            row: 5,
            step: 1,
          ),
          for (var c = 0; c < 2; c++)
            (bytes: Uint8List.fromList([128, 0, 128, 0]), row: 4, step: 2),
        ],
      ));
      expect(f.width, rotation % 180 == 0 ? 4 : 2);
      for (var i = 0; i < 8; i++) {
        expect(f.pixels[4 * i], i == offset ? 255 : 0);
        expect(f.pixels[4 * i + 3], 255);
      }
    }
  });
  test('Crveni prsten u YUV kadru prolazi detekciju', () {
    final y = Uint8List(10000), u = Uint8List(2500), v = Uint8List(2500);
    for (var i = 0; i < y.length; i++) {
      final x = i % 100 - 50, dy = i ~/ 100 - 50;
      final radius = x * x + dy * dy;
      final red = radius >= 900 && radius <= 1600;
      final uv = i ~/ 200 * 50 + i % 100 ~/ 2;
      y[i] = red ? 82 : 235;
      u[uv] = red ? 90 : 128;
      v[uv] = red ? 240 : 128;
    }
    final f = convertFrame((
      w: 100,
      h: 100,
      rotation: 90,
      planes: [
        (bytes: y, row: 100, step: 1),
        (bytes: u, row: 50, step: 1),
        (bytes: v, row: 50, step: 1),
      ],
    ));
    expect(f.rings.single.width, closeTo(80, 3));
  });
  test('Ruta čuva detekciju između intervala i ponovo meri dve sekunde', () {
    final route = RouteSampler();
    const a = (x: 20, y: 10, width: 50, height: 50);
    expect(route.observe([], 0), CaptureReason.interval);
    expect(route.observe([a], 300), isNull);
    expect(route.observe([a], 600), CaptureReason.detection);
    expect(route.observe([a], 900), isNull);
    expect(route.observe([], 2000), isNull);
    expect(route.observe([], 2600), CaptureReason.interval);
    expect(route.observe([a], 4300), isNull);
    expect(route.observe([a], 4600), CaptureReason.detection);
    expect(route.observe([], 4850), isNull);
    expect(route.observe([], RouteSampler.limit.inMilliseconds), isNull);
  });
  test('Dve detekcije po prolasku, bez ponavljanja posle kratkog prekida', () {
    final t = LivePasses();
    const a = (x: 20, y: 10, width: 50, height: 50),
        b = (x: 25, y: 12, width: 57, height: 57);
    expect(t.observe([a], 0), isFalse);
    expect(t.observe([b], 300), isTrue);
    expect(t.observe([], 600), isFalse);
    expect(t.observe([b], 900), isFalse);
    expect(t.observe([a], 3000), isFalse);
    expect(t.observe([b], 3300), isTrue);
  });
}
