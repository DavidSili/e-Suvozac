import 'dart:io';
import 'dart:typed_data';
import 'package:e_suvozac/restrictions.dart';
import 'package:e_suvozac/road_mark.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  const point = LatLng(46.09762, 19.66548);
  final time = DateTime.utc(2026, 12, 27, 12);
  const distance = Distance(roundResult: false);
  LatLng at(double metres, double angle) =>
      distance.offset(point, metres, angle);
  RoadMark sign(
    Kind kind, {
    String value = '',
    LatLng location = point,
    double direction = 240,
  }) => RoadMark(location, kind, value, time, bearing: direction);
  final limit = sign(Kind.limit, value: '40');
  final ban = sign(Kind.noPassing, location: at(2, 60));
  const mapped = (kmh: 50, source: 'Naselje', timed: false);
  test('Brzina i zabrana preticanja imaju nezavisne završetke', () {
    final t = Restrictions()
      ..pass(limit)
      ..pass(ban);
    expect(t.effective(mapped)?.kmh, 40);
    t.pass(sign(Kind.endLimit, value: '40'));
    expect(t.ban, ban);
    expect(t.effective(mapped), mapped);
    t.pass(limit);
    t.pass(sign(Kind.endPassing));
    expect(t.ban, isNull);
    expect(t.limit, limit);
    t.pass(sign(Kind.limit, value: '60'));
    expect(t.effective(mapped)?.kmh, 50);
    t.pass(ban);
    t.pass(sign(Kind.endAll));
    expect(t.ban, isNull);
    expect(t.limit, isNull);
  });
  test('Prolazak u suprotnom smeru i blizina ne uključuju znak', () {
    final t = Restrictions();
    void sample(int step, LatLng fix) =>
        t.update([limit, ban], [], fix, time.add(Duration(seconds: step)), 4);
    sample(0, at(12, 240));
    sample(1, at(12, 60));
    expect(t.ban, isNull);
    expect(t.limit, isNull);
    sample(2, at(10, 240));
    expect(t.limit, limit);
    expect(t.ban, ban);
    t.retain([ban]);
    expect(t.limit, isNull);
  });
  final index = JunctionIndex(
    ByteData.sublistView(File('assets/serbia.junctions').readAsBytesSync()),
  );
  test('Maksima Gorkog i Štrosmajerova: zaustavljanje pa skretanje', () {
    final t = Restrictions()
      ..pass(limit)
      ..pass(ban);
    final marks = [limit, ban];
    void sample(int s, LatLng p) =>
        t.update(marks, index.near(p), p, time.add(Duration(seconds: s)), 4);
    expect(
      index.near(point).any((j) => j.point == point && j.arms.length == 4),
      isTrue,
    );
    sample(0, at(28, 56));
    sample(1, at(7, 56));
    expect(t.ban, ban);
    sample(2, at(18, 348));
    expect(t.limit, isNull);
    expect(t.ban, isNull);
  });
  test('Novi znak iza raskrsnice ostaje aktivan u istom GPS koraku', () {
    final t = Restrictions()..pass(ban);
    final next = sign(Kind.limit, value: '30', location: at(13, 240));
    final marks = [ban, next];
    for (final (i, p) in [at(22, 60), at(23, 240)].indexed) {
      t.update(marks, index.near(p), p, time.add(Duration(seconds: i)), 4);
    }
    expect(t.limit, next);
    expect(t.ban, isNull);
  });
  test('Prolazak paralelnom ulicom ne ukida zabranu', () {
    final t = Restrictions()..pass(ban);
    final p = at(22, 150);
    final j = Junction(point, [60, 150, 240, 330]);
    for (final (i, angle) in [60.0, 240.0].indexed) {
      t.update(
        [ban],
        [j],
        distance.offset(p, 35, angle),
        time.add(Duration(seconds: i)),
        4,
      );
    }
    expect(t.ban, ban);
  });
  test('Jedan ton za neprekidno prekoračenje tek posle dva uzorka', () {
    final warning = OverspeedWarning();
    expect(
      [
        51,
        50,
        51,
        52,
        53,
        49,
        55,
        55,
      ].map((speed) => warning.update(speed, 50)),
      [false, false, false, true, false, false, false, true],
    );
    expect(warning.update(70, null), false);
  });
}
