import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:e_suvozac/sign_samples.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Image frame;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('samples-');
    final recorder = PictureRecorder();
    Canvas(recorder).drawColor(const Color(0xffffffff), BlendMode.src);
    final picture = recorder.endRecording();
    frame = await picture.toImage(100, 80);
    picture.dispose();
  });
  tearDown(() async {
    frame.dispose();
    await root.delete(recursive: true);
  });
  Future<Directory> save(String source, {int quota = 100000}) =>
      SignSamples(root, limit: quota).save(
        frame,
        [
          for (final code in ['UNKNOWN', 'RS:III-24'])
            (
              box: const Rect.fromLTWH(10, 15, 30, 25),
              code: code,
              attributes: <String, Object?>{},
              rawText: null,
              confidence: null,
            ),
        ],
        source: source,
        started: DateTime.utc(2026),
        location: {'latitude': 46.1},
        model: 'test',
        elapsedMs: 20,
      );
  test('Jedan kadar, dva različita znaka, izvorna slika i GPS', () async {
    final dir = await save('camera');
    final data = jsonDecode(
      await File('${dir.path}/sample.json').readAsString(),
    );
    expect(data['location']['latitude'], 46.1);
    expect(data['signs'][0]['prediction']['code'], 'UNKNOWN');
    expect(data['signs'][1]['box'], [10, 15, 30, 25]);
    expect(data['signs'][1]['review'], isNull);
    expect(await dir.list().length, 4);
    expect((await SignSamples(root).frames()).single.path, dir.path);
  });
  test('Kadar uživo ima zaseban izvor i GPS u zbirci', () async {
    final dir = await save('live');
    final data = jsonDecode(
      await File('${dir.path}/sample.json').readAsString(),
    );
    expect(data['source'], 'live');
    expect(data['location']['latitude'], 46.1);
    expect(await File('${dir.path}/sign-0.png').exists(), isTrue);
  });
  test('Galerija nema trenutni GPS, primer se odbija', () async {
    final dir = await save('gallery');
    final data = jsonDecode(
      await File('${dir.path}/sample.json').readAsString(),
    );
    expect(data['location'], isNull);
    await expectLater(save('demo'), throwsArgumentError);
  });
  test('Prekoračenje kvote ne ostavlja nepotpun zapis', () async {
    await expectLater(
      save('camera', quota: 1),
      throwsA(isA<FileSystemException>()),
    );
    expect(await root.list().isEmpty, isTrue);
  });
}
