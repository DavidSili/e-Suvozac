import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:e_suvozac/sign_samples.dart';
import 'package:e_suvozac/signal_focus.dart';
import 'package:e_suvozac/detection_tracker.dart';

SignCandidate lamp(
  String code, {
  double x = 300,
  double width = 15,
  String? original,
}) => (
  code: code,
  box: Rect.fromLTWH(x, 100, width, 45),
  confidence: .95,
  rawText: null,
  attributes: <String, Object?>{
    if (original != null) ...{'originalCode': original, 'colorCheck': true},
  },
);

void main() {
  final red = lamp('RED_SIGNAL');
  final green = lamp('GREEN_SIGNAL');
  final left = lamp('GREEN_SIGNAL_LEFT', x: 200);
  final straight = lamp('RED_YELLOW_SIGNAL_STRAIGHT', x: 345);
  final arrow = lamp('GREEN_ARROW_RIGHT', x: 330, width: 40);
  SignalFocus select(
    List<SignCandidate> input, {
    List<SignCandidate>? stable,
    SignalDirection filter = SignalDirection.all,
  }) => SignalFocus.select(input, stable ?? input, 640, 480, filter);

  test('Glavni signal i dopunska strelica ostaju odvojeni', () {
    final result = select([red, arrow]);
    expect(result.phases, {SignalDirection.all: 'RED_SIGNAL'});
    expect(result.labels, ['Opšti · crveno', 'Dopunska strelica · desno']);
    expect(select([red, arrow], filter: SignalDirection.left).labels, [
      'Opšti · crveno',
    ]);
  });
  test('Filter ne prenosi boju sa bočnog na izabrani smer', () {
    final result = select([
      left,
      straight,
      arrow,
    ], filter: SignalDirection.straight);
    expect(result.labels, ['Pravo · crveno i žuto']);
    expect(result.highlight, {straight});
    expect(select([left], filter: SignalDirection.right).labels, isEmpty);
  });
  test('Neslaganje boja uključujući novi nepotvrđeni signal', () {
    final result = select([red, green], stable: [green]);
    expect(result.labels, ['Opšti · nejasno']);
    expect(result.phases, isEmpty);
    expect(result.highlight, isEmpty);
    expect(select([green, lamp('TRAFFIC_LIGHT')]).highlight, isEmpty);
  });
  test('Bočni profil i ivica kadra se ne ističu', () {
    expect(
      select([
        lamp('RED_SIGNAL', width: 6),
        lamp('GREEN_SIGNAL', x: 10),
      ]).labels,
      isEmpty,
    );
  });
  test('Ispravka boje ostaje vezana za originalni smer', () {
    final corrected = lamp('RED_SIGNAL', original: 'GREEN_SIGNAL_LEFT');
    expect(select([corrected]).labels, ['Levo · crveno']);
    expect(
      select([corrected], filter: SignalDirection.straight).labels,
      isEmpty,
    );
  });
  test('Zeleno čeka tri kadra i nestaje pri gubitku detekcije', () {
    final tracker = DetectionTracker();
    SignalFocus update(List<SignCandidate> input, int ms) => select(
      input,
      stable: tracker.update(input, ms).map((s) => s.sign).toList(),
    );
    expect(update([green], 0).labels, isEmpty);
    expect(update([green], 250).labels, isEmpty);
    expect(update([green], 500).labels, ['Opšti · zeleno']);
    expect(update([], 750).labels, isEmpty);
  });
}
