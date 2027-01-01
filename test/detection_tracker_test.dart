import 'dart:ui';
import 'package:e_suvozac/detection_tracker.dart';
import 'package:e_suvozac/sign_samples.dart';
import 'package:flutter_test/flutter_test.dart';

SignCandidate sign(
  String code, {
  double x = 100,
  double size = 30,
  double? score = .8,
  int? speed,
  double? width,
}) => (
  box: Rect.fromCenter(
    center: Offset(x, 100),
    width: width ?? size,
    height: size,
  ),
  code: code,
  confidence: score,
  rawText: null,
  attributes: <String, Object?>{'kmh': ?speed},
);

void main() {
  late DetectionTracker t;
  setUp(() => t = DetectionTracker());
  final stop = sign('STOP');
  test('Kamera prikazuje samo nedvosmisleno potvrđen broj', () {
    final limit = sign('RS:II-30', speed: 30);
    final first = t.update([limit], 0);
    expect(cameraSpeedReading([limit], first).speed, isNull);
    final stable = t.update([limit], 300);
    expect(cameraSpeedReading([limit], stable).speed, 30);
    expect(cameraSpeedReading([stop], []).clear, isFalse);
    expect(cameraSpeedReading([], []), (clear: false, speed: null));
    expect(cameraSpeedReading([limit], t.update([limit], 600)), (
      clear: false,
      speed: null,
    ));
    expect(cameraSpeedReading([sign('RS:II-30', speed: 50)], []), (
      clear: false,
      speed: null,
    ));
    for (final other in [
      sign('RS:II-30', speed: 50),
      sign('END_SPEED'),
      sign('END_ALL'),
    ]) {
      expect(cameraSpeedReading([limit, other], stable), (
        clear: true,
        speed: null,
      ));
    }
  });
  test('Potvrda, prekid i ponovno brojanje nakon isteka', () {
    expect(t.update([stop], 0), isEmpty);
    final first = t.update([stop], 250).single;
    expect(first.fresh, isTrue);
    final second = t.update([stop], 500).single;
    expect(second.fresh, isFalse);
    expect(second.sequence, same(first.sequence));
    expect(t.update([], 750), isEmpty);
    expect(t.update([stop], 1000), isEmpty);
    final resumed = t.update([stop], 1250).single;
    expect(resumed.fresh, isFalse);
    expect(resumed.sequence, isNot(same(first.sequence)));
    expect(t.update([stop], 3500), isEmpty);
    expect(t.update([stop], 3750).single.fresh, isTrue);
    expect(t.update([stop], 4000, view: 90), isEmpty);
  });
  test('OCR i različite brzine', () {
    final a = sign('RS:II-30', speed: 30, score: null);
    final b = sign('RS:II-30', speed: 50);
    t.update([a], 0);
    expect(t.update([a], 250).single.sign, a);
    expect(t.update([b], 500), isEmpty);
    expect(t.update([b], 750).single.fresh, isTrue);
  });
  test('Dva semafora i promena svetla', () {
    final g = sign('GREEN_SIGNAL'), r = sign('RED_SIGNAL', x: 125);
    t.update([g, r], 0);
    expect(t.update([r, g], 250).single.sign, r);
    expect(t.update([g, r], 500).where((s) => s.fresh).single.sign, g);
    final red = sign('RED_SIGNAL');
    expect(t.update([red, r], 750).single.sign, r);
    expect(t.update([r, red], 1000).where((s) => s.fresh).single.sign, red);
    expect(t.update([g], 1250), isEmpty);
    expect(t.update([g], 1500), isEmpty);
    expect(t.update([g], 1750).single.fresh, isTrue);
  });
  test('Nesigurni i bočni znaci', () {
    for (final c in [
      sign('STOP', width: 8),
      sign('GREEN_SIGNAL_LEFT', score: .55),
      sign('SCHOOL', score: .5),
      sign('UNKNOWN'),
    ]) {
      for (int i = 0; i < 4; i++) {
        expect(t.update([c], 250 * i), isEmpty);
      }
    }
  });
  test('Približavanje i udaljavanje', () {
    t.update([stop], 0);
    t.update([sign('STOP', size: 36)], 250);
    expect(t.update([sign('STOP', size: 43)], 500).single.approaching, isTrue);
    t.update([stop], 750);
    expect(t.update([sign('STOP', size: 22)], 1000), isEmpty);
  });
}
