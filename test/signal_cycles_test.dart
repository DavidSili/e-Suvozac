import 'dart:convert';
import 'package:e_suvozac/restrictions.dart';
import 'package:e_suvozac/signal_focus.dart';
import 'package:e_suvozac/signal_cycles.dart';
import 'package:e_suvozac/signal_history_view.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const point = LatLng(46.1, 19.65);
  const site = (point: point, arm: 180);
  const main = SignalDirection.all;
  final start = DateTime.utc(2027);
  DateTime at(int sec) => start.add(Duration(seconds: sec));
  late SignalHistory h;
  setUp(() => h = SignalHistory());
  void record(int sec, String code, {String session = 'a'}) {
    h.record(session, site, at(sec), {main: code});
  }

  const red = 'RED_SIGNAL', green = 'GREEN_SIGNAL', amber = 'YELLOW_SIGNAL';
  test('Samo jedna raskrsnica ispred vozila, pamti prilaz pri stajanju', () {
    final approach = SignalApproach();
    const geo = Distance();
    final fix = geo.offset(point, 30, 180);
    const junction = Junction(point, [90, 180, 270]);
    expect(approach.locate([junction], fix, start, 5, 10, 0), site);
    expect(approach.locate([junction], fix, at(60), 5, 0, null), site);
    expect(approach.locate([junction], fix, at(65), 25, 0, null), isNull);
    expect(
      approach.locate(
        [
          junction,
          Junction(geo.offset(point, 20, 0), [180]),
        ],
        fix,
        at(66),
        5,
        0,
        null,
      ),
      isNull,
    );
    expect(approach.locate([junction], fix, at(300), 5, 0, null), site);
    expect(approach.locate([junction], fix, at(550), 5, 0, null), isNull);
    expect(approach.locate([junction], fix, at(551), 5, 8, 180), isNull);
  });
  test('Samo promene, bez sabiranja preko prekida i novih vožnji', () {
    record(0, red);
    record(1, red);
    record(2, green);
    record(3, red);
    record(8, green);
    record(9, red);
    record(10, green, session: 'b');
    h.record('b', site, at(11), {SignalDirection.left: red});
    h.record('b', (point: point, arm: 90), at(12), {main: red});
    expect(h.groups.length, 3);
    final rows = h.groups.values.first;
    expect(rows.length, 6);
    final stats = CycleAnalysis(rows);
    expect(stats.waits, [2.0]);
    expect(stats.seconds, isEmpty);
    final data = jsonDecode(jsonEncode(h.events)) as List;
    final restored = SignalHistory()
      ..events.addAll(data.map((e) => SignalEvent.fromJson(e)));
    expect(restored.groups.length, 3);
    restored.remove((site: site, direction: main));
    expect(restored.groups.length, 2);
  });
  test('Tri puna ciklusa, delimični početak se izostavlja', () {
    for (int i = 0; i <= 185; i++) {
      final t = i % 60;
      record(
        i,
        t < 4
            ? red
            : t == 4
            ? 'RED_YELLOW_SIGNAL'
            : t < 32
            ? green
            : t < 35
            ? amber
            : red,
      );
    }
    final result = CycleAnalysis(h.events);
    expect(result.seconds, [60, 60, 60]);
    expect(result.period, 60);
    for (int i = 186; i <= 260; i++) {
      record(
        i,
        i < 210
            ? green
            : i < 260
            ? red
            : green,
      );
    }
    expect(CycleAnalysis(h.events).period, isNull);
  });
  test('Promena bez prelaska na crveno nije ciklus', () {
    for (int i = 0; i < 90; i++) {
      record(i, i % 30 == 0 ? amber : green);
    }
    expect(CycleAnalysis(h.events).seconds, isEmpty);
  });
  testWidgets('Pregled i trajanje kratkog čekanja', (tester) async {
    record(0, red);
    record(2, green);
    await tester.pumpWidget(
      MaterialApp(home: SignalHistoryView(h, onDelete: (_) {})),
    );
    await tester.tap(find.textContaining('Opšti'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2.0 s'), findsOneWidget);
    expect(find.textContaining('Nedovoljno ciklusa'), findsOneWidget);
  });
}
