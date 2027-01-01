import 'package:e_suvozac/camera_menu.dart';
import 'package:e_suvozac/signal_focus.dart';
import 'package:e_suvozac/live_signs.dart';
import 'package:e_suvozac/sign_samples.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Podela prostora čuva mapu i propušta dodire', (tester) async {
    var taps = 0;
    Widget layout(CameraLayout mode) => MaterialApp(
      home: DriveLayout(
        layout: mode,
        map: GestureDetector(
          key: const Key('map'),
          behavior: HitTestBehavior.opaque,
          onTap: () => taps++,
        ),
        panel: mode != CameraLayout.map
            ? const ColoredBox(key: Key('camera'), color: Colors.black)
            : const Align(),
      ),
    );
    final map = find.byKey(const Key('map'));
    await tester.pumpWidget(layout(CameraLayout.map));
    final original = tester.element(map);
    final full = tester.getRect(map);
    await tester.pumpWidget(layout(CameraLayout.split));
    final upper = tester.getRect(find.byKey(const Key('camera')));
    expect(upper.height, full.height / 2);
    expect(tester.getRect(map).top, upper.bottom);
    expect(tester.getSize(map), upper.size);
    await tester.tap(map);
    expect(taps, 1);
    await tester.pumpWidget(layout(CameraLayout.camera));
    expect(map, findsNothing);
    expect(tester.getRect(find.byKey(const Key('camera'))), full);
    await tester.tap(find.byKey(const Key('camera')));
    expect(taps, 1);
    await tester.pumpWidget(layout(CameraLayout.map));
    expect(tester.element(map), same(original));
    expect(tester.getRect(map), full);
  });
  test('Izveštaj razlikuje kadrove, ponovljene detekcije i upisane slike', () {
    final report = TripReport('Moj model · abc', CameraMode.route);
    const SignCandidate arrow = (
      code: 'GREEN_SIGNAL_LEFT',
      attributes: {},
      box: Rect.zero,
      confidence: .8,
      rawText: null,
    );
    report.record(
      [arrow],
      elapsedMs: 250,
      hasCandidates: true,
      hasConfirmation: true,
    );
    report.record(
      [],
      elapsedMs: 500,
      hasCandidates: true,
      hasConfirmation: true,
    );
    report.record(
      [],
      elapsedMs: 750,
      hasCandidates: false,
      hasConfirmation: false,
    );
    report.record(
      [],
      elapsedMs: 1000,
      hasCandidates: true,
      hasConfirmation: false,
    );
    report.record(
      [arrow],
      elapsedMs: 1250,
      hasCandidates: true,
      hasConfirmation: true,
    );
    final result = report.summary(const Duration(seconds: 2), 1, gib, 2, true);
    for (final label in [
      'Strelica levo · zeleno · 2',
      '2.5 FPS',
      'Bez kandidata · 1',
      'Kandidati bez potvrde · 1',
      'Sa potvrdom · 3',
      '00:01 · Strelica levo · zeleno · 80%',
      'Sačuvano fotografija · 1',
      '1.00 GB',
      'Preskočeno ponavljanja · 2',
      'greške',
      'Moj model · abc',
    ]) {
      expect(result, contains(label));
    }
  });
  testWidgets('Kamera prikazuje model, kvotu i izveštaj pre izbora rute', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    CameraMode? selected;
    var direction = SignalDirection.all;
    var layout = CameraLayout.map;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                selected = await showDialog<CameraMode>(
                  context: context,
                  builder: (_) => CameraMenu(
                    onDirectionChanged: (d) => direction = d,
                    onLayoutChanged: (value) => layout = value,
                    model: Future.value('Moj model · abc'),
                    usage: Future.value((gib, 2 * gib)),
                    change: () {},
                    reports: const ['Test prethodne sesije', 'Starija vožnja'],
                  ),
                );
              },
              child: const Text('Otvori'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Otvori'));
    await tester.pumpAndSettle();
    expect(find.text('Moj model · abc'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      .5,
    );
    await tester.tap(find.text('Poslednji izveštaj'));
    await tester.pumpAndSettle();
    expect(find.text('Test prethodne sesije'), findsOneWidget);
    await tester.tap(find.text('Zatvori'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Istorija vožnji (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Starija vožnja'));
    await tester.pumpAndSettle();
    expect(find.text('Izveštaj vožnje'), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Zatvori').last);
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.text('Raspored'));
    await tester.tap(find.text('Raspored'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(
        CheckedPopupMenuItem<CameraLayout>,
        'Kamera i mapa 50/50',
      ),
    );
    await tester.pumpAndSettle();
    expect(layout, CameraLayout.split);
    expect(find.text('Kamera i mapa 50/50'), findsOneWidget);
    final filter = find.byType(DropdownButtonFormField<SignalDirection>);
    await tester.ensureVisible(filter);
    await tester.tap(filter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pravo').last);
    await tester.pumpAndSettle();
    expect(direction, SignalDirection.straight);
    await tester.ensureVisible(find.text('Testna ruta'));
    await tester.tap(find.text('Testna ruta'));
    await tester.pumpAndSettle();
    expect(selected, CameraMode.route);
  });
  test('Istorija prenosi stari izveštaj i zadržava poslednjih 20', () async {
    SharedPreferences.setMockInitialValues({TripReport.key: 'stari'});
    final prefs = await SharedPreferences.getInstance();
    await TripReport.store(prefs, '0');
    expect(TripReport.history(prefs), ['0', 'stari']);
    for (var i = 1; i <= 20; i++) {
      await TripReport.store(prefs, '$i');
    }
    final reports = TripReport.history(prefs);
    expect(reports.length, 20);
    expect(reports.first, '20');
    expect(reports.last, '1');
  });
  testWidgets('Promena rasporeda u toku rada i čuvanje izbora', (tester) async {
    SharedPreferences.setMockInitialValues({'cameraSplitLayout': true});
    final prefs = await SharedPreferences.getInstance();
    var current = CameraLayout.read(prefs);
    expect(current, CameraLayout.split);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, refresh) => LayoutPicker(
              compact: true,
              current: current,
              onSelected: (value) {
                refresh(() => current = value);
                value.save(prefs);
              },
            ),
          ),
        ),
      ),
    );
    for (final next in [
      CameraLayout.camera,
      CameraLayout.map,
      CameraLayout.split,
    ]) {
      await tester.tap(find.byTooltip('Promeni raspored'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<CameraLayout>, next.title),
      );
      await tester.pumpAndSettle();
      expect(current, next);
      expect(CameraLayout.read(prefs), next);
    }
  });
}
