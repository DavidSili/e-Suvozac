import 'dart:convert';
import 'package:latlong2/latlong.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:e_suvozac/signal_panel.dart';
import 'package:timezone/data/latest.dart';
import 'package:e_suvozac/signal_cycles.dart';
import 'package:e_suvozac/signal_focus.dart';
import 'package:e_suvozac/signal_pattern.dart';

void main() {
  setUpAll(initializeTimeZones);
  const point = LatLng(46.1, 19.65);
  const site = (point: point, arm: 180);
  final base = DateTime.utc(2027, 1, 4, 7);
  DateTime at(int s) => base.add(Duration(seconds: s));
  List<SignalEvent> samples({
    List<int> offsets = const [0, 420, 1080],
    bool one = false,
  }) {
    final events = <SignalEvent>[];
    for (final t in offsets) {
      void add(int delta, String code, {bool start = false}) {
        events.add(
          SignalEvent(
            site,
            SignalDirection.all,
            code,
            at(t + delta),
            start,
            one ? 'a' : 'trip-$t',
          ),
        );
      }

      add(-1, 'RED_YELLOW_SIGNAL', start: true);
      add(0, 'GREEN_SIGNAL');
      add(25, 'YELLOW_SIGNAL');
      add(28, 'RED_SIGNAL');
      add(58, 'RED_YELLOW_SIGNAL');
    }
    return events;
  }

  test('Kratke sesije daju isti period bez ijednog celog ciklusa', () {
    final data = samples();
    expect(CycleAnalysis(data).seconds, isEmpty);
    final model = SignalPattern.fit(data, at(1150));
    expect(model.period, 60);
    expect(model.sessions, 3);
    expect(model.predict(at(1150)), (code: 'GREEN_SIGNAL', remaining: 15));
    expect(model.predict(at(1175)), (code: 'RED_SIGNAL', remaining: 23));
    expect(model.predict(at(1164)), isNull);
    expect(model.predict(at(1260)), isNull);
  });
  test('Različiti režimi, zastareli podaci i prekidi jedne sesije', () {
    expect(SignalPattern.fit(samples(one: true), at(1150)).period, isNull);
    expect(
      SignalPattern.fit(
        samples(),
        at(1150).add(const Duration(days: 5)),
      ).sessions,
      0,
    );
    expect(
      SignalPattern.fit(
        samples(),
        at(1150).add(const Duration(hours: 6)),
      ).sessions,
      0,
    );
    expect(
      SignalPattern.fit(
        samples(),
        at(1150).add(const Duration(days: 35)),
      ).sessions,
      0,
    );
    expect(signalRegime(belgradeTime(base)), 'Radni dan · jutro');
    expect(
      signalRegime(belgradeTime(base.add(const Duration(hours: 12)))),
      'Radni dan · veče',
    );
  });
  test('Neslaganje vremena i nedostatak faza ne daju prognozu', () {
    expect(
      SignalPattern.fit(
        samples(offsets: [0, 420, 1090]),
        at(1160),
      ).predict(at(1160)),
      isNull,
    );
    final partial = samples()..removeWhere((e) => e.code == 'YELLOW_SIGNAL');
    expect(SignalPattern.fit(partial, at(1150)).predict(at(1150)), isNull);
  });
  test('Ne bira između više mogućih perioda', () {
    final data = samples(offsets: [0, 120, 240])
      ..removeWhere(
        (e) =>
            !e.start &&
            (e.code == 'RED_SIGNAL' || e.code == 'RED_YELLOW_SIGNAL'),
      );
    final model = SignalPattern.fit(data, at(305));
    expect(model.status, 'Više mogućih perioda');
    expect(model.predict(at(305)), isNull);
  });
  testWidgets('Panel razdvaja zapis i procenu', (tester) async {
    final history = SignalHistory()..events.add(samples().first);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: SignalPanel(history, point))),
    );
    expect(find.textContaining('Poslednji zapis kamere'), findsOneWidget);
    expect(find.text('Trenutno bez procene'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpWidget(const SizedBox());
  });
  test('Stari zapisi ostaju čitljivi, ne stvaraju izmišljene sesije', () {
    final data = samples();
    final rows = (jsonDecode(jsonEncode(data)) as List);
    expect(SignalEvent.fromJson(rows.first).session, 'trip-0');
    final legacy = rows
        .map((row) => SignalEvent.fromJson(row.sublist(0, 7)))
        .toList();
    expect(SignalPattern.fit(legacy, at(1150)).sessions, 0);
  });
}
