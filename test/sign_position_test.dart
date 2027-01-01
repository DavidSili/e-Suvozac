import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:e_suvozac/road_mark.dart';
import 'package:e_suvozac/sign_proposal.dart';
import 'package:e_suvozac/sign_position.dart';

void main() {
  const origin = LatLng(46.1, 19.65);
  const geo = Distance(roundResult: false);
  LatLng at(double m) => geo.offset(origin, m, 0);
  SignFrame frame(
    double m,
    double size,
    int ms, {
    double accuracy = 4,
    double heading = 0,
    double age = 0,
  }) => SignFrame(at(m), heading, 10, accuracy, age, ms, size, .55, .9);
  SignProposal pass(
    String id,
    double start, {
    double accuracy = 4,
    double size = 40,
  }) =>
      SignProposal(
        RoadMark(at(start), Kind.limit, '30', DateTime.utc(2027), bearing: 0),
        id,
        .9,
      ).sampled(
        frame(start, 20, 0),
        frame(start + 10, size, 1000, accuracy: accuracy),
      );

  test('Kamera gleda napred u smeru vožnje i pri kašnjenju GPS-a', () {
    for (final heading in [0.0, 90.0, 180.0, 270.0]) {
      final first = frame(0, 20, 0, heading: heading, age: .5);
      final last = SignFrame(
        geo.offset(origin, 10, heading),
        heading,
        10,
        4,
        .5,
        1000,
        40,
        .55,
        .9,
      );
      final estimate = SignPass('a', first, last).estimate!;
      expect(geo(estimate, geo.offset(origin, 25, heading)), lessThan(.1));
    }
  });

  test('Rast znaka i kretanje daju procenu, jedna sesija ne pomera oznaku', () {
    final p = pass('a', 0);
    expect(geo(p.passes.single.estimate!, at(20)), lessThan(.1));
    expect(p.point, origin);
    expect(p.agreement, isNull);
  });
  test('Ponavljanje iste sesije, precizniji GPS, odstupanje i učitavanje', () {
    final list = <SignProposal>[];
    pass('a', 0).mergeInto(list, []);
    expect(pass('a', 0).mergeInto(list, []), isFalse);
    pass('b', 6, accuracy: 9).mergeInto(list, []);
    final shifted = geo(origin, list.single.point);
    expect(shifted, inExclusiveRange(20, 23));
    pass('c', 30).mergeInto(list, []);
    final restored = SignProposal.fromJson(jsonDecode(jsonEncode(list.single)));
    expect(restored.agreement!.count, 2);
    expect(geo(origin, restored.point), closeTo(shifted, .01));
    expect(restored.sessions, 3);
    expect(restored.passes.last.last!.size, 40);
  });
  test('Bez pomeranja za loš GPS, skretanje, slab rast ili neslaganje', () {
    for (final end in [
      frame(10, 40, 1000, accuracy: 12),
      frame(10, 40, 1000, heading: 45),
      frame(10, 23, 1000),
      frame(10, 40, 1000, age: 2),
    ]) {
      expect(SignPass('a', frame(0, 20, 0), end).estimate, isNull);
    }
    final list = <SignProposal>[];
    pass('a', 0).mergeInto(list, []);
    pass('b', 25).mergeInto(list, []);
    expect(list.single.agreement, isNull);
  });
  test('Stari predlog bez uzoraka i zaključana korisnička oznaka', () {
    final p = pass('a', 0);
    final old = SignProposal.fromJson(p.toJson()..remove('passes'));
    expect(old.point, p.mark.point);
    final confirmed = [old.mark];
    expect(pass('b', 5).mergeInto([], confirmed), isFalse);
    expect(confirmed.single.point, origin);
  });
}
