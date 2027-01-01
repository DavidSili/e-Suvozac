import 'package:e_suvozac/drive_alerts.dart';
import 'package:e_suvozac/road_mark.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:e_suvozac/school_settings.dart';

void main() {
  testWidgets('Proba govora i čuvanje izabranog režima', (tester) async {
    AlertMode? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<double>(
                context: ctx,
                builder: (_) => SchoolSettings(
                  2,
                  onModeSaved: (value) => saved = value,
                  onPreview: (mode, text) async {
                    expect(mode, AlertMode.voice);
                    expect(text, contains('škole'));
                    return false;
                  },
                ),
              ),
              child: const Text('Otvori'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Otvori'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<AlertMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Govor na srpskom').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Isprobaj upozorenje'));
    await tester.tap(find.text('Isprobaj upozorenje'));
    await tester.pumpAndSettle();
    expect(find.textContaining('srpski glas'), findsOneWidget);
    expect(saved, isNull);
    await tester.tap(find.text('Sačuvaj'));
    await tester.pumpAndSettle();
    expect(saved, AlertMode.voice);
  });
  final now = DateTime.utc(2027);
  const point = LatLng(46.1, 19.65);
  final stop = RoadMark(point, Kind.other, 'STOP', now);
  final hole = RoadMark(point, Kind.hole, '', now);
  final school = RoadMark(point, Kind.school, '', now, sign: SchoolSign.entry);
  late DriveAlerts alerts;
  setUp(() => alerts = DriveAlerts());
  String? approach(
    RoadMark m,
    int seconds, {
    int speed = 30,
    int meters = 40,
    double? heading = 10,
  }) => alerts.next(
    [(mark: m, meters: meters)],
    point,
    now.add(Duration(seconds: seconds)),
    speed,
    heading,
  );

  test('Jednom do udaljavanja, sa razmakom između najava', () {
    expect(approach(stop, 0), contains('stop'));
    expect(approach(hole, 2), isNull);
    expect(approach(hole, 4), contains('rupa'));
    expect(approach(stop, 50), isNull);
    alerts.next(
      [],
      const LatLng(46.11, 19.65),
      now.add(const Duration(seconds: 55)),
      30,
      10,
    );
    expect(approach(stop, 60), contains('stop'));
  });
  test('Prag zavisi od brzine, stajanje i nepoznat smer su tihi', () {
    expect(approach(school, 0, speed: 0), isNull);
    expect(approach(school, 1, heading: null), isNull);
    expect(approach(school, 2, meters: 80), isNull);
    expect(approach(school, 3, meters: 80, speed: 60), contains('zona škole'));
  });
  test('Samo podržane oznake i samo dok se prilazi', () {
    expect(approach(RoadMark(point, Kind.other, 'prodavnica', now), 0), isNull);
    expect(approach(hole, 1, meters: 2), isNull);
    expect(approach(RoadMark(point, Kind.limit, '30', now), 2), contains('30'));
  });
}
