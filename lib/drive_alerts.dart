import 'package:latlong2/latlong.dart';
import 'approach.dart';
import 'road_mark.dart';

enum AlertMode {
  off('Isključeno'),
  tone('Kratak ton'),
  voice('Govor na srpskom');

  const AlertMode(this.label);
  final String label;
}

class DriveAlerts {
  final _announced = <RoadMark>{};
  DateTime? _last;

  String? next(
    List<DistanceAlert> approaching,
    LatLng fix,
    DateTime now,
    int? speed,
    double? heading,
  ) {
    _announced.removeWhere((m) => const Distance()(fix, m.point) > 180);
    if (speed == null ||
        speed < 5 ||
        heading == null ||
        !heading.isFinite ||
        (_last != null &&
            now.difference(_last!) < const Duration(seconds: 4))) {
      return null;
    }
    final threshold = (speed / 3.6 * 6).clamp(45, 140);
    for (final item in approaching) {
      final m = item.mark;
      if (item.meters > threshold ||
          item.meters < 5 ||
          _announced.contains(m)) {
        continue;
      }
      final text = switch (m.kind) {
        Kind.hole => 'Oprez, rupa na putu.',
        Kind.school when m.sign == SchoolSign.entry => 'Ispred je zona škole.',
        Kind.school when m.sign == SchoolSign.exit =>
          'Ispred je znak za kraj zone škole.',
        Kind.limit => 'Ispred je ograničenje ${m.detail}.',
        Kind.noPassing => 'Ispred je zabrana preticanja.',
        Kind.other when m.detail.trim().toUpperCase() == 'STOP' =>
          'Ispred je znak stop.',
        _ => null,
      };
      if (text == null) continue;
      _announced.add(m);
      _last = now;
      return text;
    }
    return null;
  }
}
