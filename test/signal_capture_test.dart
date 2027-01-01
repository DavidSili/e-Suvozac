import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:e_suvozac/sign_samples.dart';
import 'package:e_suvozac/signal_capture.dart';
import 'package:e_suvozac/signal_focus.dart';

SignCandidate sign(String code) => (
  box: const Rect.fromLTWH(150, 80, 14, 42),
  code: code,
  confidence: .9,
  rawText: null,
  attributes: <String, Object?>{},
);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final red = sign('RED_SIGNAL'),
      green = sign('GREEN_SIGNAL'),
      yellow = sign('RED_YELLOW_SIGNAL');
  SignalFocus focus(SignCandidate s) =>
      SignalFocus.select([s], [s], 320, 240, SignalDirection.all);
  test('Prilazak, čekanje, promena i prekid', () {
    final sampler = SignalSampler();
    String? read(int ms, SignCandidate s, [int speed = 0]) =>
        sampler.observe(ms, [s], focus(s), speed);
    expect(sampler.observe(0, [], SignalFocus.empty, 20), isNull);
    expect(read(0, red, 30), 'first');
    expect(read(750, red, 30), isNull);
    expect(read(1000, red, 20), 'approach');
    for (int t = 1250; t < 11000; t += 250) {
      expect(read(t, red), isNull);
    }
    expect(read(11000, red), 'waiting');
    expect(read(11250, yellow), 'change');
    expect(read(11500, yellow), 'redYellow');
    expect(read(11750, green), 'change');
    expect(read(12000, green), 'after');
    expect(read(15000, red), 'first');
  });
  test('Dopunska strelica se čuva i kada je glavno svetlo isto', () {
    final sampler = SignalSampler();
    final arrow = sign('GREEN_ARROW_RIGHT');
    sampler.observe(0, [red], focus(red), 0);
    final both = [red, arrow];
    expect(
      sampler.observe(
        250,
        both,
        SignalFocus.select(both, both, 320, 240, SignalDirection.all),
        0,
      ),
      'arrow',
    );
  });
  test('Bafer, zasebni isečci i upis pre zatvaranja', () async {
    final root = await Directory.systemTemp.createTemp('signal-capture-');
    addTearDown(() => root.delete(recursive: true));
    final recorder = PictureRecorder();
    Canvas(recorder).drawColor(const Color(0xff445566), BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(320, 240);
    picture.dispose();
    final store = SignSamples(root);
    final capture = SignalCapture(
      store,
      'trip',
      'yolo',
      () => fail('Čuvanje nije uspelo'),
    );
    final time = DateTime.utc(2027);
    for (int t = 0; t <= 3500; t += 500) {
      final s = t < 3000 ? red : green;
      capture.add(
        t,
        image,
        [s, sign('STOP')],
        focus(s),
        time.add(Duration(milliseconds: t)),
        {'speedKmh': 0},
        50,
        'day',
      );
    }
    image.dispose();
    await capture.close();
    final dirs = (await store.frames()).reversed.toList();
    final rows = [
      for (final d in dirs)
        jsonDecode(File('${d.path}/sample.json').readAsStringSync()),
    ];
    expect(rows.map((e) => e['captureReason']), [
      'first',
      'before',
      'before',
      'before',
      'before',
      'change',
      'after',
    ]);
    expect(
      rows[1]['startedUtc'],
      time.add(const Duration(seconds: 1)).toIso8601String(),
    );
    expect(rows[1]['width'], 142);
    expect(rows[1]['signs'].single['box'], [64, 64, 14, 42]);
    expect(rows[1]['signalArea'], [86, 16, 320, 240]);
    expect(rows[1]['source'], 'signal');
    expect(rows[1]['routeId'], 'trip');
    expect(rows.first['width'], 320);
    expect(File('${dirs.first.path}/sign-0.png').existsSync(), isTrue);
    expect(capture.saved, 7);
  });
}
