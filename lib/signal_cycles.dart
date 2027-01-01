import 'package:latlong2/latlong.dart';
import 'restrictions.dart';
import 'signal_focus.dart';

typedef SignalSite = ({LatLng point, int arm});
const _distance = Distance(roundResult: false);

class SignalApproach {
  LatLng? _moving;
  double? _course;
  DateTime? _time;
  void reset() {
    _moving = null;
    _course = null;
    _time = null;
  }

  SignalSite? locate(
    Iterable<Junction> nearby,
    LatLng fix,
    DateTime time,
    double accuracy,
    double speed,
    double? heading,
  ) {
    if (!accuracy.isFinite ||
        accuracy <= 0 ||
        accuracy > 12 ||
        !speed.isFinite ||
        speed < 0) {
      return null;
    }
    if (speed >= 1.5 && heading != null && heading.isFinite) {
      _course = heading;
      _moving = fix;
      _time = time;
    }
    if (_time == null ||
        time.isBefore(_time!) ||
        time.difference(_time!) > const Duration(minutes: 4) ||
        _distance(fix, _moving!) > 15) {
      return null;
    }
    // Keep the approach while fresh, stationary fixes continue at the stop.
    if (speed < 1.5) _time = time;
    final course = _course!;
    SignalSite? found;
    for (final j in nearby) {
      final meters = _distance(fix, j.point);
      if (meters < 5 || meters > 65) continue;
      final delta =
          ((_distance.bearing(fix, j.point) - course + 180) % 360 - 180).abs();
      if (delta > 25) continue;
      final arm = j.arm((course + 180) % 360);
      if (arm == null) continue;
      if (found != null) return null;
      found = (point: j.point, arm: arm);
    }
    return found;
  }
}

class SignalEvent {
  const SignalEvent(
    this.site,
    this.direction,
    this.code,
    this.time,
    this.start, [
    this.session,
  ]);
  final SignalSite site;
  final SignalDirection direction;
  final String code;
  final DateTime time;
  final bool start;
  final String? session;
  List<Object> toJson() => [
    site.point.latitude,
    site.point.longitude,
    site.arm,
    direction.name,
    code,
    time.millisecondsSinceEpoch,
    start,
    ?session,
  ];
  factory SignalEvent.fromJson(List a) => SignalEvent(
    (
      point: LatLng((a[0] as num).toDouble(), (a[1] as num).toDouble()),
      arm: a[2] as int,
    ),
    SignalDirection.values.byName(a[3]),
    a[4],
    DateTime.fromMillisecondsSinceEpoch(a[5], isUtc: true),
    a[6],
    a.length > 7 ? a[7] : null,
  );
}

typedef SignalKey = ({SignalSite site, SignalDirection direction});

class SignalHistory {
  static const limit = 1200;
  final events = <SignalEvent>[];
  final _active = <SignalDirection, ({DateTime time, String code})>{};
  String? _session;
  SignalSite? _site;
  bool record(
    String session,
    SignalSite? site,
    DateTime time,
    Map<SignalDirection, String> phases,
  ) {
    if (_session != session || site != _site) _active.clear();
    _session = session;
    _site = site;
    if (site == null) return false;
    var changed = false;
    for (final entry in phases.entries) {
      final last = _active[entry.key];
      final start =
          last == null ||
          time.isBefore(last.time) ||
          time.difference(last.time) > const Duration(milliseconds: 2500);
      _active[entry.key] = (time: time, code: entry.value);
      if (!start && last.code == entry.value) continue;
      events.add(
        SignalEvent(site, entry.key, entry.value, time.toUtc(), start, session),
      );
      changed = true;
    }
    if (events.length > limit) events.removeRange(0, events.length - limit);
    return changed;
  }

  Map<SignalKey, List<SignalEvent>> get groups {
    final result = <SignalKey, List<SignalEvent>>{};
    for (final e in events) {
      (result[(site: e.site, direction: e.direction)] ??= []).add(e);
    }
    return result;
  }

  void remove(SignalKey key) {
    events.removeWhere(
      (e) => e.site == key.site && e.direction == key.direction,
    );
    if (_site == key.site) _active.remove(key.direction);
  }
}

class CycleAnalysis {
  final seconds = <double>[];
  final waits = <double>[];
  int changes = 0;
  CycleAnalysis(List<SignalEvent> events) {
    DateTime? green;
    DateTime? red;
    String? previous;
    bool sawRed = false;
    for (final event in events) {
      final phase = event.code;
      // First visible light may be halfway through a phase.
      if (event.start || previous == null) {
        green = null;
        red = phase == 'RED_SIGNAL' ? event.time : null;
        sawRed = false;
        previous = phase;
        continue;
      }
      changes++;
      final valid = switch (previous) {
        'RED_SIGNAL' => phase == 'RED_YELLOW_SIGNAL' || phase == 'GREEN_SIGNAL',
        'RED_YELLOW_SIGNAL' => phase == 'GREEN_SIGNAL',
        'GREEN_SIGNAL' => phase == 'YELLOW_SIGNAL' || phase == 'RED_SIGNAL',
        'YELLOW_SIGNAL' => phase == 'RED_SIGNAL',
        _ => false,
      };
      previous = phase;
      if (!valid) {
        green = null;
        red = null;
        sawRed = false;
        continue;
      }
      if (phase == 'RED_SIGNAL') {
        sawRed = true;
        red = event.time;
      }
      if (phase != 'GREEN_SIGNAL') continue;
      if (red != null) {
        waits.add(event.time.difference(red).inMilliseconds / 1000);
        red = null;
      }
      if (green != null && sawRed) {
        final length = event.time.difference(green).inMilliseconds / 1000;
        if (length >= 15 && length <= 240) seconds.add(length);
      }
      green = event.time;
      sawRed = false;
    }
  }

  double? get period {
    if (seconds.length < 3) return null;
    final recent = seconds.reversed.take(7).toList()..sort();
    final middle = recent[recent.length ~/ 2];
    if (recent.any((s) => (s - middle).abs() > 3)) return null;
    return middle;
  }
}
