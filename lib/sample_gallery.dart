import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'sign_samples.dart';
import 'vision.dart';
import 'collection_stats.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SampleGallery extends StatefulWidget {
  const SampleGallery({super.key});
  @override
  State<SampleGallery> createState() => _SampleGalleryState();
}

class _SampleGalleryState extends State<SampleGallery> {
  List<Directory> items = [];
  bool busy = true;
  int bytes = 0;
  int quota = 2 * gib;
  CollectionStats stats = const CollectionStats(0, 0, 0);
  bool filter = true;
  String get limitLabel => (quota / gib)
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'\.?0+$'), '')
      .replaceAll('.', ',');
  String? status;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final store = await SignSamples.open();
      quota = store.limit;
      final prefs = await SharedPreferences.getInstance();
      stats = CollectionStats.read(prefs);
      filter = prefs.getBool(filterKey) ?? true;
      items = await store.frames();
      bytes = await store.usage();
    } catch (_) {
      status = 'Zbirka nije dostupna.';
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> settings() async {
    final input = TextEditingController(text: limitLabel);
    var enabled = filter;
    String? error;
    final selected = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          scrollable: true,
          title: const Text('Čuvanje kadrova'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 6,
                children: [
                  for (final n in [1, 2, 5, 10, 20])
                    ActionChip(
                      label: Text('$n GB'),
                      onPressed: () => input.text = '$n',
                    ),
                ],
              ),
              TextField(
                controller: input,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Limit u GB',
                  errorText: error,
                ),
              ),
              const Text('Smanjenje limita ne briše postojeće kadrove.'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Preskoči GPS duplikate'),
                subtitle: const Text(
                  'Uživo · isti broj, smer i slično osvetljenje u krugu od 20 m.',
                ),
                value: enabled,
                onChanged: (v) => update(() => enabled = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Otkaži'),
            ),
            FilledButton(
              onPressed: () {
                final v = double.tryParse(
                  input.text.trim().replaceAll(',', '.'),
                );
                if (v == null || !v.isFinite || v < 0.01 || v > 8192) {
                  update(() => error = 'Unesi 0,01 do 8192 GB');
                  return;
                }
                Navigator.pop(ctx, (v * 100).round() * gib ~/ 100);
              },
              child: const Text('Sačuvaj'),
            ),
          ],
        ),
      ),
    );
    if (selected == null || !mounted) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(quotaKey, selected);
    await prefs.setBool(filterKey, enabled);
    if (mounted) {
      setState(() {
        quota = selected;
        filter = enabled;
      });
    }
  }

  Future<void> clean() async {
    setState(() {
      busy = true;
      status = 'Izaberi potvrdu iz lokalnog panela.';
    });
    try {
      final receipt = await SignSamples.channel.invokeMethod<String>('receipt');
      if (!mounted) return;
      if (receipt == null) {
        status = null;
        return;
      }
      setState(() => status = 'Proveravam fajlove…');
      final store = await SignSamples.open();
      final verified = await store.verified(receipt);
      if (!mounted) return;
      status = 'Broj potvrđenih kadrova: ${verified.length}.';
      if (verified.isNotEmpty &&
          await confirm(
            'Obriši prenete kadrove?',
            'Potpuno podudaranje za ${verified.length} od ${items.length} kadrova. Proveri da li si sačuvao kopiju na računaru. Ova radnja se ne može poništiti.',
            'Obriši potvrđene',
          )) {
        for (final dir in verified) {
          await dir.delete(recursive: true);
        }
        status = 'Obrisano prenetih kadrova: ${verified.length}.';
      }
    } catch (_) {
      status = 'Provera ili čišćenje nije uspelo. Proveri potvrdu.';
    } finally {
      if (mounted) await load();
    }
  }

  String get metrics {
    final avg = items.isEmpty
        ? '—'
        : (bytes / items.length / 1048576).toStringAsFixed(2);
    final left = stats.remaining(quota - bytes);
    final rate = left == null
        ? 'Još nema podataka o potrošnji uživo.'
        : 'Uživo · ${(stats.perHour / 1048576).toStringAsFixed(1)} MB/h · preostalo ≈ ${left.toStringAsFixed(1)} h';
    return 'Prosek po kadru: $avg MB\n$rate\nPreskočeno ponavljanja (slika ili GPS): ${stats.skipped}';
  }

  Future<bool> confirm(String title, String text, String label) async {
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(title),
            content: Text(text),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Otkaži'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(label),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> export() async {
    if (!await confirm(
          'Izvezi zbirku?',
          'ZIP sadrži cele slike, isečke i dostupne lokacije. Lica i tablice nisu zamagljeni. Izaberi privatnu fasciklu.',
          'Izvezi',
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      busy = true;
      status = null;
    });
    try {
      final saved = await SignSamples.channel.invokeMethod<bool>('export');
      status = saved == true ? 'ZIP je sačuvan.' : 'Izvoz otkazan.';
    } catch (_) {
      status = 'Izvoz nije uspeo. Proveri slobodan prostor.';
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> remove(Directory dir) async {
    if (!await confirm(
          'Obriši kadar?',
          'Iz zbirke se uklanjaju slika, svi njeni isečci i podaci.',
          'Obriši',
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      busy = true;
      status = null;
    });
    try {
      await dir.delete(recursive: true);
    } catch (_) {
      status = 'Brisanje nije uspelo.';
    }
    await load();
  }

  Future<Map<String, dynamic>> read(Directory folder) async =>
      jsonDecode(await File('${folder.path}/sample.json').readAsString())
          as Map<String, dynamic>;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Zbirka znakova'),
      actions: [
        IconButton(
          onPressed: busy ? null : settings,
          tooltip: 'Čuvanje kadrova',
          icon: const Icon(Icons.tune),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          ListTile(
            title: Text('Kadrova: ${items.length}'),
            subtitle: Text(
              '${(bytes / 1048576).toStringAsFixed(1)} MB / $limitLabel GB',
            ),
            trailing: FilledButton.icon(
              onPressed: busy || items.isEmpty ? null : export,
              icon: const Icon(Icons.save_alt),
              label: const Text('ZIP'),
            ),
          ),
          ExpansionTile(
            title: const Text('Statistika i prenos'),
            children: [
              Text(metrics),
              TextButton.icon(
                onPressed: busy || items.isEmpty ? null : clean,
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('Učitaj potvrdu prenosa'),
              ),
            ],
          ),
          if (status != null) Text(status!),
          if (busy)
            const LinearProgressIndicator()
          else if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Uključi „Čuvaj za učenje” i fotografiši znak ili izaberi sliku iz galerije.',
              ),
            )
          else
            Expanded(
              child: ListView.builder(
                itemCount: items.length,
                itemBuilder: (ctx, i) {
                  final dir = items[i];
                  return FutureBuilder<Map<String, dynamic>>(
                    key: ValueKey(dir.path),
                    future: read(dir),
                    builder: (ctx, snapshot) {
                      final data = snapshot.data;
                      if (data == null) {
                        return Text(
                          snapshot.hasError ? 'Nečitljiv zapis' : 'Učitavanje…',
                        );
                      }
                      final location = data['location'];
                      final signs = data['signs'] as List;
                      return Card(
                        margin: const EdgeInsets.all(12),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${data["source"] == "signal"
                                          ? "Semafori"
                                          : data["source"] == "route"
                                          ? "Ruta"
                                          : data["source"] == "diagnostic"
                                          ? "Test"
                                          : data["source"] == "live"
                                          ? "Uživo"
                                          : data["source"] == "camera"
                                          ? "Kamera"
                                          : "Galerija"} · ${DateTime.parse(data["startedUtc"]).toLocal().toString().split(".").first}',
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () => remove(dir),
                                    tooltip: 'Obriši kadar',
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                                ],
                              ),
                              Image.file(
                                File(
                                  '${dir.path}/${data["image"] == "frame.jpg" ? "frame.jpg" : "frame.png"}',
                                ),
                                cacheWidth: 640,
                                height: 155,
                                width: double.infinity,
                                fit: BoxFit.contain,
                              ),
                              if (location != null)
                                Text(
                                  'GPS · ${location["latitude"]}, ${location["longitude"]}',
                                ),
                              if (signs.isEmpty)
                                const Text('Bez detekcija · proveri ceo kadar'),
                              for (final sign in signs)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Image.file(
                                    File('${dir.path}/${sign["crop"]}'),
                                    width: 52,
                                    cacheWidth: 128,
                                  ),
                                  title: Text(
                                    signLabels[sign['prediction']['code']] ??
                                        sign['prediction']['code'],
                                  ),
                                  subtitle: Text(
                                    '${sign["prediction"]["attributes"]["kmh"] == null ? "" : "${sign["prediction"]["attributes"]["kmh"]} km/h · "}Za proveru',
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
        ],
      ),
    ),
  );
}
