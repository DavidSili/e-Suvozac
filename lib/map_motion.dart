import 'package:latlong2/latlong.dart';

typedef VehiclePose = ({LatLng point, double? bearing, bool estimated});

class MapMotion {
  static const distance = Distance(roundResult: false);
  static const horizon = Duration(seconds: 2);
  final LatLng fix;
  final double? bearing;
  final double speed;
  final LatLng? previous;
  final Duration initialAge;

  MapMotion(
    this.fix, {
    required double? heading,
    required this.speed,
    required double accuracy,
    required this.initialAge,
    LatLng? from,
  }) : bearing =
           heading != null &&
               heading.isFinite &&
               speed.isFinite &&
               speed >= 1.5 &&
               speed <= 60 &&
               accuracy >= 0 &&
               accuracy <= 20 &&
               initialAge < horizon
           ? heading
           : null,
       previous = from != null && distance(from, fix) < 25 ? from : null;

  VehiclePose at(Duration elapsed) {
    final direction = bearing;
    if (direction == null) return (point: fix, bearing: null, estimated: false);
    final age = initialAge + elapsed;
    final meters =
        (speed * age.inMilliseconds.clamp(0, horizon.inMilliseconds) / 1000)
            .clamp(0.0, 35.0);
    var point = distance.offset(fix, meters, direction);
    final old = previous;
    if (old != null && elapsed.inMilliseconds < 250) {
      final t = elapsed.inMilliseconds / 250;
      point = LatLng(
        old.latitude + (point.latitude - old.latitude) * t,
        old.longitude + (point.longitude - old.longitude) * t,
      );
    }
    return (
      point: point,
      bearing: age >= horizon ? null : direction,
      estimated: point != fix,
    );
  }
}
