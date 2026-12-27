import 'package:latlong2/latlong.dart';

enum Kind {
  limit('Ograničenje'),
  school('Zona škole'),
  hole('Rupa'),
  other('Drugi znak');

  const Kind(this.title);
  final String title;
}

class RoadMark {
  RoadMark(this.point, this.kind, this.detail, this.checked);
  final LatLng point;
  final Kind kind;
  final String detail;
  final DateTime checked;

  String get label => switch (kind) {
    Kind.limit => 'Znak $detail km/h',
    Kind.other => detail,
    _ => kind.title,
  };

  bool due(DateTime now) =>
      kind == Kind.hole && now.difference(checked) >= const Duration(days: 7);

  Map<String, dynamic> toJson() => {
    'lat': point.latitude,
    'lon': point.longitude,
    'kind': kind.name,
    'detail': detail,
    'checked': checked.toIso8601String(),
  };

  factory RoadMark.fromJson(Map<String, dynamic> data) => RoadMark(
    LatLng(data['lat'], data['lon']),
    Kind.values.byName(data['kind']),
    data['detail'],
    DateTime.parse(data['checked']),
  );
}

List<({RoadMark mark, int meters})> nearby(
  LatLng location,
  List<RoadMark> marks,
) {
  const distance = Distance();
  return [
      for (final m in marks)
        (mark: m, meters: distance(location, m.point).round()),
    ].where((item) => item.meters <= 150).toList()
    ..sort((a, b) => a.meters.compareTo(b.meters));
}
