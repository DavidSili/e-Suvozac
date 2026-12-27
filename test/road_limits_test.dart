import 'dart:typed_data';
import 'dart:io';
import 'package:e_suvozac/road_limits.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:timezone/data/latest.dart';

// Synthetic northbound road(s) at longitude 19.01, latitude 46.01.
RoadIndex sample(List<(int, int, int)> roads) {
  final bytes = ByteData(16 + roads.length * 10);
  bytes.setUint32(0, 0x52533031);
  bytes.setUint32(4, 1, Endian.little);
  bytes.setUint32(8, (950 << 16) | 2300, Endian.little);
  bytes.setUint32(12, 16, Endian.little);
  var offset = 16;
  for (final (x, forward, backward) in roads) {
    bytes.setInt16(offset, x, Endian.little);
    bytes.setInt16(offset + 2, 500, Endian.little);
    bytes.setInt16(offset + 4, x, Endian.little);
    bytes.setInt16(offset + 6, 1500, Endian.little);
    bytes.setUint8(offset + 8, forward);
    bytes.setUint8(offset + 9, backward);
    offset += 10;
  }
  return RoadIndex(bytes);
}

void main() {
  setUpAll(initializeTimeZones);
  test('Indeks Srbije: javne deonice u Subotici', () {
    final data = File('assets/serbia.roads').readAsBytesSync();
    final index = RoadIndex(ByteData.sublistView(data));
    // Geofabrik 2026-12-26, OSM ways 713772230, 75682422 and 652826620.
    const gorkog = LatLng(46.097677, 19.665598);
    int? speed(int h, int m) => index
        .lookup(
          gorkog,
          accuracy: 4,
          heading: 235,
          at: DateTime.utc(2026, 12, 27, h - 1, m),
        )
        ?.kmh;
    expect(speed(6, 54), 50);
    expect(speed(6, 55), 30);
    expect(speed(7, 0), 30);
    expect(speed(20, 59), 30);
    expect(speed(21, 0), 50);
    expect(
      index
          .lookup(
            gorkog,
            accuracy: 4,
            heading: 235,
            at: DateTime.utc(2026, 12, 27, 20, 2),
            entered: DateTime.utc(2026, 12, 27, 19, 59),
          )
          ?.kmh,
      30,
    );
    expect(
      index.lookup(const LatLng(46.098052, 19.655941), accuracy: 4)?.kmh,
      50,
    );
    const strosmajerova = LatLng(46.099859, 19.662878);
    expect(index.lookup(strosmajerova, accuracy: 4), isNull);
    expect(index.lookup(strosmajerova, accuracy: 4, heading: 112)?.kmh, 50);
  });
  const here = LatLng(46.01, 19.01);
  test('Opšta ograničenja i posebno označena deonica', () {
    for (final entry in {
      131: 50,
      132: 80,
      133: 100,
      134: 130,
      135: 50,
      136: 80,
      40: 40,
    }.entries) {
      final road = sample([(1000, entry.key, entry.key)]);
      expect(road.lookup(here, accuracy: 5)?.kmh, entry.value);
    }
  });
  test('Uslovno ograničenje i loša lokacija ne daju broj', () {
    expect(sample([(1000, 0, 0)]).lookup(here, accuracy: 4), isNull);
    final road = sample([(1000, 50, 50)]);
    expect(road.lookup(here, accuracy: 28), isNull);
    expect(road.lookup(const LatLng(46.01, 19.014), accuracy: 3), isNull);
    expect(road.lookup(const LatLng(47, 18), accuracy: 3), isNull);
  });
  test('Različita ograničenja po smeru traže smer kretanja', () {
    final road = sample([(1000, 60, 40)]);
    expect(road.lookup(here, accuracy: 4), isNull);
    expect(road.lookup(here, accuracy: 4, heading: 358)?.kmh, 60);
    expect(road.lookup(here, accuracy: 4, heading: 180)?.kmh, 40);
    expect(road.lookup(here, accuracy: 4, heading: 90), isNull);
  });
  test('Paralelni putevi sa različitim brzinama daju nepoznato', () {
    final roads = sample([(1000, 50, 50), (1006, 80, 80)]);
    expect(roads.lookup(here, accuracy: 6), isNull);
  });
  test('Jednosmeran put se odbacuje za suprotni smer', () {
    final roads = sample([(1000, 134, 255)]);
    expect(roads.lookup(here, accuracy: 5, heading: 1)?.kmh, 130);
    expect(roads.lookup(here, accuracy: 5, heading: 181), isNull);
  });
}
