import 'dart:io';
import 'package:e_suvozac/settlements.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  const distance = Distance(roundResult: false);
  const point = LatLng(46.0634002, 19.6787007);
  const rural = (kmh: 80, source: 'Moguć otvoren put', timed: false);
  const posted = (kmh: 40, source: 'OSM · deonica', timed: false);
  final data = File('assets/serbia.settlements').readAsStringSync();
  late SettlementTracker tracker;
  setUp(() => tracker = SettlementTracker(data));
  void drive(int t, double meters, {double error = 4, double side = 0}) {
    final p = distance.offset(point, meters.abs(), meters < 0 ? 234 : 54);
    tracker.update(
      distance.offset(p, side, 144),
      DateTime.utc(2026, 1, 1, 12, 0, t),
      error,
    );
  }

  test('Subotica: oba smera i prioritet upisane brzine', () {
    drive(0, -18);
    expect(tracker.inside, isNull);
    drive(2, 18);
    expect(tracker.inside, isTrue);
    expect(tracker.apply(rural)?.kmh, 50);
    expect(tracker.apply(posted), posted);
    expect(tracker.apply(null), isNull);
    drive(4, -18);
    expect(tracker.inside, isFalse);
    expect(tracker.apply(posted), posted);
    expect(tracker.apply(rural), rural);
  });
  test('Paralelna ulica, prekid i slaba preciznost', () {
    drive(0, -18, side: 16);
    drive(2, 18, side: 16);
    expect(tracker.inside, isNull);
    drive(3, -18);
    drive(13, 18);
    expect(tracker.inside, isNull);
    drive(14, -18, error: 15);
    drive(15, 18);
    expect(tracker.inside, isNull);
  });
  test('Uticaj znaka je lokalni', () {
    drive(0, -18);
    drive(2, 18);
    drive(9, 330);
    expect(tracker.inside, isNull);
    expect(tracker.apply(rural), rural);
  });
}
