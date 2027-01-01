import 'dart:typed_data';
import 'dart:ui';
import 'package:e_suvozac/live_frame.dart';
import 'package:e_suvozac/scene_filter.dart';
import 'package:e_suvozac/sign_samples.dart';
import 'package:flutter_test/flutter_test.dart';

LiveFrame sample({int offset = 0, int change = 0}) {
  final pixels = Uint8List(128 * 96 * 4);
  for (int i = 0; i < pixels.length; i += 4) {
    final value = 100 + offset + (i < pixels.length ~/ 2 ? change : 0);
    pixels.fillRange(i, i + 3, value);
    pixels[i + 3] = 255;
  }
  return (width: 128, height: 96, pixels: pixels, rings: []);
}

SignCandidate sign(String code, {double x = 20, int? speed}) => (
  box: Rect.fromLTWH(x, 20, 10, 25),
  code: code,
  confidence: .9,
  attributes: {'kmh': ?speed},
  rawText: null,
);

void main() {
  test('Dvadeset skoro identičnih kadrova dok auto stoji daje jedan upis', () {
    final filter = SceneFilter();
    final route = RouteSampler();
    int saved = 0;
    for (int i = 0; i < 20; i++) {
      expect(route.observe([], i * 2000), CaptureReason.interval);
      if (filter.accept(
        sample(offset: i % 8, change: i % 4),
        0,
        [],
        speed: 0,
        newSign: false,
      )) {
        saved++;
      }
    }
    expect(saved, 1);
  });
  test(
    'Poređenje sa sačuvanim kadrom otkriva postepeni polazak i promenu orijentacije',
    () {
      final f = SceneFilter();
      bool accept(int change, {int orientation = 0, num? speed = 0}) =>
          f.accept(
            sample(change: change),
            orientation,
            [],
            speed: speed,
            newSign: false,
          );
      expect(accept(0), isTrue);
      expect(accept(12), isFalse);
      expect(accept(24), isTrue);
      expect(accept(24, orientation: 90), isTrue);
      expect(accept(24, orientation: 90, speed: null), isFalse);
      expect(accept(34, orientation: 90, speed: 20), isTrue);
    },
  );
  test('Potvrđena promena semafora prolazi pre isteka intervala', () {
    final filter = SceneFilter();
    final route = RouteSampler();
    final frame = sample();
    final red = sign('RED_SIGNAL'), green = sign('GREEN_SIGNAL');
    expect(route.observe([], 0), CaptureReason.interval);
    expect(filter.accept(frame, 0, [red], speed: 0, newSign: false), isTrue);
    expect(filter.hasNewSign([sign('RED_SIGNAL', x: 22)]), isFalse);
    final changed = filter.hasNewSign([green]);
    expect(route.observe([], 750, newSign: changed), CaptureReason.detection);
    expect(
      filter.accept(frame, 0, [green], speed: 0, newSign: changed),
      isTrue,
    );
    expect(route.observe([], 2000), isNull);
    expect(filter.hasNewSign([red]), isTrue);
    expect(filter.hasNewSign([green, green]), isTrue);
    expect(
      route.observe([], RouteSampler.limit.inMilliseconds, newSign: true),
      isNull,
    );
  });
  test('Različiti brojevi i znak na drugoj strani kadra nisu duplikati', () {
    final f = SceneFilter();
    f.accept(
      sample(),
      0,
      [sign('RS:II-30', speed: 30)],
      speed: null,
      newSign: false,
    );
    expect(f.hasNewSign([sign('RS:II-30', speed: 50)]), isTrue);
    expect(f.hasNewSign([sign('RS:II-30', speed: 30, x: 90)]), isTrue);
  });
}
