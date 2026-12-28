import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'sign_samples.dart';

const liveModel = 'red-ring-v2+mlkit-latin-16.0.1';
const filterKey = 'filterRepeatedSigns';
const statsKey = 'collectionTotalsV1';

class CollectionStats {
  final int bytes, ms, skipped;
  const CollectionStats(this.bytes, this.ms, this.skipped);
  static CollectionStats read(SharedPreferences prefs) {
    final data = prefs.getStringList(statsKey);
    if (data == null) return const CollectionStats(0, 0, 0);
    return CollectionStats(
      int.parse(data[0]),
      int.parse(data[1]),
      int.parse(data[2]),
    );
  }

  double get perHour => ms == 0 ? 0 : bytes * 3600000 / ms;
  double? remaining(int free) =>
      perHour == 0 ? null : free.clamp(0, double.infinity) / perHour;
  Future<void> add(
    SharedPreferences prefs,
    int size,
    int duration,
    int omitted,
  ) async {
    await prefs.setStringList(statsKey, [
      '${bytes + size}',
      '${ms + duration}',
      '${skipped + omitted}',
    ]);
  }
}

String lighting(Uint8List pixels) {
  var total = 0, n = 0;
  for (var i = 0; i + 2 < pixels.length; i += 4 * 251) {
    total += pixels[i] + 2 * pixels[i + 1] + pixels[i + 2];
    n++;
  }
  final avg = total / (4 * n);
  return avg < 65
      ? 'dark'
      : avg < 150
      ? 'normal'
      : 'bright';
}

class SeenSigns {
  final _seen = <({LatLng point, double heading, String key})>[];
  static const distance = Distance(roundResult: false);
  static Future<SeenSigns> load(
    SignSamples store, {
    String model = liveModel,
  }) async {
    final index = SeenSigns();
    for (final dir in await store.frames()) {
      try {
        final data = jsonDecode(
          await File('${dir.path}/sample.json').readAsString(),
        );
        if (data['source'] != 'live' ||
            data['model'] != model ||
            data['lighting'] == null) {
          continue;
        }
        index.match(
          data['location'],
          [
            for (final s in data['signs'])
              s['prediction']['attributes']['kmh'] as int?,
          ],
          data['lighting'],
          record: true,
        );
      } catch (_) {
        continue;
      }
    }
    return index;
  }

  // Ambiguous or multiple signs are valuable training examples.
  bool match(
    SampleLocation? location,
    List<int?> speeds,
    String light, {
    bool record = false,
  }) {
    if (location == null || speeds.length != 1 || speeds.single == null) {
      return false;
    }
    final heading = location['headingDegrees'] as num?;
    final accuracy = location['accuracyMeters'] as num?;
    final lat = location['latitude'], lon = location['longitude'];
    if (heading == null ||
        !heading.isFinite ||
        heading < 0 ||
        heading >= 360 ||
        accuracy == null ||
        !accuracy.isFinite ||
        accuracy > 10 ||
        accuracy < 0 ||
        lat is! num ||
        lon is! num ||
        !lat.isFinite ||
        !lon.isFinite ||
        lat.abs() > 90 ||
        lon.abs() > 180) {
      return false;
    }
    final point = LatLng(lat.toDouble(), lon.toDouble());
    final key = '${speeds.single}-$light';
    if (record) {
      _seen.add((point: point, heading: heading.toDouble(), key: key));
      return false;
    }
    return _seen.any(
      (s) =>
          s.key == key &&
          ((s.heading - heading + 180) % 360 - 180).abs() <= 20 &&
          distance(s.point, point) <= 20,
    );
  }
}
