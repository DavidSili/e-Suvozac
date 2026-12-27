import 'dart:convert';
import 'package:e_suvozac/road_limits.dart';
import 'package:timezone/data/latest.dart';
import 'package:e_suvozac/speed_marker.dart';
import 'package:e_suvozac/limit_display.dart';
import 'package:e_suvozac/school.dart';
import 'package:e_suvozac/school_marker.dart';
import 'package:e_suvozac/school_settings.dart';
import 'package:e_suvozac/main.dart'
    show HoleAlert, MapCompass, MapWheelZoom, MapZoomSlider;
import 'package:flutter/gestures.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:e_suvozac/road_mark.dart';
import 'package:e_suvozac/mark_form.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  setUpAll(initializeTimeZones);
  const point = LatLng(44.8, 20.4);
  testWidgets('Detalji školske zone prikazuju član 163', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LimitDisplay(
            road: decodeLimit(144, DateTime.utc(2026, 12, 27, 17), null),
          ),
        ),
      ),
    );
    await tester.tap(find.text('30'));
    await tester.pumpAndSettle();
    expect(find.textContaining('07:00 do 21:00'), findsOneWidget);
    expect(find.textContaining('član 163'), findsOneWidget);
  });
  testWidgets('Saobraćajni znak otvara detalje procene', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LimitDisplay(
            road: (kmh: 50, source: 'Moguće naselje', timed: false),
          ),
        ),
      ),
    );
    expect(find.textContaining('Moguće naselje'), findsNothing);
    expect(find.text('S'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.text('50'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Moguće naselje'), findsOneWidget);
  });
  testWidgets('Znak prikazuje nižu brzinu, a detalji satnicu', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LimitDisplay(
            road: (kmh: 50, source: 'Naselje', timed: false),
            schoolSpeed: 30,
            phase: SchoolPhase.regular,
          ),
        ),
      ),
    );
    expect(find.textContaining('07:00'), findsNothing);
    final clock = tester.getRect(find.byIcon(Icons.schedule));
    final sign = tester.getRect(find.byType(SpeedSign));
    expect(clock.center.dx, sign.right);
    for (final offset in [-6.0, 6.0]) {
      await tester.tapAt(clock.center + Offset(offset, 0));
      await tester.pumpAndSettle();
      expect(find.textContaining('07:00 do 21:00'), findsOneWidget);
      await tester.tap(find.text('Zatvori'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('30'));
    await tester.pumpAndSettle();
    expect(find.textContaining('07:00 do 21:00'), findsOneWidget);
  });
  testWidgets('Pravougaoni znakovi zone razlikuju ulaz i izlaz', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FlutterMap(
            options: const MapOptions(initialCenter: point),
            children: [
              MarkerLayer(
                markers: [
                  for (final sign in SchoolSign.values)
                    Marker(
                      point: point,
                      width: 62,
                      height: 60,
                      child: SchoolMarker(
                        mark: RoadMark(
                          point,
                          Kind.school,
                          '',
                          DateTime.utc(2026),
                          sign: sign,
                          bearing: 90,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);
    expect(find.byIcon(Icons.navigation), findsNWidgets(2));
    expect(find.text('ЗОНА\nШКОЛЕ'), findsNWidgets(2));
  });
  testWidgets('Podešavanja prihvataju decimalni zarez i odbijaju nulu', (
    tester,
  ) async {
    double? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              saved = await showDialog<double>(
                context: context,
                builder: (_) => const SchoolSettings(2),
              );
            },
            child: const Text('Otvori'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Otvori'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '0');
    await tester.tap(find.text('Sačuvaj'));
    await tester.pumpAndSettle();
    expect(find.text('Unesi broj veći od nule.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '1,5');
    await tester.tap(find.text('Sačuvaj'));
    await tester.pumpAndSettle();
    expect(saved, 1.5);
  });
  testWidgets('Kraj zone traži pravac dolaska', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: MarkForm(point))),
    );
    await tester.tap(find.text('Ograničenje'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zona škole').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kraj'));
    await tester.pumpAndSettle();
    expect(find.textContaining('odakle vozilo prilazi'), findsOneWidget);
    expect(find.text('Odredi smer'), findsOneWidget);
  });
  testWidgets('Klizač prati zum i približava nagore bez pomeranja mape', (
    tester,
  ) async {
    final map = MapController();
    addTearDown(map.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FlutterMap(
            mapController: map,
            options: const MapOptions(
              initialCenter: point,
              initialZoom: 15,
              maxZoom: 19,
            ),
            children: const [MapZoomSlider()],
          ),
        ),
      ),
    );
    map.move(point, 9.5);
    await tester.pumpAndSettle();
    final slider = find.byType(Slider);
    expect(tester.widget<Slider>(slider).value, closeTo(0.2, 0.001));
    await tester.tap(slider);
    await tester.pumpAndSettle();
    final middle = map.camera.zoom;
    expect(middle, closeTo(14.66545, 0.001));
    await tester.drag(slider, const Offset(0, -38));
    await tester.pumpAndSettle();
    expect(map.camera.zoom, greaterThan(middle));
    expect(map.camera.center, point);
    await tester.drag(slider, const Offset(0, 38));
    await tester.pumpAndSettle();
    expect(map.camera.zoom, lessThan(middle));
  });
  testWidgets('Točkić zadržava tačku ispod kursora', (tester) async {
    final map = MapController();
    addTearDown(map.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FlutterMap(
            mapController: map,
            options: const MapOptions(initialCenter: point, initialZoom: 15),
            children: const [MapWheelZoom()],
          ),
        ),
      ),
    );
    const cursor = Offset(120, 220);
    final anchor = map.camera.screenOffsetToLatLng(cursor);
    for (final dy in [-100.0, 100.0]) {
      await tester.sendEventToBinding(
        PointerScrollEvent(position: cursor, scrollDelta: Offset(0, dy)),
      );
      await tester.pumpAndSettle();
      final actual = map.camera.screenOffsetToLatLng(cursor);
      expect(actual.latitude, closeTo(anchor.latitude, 0.000001));
      expect(actual.longitude, closeTo(anchor.longitude, 0.000001));
      expect(map.camera.zoom, dy < 0 ? 15.5 : 15);
    }
  });
  testWidgets('Kompas vraća sever i zadržava centar i zum', (tester) async {
    final map = MapController();
    addTearDown(map.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FlutterMap(
            mapController: map,
            options: const MapOptions(
              initialCenter: point,
              initialZoom: 15,
              initialRotation: 63,
            ),
            children: const [MapCompass()],
          ),
        ),
      ),
    );
    expect(map.camera.rotation, 63);
    await tester.tap(find.byTooltip('Vrati sever na vrh'));
    await tester.pump();
    expect(map.camera.rotation, 0);
    expect(map.camera.center, point);
    expect(map.camera.zoom, 15);
  });
  final date = DateTime.utc(2026);
  final hole = RoadMark(point, Kind.hole, '', date);
  testWidgets('Dugme bira samo rupu iz svog upozorenja', (tester) async {
    final other = RoadMark(const LatLng(44.801, 20.4), Kind.hole, '', date);
    final removed = <RoadMark>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              HoleAlert(mark: hole, meters: 20, onRemove: removed.add),
              HoleAlert(mark: other, meters: 85, onRemove: removed.add),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('Nema više rupe').last);
    expect(removed, [other]);
  });
  test('Provera posle sedam dana', () {
    final restored = RoadMark.fromJson(jsonDecode(jsonEncode(hole)));
    expect(restored.due(date.add(const Duration(days: 6))), false);
    expect(restored.due(date.add(const Duration(days: 7))), true);
    expect(
      RoadMark(
        point,
        Kind.school,
        '',
        date,
      ).due(date.add(const Duration(days: 8))),
      false,
    );
  });
  test('Najbliže prvo, bez udaljenih oznaka', () {
    final sign = RoadMark(const LatLng(44.801, 20.4), Kind.limit, '40', date);
    final far = RoadMark(const LatLng(44.802, 20.4), Kind.school, '', date);
    expect(nearby(point, [far, sign, hole]).map((e) => e.mark), [hole, sign]);
  });
  testWidgets('Prazno ograničenje se odbija', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: MarkForm(point))),
    );
    await tester.tap(find.text('Odredi smer'));
    await tester.pump();
    expect(find.text('Unesi vrednost'), findsOneWidget);
  });
  test('Ograničenje se filtrira po smeru i čuva kroz JSON', () {
    final sign = RoadMark(
      point,
      Kind.limit,
      '50',
      date,
    ).directedTo(const LatLng(44.801, 20.4));
    final saved = RoadMark.fromJson(jsonDecode(jsonEncode(sign)));
    expect(nearby(point, [saved], heading: 355), hasLength(1));
    expect(nearby(point, [saved], heading: 180), isEmpty);
    expect(nearby(point, [saved]), hasLength(1));
    expect(
      nearby(point, [RoadMark(point, Kind.limit, '30', date)], heading: 180),
      hasLength(1),
    );
  });
}
