import 'package:latlong2/latlong.dart';

enum Kind {
  limit('Ograničenje'),
  school('Zona škole'),
  hole('Rupa'),
  endLimit('Kraj ograničenja'),
  noPassing('Zabrana preticanja'),
  endPassing('Kraj zabrane preticanja'),
  endAll('Kraj svih zabrana'),
  other('Drugi znak');

  const Kind(this.title);
  final String title;
  bool get restriction => switch (this) {
    Kind.limit ||
    Kind.endLimit ||
    Kind.noPassing ||
    Kind.endPassing ||
    Kind.endAll => true,
    _ => false,
  };
}

enum SchoolSign { entry, exit }

class RoadMark {
  RoadMark(
    this.point,
    this.kind,
    this.detail,
    this.checked, {
    this.end,
    this.inTown,
    this.sign,
    this.bearing,
  });
  final SchoolSign? sign;
  final double? bearing;
  RoadMark directedTo(LatLng reference) {
    final distance = const Distance();
    final angle = sign == SchoolSign.exit
        ? distance.bearing(point, reference) + 180
        : distance.bearing(point, reference);
    return RoadMark(
      point,
      kind,
      detail,
      checked,
      inTown: inTown,
      sign: sign,
      bearing: angle % 360,
    );
  }

  final LatLng? end;
  final bool? inTown;
  int? get schoolSpeed => kind != Kind.school || inTown == null
      ? null
      : inTown!
      ? 30
      : 50;
  final LatLng point;
  final Kind kind;
  final String detail;
  final DateTime checked;

  String get label => switch (kind) {
    Kind.limit => 'Znak $detail km/h',
    Kind.endLimit => 'Kraj ograničenja $detail km/h',
    Kind.other => detail,
    Kind.school when sign != null =>
      '${sign == SchoolSign.entry ? "Početak zone škole" : "Kraj zone škole"}${detail.isEmpty ? "" : " · $detail"}',
    Kind.school when end != null => 'Zona škole · deonica',
    _ => kind.title,
  };

  bool due(DateTime now) =>
      kind == Kind.hole && now.difference(checked) >= const Duration(days: 7);

  Map<String, dynamic> toJson() => {
    if (sign != null) 'sign': sign!.name,
    if (bearing != null) 'bearing': bearing,
    if (end != null) 'end': [end!.latitude, end!.longitude],
    if (inTown != null) 'inTown': inTown,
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
    end: data['end'] == null ? null : LatLng(data['end'][0], data['end'][1]),
    inTown: data['inTown'],
    sign: data['sign'] == null ? null : SchoolSign.values.byName(data['sign']),
    bearing: (data['bearing'] as num?)?.toDouble(),
  );
}

List<({RoadMark mark, int meters})> nearby(
  LatLng location,
  List<RoadMark> marks, {
  double? heading,
}) {
  const distance = Distance();
  return [
      for (final m in marks)
        if (m.bearing == null ||
            heading == null ||
            ((heading - m.bearing! + 180) % 360 - 180).abs() <= 45)
          (mark: m, meters: distance(location, m.point).round()),
    ].where((item) => item.meters <= 150).toList()
    ..sort((a, b) => a.meters.compareTo(b.meters));
}
