import 'package:timezone/timezone.dart' as tz;
import 'signal_cycles.dart';

DateTime belgradeTime(DateTime time) =>
    tz.TZDateTime.from(time, tz.getLocation('Europe/Belgrade'));

String signalRegime(DateTime local) {
  final day = local.weekday >= 6 ? 'Vikend' : 'Radni dan';
  final h = local.hour;
  final part = h < 6
      ? 'noć'
      : h < 10
      ? 'jutro'
      : h < 18
      ? 'dan'
      : 'veče';
  return '$day · $part';
}

const _order = [
  'GREEN_SIGNAL',
  'YELLOW_SIGNAL',
  'RED_SIGNAL',
  'RED_YELLOW_SIGNAL',
];
double _seconds(DateTime local) =>
    local.hour * 3600 +
    local.minute * 60 +
    local.second +
    local.millisecond / 1000;
typedef PhaseEstimate = ({String code, int remaining});

class SignalPattern {
  SignalPattern._(
    this.regime,
    this.sessions,
    this.status,
    this.period,
    this.starts,
    this.lastChange,
    this.offset,
  );
  final String regime, status;
  final int sessions;
  final int? period;
  final Map<String, double> starts;
  final DateTime? lastChange;
  final Duration offset;

  // Fit a local clock schedule. Only actual transitions constrain phase starts.
  factory SignalPattern.fit(List<SignalEvent> events, DateTime now) {
    final clock = belgradeTime(now), regime = signalRegime(clock);
    final trips = <String>{};
    final changes = <String, List<double>>{};
    final support = <String, Set<String>>{};
    final observations = <({double time, String code})>[];
    DateTime? last;
    SignalEvent? previous;
    for (final e in events) {
      final prev = previous;
      previous = null;
      final id = e.session;
      if (id == null ||
          e.time.isAfter(now) ||
          now.difference(e.time) > const Duration(days: 28)) {
        continue;
      }
      final local = belgradeTime(e.time);
      if (signalRegime(local) != regime ||
          local.timeZoneOffset != clock.timeZoneOffset) {
        continue;
      }
      final t = _seconds(local);
      previous = e;
      observations.add((time: t, code: e.code));
      if (e.start ||
          prev == null ||
          prev.session != id ||
          prev.site != e.site ||
          prev.direction != e.direction ||
          !e.time.isAfter(prev.time) ||
          e.time.difference(prev.time) > const Duration(minutes: 4)) {
        continue;
      }
      final from = _order.indexOf(prev.code), to = _order.indexOf(e.code);
      if (from < 0 ||
          to < 0 ||
          ((to - from) % 4 != 1 && !(from.isEven && (to - from) % 4 == 2))) {
        continue;
      }
      trips.add(id);
      (support[e.code] ??= {}).add(id);
      (changes[e.code] ??= []).add(t);
      last = e.time;
    }
    SignalPattern result(
      String status, [
      int? period,
      Map<String, double> starts = const {},
    ]) => SignalPattern._(
      regime,
      trips.length,
      status,
      period,
      starts,
      last,
      clock.timeZoneOffset,
    );
    if (trips.length < 3 ||
        support.values.where((s) => s.length >= 3).length < 2) {
      return result('Nedovoljno promena iz različitih sesija');
    }
    final fits = <int, Map<String, double>>{};
    for (int p = 30; p <= 180; p++) {
      final starts = <String, double>{};
      for (final entry in changes.entries) {
        final values = entry.value;
        final base = values.first % p;
        final deltas =
            values.map((v) => (v - base + p / 2) % p - p / 2).toList()..sort();
        final center = deltas[deltas.length ~/ 2];
        if (deltas.any((v) => (v - center).abs() > 1.5)) break;
        starts[entry.key] = (base + center) % p;
      }
      if (starts.length != changes.length) continue;
      final ordered = _order.where(starts.containsKey).toList();
      final gaps = [
        for (int i = 0; i < ordered.length; i++)
          (starts[ordered[(i + 1) % ordered.length]]! - starts[ordered[i]]!) %
              p,
      ];
      if (gaps.any((v) => v < .5) ||
          (gaps.reduce((a, b) => a + b) - p).abs() > .01) {
        continue;
      }
      if (ordered.length == 4) {
        if (gaps[0] < 5 || gaps[2] < 5 || gaps[1] > 10 || gaps[3] > 10) {
          continue;
        }
        if (observations.any((o) {
          final phase = _order.indexOf(o.code);
          if (phase < 0) return true;
          final age = (o.time - starts[o.code]!) % p;
          return age > gaps[phase] + 2 && age < p - 2;
        })) {
          continue;
        }
      }
      fits[p] = starts;
    }
    if (fits.isEmpty) return result('Nema stabilnog obrasca');
    if (fits.length != 1) return result('Više mogućih perioda');
    final p = fits.keys.single;
    if (_order.any((phase) => (support[phase]?.length ?? 0) < 3)) {
      return result('Mogući period · nedostaju faze', p);
    }
    final minSupport = support.values
        .map((v) => v.length)
        .reduce((a, b) => a < b ? a : b);
    return result(
      'Saglasna opažanja · minimum sesija po fazi: $minSupport',
      p,
      fits[p]!,
    );
  }

  PhaseEstimate? predict(DateTime now) {
    final p = period, last = lastChange;
    if (p == null ||
        last == null ||
        starts.length != 4 ||
        now.isBefore(last) ||
        now.difference(last) > Duration(seconds: p * 2)) {
      return null;
    }
    final local = belgradeTime(now);
    if (signalRegime(local) != regime || local.timeZoneOffset != offset) {
      return null;
    }
    final t = _seconds(local);
    for (int i = 0; i < _order.length; i++) {
      final code = _order[i];
      final age = (t - starts[code]!) % p;
      final duration = (starts[_order[(i + 1) % 4]]! - starts[code]!) % p;
      if (age > 2 && duration - age > 2) {
        return (code: code, remaining: (duration - age).round());
      }
    }
    return null;
  }
}
