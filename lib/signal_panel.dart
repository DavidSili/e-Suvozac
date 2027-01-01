import 'dart:async';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'signal_cycles.dart';
import 'signal_focus.dart';
import 'signal_pattern.dart';

class SignalPanel extends StatefulWidget {
  const SignalPanel(this.history, this.point, {super.key});
  final SignalHistory history;
  final LatLng point;
  @override
  State<SignalPanel> createState() => _SignalPanelState();
}

class _SignalPanelState extends State<SignalPanel> {
  late final Timer timer;
  DateTime now = DateTime.now();
  SignalEvent? latest;
  String? regime;
  final patterns = <SignalKey, SignalPattern>{};
  Map<SignalKey, List<SignalEvent>> rows = {};
  @override
  void initState() {
    super.initState();
    refresh();
    timer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(refresh),
    );
  }

  void refresh() {
    now = DateTime.now();
    final last = widget.history.events.lastOrNull;
    final schedule = signalRegime(belgradeTime(now));
    if (last == latest && schedule == regime) return;
    latest = last;
    regime = schedule;
    rows = widget.history.groups
      ..removeWhere((k, _) => k.site.point != widget.point);
    patterns.clear();
    for (final row in rows.entries) {
      patterns[row.key] = SignalPattern.fit(row.value, now);
    }
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
      children: [
        Text(
          'Semafori · $regime',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const Text(
          'Eksperimentalna procena. Za prolazak prati stvarni semafor.',
        ),
        for (final row in rows.entries) _card(row.key, row.value.last),
      ],
    ),
  );
  Widget _card(SignalKey key, SignalEvent last) {
    final model = patterns[key]!;
    final estimate = model.predict(now);
    final direction = key.direction == SignalDirection.all
        ? 'Opšti'
        : key.direction.title;
    final stamp = belgradeTime(last.time).toString().substring(0, 19);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$direction · smer vožnje ${(key.site.arm + 180) % 360}°',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('Poslednji zapis kamere · ${phaseLabel(last.code)}\n$stamp'),
            const Divider(),
            Text(
              estimate == null
                  ? 'Trenutno bez procene'
                  : 'Procena · ${phaseLabel(estimate.code)} · još oko ${estimate.remaining} s',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text('${model.status} · sesije sa promenama: ${model.sessions}'),
            if (model.period != null) Text('Period oko ${model.period} s'),
          ],
        ),
      ),
    );
  }
}
