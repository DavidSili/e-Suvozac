import 'package:material_ui/material_ui.dart';
import 'signal_cycles.dart';
import 'signal_focus.dart';

class SignalHistoryView extends StatelessWidget {
  const SignalHistoryView(this.history, {super.key, required this.onDelete});
  final SignalHistory history;
  final ValueChanged<SignalKey> onDelete;

  @override
  Widget build(BuildContext context) {
    final rows = history.groups.entries.toList()
      ..sort((a, b) => b.value.last.time.compareTo(a.value.last.time));
    return Scaffold(
      appBar: AppBar(title: const Text('Ciklusi semafora')),
      body: SafeArea(
        child: ListView.builder(
          itemCount: rows.length + 1,
          itemBuilder: (ctx, i) {
            if (i == 0) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Istorija opažanja, bez prognoze trenutnog svetla. Snimaj uz GPS u režimu Testna ruta ili Prepoznavanje i čuvanje. Ciklus traje od početka jednog zelenog do početka sledećeg. Za procenu su potrebna tri ujednačena ciklusa. Lokacija raskrsnice je procena.',
                ),
              );
            }
            final row = rows[i - 1], key = row.key, site = key.site;
            final stats = CycleAnalysis(row.value);
            final direction = key.direction == SignalDirection.all
                ? 'Opšti'
                : key.direction.title;
            final period = stats.period;
            final summary = period != null
                ? 'Oko ${period.toStringAsFixed(1)} s'
                : stats.seconds.length >= 3
                ? 'Neujednačeno trajanje'
                : 'Nedovoljno ciklusa';
            return ExpansionTile(
              title: Text(
                '$direction · smer vožnje ${(site.arm + 180) % 360}°',
              ),
              subtitle: Text(
                '${site.point.latitude.toStringAsFixed(5)}, ${site.point.longitude.toStringAsFixed(5)}\nPromene: ${stats.changes} · Ciklusi: ${stats.seconds.length}\n$summary',
              ),
              children: [
                if (stats.waits.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Od uočenog crvenog do zelenog: ${stats.waits.last.toStringAsFixed(1)} s. Crveno je možda počelo ranije.',
                    ),
                  ),
                if (stats.seconds.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      'Poslednji ciklusi u sekundama: ${stats.seconds.reversed.take(7).map((s) => s.toStringAsFixed(1)).join(" · ")}',
                    ),
                  ),
                Wrap(
                  children: [
                    TextButton.icon(
                      icon: const Icon(Icons.map_outlined),
                      label: const Text('Na mapi'),
                      onPressed: () => Navigator.pop(context, site.point),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Obriši zapise'),
                      onPressed: () async {
                        final yes = await showDialog<bool>(
                          context: context,
                          builder: (c) => AlertDialog(
                            title: const Text('Obriši istoriju ovog signala?'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(c),
                                child: const Text('Otkaži'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(c, true),
                                child: const Text('Obriši'),
                              ),
                            ],
                          ),
                        );
                        if (yes == true && context.mounted) {
                          onDelete(key);
                          Navigator.pop(context);
                        }
                      },
                    ),
                  ],
                ),
                for (final event in row.value.reversed.take(20))
                  ListTile(
                    dense: true,
                    title: Text(phaseLabel(event.code)),
                    subtitle: Text(
                      '${event.time.toLocal().toString().split(".").first}${event.start ? " · početak praćenja" : ""}',
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
