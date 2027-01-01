import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'sign_samples.dart';
import 'vision.dart';
import 'signal_focus.dart';

enum CameraMode {
  route(
    'Testna ruta',
    'Do 15 min. Provera na 2 s i pri detekciji. Preskače ponavljanja dok stojiš. Čuva GPS predloge i promene semafora.',
    Icons.route,
  ),
  signals(
    'Učenje semafora',
    'Čuva semafore, promene svetla i prethodne 2 s. Koristi model za semafore.',
    Icons.traffic,
  ),
  collect(
    'Prepoznavanje i čuvanje',
    'Čuva ponovljene detekcije, GPS predloge znakova i promene semafora.',
    Icons.photo_camera_outlined,
  ),
  preview(
    'Samo prepoznavanje',
    'Prikazuje rezultate bez čuvanja slika.',
    Icons.visibility_outlined,
  ),
  diagnostic(
    'Dijagnostika',
    'Do jednog kadra u sekundi tokom 60 s, čak i bez detekcija.',
    Icons.build_outlined,
  );

  const CameraMode(this.title, this.hint, this.icon);
  final String title, hint;
  final IconData icon;
}

String storageSize(int n) => n >= gib
    ? '${(n / gib).toStringAsFixed(2)} GB'
    : '${(n * 1024 / gib).toStringAsFixed(1)} MB';

String detectorTitle(Detector detector) => detector == Detector.custom
    ? 'Moj model · ${detector.version.substring(6, 18)}'
    : detector.title;

class TripReport {
  static const key = 'lastCameraReport';
  static const historyKey = 'cameraReportsV1';
  static const historyLimit = 20;
  static const eventLimit = 200;
  static List<String> history(SharedPreferences prefs) {
    final reports = prefs.getStringList(historyKey);
    if (reports != null) return reports;
    final legacy = prefs.getString(key);
    return legacy == null ? [] : [legacy];
  }

  static Future<void> store(SharedPreferences prefs, String summary) async {
    final reports = [summary, ...history(prefs).take(historyLimit - 1)];
    if (!await prefs.setStringList(historyKey, reports)) {
      throw StateError('Upis istorije vožnji nije uspeo.');
    }
    if (prefs.containsKey(key)) await prefs.remove(key);
  }

  TripReport(this.model, this.mode);
  final started = DateTime.now();
  final String model;
  final CameraMode mode;
  int frames = 0;
  int withCandidates = 0, withConfirmation = 0;
  final events = <String>[];
  final counts = <String, int>{};
  void record(
    Iterable<SignCandidate> results, {
    required int elapsedMs,
    required bool hasCandidates,
    required bool hasConfirmation,
  }) {
    frames++;
    if (hasCandidates) withCandidates++;
    if (hasConfirmation) withConfirmation++;
    for (final c in results) {
      counts.update(categoryTitle(c), (n) => n + 1, ifAbsent: () => 1);
      if (events.length < eventLimit) {
        final seconds = elapsedMs ~/ 1000;
        final clock =
            '${(seconds ~/ 60).toString().padLeft(2, "0")}:${(seconds % 60).toString().padLeft(2, "0")}';
        events.add('$clock · ${description(c)}');
      }
    }
  }

  String summary(
    Duration duration,
    int saved,
    int bytes,
    int skipped,
    bool failed,
  ) {
    final fps = duration.inMilliseconds == 0
        ? 0.0
        : frames * 1000 / duration.inMilliseconds;
    final entries = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final total = counts.values.fold<int>(0, (a, b) => a + b);
    return [
      mode.title,
      model,
      started.toString().substring(0, 19),
      '',
      'Trajanje · ${duration.inMinutes} min ${duration.inSeconds % 60} s',
      'Obrađeno kadrova · $frames',
      'Bez kandidata · ${frames - withCandidates}',
      'Kandidati bez potvrde · ${withCandidates - withConfirmation}',
      'Sa potvrdom · $withConfirmation',
      'Prosečno · ${fps.toStringAsFixed(1)} FPS',
      'Sačuvano fotografija · $saved',
      'Zauzeto u ovoj sesiji · ${storageSize(bytes)}',
      if (skipped > 0)
        mode == CameraMode.signals
            ? 'Preskočeno zbog zauzetog upisa · $skipped'
            : 'Preskočeno ponavljanja · $skipped',
      if (failed) 'Čuvanje je prekinuto zbog greške.',
      '',
      'Potvrđene detekcije · $total',
      if (total > 0)
        'Ponovljeni kadrovi istog znaka broje se jednom. Promena svetla se broji posebno.',
      for (final e in entries) '${e.key} · ${e.value}',
      if (events.isNotEmpty) ...[
        '',
        'Tok vožnje · min:sek od početka',
        ...events,
        if (total > events.length)
          'Još ${total - events.length} događaja uključeno je u zbir.',
      ],
    ].join('\n');
  }
}

Future<void> showTripReport(BuildContext context, String summary) =>
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Izveštaj vožnje'),
        content: Text(summary),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Zatvori'),
          ),
        ],
      ),
    );

Future<void> showTripHistory(BuildContext context, List<String> reports) =>
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Istorija vožnji'),
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        content: SizedBox(
          width: 410,
          height: 420,
          child: ListView.separated(
            itemCount: reports.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, index) {
              final report = reports[index];
              final lines = report.split('\n');
              final header = lines.take(3).toList();
              final stats = lines.where(
                (line) =>
                    line.startsWith('Potvrđene detekcije') ||
                    line.startsWith('Sačuvano fotografija'),
              );
              return ListTile(
                title: Text(
                  header.length == 3
                      ? '${header.last} · ${header.first}'
                      : header.first,
                ),
                subtitle: Text(
                  [if (header.length >= 2) header[1], ...stats].join('\n'),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showTripReport(ctx, report),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Zatvori'),
          ),
        ],
      ),
    );

Future<String> cameraModelName(SharedPreferences prefs) async {
  final d = Detector.selected(prefs);
  final title = detectorTitle(d);
  if (d != Detector.custom) return title;
  final id = d.version;
  final key = 'classes_$id';
  try {
    var count = prefs.getInt(key);
    if (count == null) {
      count = await Detector.channel.invokeMethod<int>('classCount', {
        'model': id,
      });
      if (count != null) await prefs.setInt(key, count);
    }
    if (count != null) return '$title\n$count kategorija';
  } catch (_) {
    return '$title\nProveri dostupnost modela';
  }
  return title;
}

Future<(int, int)> cameraUsage() async {
  final samples = await SignSamples.open();
  return (await samples.usage(), samples.limit);
}

enum CameraLayout {
  map('Mapa sa pregledom'),
  split('Kamera i mapa 50/50'),
  camera('Samo kamera');

  const CameraLayout(this.title);
  final String title;
  static CameraLayout read(SharedPreferences prefs) =>
      values.asNameMap()[prefs.getString('cameraLayout')] ??
      (prefs.getBool('cameraSplitLayout') == true ? split : map);
  Future<bool> save(SharedPreferences prefs) =>
      prefs.setString('cameraLayout', name);
}

class LayoutPicker extends StatelessWidget {
  const LayoutPicker({
    super.key,
    required this.current,
    required this.onSelected,
    this.compact = false,
  });
  final CameraLayout current;
  final ValueChanged<CameraLayout> onSelected;
  final bool compact;
  @override
  Widget build(BuildContext context) => PopupMenuButton<CameraLayout>(
    tooltip: 'Promeni raspored',
    initialValue: current,
    onSelected: onSelected,
    itemBuilder: (_) => [
      for (final layout in CameraLayout.values)
        CheckedPopupMenuItem(
          value: layout,
          checked: current == layout,
          child: Text(layout.title),
        ),
    ],
    child: compact
        ? const SizedBox.square(
            dimension: 48,
            child: Icon(Icons.dashboard_outlined, color: Colors.white),
          )
        : ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Raspored'),
            subtitle: Text(current.title),
            trailing: const Icon(Icons.expand_more),
          ),
  );
}

class CameraMenu extends StatelessWidget {
  const CameraMenu({
    super.key,
    required this.model,
    required this.usage,
    required this.change,
    this.initialLayout = CameraLayout.map,
    this.onLayoutChanged,
    this.onDirectionChanged,
    this.reports = const [],
  });
  final Future<String> model;
  final Future<(int, int)> usage;
  final VoidCallback change;
  final CameraLayout initialLayout;
  final ValueChanged<CameraLayout>? onLayoutChanged;
  final ValueChanged<SignalDirection>? onDirectionChanged;
  final List<String> reports;
  @override
  Widget build(BuildContext context) {
    var layout = initialLayout;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      scrollable: true,
      title: const Text('Prepoznavanje znakova'),
      content: SizedBox(
        width: 410,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Aktivni model'),
                      FutureBuilder<String>(
                        future: model,
                        builder: (_, s) => Text(
                          s.data ?? 'Provera modela…',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(onPressed: change, child: const Text('Promeni')),
              ],
            ),
            if (reports.isNotEmpty)
              TextButton.icon(
                onPressed: () => showTripReport(context, reports.first),
                icon: const Icon(Icons.assessment_outlined),
                label: const Text('Poslednji izveštaj'),
              ),
            if (reports.length > 1)
              TextButton.icon(
                onPressed: () => showTripHistory(context, reports),
                icon: const Icon(Icons.history),
                label: Text('Istorija vožnji (${reports.length})'),
              ),
            const Text(
              'Dok si parkiran, usmeri glavnu kameru telefona pravo napred kroz vetrobran. Detekcije ne menjaju ograničenje na mapi.',
            ),
            StatefulBuilder(
              builder: (context, refresh) => LayoutPicker(
                current: layout,
                onSelected: (value) {
                  refresh(() => layout = value);
                  onLayoutChanged?.call(value);
                },
              ),
            ),
            DropdownButtonFormField<SignalDirection>(
              initialValue: SignalDirection.all,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Semafori · filter za ovu sesiju',
              ),
              items: [
                for (final d in SignalDirection.values)
                  DropdownMenuItem(value: d, child: Text(d.title)),
              ],
              onChanged: (d) {
                if (d != null) onDirectionChanged?.call(d);
              },
            ),
            const Text(
              'Opšti semafor se prikazuje zasebno. Kamera ne utvrđuje tvoju traku.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 10),
            for (final mode in CameraMode.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Material(
                  color: mode == CameraMode.route
                      ? const Color(0xff075e58)
                      : Theme.of(context).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 3,
                    ),
                    textColor: mode == CameraMode.route ? Colors.white : null,
                    iconColor: mode == CameraMode.route ? Colors.white : null,
                    leading: Icon(mode.icon),
                    title: Text(mode.title),
                    subtitle: Text(mode.hint),
                    onTap: () => Navigator.pop(context, mode),
                  ),
                ),
              ),
            const SizedBox(height: 6),
            FutureBuilder<(int, int)>(
              future: usage,
              builder: (_, snapshot) {
                final data = snapshot.data;
                if (data == null) {
                  return Text(
                    snapshot.hasError
                        ? 'Zauzeće zbirke nedostupno'
                        : 'Provera zbirke…',
                  );
                }
                final (used, limit) = data;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Zbirka · ${storageSize(used)} / ${storageSize(limit)}',
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: limit > 0 ? (used / limit).clamp(0.0, 1.0) : 0,
                    ),
                    if (used >= limit)
                      const Text(
                        'Zbirka je puna. Oslobodi prostor pre snimanja.',
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
            const Text(
              'Režimi čuvanja beleže cele slike, isečke i dostupan GPS, bez zvuka. Lica i tablice nisu zamagljeni.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Otkaži'),
        ),
      ],
    );
  }
}
