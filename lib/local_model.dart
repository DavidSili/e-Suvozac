import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

// Order is part of the ESUV1 format. Keep aligned with tool/catalog.js.
const localClasses = <String>[
  'SPEED_10',
  'SPEED_20',
  'SPEED_30',
  'SPEED_40',
  'SPEED_50',
  'SPEED_60',
  'SPEED_70',
  'SPEED_80',
  'SPEED_90',
  'SPEED_100',
  'SPEED_110',
  'SPEED_120',
  'SPEED_130',
  'STOP',
  'GIVE_WAY',
  'PRIORITY',
  'NO_ENTRY',
  'NO_VEHICLES',
  'HEIGHT_LIMIT',
  'NO_OVERTAKING',
  'NO_TRUCK_OVERTAKING',
  'NO_TRUCK',
  'NO_PARKING',
  'NO_STOPPING',
  'END_SPEED',
  'END_ALL',
  'SCHOOL',
  'SCHOOL_END',
  'PEDESTRIAN',
  'BUMP',
  'PARKING',
  'ONE_WAY',
  'ROUNDABOUT',
  'TURN_RIGHT',
  'TURN_LEFT',
  'STRAIGHT',
  'KEEP_RIGHT',
  'KEEP_LEFT',
  'EITHER_SIDE',
  'DANGER',
  'ROAD_WORK',
  'RIGHT_CURVE',
  'LEFT_CURVE',
  'SHARP_RIGHT',
  'SHARP_LEFT',
  'CURVES',
  'CHILDREN',
  'RAIL_CROSSING',
  'CROSSBUCK',
  'UNEVEN',
  'RED_SIGNAL',
  'YELLOW_SIGNAL',
  'GREEN_SIGNAL',
  'TRAFFIC_LIGHT',
  'SUPPLEMENT',
  'OTHER',
  'BUS_STOP',
  'NO_LEFT_TURN',
  'NO_RIGHT_TURN',
  'CYCLE_PATH',
  'RED_YELLOW_SIGNAL',
  'GREEN_ARROW_RIGHT',
  'GREEN_ARROW_LEFT',
  'ARROW_SIGNAL_OFF',
  'RED_SIGNAL_LEFT',
  'YELLOW_SIGNAL_LEFT',
  'GREEN_SIGNAL_LEFT',
  'RED_YELLOW_SIGNAL_LEFT',
  'RED_SIGNAL_STRAIGHT',
  'YELLOW_SIGNAL_STRAIGHT',
  'GREEN_SIGNAL_STRAIGHT',
  'RED_YELLOW_SIGNAL_STRAIGHT',
  'RED_SIGNAL_RIGHT',
  'YELLOW_SIGNAL_RIGHT',
  'GREEN_SIGNAL_RIGHT',
  'RED_YELLOW_SIGNAL_RIGHT',
  'TAXI_STOP',
  'ONE_WAY_LEFT',
  'ONE_WAY_RIGHT',
  'CYCLE_PATH_END',
  'CYCLISTS',
  'FUEL_STATION',
  'ROUNDABOUT_AHEAD',
  'NO_TRUCK_BUS',
  'DEAD_END_LEFT',
  'DEAD_END_RIGHT',
  'DEAD_END',
  'TOW_AWAY',
  'NO_MOTORCYCLE',
  'NO_MOPED',
];

final localIdPattern = RegExp(r'^local_[0-9a-f]{64}$');

({String id, Uint8List bytes}) decodeModelPackage(Uint8List data) {
  final headerLength = data.indexOf(10, 71) + 1;
  if (headerLength <= 71 ||
      headerLength > 72 + localClasses.join(',').length ||
      data.length <= headerLength ||
      data.length > 38089296) {
    throw const FormatException('Veličina paketa');
  }
  final header = ascii.decode(Uint8List.sublistView(data, 0, headerLength));
  final bytes = Uint8List.sublistView(data, headerLength);
  final digest = sha256.convert(bytes).toString();
  if (header != 'ESUV1\n$digest\n${localClasses.join(',')}\n' &&
      header != 'ESUV1\n$digest\n${localClasses.take(76).join(',')}\n' &&
      header != 'ESUV1\n$digest\n${localClasses.take(64).join(',')}\n' &&
      header != 'ESUV1\n$digest\n${localClasses.take(60).join(',')}\n' &&
      header != 'ESUV1\n$digest\n${localClasses.take(59).join(',')}\n' &&
      header != 'ESUV1\n$digest\n${localClasses.take(57).join(',')}\n' &&
      header != 'ESUV1\n$digest\n${localClasses.take(56).join(',')}\n') {
    throw const FormatException('Neispravan paket ili drugačiji katalog');
  }
  return (id: 'local_$digest', bytes: bytes);
}
