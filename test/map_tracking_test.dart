import 'package:e_suvozac/main.dart' show MapWheelZoom, MapZoomSlider;
import 'package:e_suvozac/map_tracking.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const start = LatLng(46.098, 19.65);
  const next = LatLng(46.099, 19.652);
  late MapController map;
  late MapTracking tracking;
  Future<void> setup(WidgetTester tester) async {
    map = MapController();
    tracking = MapTracking();
    addTearDown(map.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) => FlutterMap(
              mapController: map,
              options: MapOptions(
                initialCenter: start,
                initialZoom: 15,
                onMapEvent: (event) {
                  final before = tracking.enabled;
                  tracking.handle(event);
                  if (before != tracking.enabled) update(() {});
                },
              ),
              children: [
                const MapWheelZoom(),
                const MapZoomSlider(),
                Align(
                  alignment: Alignment.topLeft,
                  child: MapFollowButton(
                    active: tracking.enabled,
                    onPressed: () {
                      update(() => tracking.setEnabled(!tracking.enabled));
                      tracking.followPosition(map, next);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Prevlačenje prekida praćenje, dugme centrira i menja režim', (
    tester,
  ) async {
    await setup(tester);
    await tester.drag(find.byType(FlutterMap), const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(tracking.enabled, isFalse);
    final browsed = map.camera.center;
    expect(browsed, isNot(start));
    tracking.followPosition(map, next);
    expect(map.camera.center, browsed);
    await tester.tap(find.byTooltip('Centriraj i prati lokaciju'));
    await tester.pumpAndSettle();
    expect(map.camera.center, next);
    await tester.tap(find.byTooltip('Isključi praćenje'));
    await tester.pumpAndSettle();
    tracking.followPosition(map, start);
    expect(map.camera.center, next);
    expect(tracking.enabled, isFalse);
  });

  testWidgets('Točkić i slajder čuvaju praćenje i izabrani zum', (
    tester,
  ) async {
    await setup(tester);
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(120, 220),
        scrollDelta: Offset(0, -100),
      ),
    );
    await tester.pumpAndSettle();
    expect(map.camera.zoom, 15.5);
    expect(tracking.enabled, isTrue);
    await tester.drag(find.byType(Slider), const Offset(0, 35));
    await tester.pumpAndSettle();
    final zoom = map.camera.zoom;
    expect(zoom, isNot(15.5));
    tracking.followPosition(map, next);
    expect(map.camera.center, next);
    expect(map.camera.zoom, zoom);
    expect(tracking.needsCenter(map.camera, next), isFalse);
    expect(tracking.needsCenter(map.camera, const LatLng(0, 0)), isTrue);
  });

  testWidgets('Dvostruki dodir ne menja režim mape', (tester) async {
    await setup(tester);
    for (final active in [true, false]) {
      tracking.setEnabled(active);
      final before = map.camera.zoom;
      for (var n = 0; n < 2; n++) {
        await tester.tapAt(const Offset(320, 250));
        await tester.pump(const Duration(milliseconds: 70));
      }
      await tester.pumpAndSettle();
      expect(map.camera.zoom, greaterThan(before));
      expect(tracking.enabled, active);
    }
  });

  testWidgets('Zum sa dva prsta ostavlja praćenje uključeno', (tester) async {
    await setup(tester);
    final left = await tester.startGesture(const Offset(190, 250));
    final right = await tester.startGesture(const Offset(310, 250));
    for (var i = 1; i <= 6; i++) {
      await left.moveTo(Offset(190 - i * 12, 250));
      await right.moveTo(Offset(310 + i * 16, 250));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await left.up();
    await right.up();
    await tester.pumpAndSettle();
    expect(map.camera.zoom, greaterThan(15));
    expect(tracking.enabled, isTrue);
    tracking.followPosition(map, next);
    expect(map.camera.center, next);
  });
}
