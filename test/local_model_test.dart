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
    ], const Size(200, 100));
    expect(
      found.map((f) => f.code),
      containsAll(['RS:II-30', 'OTHER', 'SCHOOL']),
    );
    expect(found.length, 4);
    expect(found.map((f) => f.attributes['kmh']), containsAll([10, 30]));
    expect(localClasses.length, 56);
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
