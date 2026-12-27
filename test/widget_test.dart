import 'dart:convert';
import 'package:e_suvozac/main.dart' show HoleAlert;
import 'package:e_suvozac/road_mark.dart';
import 'package:e_suvozac/mark_form.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  const point = LatLng(44.8, 20.4);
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
    await tester.tap(find.text('Sačuvaj'));
    await tester.pump();
    expect(find.text('Unesi vrednost'), findsOneWidget);
  });
}
