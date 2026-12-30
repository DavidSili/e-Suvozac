import 'dart:typed_data';
import 'sign_samples.dart';

// Check a predicted green main signal against its vertical lamp layout.
// Never promote a different prediction to green or infer a turn direction.
SignCandidate verifyGreen(
  SignCandidate sign,
  Uint8List rgba,
  int width,
  int height,
) {
  if (sign.code != 'GREEN_SIGNAL' && !sign.code.startsWith('GREEN_SIGNAL_')) {
    return sign;
  }
  final box = sign.box;
  final x = box.left.floor().clamp(0, width),
      y = box.top.floor().clamp(0, height);
  final w = box.right.ceil().clamp(0, width) - x,
      h = box.bottom.ceil().clamp(0, height) - y;
  var code = 'TRAFFIC_LIGHT';
  if (w >= 6 && h >= 18 && h >= 1.6 * w && h <= 5 * w) {
    final margin = w ~/ 5;
    final area = (w - 2 * margin) * h / 3;
    int red = 0, green = 0, amber = 0, bright = 0;
    for (int j = 0; j < h; j++) {
      final band = j * 3 ~/ h;
      for (int i = margin; i < w - margin; i++) {
        final p = ((y + j) * width + x + i) * 4;
        final r = rgba[p], g = rgba[p + 1], b = rgba[p + 2];
        if (band == 0 && r > 155 && r - g > 70 && r - b > 60) red++;
        if (band == 1 && r > 200 && g > 90 && b < 90) amber++;
        if (band == 1 && r > 210 && g > 210 && b > 160) bright++;
        if (band == 2 && g > 150 && g - r > 65 && g - b >= -15) green++;
      }
    }
    final top = red >= 4 && red >= area * .035;
    final bottom = green >= 4 && green >= area * .035;
    final middle =
        amber >= 3 &&
        (amber > area * .1 || (bright > area * .3 && amber > area * .018));
    if (top && !bottom) {
      code = middle ? 'RED_YELLOW_SIGNAL' : 'RED_SIGNAL';
    } else if (bottom && !top && !middle) {
      return sign;
    } else if (middle && !bottom) {
      code = 'YELLOW_SIGNAL';
    }
  }
  return (
    box: sign.box,
    code: code,
    rawText: sign.rawText,
    confidence: null,
    attributes: {
      ...sign.attributes,
      'originalCode': sign.code,
      'originalConfidence': sign.confidence,
      'colorCheck': true,
    },
  );
}
