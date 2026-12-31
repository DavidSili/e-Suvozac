import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'package:crypto/crypto.dart';
import 'package:e_suvozac/vision.dart';
import 'package:e_suvozac/local_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('ESUV1 proverava sadržaj i redosled oznaka', () {
    final bytes = [1, 2, 3, 4];
    Uint8List package(String classes) => Uint8List.fromList([
      ...ascii.encode('ESUV1\n${sha256.convert(bytes)}\n$classes\n'),
      ...bytes,
    ]);
    final data = package(localClasses.join(','));
    expect(
      decodeModelPackage(package(localClasses.take(76).join(','))).bytes,
      bytes,
    );
    expect(
      decodeModelPackage(package(localClasses.take(64).join(','))).bytes,
      bytes,
    );
    expect(
      decodeModelPackage(package(localClasses.take(60).join(','))).bytes,
      bytes,
    );
    expect(
      decodeModelPackage(package(localClasses.take(59).join(','))).bytes,
      bytes,
    );
    expect(
      decodeModelPackage(package(localClasses.take(57).join(','))).bytes,
      bytes,
    );
    expect(
      decodeModelPackage(package(localClasses.take(56).join(','))).bytes,
      bytes,
    );
    final model = decodeModelPackage(data);
    expect(model.bytes, bytes);
    expect(model.id, 'local_${sha256.convert(bytes)}');
    data.last = 0;
    expect(() => decodeModelPackage(data), throwsFormatException);
    expect(
      () => decodeModelPackage(package(localClasses.reversed.join(','))),
      throwsFormatException,
    );
    expect(() => decodeModelPackage(Uint8List(0)), throwsFormatException);
  });
  test('Lokalni model čuva obe granične klase, brzinu i zonu škole', () {
    Float32List row(int id, double x) =>
        Float32List.fromList([id.toDouble(), .85, x, 50, 18, 18]);
    final found = decodeObjects(Detector.custom, [
      row(0, 10),
      row(2, 40),
      row(55, 80),
      row(26, 120),
      row(56, 160),
      row(57, 185),
      row(58, 210),
      row(59, 235),
      row(60, 260),
      row(61, 285),
      row(62, 310),
      row(63, 335),
    ], const Size(355, 100));
    final arrows = decodeObjects(Detector.custom, [
      row(64, 360),
      row(70, 385),
      row(75, 410),
      row(76, 435),
      row(77, 460),
      row(78, 485),
      row(79, 510),
      row(80, 535),
      row(81, 560),
      row(82, 585),
      row(localClasses.length, 610),
    ], const Size(630, 100));
    expect(
      [...found, ...arrows].map((f) => f.code),
      containsAll([
        'RS:II-30',
        'OTHER',
        'SCHOOL',
        'BUS_STOP',
        'NO_LEFT_TURN',
        'NO_RIGHT_TURN',
        'CYCLE_PATH',
        'RED_YELLOW_SIGNAL',
        'GREEN_ARROW_RIGHT',
        'GREEN_ARROW_LEFT',
        'ARROW_SIGNAL_OFF',
        'RED_SIGNAL_LEFT',
        'GREEN_SIGNAL_STRAIGHT',
        'RED_YELLOW_SIGNAL_RIGHT',
        'TAXI_STOP',
        'ONE_WAY_LEFT',
        'ONE_WAY_RIGHT',
        'CYCLE_PATH_END',
        'CYCLISTS',
        'FUEL_STATION',
        'ROUNDABOUT_AHEAD',
      ]),
    );
    expect(found.length, 12);
    expect(arrows.length, 10);
    expect(found.map((f) => f.attributes['kmh']), containsAll([10, 30]));
    expect(localClasses.length, 90);
    final signs = decodeObjects(Detector.custom, [
      for (var id = 83; id <= 89; id++) row(id, 20.0 + (id - 83) * 25),
    ], const Size(190, 100));
    expect(signs.map((f) => f.code), unorderedEquals([
      'NO_TRUCK_BUS',
      'DEAD_END_LEFT',
      'DEAD_END_RIGHT',
      'DEAD_END',
      'TOW_AWAY',
      'NO_MOTORCYCLE',
      'NO_MOPED',
    ]));
  });
  test('Prethodna lokalna verzija se može ponovo izabrati', () async {
    final id = 'local_${'a' * 64}';
    SharedPreferences.setMockInitialValues({Detector.key: id});
    final prefs = await SharedPreferences.getInstance();
    expect(Detector.selected(prefs), Detector.custom);
    expect(Detector.custom.fileId, id);
    await prefs.setString(Detector.key, Detector.tiny.version);
    expect(Detector.selected(prefs), Detector.tiny);
    await prefs.setString(Detector.key, 'local_../x');
    expect(Detector.selected(prefs), Detector.basic);
  });
  final sample = Platform.environment['ESUV_TEST_MODEL'];
  if (sample != null) {
    test('Android čita stvarni izvoz probnog GPU treninga', () {
      final decoded = decodeModelPackage(File(sample).readAsBytesSync());
      expect(decoded.id, matches(localIdPattern));
      expect(decoded.bytes.length, greaterThan(1000000));
    });
  }
}
