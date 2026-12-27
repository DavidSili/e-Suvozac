import 'package:e_suvozac/approach.dart';
import 'package:e_suvozac/road_mark.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  const origin = LatLng(46, 19);
  const distance = Distance(roundResult: false);
  final time = DateTime.utc(2026, 12, 27);
  final hole = RoadMark(origin, Kind.hole, '', time);
  final school = RoadMark(
    origin,
    Kind.school,
    '',
    time,
    sign: SchoolSign.entry,
    bearing: 0,
    inTown: true,
  );
  final limit = RoadMark(origin, Kind.limit, '40', time, bearing: 0);
  late ApproachTracker tracker;
  var step = 0;
  setUp(() {
    tracker = ApproachTracker();
    step = 0;
  });
  List<RoadMark> sample(double north, {double accuracy = 4, double? speed}) {
    tracker.update(
      [hole, school, limit],
      distance.offset(origin, north.abs(), north < 0 ? 180 : 0),
      time.add(Duration(seconds: step++)),
      accuracy: accuracy,
      speedMps: speed,
    );
    return tracker.alerts.map((a) => a.mark).toList();
  }

  test('Dolazak, prolazak preko znaka i povratak sa druge strane', () {
    expect(sample(-155), isEmpty);
    expect(sample(-100), unorderedEquals([hole, school, limit]));
    expect(sample(-20), hasLength(3));
    expect(sample(3), isEmpty);
    expect(sample(40), isEmpty);
    expect(sample(20), [hole]);
  });
  test('Udaljavanje, mirovanje i nepouzdan signal prekidaju obaveštenja', () {
    sample(-60);
    expect(sample(-40), hasLength(3));
    expect(sample(-43), isEmpty);
    expect(sample(-30), hasLength(3));
    expect(sample(-29, speed: 0), isEmpty);
    expect(sample(-18, accuracy: 30), isEmpty);
    expect(sample(-10), isEmpty);
  });
}
