import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crypto/crypto.dart';

const gib = 1024 * 1024 * 1024;
const quotaKey = 'sampleQuotaBytes';
Uint8List _jpeg(({int width, int height, Uint8List rgba}) input) =>
    img.encodeJpg(
      img.Image.fromBytes(
        width: input.width,
        height: input.height,
        bytes: input.rgba.buffer,
        bytesOffset: input.rgba.offsetInBytes,
        numChannels: 4,
        order: img.ChannelOrder.rgba,
      ),
      quality: 90,
    );

typedef SampleLocation = Map<String, Object?>;
typedef SignCandidate = ({
  ui.Rect box,
  String code,
  Map<String, Object?> attributes,
  String? rawText,
  double? confidence,
});

class SignSamples {
  SignSamples(this.root, {this.limit = 2 * gib});
  int? _used;
  int lastBytes = 0;
  final Directory root;
  final int limit;
  static const channel = MethodChannel('rs.esuvozac/samples');
  static Future<SignSamples> open() async {
    final dir = Directory((await channel.invokeMethod<String>('directory'))!);
    await dir.create(recursive: true);
    final prefs = await SharedPreferences.getInstance();
    return SignSamples(dir, limit: prefs.getInt(quotaKey) ?? 2 * gib);
  }

  Future<List<Directory>> frames() async {
    final items = await root
        .list(followLinks: false)
        .where(
          (e) =>
              e is Directory &&
              e.uri.pathSegments
                  .where((s) => s.isNotEmpty)
                  .last
                  .startsWith('frame-'),
        )
        .cast<Directory>()
        .toList();
    return items..sort((a, b) => b.path.compareTo(a.path));
  }

  Future<int> usage() async => _used = await folderSize(root);
  static Future<int> folderSize(Directory root) async {
    var bytes = 0;
    await for (final file in root.list(recursive: true, followLinks: false)) {
      if (file is File) bytes += await file.length();
    }
    return bytes;
  }

  // Only enumerate local folders. A receipt must never supply a deletion path.
  Future<List<Directory>> verified(String receipt) async {
    final data = jsonDecode(receipt);
    if (data['format'] != 'esuvozac-receipt-1') throw const FormatException();
    final entries = data['frames'] as Map<String, dynamic>;
    final matches = <Directory>[];
    for (final dir in await frames()) {
      final id = dir.uri.pathSegments.where((e) => e.isNotEmpty).last;
      final expected = entries[id];
      if (expected is! Map ||
          !expected.containsKey('sample.json') ||
          !(expected.containsKey('frame.jpg') ||
              expected.containsKey('frame.png'))) {
        continue;
      }
      final files = await dir.list(followLinks: false).toList();
      if (files.length != expected.length) continue;
      var valid = true;
      for (final f in files) {
        if (f is! File ||
            expected[f.uri.pathSegments.last] !=
                (await sha256.bind(f.openRead()).first).toString()) {
          valid = false;
          break;
        }
      }
      if (valid) matches.add(dir);
    }
    return matches;
  }

  Future<Directory> saveSignal(
    ui.Image frame,
    List<SignCandidate> signs, {
    required bool full,
    required String reason,
    required String session,
    required DateTime started,
    required SampleLocation? location,
    required String model,
    required int elapsedMs,
    required String lighting,
  }) async {
    final bounds =
        ui.Offset.zero &
        ui.Size(frame.width.toDouble(), frame.height.toDouble());
    final area = full
        ? bounds
        : signs
              .map((s) => s.box)
              .reduce((a, b) => a.expandToInclude(b))
              .inflate(64)
              .intersect(bounds);
    final x = area.left.floor(), y = area.top.floor();
    final shift = ui.Offset(-x.toDouble(), -y.toDouble());
    ui.Image? region;
    if (!full) {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawImage(frame, shift, ui.Paint());
      final picture = recorder.endRecording();
      try {
        region = await picture.toImage(
          area.right.ceil() - x,
          area.bottom.ceil() - y,
        );
      } finally {
        picture.dispose();
      }
    }
    try {
      return await save(
        region ?? frame,
        [
          for (final s in signs)
            (
              box: s.box.shift(shift),
              code: s.code,
              confidence: s.confidence,
              rawText: s.rawText,
              attributes: s.attributes,
            ),
        ],
        source: 'signal',
        routeId: session,
        captureReason: reason,
        started: started,
        location: location,
        model: model,
        elapsedMs: elapsedMs,
        lighting: lighting,
        signalArea: [x, y, frame.width, frame.height],
      );
    } finally {
      region?.dispose();
    }
  }

  Future<Directory> save(
    ui.Image frame,
    List<SignCandidate> signs, {
    required String source,
    required DateTime started,
    required SampleLocation? location,
    required String model,
    required int elapsedMs,
    String? lighting,
    String? routeId,
    String? captureReason,
    List<int>? signalArea,
  }) async {
    if (!const {
          'camera',
          'gallery',
          'live',
          'diagnostic',
          'route',
          'signal',
        }.contains(source) ||
        (source == 'route' || source == 'signal') != (routeId != null)) {
      throw ArgumentError.value(source);
    }
    final id = 'frame-${started.microsecondsSinceEpoch}';
    _used ??= await folderSize(root);
    final temp = await root.createTemp('.writing-');
    try {
      Future<void> png(String name, ui.Image image) async {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) throw const FileSystemException('PNG');
        await File('${temp.path}/$name').writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
      }

      final rgba = await frame.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (rgba == null) throw const FileSystemException('RGBA');
      final jpg = await compute(_jpeg, (
        width: frame.width,
        height: frame.height,
        rgba: Uint8List.sublistView(rgba),
      ));
      await File('${temp.path}/frame.jpg').writeAsBytes(jpg);
      final annotations = <Map<String, Object?>>[];
      for (final (index, sign) in signs.indexed) {
        final box = sign.box.intersect(
          ui.Rect.fromLTWH(
            0,
            0,
            frame.width.toDouble(),
            frame.height.toDouble(),
          ),
        );
        if (box.isEmpty || !box.isFinite) throw ArgumentError.value(box);
        final x = box.left.floor(), y = box.top.floor();
        final w = box.right.ceil() - x, h = box.bottom.ceil() - y;
        final recorder = ui.PictureRecorder();
        ui.Canvas(
          recorder,
        ).drawImage(frame, ui.Offset(-x.toDouble(), -y.toDouble()), ui.Paint());
        final picture = recorder.endRecording();
        final name = 'sign-$index.png';
        try {
          final crop = await picture.toImage(w, h);
          try {
            await png(name, crop);
          } finally {
            crop.dispose();
          }
        } finally {
          picture.dispose();
        }
        annotations.add({
          'id': index,
          'crop': name,
          'box': [x, y, w, h],
          'prediction': {
            'code': sign.code,
            'attributes': sign.attributes,
            'rawText': sign.rawText,
            'confidence': sign.confidence,
          },
          'review': null,
          'group': null,
        });
      }
      await File('${temp.path}/sample.json').writeAsString(
        jsonEncode({
          'version': 2,
          'lighting': lighting,
          'id': id,
          'source': source,
          'routeId': ?routeId,
          'captureReason': ?captureReason,
          'signalArea': ?signalArea,
          'startedUtc': started.toUtc().toIso8601String(),
          'location': source == 'gallery' ? null : location,
          'model': model,
          'elapsedMs': elapsedMs,
          'image': 'frame.jpg',
          'width': frame.width,
          'height': frame.height,
          'signs': annotations,
        }),
      );
      final size = await folderSize(temp);
      if (_used! + size > limit) throw const FileSystemException('quota');
      final saved = await temp.rename(
        '${root.path}${Platform.pathSeparator}$id',
      );
      _used = _used! + size;
      lastBytes = size;
      return saved;
    } catch (_) {
      if (await temp.exists()) await temp.delete(recursive: true);
      rethrow;
    }
  }
}
