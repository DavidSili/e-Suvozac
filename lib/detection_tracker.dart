import 'dart:math' as math;
import 'dart:ui';
import 'sign_samples.dart';

typedef ConfirmedSign = ({SignCandidate sign, bool fresh, bool approaching});

bool _light(String code) =>
    code.contains('SIGNAL') ||
    code.startsWith('GREEN_ARROW') ||
    code == 'TRAFFIC_LIGHT';

bool _usable(SignCandidate c) {
  final code = c.code;
  if (c.box.isEmpty || code == 'UNKNOWN') return false;
  final ratio = c.box.width / c.box.height;
  // Only filter narrow profiles for shapes with known frontal proportions.
  if (_light(code) && ratio < .18) return false;
  if (const {
        'STOP',
        'RS:II-30',
        'NO_ENTRY',
        'CYCLE_PATH',
        'GIVE_WAY',
        'PRIORITY',
      }.contains(code) &&
      (ratio < .55 || ratio > 1.8)) {
    return false;
  }
  if (code == 'RS:II-30' && c.attributes['kmh'] == null) return false;
  final confidence =
      c.confidence ?? (c.attributes['originalConfidence'] as num?);
  if (confidence == null) return code == 'STOP' || code == 'RS:II-30';
  final threshold = code.startsWith('GREEN_')
      ? .60
      : _light(code)
      ? .50
      : code == 'RS:II-30' || code.startsWith('SCHOOL')
      ? .55
      : .45;
  return confidence >= threshold;
}

class _Track {
  _Track(this.box, this.light, this.last);
  Rect box;
  final bool light;
  int last;
  int streak = 0;
  String? reading, announced;
  final sizes = <double>[];

  void miss() {
    streak = 0;
    sizes.clear();
  }

  ConfirmedSign? observe(SignCandidate c, int now) {
    final key = '${c.code}/${c.attributes["kmh"] ?? ""}';
    if (now - last > 900 || reading != key) miss();
    reading = key;
    last = now;
    box = c.box;
    streak++;
    sizes.add(math.sqrt(box.width * box.height));
    if (sizes.length > 4) sizes.removeAt(0);
    if (streak < (c.code.startsWith('GREEN_') ? 3 : 2)) return null;
    // Apparent size is a visual cue only, never a distance in metres.
    final scale = sizes.length >= 3 ? sizes.last / sizes.first : 1;
    if (scale < .8) return null;
    final fresh = announced != key;
    announced = key;
    return (sign: c, fresh: fresh, approaching: scale > 1.2);
  }
}

class DetectionTracker {
  final _tracks = <_Track>[];
  Object? _view;
  int _last = -1;

  List<ConfirmedSign> update(
    Iterable<SignCandidate> input,
    int now, {
    Object? view,
  }) {
    if (view != _view || now < _last) _tracks.clear();
    _last = now;
    _view = view;
    _tracks.removeWhere((t) => now - t.last > 1800);
    final signs = input.where(_usable).toList();
    final pairs = <({double cost, int index, _Track track})>[];
    for (final t in _tracks) {
      for (final (i, c) in signs.indexed) {
        if (t.light != _light(c.code)) continue;
        final a = t.box, b = c.box;
        final ratio = math.sqrt(b.width * b.height / (a.width * a.height));
        if (ratio < .5 || ratio > 2) continue;
        final dx = (a.center.dx - b.center.dx) / math.max(a.width, b.width);
        final dy = (a.center.dy - b.center.dy) / math.max(a.height, b.height);
        final distance = math.sqrt(dx * dx + dy * dy);
        if (distance < .9) {
          pairs.add((
            cost: distance + math.log(ratio).abs() * .25,
            index: i,
            track: t,
          ));
        }
      }
    }
    pairs.sort((a, b) => a.cost.compareTo(b.cost));
    final matched = <int, _Track>{};
    final used = <_Track>{};
    for (final p in pairs) {
      if (!matched.containsKey(p.index) && used.add(p.track)) {
        matched[p.index] = p.track;
      }
    }
    for (final t in _tracks) {
      if (!used.contains(t)) t.miss();
    }
    final output = <ConfirmedSign>[];
    for (final (i, c) in signs.indexed) {
      final t = matched[i] ?? _Track(c.box, _light(c.code), now);
      if (!matched.containsKey(i)) _tracks.add(t);
      final result = t.observe(c, now);
      if (result != null) output.add(result);
    }
    return output;
  }
}
