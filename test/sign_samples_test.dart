import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:crypto/crypto.dart';
import 'package:e_suvozac/collection_stats.dart';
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
    expect(data['image'], 'frame.jpg');
    expect((await File('${dir.path}/frame.jpg').readAsBytes()).take(3), [
      255,
      216,
      255,
    ]);
    expect((await File('${dir.path}/sign-0.png').readAsBytes()).take(4), [
      137,
      80,
      78,
      71,
    ]);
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
  test('Potvrda mora obuhvatiti sve fajlove bez izmena', () async {
    final dir = await save('camera');
    final store = SignSamples(root);
    final files = <String, String>{};
    await for (final file in dir.list()) {
      files[file.uri.pathSegments.last] = sha256
          .convert(await File(file.path).readAsBytes())
          .toString();
    }
    final id = 'frame-${DateTime.utc(2026).microsecondsSinceEpoch}';
    String receipt() => jsonEncode({
      'format': 'esuvozac-receipt-1',
      'frames': {id: files, '../other': files},
    });
    expect(await store.verified(receipt()), hasLength(1));
    final hash = files.remove('sign-1.png')!;
    expect(await store.verified(receipt()), isEmpty);
    files['sign-1.png'] = hash;
    await File('${dir.path}/frame.jpg').writeAsBytes([0, 1, 2]);
    expect(await store.verified(receipt()), isEmpty);
    expect(await dir.exists(), isTrue);
  });
  test('GPS filter zadržava nove uslove i nepouzdane detekcije', () {
    final seen = SeenSigns();
    final p = {
      'latitude': 46.1,
      'longitude': 19.6,
      'accuracyMeters': 5,
      'headingDegrees': 355,
    };
    seen.match(p, [50], 'bright', record: true);
    expect(seen.match({...p, 'headingDegrees': 4}, [50], 'bright'), isTrue);
    expect(seen.match({...p, 'headingDegrees': 180}, [50], 'bright'), isFalse);
    expect(seen.match({...p, 'accuracyMeters': 12}, [50], 'bright'), isFalse);
    expect(seen.match({...p, 'latitude': 46.101}, [50], 'bright'), isFalse);
    expect(seen.match(p, [50], 'dark'), isFalse);
    expect(seen.match(p, [30], 'bright'), isFalse);
    expect(seen.match(p, [null], 'bright'), isFalse);
    expect(seen.match(p, [50, 50], 'bright'), isFalse);
  });
  test(
    'Testna ruta čuva i kadar bez detekcija sa identifikatorom vožnje',
    () async {
      final start = DateTime.utc(2026, 12, 28);
      final dir = await SignSamples(root).save(
        frame,
        [],
        source: 'route',
        routeId: start.toIso8601String(),
        started: start,
        location: null,
        model: 'test',
        elapsedMs: 30,
      );
      final data = jsonDecode(
        await File('${dir.path}/sample.json').readAsString(),
      );
      expect(data['routeId'], start.toIso8601String());
      expect(data['source'], 'route');
      expect(data['signs'], isEmpty);
      expect(await File('${dir.path}/frame.jpg').length(), greaterThan(0));
    },
  );
  test('Potrošnja i preostalo vreme zavise od trajanja sesija', () {
    const stats = CollectionStats(1048576, 1800000, 2);
    expect(stats.perHour, 2097152);
    expect(stats.remaining(10485760), 5);
    expect(stats.remaining(-1), 0);
    expect(const CollectionStats(0, 0, 0).remaining(gib), isNull);
  });
}
