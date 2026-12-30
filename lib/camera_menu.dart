import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'sign_samples.dart';
import 'vision.dart';

enum CameraMode {
  route(
    'Testna ruta',
    'Za učenje · do 15 min. Čuva ponovljene detekcije i kadar posle 2 s bez upisa.',
    Icons.route,
  ),
  collect(
    'Prepoznavanje i čuvanje',
    'Čuva samo ponovljene detekcije. Za duže vožnje.',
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
  TripReport(this.model, this.mode);
  final String model;
  final CameraMode mode;
  int frames = 0;
  final counts = <String, int>{};
  void record(Iterable<SignCandidate> results) {
    frames++;
    for (final c in results) {
      counts.update(categoryTitle(c), (n) => n + 1, ifAbsent: () => 1);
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
      DateTime.now().toString().substring(0, 16),
      '',
      'Trajanje · ${duration.inMinutes} min ${duration.inSeconds % 60} s',
      'Obrađeno kadrova · $frames',
      'Prosečno · ${fps.toStringAsFixed(1)} FPS',
      'Sačuvano fotografija · $saved',
      'Zauzeto u ovoj sesiji · ${storageSize(bytes)}',
      if (skipped > 0) 'Preskočeno ponavljanja · $skipped',
      if (failed) 'Čuvanje je prekinuto zbog greške.',
      '',
      'Detekcije · $total',
      if (total > 0) 'Isti objekat može biti prepoznat u više kadrova.',
      for (final e in entries) '${e.key} · ${e.value}',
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

class CameraMenu extends StatelessWidget {
  const CameraMenu({
    super.key,
    required this.model,
    required this.usage,
    required this.change,
    this.previous,
  });
  final Future<String> model;
  final Future<(int, int)> usage;
  final VoidCallback change;
  final String? previous;
  @override
  Widget build(BuildContext context) => AlertDialog(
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
          if (previous != null)
            TextButton.icon(
              onPressed: () => showTripReport(context, previous!),
              icon: const Icon(Icons.assessment_outlined),
              label: const Text('Poslednji izveštaj'),
            ),
          const Text(
            'Pokreni dok si parkiran. Detekcije ne menjaju ograničenje na mapi.',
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
                  Text('Zbirka · ${storageSize(used)} / ${storageSize(limit)}'),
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
