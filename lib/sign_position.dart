import 'dart:math' as math;
import 'package:latlong2/latlong.dart';
import 'sign_samples.dart';

const _geo = Distance(roundResult: false);
double _angle(double a, double b) => ((a - b + 180) % 360 - 180).abs();

/// One observation of the vehicle and the sign, in the upright image.
class SignFrame {
  SignFrame(
    this.point,
    this.heading,
    this.speed,
    this.accuracy,
    this.age,
    this.time,
    this.size,
    this.x,
    this.score,
  );
  final LatLng point;
  final double heading, speed, accuracy, age, size, x;
  final double? score;
  final int time;

  // Called after SignProposal.observe has validated the GPS fix.
  factory SignFrame.capture(
    SignCandidate sign,
    SampleLocation fix,
    DateTime now,
    int width,
  ) {
    double value(String key) => (fix[key] as num).toDouble();
    return SignFrame(
      LatLng(value('latitude'), value('longitude')),
      value('headingDegrees'),
      value('speedKmh') / 3.6,
      value('accuracyMeters'),
      now.difference(DateTime.parse(fix['fixUtc'] as String)).inMilliseconds /
          1000,
      now.millisecondsSinceEpoch,
      math.sqrt(sign.box.width * sign.box.height),
      sign.box.center.dx / width,
      sign.confidence,
    );
  }

  List<num?> toJson() => [
    point.latitude,
    point.longitude,
    heading,
    speed,
    accuracy,
    age,
    time,
    size,
    x,
    score,
  ];
  factory SignFrame.fromJson(List data) {
    double n(int i) => (data[i] as num).toDouble();
    return SignFrame(
      LatLng(n(0), n(1)),
      n(2),
      n(3),
      n(4),
      n(5),
      data[6],
      n(7),
      n(8),
      (data[9] as num?)?.toDouble(),
    );
  }
}

/// Only one pair per camera session contributes to the estimate.
class SignPass {
  SignPass(this.session, this.first, [this.last]);
  final String session;
  final SignFrame first;
  final SignFrame? last;
  Map<String, dynamic> toJson() => {
    'session': session,
    'first': first.toJson(),
    'last': last?.toJson(),
  };
  factory SignPass.fromJson(Map data) => SignPass(
    data['session'],
    SignFrame.fromJson(data['first']),
    data['last'] == null ? null : SignFrame.fromJson(data['last']),
  );

  // With a fixed focal length the apparent size is proportional to 1/depth.
  // Estimate distance along the road only; no calibrated lateral bearing.
  LatLng? get estimate {
    final a = first, b = last;
    if (b == null ||
        a.size < 14 ||
        a.age > 1.5 ||
        b.age > 1.5 ||
        a.accuracy > 10 ||
        b.accuracy > 10 ||
        _angle(a.heading, b.heading) > 10 ||
        (a.x - b.x).abs() > .25 ||
        (b.x - .5).abs() > .46) {
      return null;
    }
    final elapsed = (b.time - a.time) / 1000;
    final travel = elapsed * (a.speed + b.speed) / 2;
    final growth = b.size / a.size;
    if (elapsed < .35 ||
        elapsed > 4 ||
        travel < 5 ||
        travel > 40 ||
        growth < 1.35 ||
        growth > 5 ||
        (a.speed - b.speed).abs() > 5) {
      return null;
    }
    final moved = _geo(a.point, b.point);
    if (moved > travel + 15 ||
        (moved > 8 && _angle(_geo.bearing(a.point, b.point), a.heading) > 35)) {
      return null;
    }
    final remaining = travel / (growth - 1);
    if (remaining > 40 || remaining + travel > 65) return null;
    // The phone's rear lens faces through the windshield. GPS motion and
    // the optical axis both point forward, regardless of screen rotation.
    final cameraPosition = _geo.offset(b.point, b.speed * b.age, b.heading);
    return _geo.offset(cameraPosition, remaining, b.heading);
  }

  double get weight {
    final b = last;
    if (b == null || estimate == null) return 0;
    return ((first.score ?? .5) + (b.score ?? .5)).clamp(.1, 2) *
        math.min(2, b.size / first.size - 1) /
        (math.max(3, b.accuracy) + b.age * b.speed);
  }
}

typedef PositionAgreement = ({LatLng point, int count});

PositionAgreement? combinePositions(List<SignPass> passes) {
  final valid = [
    for (final p in passes)
      if (p.estimate case final point?) (point: point, weight: p.weight),
  ];
  if (valid.length < 2) return null;
  var best = valid.take(0).toList();
  for (final seed in valid) {
    final group = valid.where((p) => _geo(seed.point, p.point) <= 10).toList();
    if (group.length > best.length) best = group;
  }
  if (best.length < 2 || best.length * 2 <= valid.length) return null;
  double lat = 0, lon = 0, total = 0;
  for (final v in best) {
    lat += v.point.latitude * v.weight;
    lon += v.point.longitude * v.weight;
    total += v.weight;
  }
  final point = LatLng(lat / total, lon / total);
  if (best.any((v) => _geo(point, v.point) > 10)) return null;
  return (point: point, count: best.length);
}
