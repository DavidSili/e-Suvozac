import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'package:e_suvozac/map_motion.dart';
import 'package:e_suvozac/signal_check.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  const start = LatLng(46, 19);
  MapMotion move({
    double speed = 10,
    double? heading = 90,
    double accuracy = 5,
    LatLng? from,
  }) => MapMotion(
    start,
    speed: speed,
    heading: heading,
    accuracy: accuracy,
    initialAge: Duration.zero,
    from: from,
  );
  test('Projekcija po smeru ima ograničenje vremena i udaljenosti', () {
    final m = move();
    final p = m.at(const Duration(seconds: 1));
    expect(p.point.longitude, greaterThan(start.longitude));
    expect(MapMotion.distance(start, p.point), closeTo(10, .05));
    expect(p.bearing, 90);
    final stale = m.at(const Duration(seconds: 6));
    expect(stale.bearing, isNull);
    expect(MapMotion.distance(start, stale.point), closeTo(20, .05));
    expect(
      MapMotion.distance(
        start,
        move(speed: 35).at(const Duration(seconds: 2)).point,
      ),
      closeTo(35, .1),
    );
  });
  test(
    'Bez pouzdanog smera, u mestu i sa lošom preciznošću nema projekcije',
    () {
      for (final m in [
        move(speed: 0),
        move(heading: null),
        move(accuracy: 30),
        move(speed: double.nan),
      ]) {
        expect(m.at(const Duration(seconds: 1)).point, start);
      }
      final old = MapMotion.distance.offset(start, 5, 90);
      expect(move(from: old).at(Duration.zero).point, old);
      expect(
        move(from: old).at(const Duration(milliseconds: 300)).point,
        move().at(const Duration(milliseconds: 300)).point,
      );
    },
  );
  String check(int w, int h, Uint8List pixels) => verifyGreen(
    (
      box: Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      code: 'GREEN_SIGNAL',
      attributes: {},
      rawText: null,
      confidence: .95,
    ),
    pixels,
    w,
    h,
  ).code;
  test('Zeleno zahteva donje svetlo, protivrečni signali ostaju nepoznati', () {
    final pixels = Uint8List(10 * 30 * 4);
    expect(check(10, 30, pixels), 'TRAFFIC_LIGHT');
    void lamp(int top, int channel) {
      for (int y = top; y < top + 5; y++) {
        for (int x = 3; x < 7; x++) {
          pixels[4 * (10 * y + x) + channel] = 255;
        }
      }
    }

    lamp(22, 1);
    expect(check(10, 30, pixels), 'GREEN_SIGNAL');
    lamp(2, 0);
    expect(check(10, 30, pixels), 'TRAFFIC_LIGHT');
    pixels.fillRange(800, 1200, 0);
    expect(check(10, 30, pixels), 'RED_SIGNAL');
    lamp(12, 0);
    lamp(12, 1);
    expect(check(10, 30, pixels), 'RED_YELLOW_SIGNAL');
  });
  final replay = Platform.environment['ESUV_REPLAY'];
  if (replay != null) {
    test('Provera na sačuvanim isečcima', () {
      final rows = jsonDecode(File(replay).readAsStringSync()) as List;
      final actual = [
        for (final row in rows) check(row[0], row[1], base64Decode(row[2])),
      ];
      const r = 'RED_SIGNAL',
          g = 'GREEN_SIGNAL',
          u = 'TRAFFIC_LIGHT',
          ry = 'RED_YELLOW_SIGNAL';
      expect(actual, [u, g, g, r, ry, ry, g, r, u, g, g, g, r, r]);
    });
  }
}
