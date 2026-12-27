import 'dart:convert';
import 'package:e_suvozac/road_mark.dart';
import 'package:e_suvozac/school.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:timezone/data/latest.dart';

void main() {
  setUpAll(initializeTimeZones);
  DateTime at(int h, int m) => DateTime.utc(2026, 12, 27, h - 1, m);
  final early = at(6, 50);
  final late = at(20, 59);
  const start = LatLng(46, 19);
  const end = LatLng(46.002, 19);
  final zone = RoadMark(start, Kind.school, '', early, end: end, inTown: true);
  test('Prag se meri od prvog ulaza, bez sabiranja pređenog puta', () {
    final tracker = SchoolTracker();
    final entry = RoadMark(
      start,
      Kind.school,
      '',
      early,
      sign: SchoolSign.entry,
      inTown: true,
    );
    final second = RoadMark(
      const LatLng(46.015, 19),
      Kind.school,
      '',
      early,
      sign: SchoolSign.entry,
      inTown: true,
    );
    void fix(double lat, [double accuracy = 4]) =>
        tracker.update([entry, second], LatLng(lat, 19), early, accuracy);
    tracker.observeSign(entry, early);
    fix(46.015);
    fix(46);
    fix(46.0179);
    expect(tracker.inSchoolZone, isTrue);
    tracker.observeSign(second, early);
    fix(46.0181, 40);
    expect(tracker.inSchoolZone, isTrue);
    fix(46.0181);
    expect(tracker.inSchoolZone, isFalse);
    tracker.radiusKm = 0.5;
    tracker.observeSign(entry, early);
    fix(46.005);
    expect(tracker.inSchoolZone, isFalse);
  });
  test('Raskrsnica: ulazak sa juga, izlazak na istok bez uparivanja', () {
    RoadMark sign(
      LatLng at,
      SchoolSign type,
      LatLng ref, [
      String name = 'Škola',
    ]) => RoadMark(
      at,
      Kind.school,
      name,
      early,
      inTown: type == SchoolSign.entry ? true : null,
      sign: type,
    ).directedTo(ref);
    final entry = sign(start, SchoolSign.entry, end);
    const turn = LatLng(46.0003, 19);
    final exit = sign(
      const LatLng(46.0003, 19.0006),
      SchoolSign.exit,
      turn,
      'Druga',
    );
    final other = sign(
      const LatLng(46.0003, 19.0003),
      SchoolSign.exit,
      const LatLng(46.0003, 19.0005),
      'Druga',
    );
    final saved = RoadMark.fromJson(jsonDecode(jsonEncode(exit)));
    expect(saved.bearing, closeTo(90, 0.01));
    final tracker = SchoolTracker();
    void fix(double lat, double lon) =>
        tracker.update([entry, saved, other], LatLng(lat, lon), early, 4);
    fix(46.0001, 19);
    fix(45.9999, 19);
    expect(tracker.inSchoolZone, isFalse);
    fix(46.0001, 19);
    fix(46.0003, 19);
    fix(46.0003, 19.00045);
    expect(tracker.active?.mark, entry);
    fix(46.0003, 19.0008);
    expect(tracker.inSchoolZone, isFalse);
  });
  test('Ponovljeni početak i prekid GPS-a zadržavaju vreme ulaska', () {
    final tracker = SchoolTracker();
    final entry = RoadMark(
      start,
      Kind.school,
      '',
      late,
      sign: SchoolSign.entry,
      inTown: true,
    );
    final exit = RoadMark(end, Kind.school, '', late, sign: SchoolSign.exit);
    tracker.observeSign(entry, late);
    tracker.resetMotion();
    expect(tracker.inSchoolZone, isTrue);
    tracker.observeSign(entry, at(21, 1));
    expect(tracker.active!.entered, late);
    tracker.observeSign(exit, at(21, 2));
    expect(tracker.inSchoolZone, isFalse);
  });
  test('Nedelja, jutarnji oprez i letnje vreme', () {
    expect(schoolPhase(at(6, 54), early), isNull);
    expect(schoolPhase(at(6, 55), early), SchoolPhase.morning);
    expect(schoolPhase(at(7, 0), early), SchoolPhase.regular);
    final summer = DateTime.utc(2026, 7, 1, 4, 55);
    expect(schoolPhase(summer, summer), SchoolPhase.morning);
  });
  test('Večernji oprez samo za raniji ulazak', () {
    expect(schoolPhase(late, late), SchoolPhase.regular);
    expect(schoolPhase(at(21, 0), late), SchoolPhase.evening);
    expect(schoolPhase(at(21, 4), late), SchoolPhase.evening);
    expect(schoolPhase(at(21, 5), late), isNull);
    expect(schoolPhase(at(21, 1), at(21, 0)), isNull);
  });
  test('Smer, izlazak i ponovni ulazak', () {
    final tracker = SchoolTracker();
    var time = late.add(const Duration(seconds: 56));
    void fix(double lat) {
      tracker.update([zone], LatLng(lat, 19), time, 4);
      time = time.add(const Duration(seconds: 1));
    }

    fix(46.0019);
    fix(46.0018);
    expect(tracker.inSchoolZone, isFalse);
    fix(46.0019);
    expect(tracker.inSchoolZone, true);
    fix(46.002);
    expect(tracker.inSchoolZone, isFalse);
    fix(46);
    fix(46.0001);
    expect(schoolPhase(time, tracker.active!.entered), isNull);
  });
  test('Čuvanje zone i stare oznake', () {
    final saved = RoadMark.fromJson(jsonDecode(jsonEncode(zone)));
    expect(saved.schoolSpeed, 30);
    expect(saved.end, end);
    expect(
      RoadMark(
        start,
        Kind.school,
        '',
        early,
        end: end,
        inTown: false,
      ).schoolSpeed,
      50,
    );
    expect(RoadMark(start, Kind.school, '', early).schoolSpeed, isNull);
  });
}
