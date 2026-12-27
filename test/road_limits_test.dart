import 'dart:typed_data';
import 'dart:io';
import 'package:e_suvozac/road_limits.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:timezone/data/latest.dart';

// Synthetic northbound road(s) at longitude 19.01, latitude 46.01.
RoadIndex sample(List<(int, int, int)> roads) {
  final bytes = ByteData(16 + roads.length * 10);
  bytes.setUint32(0, 0x52533031);
  bytes.setUint32(4, 1, Endian.little);
  bytes.setUint32(8, (950 << 16) | 2300, Endian.little);
  bytes.setUint32(12, 16, Endian.little);
  var offset = 16;
  for (final (x, forward, backward) in roads) {
    bytes.setInt16(offset, x, Endian.little);
    bytes.setInt16(offset + 2, 500, Endian.little);
    bytes.setInt16(offset + 4, x, Endian.little);
    bytes.setInt16(offset + 6, 1500, Endian.little);
    bytes.setUint8(offset + 8, forward);
    bytes.setUint8(offset + 9, backward);
    offset += 10;
  }
  return RoadIndex(bytes);
}

RoadIndex crossing({required bool turn, int limit = 30}) {
  final index = sample([(1000, 50, 50), (1000, limit, limit), (1005, 60, 60)]);
  void segment(int n, List<int> endpoints) {
    for (var i = 0; i < 4; i++) {
      index.data.setInt16(16 + n * 10 + i * 2, endpoints[i], Endian.little);
    }
  }

  segment(0, [1000, 500, 1000, 1000]);
  segment(1, turn ? [1000, 1000, 1500, 1000] : [1000, 1000, 1000, 1500]);
  segment(2, turn ? [1000, 1003, 1500, 1003] : [1005, 1000, 1005, 1500]);
  return index;
}

void main() {
  for (final turn in [true, false]) {
    test('Povezana deonica i paralelna ulica, skretanje: $turn', () {
      final track = RoadTrack();
      final index = crossing(turn: turn);
      int? driveAt(int second, {bool before = false, double accuracy = 4}) =>
          index
              .lookup(
                before
                    ? const LatLng(46.0098, 19.01)
                    : turn
                    ? const LatLng(46.010018, 19.0102)
                    : const LatLng(46.01015, 19.01003),
                heading: before || !turn ? 0 : 90,
                accuracy: accuracy,
                track: track,
                fixTime: DateTime.utc(2026, 1, 1, 12, 0, second),
              )
              ?.kmh;
      expect(driveAt(0), isNull);
      expect(driveAt(1, before: true), 50);
      expect(driveAt(4), 30);
      expect(driveAt(7), isNull);
      expect(driveAt(10, before: true), 50);
      expect(driveAt(11, accuracy: 21), isNull);
      expect(driveAt(13), isNull);
    });
  }
  test('Istorija ne bira višu brzinu pored sporije paralelne ulice', () {
    final track = RoadTrack();
    final index = crossing(turn: false, limit: 80);
    final time = DateTime.utc(2026);
    index.lookup(
      const LatLng(46.0098, 19.01),
      accuracy: 4,
      heading: 0,
      track: track,
      at: time,
    );
    expect(
      index.lookup(
        const LatLng(46.01015, 19.01003),
        accuracy: 4,
        heading: 0,
        track: track,
        at: time.add(const Duration(seconds: 3)),
      ),
      isNull,
    );
  });
  setUpAll(initializeTimeZones);
  test('OSM 151346724: nedelja posle 15 h ostaje školska zona', () {
    final bytes = File('assets/serbia.roads').readAsBytesSync();
    final index = RoadIndex(ByteData.sublistView(bytes));
    final limit = index.lookup(
      const LatLng(44.01058215, 19.83807755),
      accuracy: 3,
      at: DateTime.utc(2026, 12, 27, 17),
    );
    expect(limit?.kmh, 30);
    expect(limit?.source, contains('163'));
  });
  test('Školska zona ima istu satnicu vikendom i tokom raspusta', () {
    for (final (code, base, reduced) in [
      (144, 50, 30),
      (145, 40, 30),
      (146, 80, 50),
      (147, 60, 50),
      (148, 60, 30),
      (149, null, 30),
    ]) {
      int? speed(int h, int m, {DateTime? entered}) =>
          decodeLimit(code, DateTime.utc(2026, 7, 5, h - 2, m), entered)?.kmh;
      expect(speed(6, 54), base);
      expect(speed(6, 55), reduced);
      expect(speed(18, 30), reduced);
      expect(speed(21, 0), base);
      final entry = DateTime.utc(2026, 7, 5, 18, 59);
      expect(speed(21, 4, entered: entry), reduced);
      expect(speed(21, 5, entered: entry), base);
    }
  });
  test('Oba smera u školi imaju istu brzinu samo tokom dana', () {
    final road = sample([(1000, 144, 30)]);
    expect(
      road
          .lookup(
            const LatLng(46.01, 19.01),
            accuracy: 4,
            at: DateTime.utc(2026, 12, 27, 17),
          )
          ?.kmh,
      30,
    );
    expect(
      road.lookup(
        const LatLng(46.01, 19.01),
        accuracy: 4,
        at: DateTime.utc(2026, 12, 27, 22),
      ),
      isNull,
    );
  });
  test('Termini po vremenu u Srbiji, radna nedelja i letnje vreme', () {
    for (final (code, base, reduced) in [
      (137, 50, 30),
      (138, 40, 30),
      (139, 80, 50),
      (140, 60, 50),
      (141, 50, 30),
      (142, 50, 30),
      (143, 50, 30),
    ]) {
      expect(
        decodeLimit(code, DateTime.utc(2026, 12, 28, 10), null)?.kmh,
        reduced,
      );
      expect(
        decodeLimit(code, DateTime.utc(2026, 12, 28, 21), null)?.kmh,
        base,
      );
      expect(
        decodeLimit(code, DateTime.utc(2026, 12, 27, 10), null)?.kmh,
        code >= 142 ? base : reduced,
      );
    }
    final monday = DateTime.utc(2026, 7, 6, 3, 55);
    expect(decodeLimit(143, monday, null)?.kmh, 30);
    expect(decodeLimit(142, monday, null)?.kmh, 50);
    expect(
      decodeLimit(143, monday.subtract(const Duration(minutes: 1)), null)?.kmh,
      50,
    );
    expect(
      decodeLimit(143, monday, null)?.source,
      contains('ponedeljka do petka'),
    );
  });
  test('Završetak u 15 h i dodatni oprez samo za raniji ulazak', () {
    final end = DateTime.utc(2026, 12, 28, 14);
    final before = end.subtract(const Duration(minutes: 1));
    expect(decodeLimit(141, end, null)?.kmh, 50);
    expect(decodeLimit(141, end, before)?.kmh, 30);
    expect(decodeLimit(141, end, before)?.source, contains('15:05'));
    expect(
      decodeLimit(141, end.add(const Duration(minutes: 5)), before)?.kmh,
      50,
    );
  });
  final course = RoadCourse();
  setUp(course.reset);
  double? drive(
    int second,
    int north, {
    int east = 0,
    double speed = 12,
    double error = 4,
  }) => course.update(
    LatLng(46.01 + north * .00012, 19.01 + east * .00018),
    DateTime.utc(2026, 1, 1, 12, 0, second),
    error,
    speed,
  );
  test('Smer iz putanje bira odgovarajuće ograničenje u oba smera', () {
    final index = sample([(1000, 30, 50)]);
    for (final direction in [1, -1]) {
      course.reset();
      expect(drive(0, -2 * direction), isNull);
      expect(drive(1, -direction), isNull);
      final heading = drive(2, 0);
      expect(
        index
            .lookup(const LatLng(46.01, 19.01), accuracy: 4, heading: heading)
            ?.kmh,
        direction == 1 ? 30 : 50,
      );
    }
  });
  test('Skretanje, mirovanje, greška i prekid poništavaju smer', () {
    drive(0, 0);
    drive(1, 1);
    expect(drive(2, 1, east: 1), isNull);
    expect(drive(3, 1, east: 2), closeTo(90, 1));
    expect(drive(4, 1, east: 3, speed: 0), isNull);
    expect(drive(5, 1, east: 4), isNull);
    drive(6, 2, east: 4);
    expect(drive(7, 3, east: 4, error: 15), isNull);
    expect(drive(8, 4, east: 4), isNull);
    drive(9, 5, east: 4);
    expect(drive(19, 6, east: 4), isNull);
  });
  test('Indeks Srbije: javne deonice u Subotici', () {
    final data = File('assets/serbia.roads').readAsBytesSync();
    final index = RoadIndex(ByteData.sublistView(data));
    // Geofabrik 2026-12-26, OSM ways 713772230, 75682422 and 652826620.
    const gorkog = LatLng(46.097677, 19.665598);
    int? speed(int h, int m) => index
        .lookup(
          gorkog,
          accuracy: 4,
          heading: 235,
          at: DateTime.utc(2026, 12, 27, h - 1, m),
        )
        ?.kmh;
    expect(speed(6, 54), 50);
    expect(speed(6, 55), 30);
    expect(speed(7, 0), 30);
    expect(speed(20, 59), 30);
    expect(speed(21, 0), 50);
    expect(
      index
          .lookup(
            gorkog,
            accuracy: 4,
            heading: 235,
            at: DateTime.utc(2026, 12, 27, 20, 2),
            entered: DateTime.utc(2026, 12, 27, 19, 59),
          )
          ?.kmh,
      30,
    );
    expect(
      index.lookup(const LatLng(46.098052, 19.655941), accuracy: 4)?.kmh,
      50,
    );
    const strosmajerova = LatLng(46.099859, 19.662878);
    expect(index.lookup(strosmajerova, accuracy: 4), isNull);
    expect(index.lookup(strosmajerova, accuracy: 4, heading: 112)?.kmh, 50);
    const distance = Distance(roundResult: false);
    final start = DateTime.utc(2026, 12, 27, 10);
    course.update(distance.offset(strosmajerova, 24, 292), start, 4, 12);
    course.update(
      distance.offset(strosmajerova, 12, 292),
      start.add(const Duration(seconds: 1)),
      4,
      12,
    );
    final estimated = course.update(
      strosmajerova,
      start.add(const Duration(seconds: 2)),
      4,
      12,
    );
    expect(estimated, closeTo(112, 1));
    expect(
      index.lookup(strosmajerova, accuracy: 4, heading: estimated)?.kmh,
      50,
    );
  });
  const here = LatLng(46.01, 19.01);
  test('Opšta ograničenja i posebno označena deonica', () {
    for (final entry in {
      131: 50,
      132: 80,
      133: 100,
      134: 130,
      135: 50,
      136: 80,
      40: 40,
    }.entries) {
      final road = sample([(1000, entry.key, entry.key)]);
      expect(road.lookup(here, accuracy: 5)?.kmh, entry.value);
    }
  });
  test('Uslovno ograničenje i loša lokacija ne daju broj', () {
    expect(sample([(1000, 0, 0)]).lookup(here, accuracy: 4), isNull);
    final road = sample([(1000, 50, 50)]);
    expect(road.lookup(here, accuracy: 28), isNull);
    expect(road.lookup(const LatLng(46.01, 19.014), accuracy: 3), isNull);
    expect(road.lookup(const LatLng(47, 18), accuracy: 3), isNull);
  });
  test('Različita ograničenja po smeru traže smer kretanja', () {
    final road = sample([(1000, 60, 40)]);
    expect(road.lookup(here, accuracy: 4), isNull);
    expect(road.lookup(here, accuracy: 4, heading: 358)?.kmh, 60);
    expect(road.lookup(here, accuracy: 4, heading: 180)?.kmh, 40);
    expect(road.lookup(here, accuracy: 4, heading: 90), isNull);
  });
  test('Paralelni putevi sa različitim brzinama daju nepoznato', () {
    final roads = sample([(1000, 50, 50), (1006, 80, 80)]);
    expect(roads.lookup(here, accuracy: 6), isNull);
  });
  test('Jednosmeran put se odbacuje za suprotni smer', () {
    final roads = sample([(1000, 134, 255)]);
    expect(roads.lookup(here, accuracy: 5, heading: 1)?.kmh, 130);
    expect(roads.lookup(here, accuracy: 5, heading: 181), isNull);
  });
}
