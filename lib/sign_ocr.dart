import 'dart:ui' as ui;
import 'dart:ui';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'sign_samples.dart';
import 'sign_reader.dart';

Future<String> _read(ui.Image photo, Ring ring, TextRecognizer reader) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(const Color(0xffffffff), BlendMode.src);
  // Mask the red edge before OCR so the ring cannot be read as a zero.
  canvas.clipPath(ui.Path()..addOval(const Rect.fromLTWH(32, 32, 256, 256)));
  canvas.drawImageRect(
    photo,
    Rect.fromLTWH(
      ring.x.toDouble(),
      ring.y.toDouble(),
      ring.width.toDouble(),
      ring.height.toDouble(),
    ),
    const Rect.fromLTWH(-15, -15, 350, 350),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  try {
    final crop = await picture.toImage(320, 320);
    try {
      final data = await crop.toByteData(format: ui.ImageByteFormat.rawRgba);
      final result = await reader.processImage(
        InputImage.fromBitmap(
          bitmap: data!.buffer.asUint8List(),
          width: 320,
          height: 320,
        ),
      );
      return result.text;
    } finally {
      crop.dispose();
    }
  } finally {
    picture.dispose();
  }
}

Future<SignCandidate> classifyRing(
  ui.Image photo,
  Ring ring,
  TextRecognizer reader,
) async {
  String? raw;
  try {
    raw = await _read(photo, ring, reader);
  } catch (_) {
    // Preserve candidates even if OCR cannot read the digits.
  }
  final speed = raw == null ? null : readSpeed(raw);
  return (
    box: Rect.fromLTWH(
      ring.x.toDouble(),
      ring.y.toDouble(),
      ring.width.toDouble(),
      ring.height.toDouble(),
    ),
    code: speed == null ? 'UNKNOWN' : 'RS:II-30',
    attributes: <String, Object?>{'kmh': ?speed},
    rawText: raw,
    confidence: null,
  );
}
