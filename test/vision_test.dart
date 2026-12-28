import 'dart:typed_data';
import 'dart:ui';
import 'package:e_suvozac/vision.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const size = Size(200, 100);
  Float32List row(double id, double score, double x) =>
      Float32List.fromList([id, score, x, 50, 30, 30]);
  test('STOP menja zabranu ulaska samo kada je natpis na crvenoj podlozi', () {
    final items = decodeObjects(Detector.yolo23, [row(5, .88, 50)], size);
    final pixels = Uint8List(200 * 100 * 4);
    const text = Rect.fromLTWH(38, 45, 24, 10);
    checkStop(items, text, pixels, 200, 100);
    expect(items.single.code, 'NO_ENTRY');
    for (var i = 0; i < pixels.length; i += 4) {
      pixels[i] = 200;
    }
    checkStop(items, text, pixels, 200, 100);
    expect(items.single.code, 'STOP');
    expect(items.single.attributes['originalCode'], 'NO_ENTRY');
    expect(items.single.confidence, isNull);
  });
  test(
    'YOLO zadržava najbolji okvir, različite znakove i izostavlja vozila',
    () {
      final items = decodeObjects(Detector.yolo23, [
        row(20, .6, 31),
        row(20, .9, 30),
        row(16, .8, 100),
        row(3, .3, 170),
        row(0, .99, 140),
        row(22, .75, 195),
      ], size);
      expect(items.map((s) => s.code), ['STOP', 'RS:II-30']);
      expect(items.last.attributes['kmh'], 50);
      expect(items.first.confidence, closeTo(.9, .001));
      expect(asRing(items.first), (x: 15, y: 35, width: 30, height: 30));
    },
  );
  test('D-FINE ne izmišlja broj ili boju svetla', () {
    final items = decodeObjects(Detector.tiny, [
      row(1, .7, 100),
      row(0, .8, 3),
    ], size);
    expect(items.first.code, 'UNKNOWN');
    expect(items.first.box.left, 0);
    expect(items.last.code, 'TRAFFIC_LIGHT');
    expect(items.last.attributes['kmh'], isNull);
  });
}
