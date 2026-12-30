import 'package:e_suvozac/camera_menu.dart';
import 'package:e_suvozac/sign_samples.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Izveštaj razlikuje kadrove, ponovljene detekcije i upisane slike', () {
    final report = TripReport('Moj model · abc', CameraMode.route);
    const SignCandidate arrow = (
      code: 'GREEN_SIGNAL_LEFT',
      attributes: {},
      box: Rect.zero,
      confidence: .8,
      rawText: null,
    );
    report.record([arrow]);
    report.record([]);
    report.record([arrow]);
    final result = report.summary(const Duration(seconds: 2), 1, gib, 2, true);
    for (final label in [
      'Strelica levo · zeleno · 2',
      '1.5 FPS',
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
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                selected = await showDialog<CameraMode>(
                  context: context,
                  builder: (_) => CameraMenu(
                    model: Future.value('Moj model · abc'),
                    usage: Future.value((gib, 2 * gib)),
                    change: () {},
                    previous: 'Test prethodne sesije',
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
    await tester.tap(find.text('Testna ruta'));
    await tester.pumpAndSettle();
    expect(selected, CameraMode.route);
  });
}
