import 'sign_samples.dart';

enum SignalDirection {
  all('Svi smerovi', ''),
  left('Levo', 'LEFT'),
  straight('Pravo', 'STRAIGHT'),
  right('Desno', 'RIGHT');

  const SignalDirection(this.title, this.suffix);
  final String title, suffix;
}

bool isSignal(String code) =>
    code.contains('SIGNAL') ||
    code.startsWith('GREEN_ARROW') ||
    code == 'TRAFFIC_LIGHT';

const _colors = {
  'RED_SIGNAL': 'crveno',
  'RED_YELLOW_SIGNAL': 'crveno i žuto',
  'YELLOW_SIGNAL': 'žuto',
  'GREEN_SIGNAL': 'zeleno',
};

String phaseLabel(String code) => _colors[code] ?? 'nejasno';

class SignalFocus {
  const SignalFocus(this.labels, this.highlight, this.phases);
  final Map<SignalDirection, String> phases;
  final List<String> labels;
  final Set<SignCandidate> highlight;
  static const empty = SignalFocus([], {}, {});

  // Classify only what is visible. No inference of lane or permission to go.
  static SignalFocus select(
    List<SignCandidate> raw,
    Iterable<SignCandidate> stable,
    int width,
    int height,
    SignalDirection filter,
  ) {
    if (width <= 0 || height <= 0) return empty;
    final confirmed = stable.toSet();
    final groups = <SignalDirection, List<SignCandidate>>{};
    final extra = <SignalDirection, List<SignCandidate>>{};
    for (final s in raw) {
      if (!isSignal(s.code) || s.box.isEmpty) continue;
      final x = s.box.center.dx / width, y = s.box.center.dy / height;
      if (x < .10 || x > .90 || y > .76) continue;
      final arrow = s.code.startsWith('GREEN_ARROW_');
      if (s.code == 'ARROW_SIGNAL_OFF') continue;
      final ratio = s.box.width / s.box.height;
      if (!arrow && (ratio < .20 || ratio > .68 || s.box.height < 14)) continue;
      // Pixel verification may replace the color code but cannot infer a turn.
      final source = s.attributes['colorCheck'] == true
          ? s.attributes['originalCode'] as String? ?? s.code
          : s.code;
      final direction = SignalDirection.values.firstWhere(
        (d) => d != SignalDirection.all && source.endsWith('_${d.suffix}'),
        orElse: () => SignalDirection.all,
      );
      if (filter != SignalDirection.all &&
          direction != SignalDirection.all &&
          direction != filter) {
        continue;
      }
      final target = arrow ? extra : groups;
      (target[direction] ??= []).add(s);
    }
    final labels = <String>[];
    final phases = <SignalDirection, String>{};
    final highlight = <SignCandidate>{};
    for (final d in SignalDirection.values) {
      final group = groups[d] ?? [];
      final hits = group.where(confirmed.contains).toList();
      if (hits.isEmpty) continue;
      final codes = group
          .map(
            (s) => s.code.replaceFirst(RegExp(r'_(LEFT|RIGHT|STRAIGHT)$'), ''),
          )
          .toSet();
      final color = codes.length == 1 ? _colors[codes.single] : null;
      final name = d == SignalDirection.all ? 'Opšti' : d.title;
      labels.add('$name · ${color ?? "nejasno"}');
      if (color != null) {
        highlight.addAll(hits);
        phases[d] = codes.single;
      }
    }
    for (final entry in extra.entries) {
      final arrows = entry.value.where(confirmed.contains);
      if (arrows.isEmpty) continue;
      labels.add('Dopunska strelica · ${entry.key.title.toLowerCase()}');
      highlight.addAll(arrows);
    }
    return SignalFocus(labels, highlight, phases);
  }
}
