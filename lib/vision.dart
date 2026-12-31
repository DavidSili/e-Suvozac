import 'dart:io';
import 'package:flutter/foundation.dart' show compute;
import 'local_model.dart';
import 'dart:typed_data' show Float32List;
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'collection_stats.dart';
import 'sign_samples.dart';
import 'signal_check.dart';
import 'sign_reader.dart';

enum Detector {
  custom('Moj model', 'custom', '', '', '', 0),
  basic('Krugovi + OCR', liveModel, '', '', '', 0),
  yolo23(
    'YOLO26s',
    'yolo26s-23-0546d5ee+stop-ocr-v1',
    'kenantabak/yolo26s-highway-traffic-signs-23class-tr',
    'best.onnx',
    '0546d5ee0d99b3c86f3d62c4f73f7260aab49b3083356074b78cd75e6b3c8d21',
    38089296,
  ),
  tiny(
    'D-FINE',
    'dfine-nano-556855eb',
    'tinylens/traffic-sign-light-detector-small',
    'onnx/model_quantized.onnx',
    '556855eb8c445446203a15737363631c72197544a4d5f2777ba0b543f3139c7f',
    7106525,
  );

  const Detector(
    this.title,
    this._version,
    this.repo,
    this.remote,
    this.hash,
    this.bytes,
  );
  final String title, _version, repo, remote, hash;
  static String _localId = '';
  String get version => this == custom ? _localId : _version;
  String get fileId => this == custom ? _localId : name;
  final int bytes;
  static const channel = MethodChannel('rs.esuvozac/vision');
  static const key = 'signDetector';
  static Detector selected(SharedPreferences prefs) {
    final id = prefs.getString(key);
    if (id != null && localIdPattern.hasMatch(id)) {
      _localId = id;
      return custom;
    }
    return values.firstWhere(
      (m) => m != custom && m.version == id,
      orElse: () => basic,
    );
  }

  static Future<Directory> localRoot() async =>
      Directory((await channel.invokeMethod<String>('root'))!);
  static Future<List<String>> localVersions() async {
    final root = await localRoot();
    if (!await root.exists()) return [];
    final files = await root
        .list(followLinks: false)
        .where((f) => f is File && f.path.endsWith('.onnx'))
        .toList();
    return files
        .map((f) => f.uri.pathSegments.last.replaceFirst('.onnx', ''))
        .where(localIdPattern.hasMatch)
        .toList();
  }

  static Future<String?> importLocal() async {
    final path = await SignSamples.channel.invokeMethod<String>('model');
    if (path == null) return null;
    final temp = File(path);
    try {
      final decoded = await compute(
        decodeModelPackage,
        await temp.readAsBytes(),
      );
      final root = await localRoot();
      await root.create(recursive: true);
      final target = File('${root.path}/${decoded.id}.onnx');
      if (!await target.exists()) {
        final part = File('${target.path}.part');
        try {
          await part.writeAsBytes(decoded.bytes, flush: true);
          await part.rename(target.path);
          try {
            await verifyLocal(decoded.id);
          } catch (_) {
            await target.delete();
            rethrow;
          }
        } finally {
          if (await part.exists()) await part.delete();
        }
      } else {
        await verifyLocal(decoded.id);
      }
      return decoded.id;
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  static Future<void> verifyLocal(String id) async {
    if (!localIdPattern.hasMatch(id)) throw const FormatException();
    final f = File('${(await localRoot()).path}/$id.onnx');
    if ('local_${await sha256.bind(f.openRead()).first}' != id) {
      throw const FormatException();
    }
    try {
      await channel.invokeListMethod<Float32List>('detect', {
        'model': id,
        'width': 32,
        'height': 32,
        'rgba': Uint8List(32 * 32 * 4),
        'live': true,
      });
    } finally {
      await release();
    }
  }

  static Future<void> release() => channel.invokeMethod<void>('release');
  Future<File> file() async =>
      File('${await channel.invokeMethod<String>("root")}/$fileId.onnx');
  Future<bool> installed() async {
    if (this == basic) return true;
    if (this == custom) {
      return localIdPattern.hasMatch(fileId) && await (await file()).exists();
    }
    final f = await file();
    return await f.exists() && await f.length() == bytes;
  }

  Future<bool> importFile() async {
    final path = await SignSamples.channel.invokeMethod<String>('model');
    if (path == null) return false;
    final temp = File(path);
    try {
      if (await temp.length() != bytes ||
          (await sha256.bind(temp.openRead()).first).toString() != hash) {
        throw const FormatException();
      }
      await temp.rename((await file()).path);
      return true;
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<void> install(void Function(double) progress) async {
    if (this == basic) return;
    final target = await file();
    if (await installed() &&
        (await sha256.bind(target.openRead()).first).toString() == hash) {
      return;
    }
    final tmp = File('${target.path}.part');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(
        Uri.https('huggingface.co', '/$repo/resolve/main/$remote', {
          'download': 'true',
        }),
      );
      final response = await req.close().timeout(const Duration(seconds: 40));
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      final output = tmp.openWrite();
      var length = 0;
      try {
        await output.addStream(
          response.timeout(const Duration(seconds: 30)).map((chunk) {
            length += chunk.length;
            if (length > bytes) throw const FormatException();
            progress(length / bytes);
            return chunk;
          }),
        );
      } finally {
        await output.close();
      }
      if (length != bytes ||
          (await sha256.bind(tmp.openRead()).first).toString() != hash) {
        throw const FormatException();
      }
      await tmp.rename(target.path);
    } finally {
      client.close(force: true);
      if (await tmp.exists()) await tmp.delete();
    }
  }

  Future<List<SignCandidate>> detect(
    Uint8List pixels,
    int width,
    int height, {
    required bool live,
  }) async {
    final rows = await channel.invokeListMethod<Float32List>('detect', {
      'model': fileId,
      'width': width,
      'height': height,
      'rgba': pixels,
      'live': live,
    });
    final results = decodeObjects(
      this,
      rows!,
      Size(width.toDouble(), height.toDouble()),
    );
    if (this == yolo23 && (!live || results.any((s) => s.code == 'NO_ENTRY'))) {
      final reader = TextRecognizer();
      try {
        final text = await reader.processImage(
          InputImage.fromBitmap(bitmap: pixels, width: width, height: height),
        );
        for (final block in text.blocks) {
          for (final line in block.lines) {
            if (line.text.trim().toUpperCase() == 'STOP') {
              checkStop(results, line.boundingBox, pixels, width, height);
            }
          }
        }
      } on PlatformException {
        // Keep native detections if OCR is unavailable.
      } finally {
        await reader.close();
      }
    }
    for (var i = 0; i < results.length; i++) {
      results[i] = verifyGreen(results[i], pixels, width, height);
    }
    return results;
  }
}

// Require a red field above and below the lettering to reject road markings.
void checkStop(
  List<SignCandidate> results,
  Rect text,
  Uint8List rgba,
  int width,
  int height,
) {
  if (text.width < 20 ||
      text.height < 6 ||
      text.width < text.height * 1.35 ||
      text.width > text.height * 6) {
    return;
  }
  for (final side in [-1, 1]) {
    final y = (text.center.dy + side * text.width * .32).round();
    if (y < 0 || y >= height) return;
    var red = 0;
    for (var i = -4; i <= 4; i++) {
      final x = (text.center.dx + text.width * i / 12).round();
      if (x < 0 || x >= width) return;
      final p = 4 * (y * width + x);
      if (rgba[p] > 55 &&
          rgba[p] > rgba[p + 1] * 1.4 &&
          rgba[p] > rgba[p + 2] * 1.3) {
        red++;
      }
    }
    if (red < 6) return;
  }
  final index = results.indexWhere((s) => s.box.contains(text.center));
  if (index >= 0 && results[index].code != 'NO_ENTRY') return;
  final box = index >= 0
      ? results.removeAt(index).box
      : Rect.fromCenter(
          center: text.center,
          width: text.width * 1.32,
          height: text.width * 1.32,
        ).intersect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));
  results.add((
    box: box,
    code: 'STOP',
    attributes: <String, Object?>{
      'method': 'ocr-red',
      if (index >= 0) 'originalCode': 'NO_ENTRY',
    },
    rawText: 'STOP',
    confidence: null,
  ));
}

const _classes = [
  'CAR',
  'DANGER',
  'GIVE_WAY',
  'GREEN_SIGNAL',
  'SHARP_LEFT',
  'NO_ENTRY',
  'NO_OVERTAKING',
  'NO_TRUCK_OVERTAKING',
  'PEDESTRIAN',
  'RED_SIGNAL',
  'RIGHT_CURVE',
  'SHARP_RIGHT',
  'ROAD_WORK',
  '100',
  '120',
  '30',
  '50',
  '60',
  '70',
  '80',
  'STOP',
  'TURN_RIGHT',
  'HUMAN',
];
const signLabels = {
  'BUS_STOP': 'Autobusko stajalište',
  'TAXI_STOP': 'Taksi stajalište',
  'NO_LEFT_TURN': 'Zabranjeno skretanje levo',
  'NO_RIGHT_TURN': 'Zabranjeno skretanje desno',
  'CYCLE_PATH': 'Biciklistička staza',
  'CYCLE_PATH_END': 'Kraj biciklističke staze',
  'CYCLISTS': 'Biciklisti na putu',
  'FUEL_STATION': 'Benzinska pumpa',
  'ROUNDABOUT_AHEAD': 'Blizina kružnog toka',
  'NO_TRUCK_BUS': 'Zabranjeno za teretna vozila i autobuse',
  'DEAD_END_LEFT': 'Slepa ulica levo',
  'DEAD_END_RIGHT': 'Slepa ulica desno',
  'DEAD_END': 'Slepa ulica',
  'TOW_AWAY': 'Pauk – uklanjanje vozila',
  'NO_MOTORCYCLE': 'Zabrana za motocikle',
  'NO_MOPED': 'Zabrana za mopede',
  'RED_YELLOW_SIGNAL': 'Crveno i žuto svetlo',
  'GREEN_ARROW_RIGHT': 'Uslovno desno · zelena strelica',
  'GREEN_ARROW_LEFT': 'Uslovno levo · zelena strelica',
  'ARROW_SIGNAL_OFF': 'Ugašena dodatna sekcija · strelica',
  'RED_SIGNAL_LEFT': 'Strelica levo · crveno',
  'YELLOW_SIGNAL_LEFT': 'Strelica levo · žuto',
  'GREEN_SIGNAL_LEFT': 'Strelica levo · zeleno',
  'RED_YELLOW_SIGNAL_LEFT': 'Strelica levo · crveno i žuto',
  'RED_SIGNAL_STRAIGHT': 'Strelica pravo · crveno',
  'YELLOW_SIGNAL_STRAIGHT': 'Strelica pravo · žuto',
  'GREEN_SIGNAL_STRAIGHT': 'Strelica pravo · zeleno',
  'RED_YELLOW_SIGNAL_STRAIGHT': 'Strelica pravo · crveno i žuto',
  'RED_SIGNAL_RIGHT': 'Strelica desno · crveno',
  'YELLOW_SIGNAL_RIGHT': 'Strelica desno · žuto',
  'GREEN_SIGNAL_RIGHT': 'Strelica desno · zeleno',
  'RED_YELLOW_SIGNAL_RIGHT': 'Strelica desno · crveno i žuto',
  'STOP': 'Obavezno zaustavljanje · STOP',
  'PRIORITY': 'Put sa prvenstvom prolaza',
  'NO_VEHICLES': 'Zabrana saobraćaja u oba smera',
  'HEIGHT_LIMIT': 'Ograničenje visine',
  'NO_TRUCK': 'Zabrana za teretna vozila',
  'NO_PARKING': 'Zabranjeno parkiranje',
  'NO_STOPPING': 'Zabranjeno zaustavljanje i parkiranje',
  'END_SPEED': 'Prestanak ograničenja brzine',
  'END_ALL': 'Prestanak svih zabrana',
  'SCHOOL': 'Početak zone škole',
  'SCHOOL_END': 'Kraj zone škole',
  'BUMP': 'Veštačka izbočina na putu',
  'PARKING': 'Parkiralište',
  'ONE_WAY': 'Jednosmerna ulica',
  'ONE_WAY_LEFT': 'Jednosmerna ulica ulevo',
  'ONE_WAY_RIGHT': 'Jednosmerna ulica udesno',
  'ROUNDABOUT': 'Kružni tok',
  'TURN_LEFT': 'Obavezan smer levo',
  'STRAIGHT': 'Obavezan smer pravo',
  'KEEP_RIGHT': 'Obilaženje zdesna',
  'KEEP_LEFT': 'Obilaženje sleva',
  'EITHER_SIDE': 'Obilaženje sa obe strane',
  'LEFT_CURVE': 'Krivina ulevo',
  'CURVES': 'Više krivina',
  'CHILDREN': 'Deca na putu',
  'RAIL_CROSSING': 'Pružni prelaz',
  'CROSSBUCK': 'Andrejin krst',
  'UNEVEN': 'Neravan kolovoz',
  'YELLOW_SIGNAL': 'Žuto svetlo',
  'SUPPLEMENT': 'Dopunska tabla',
  'OTHER': 'Drugi saobraćajni znak',
  'DANGER': 'Opasnost',
  'GIVE_WAY': 'Ustupanje prvenstva',
  'GREEN_SIGNAL': 'Zeleno svetlo',
  'SHARP_LEFT': 'Oštra krivina ulevo',
  'NO_ENTRY': 'Zabranjen ulaz',
  'NO_OVERTAKING': 'Zabrana preticanja',
  'NO_TRUCK_OVERTAKING': 'Zabrana preticanja za kamione',
  'PEDESTRIAN': 'Pešački prelaz',
  'RED_SIGNAL': 'Crveno svetlo',
  'RIGHT_CURVE': 'Krivina udesno',
  'SHARP_RIGHT': 'Oštra krivina udesno',
  'ROAD_WORK': 'Radovi',
  'TURN_RIGHT': 'Skretanje udesno',
  'TRAFFIC_LIGHT': 'Semafor · boja nepoznata',
  'UNKNOWN': 'Nepoznat znak',
  'RS:II-30': 'Ograničenje brzine',
};

String categoryTitle(SignCandidate s) {
  final speed = s.attributes['kmh'];
  return speed == null ? (signLabels[s.code] ?? s.code) : '$speed km/h';
}

String description(SignCandidate s) {
  final title = categoryTitle(s);
  return s.confidence == null
      ? title
      : '$title · ${(s.confidence! * 100).round()}%';
}

Ring asRing(SignCandidate c) => (
  x: c.box.left.round(),
  y: c.box.top.round(),
  width: c.box.width.round(),
  height: c.box.height.round(),
);

List<SignCandidate> decodeObjects(
  Detector model,
  List<Float32List> rows,
  Size size,
) {
  final kept = <SignCandidate>[];
  rows.sort((a, b) => b[1].compareTo(a[1]));
  for (final row in rows) {
    if (row.length != 6 || row[1] < .4 || !row.every((v) => v.isFinite)) {
      continue;
    }
    final id = row[0].toInt();
    if (model == Detector.custom && (id < 0 || id >= localClasses.length)) {
      continue;
    }
    if (model == Detector.yolo23 && (id < 1 || id > 21)) continue;
    final label = model == Detector.custom
        ? localClasses[id]
        : model == Detector.yolo23
        ? _classes[id]
        : id == 0
        ? 'UNKNOWN'
        : 'TRAFFIC_LIGHT';
    final speed = int.tryParse(label.replaceFirst('SPEED_', ''));
    final box = Rect.fromCenter(
      center: Offset(row[2], row[3]),
      width: row[4],
      height: row[5],
    ).intersect(Offset.zero & size);
    if (box.shortestSide < 4 || box.isEmpty) continue;
    if (kept.any((c) {
      final overlap = c.box.intersect(box);
      if (overlap.isEmpty) return false;
      final area = overlap.width * overlap.height;
      return area /
              (c.box.width * c.box.height + box.width * box.height - area) >
          .45;
    })) {
      continue;
    }
    kept.add((
      box: box,
      code: speed == null ? label : 'RS:II-30',
      attributes: <String, Object?>{'kmh': ?speed, 'classIndex': id},
      confidence: row[1],
      rawText: null,
    ));
    if (kept.length == 12) break;
  }
  return kept;
}
