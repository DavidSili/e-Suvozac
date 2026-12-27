import 'dart:async';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'mark_form.dart';
import 'road_mark.dart';

void main() => runApp(
  MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: Colors.teal),
    home: const Dashboard(),
  ),
);

class HoleAlert extends StatelessWidget {
  const HoleAlert({
    super.key,
    required this.mark,
    required this.meters,
    required this.onRemove,
  });
  final RoadMark mark;
  final int meters;
  final ValueChanged<RoadMark>? onRemove;

  @override
  Widget build(BuildContext context) => ListTile(
    tileColor: Colors.orange.shade50,
    leading: const Icon(Icons.warning_amber, color: Colors.deepOrange),
    title: Text('Rupa · $meters m'),
    trailing: TextButton(
      onPressed: onRemove == null ? null : () => onRemove!(mark),
      child: const Text('Nema više rupe'),
    ),
  );
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  final map = MapController();
  final prefs = SharedPreferencesAsync();
  List<RoadMark> marks = [];
  bool ready = false, follow = false, starting = false;
  StreamSubscription<Position>? stream;
  Timer? expiry;
  LatLng? here;
  int? speed;
  String status = 'Uključi GPS';
  @override
  void initState() {
    super.initState();
    restore();
  }

  Future<void> restore() async {
    try {
      final data = jsonDecode(await prefs.getString('marks') ?? '[]') as List;
      if (mounted) {
        setState(() {
          marks = data.map((m) => RoadMark.fromJson(m)).toList();
          ready = true;
        });
      }
    } catch (_) {
      message('Oznake nisu učitane. Unos je zaključan.');
    }
  }

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> save(List<RoadMark> next) async {
    if (!ready) return;
    setState(() => ready = false);
    try {
      await prefs.setString('marks', jsonEncode(next));
      if (mounted) setState(() => marks = next);
    } catch (_) {
      message('Izmena nije sačuvana.');
    } finally {
      if (mounted) setState(() => ready = true);
    }
  }

  void clearFix(String reason) {
    if (mounted) {
      setState(() {
        here = null;
        speed = null;
        status = reason;
      });
    }
  }

  Future<void> locate() async {
    if (starting) return;
    if (here != null) {
      follow = true;
      map.move(here!, 16);
      return;
    }
    starting = true;
    try {
      await stream?.cancel();
      expiry?.cancel();
      clearFix('Tražim signal…');
      if (!await Geolocator.isLocationServiceEnabled()) {
        clearFix('Uključi lokaciju');
        return;
      }
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) {
        p = await Geolocator.requestPermission();
      }
      if (p == LocationPermission.deniedForever) {
        clearFix('Dozvoli GPS u podešavanjima');
        return;
      }
      if (p != LocationPermission.whileInUse &&
          p != LocationPermission.always) {
        clearFix('Lokacija odbijena');
        return;
      }
      if (!mounted) return;
      follow = true;
      stream =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
            ),
          ).listen(
            (pos) {
              if (!mounted) return;
              expiry?.cancel();
              final age = DateTime.now().difference(pos.timestamp);
              if (pos.accuracy > 50 || age.inSeconds >= 10) {
                clearFix('Slab signal');
                return;
              }
              expiry = Timer(
                const Duration(seconds: 10) - age,
                () => clearFix('Nema signala'),
              );
              setState(() {
                here = LatLng(pos.latitude, pos.longitude);
                speed = pos.speed.isFinite && pos.speed >= 0
                    ? (pos.speed * 3.6).round()
                    : null;
                status = 'GPS ±${pos.accuracy.round()} m';
              });
              if (follow) map.move(here!, map.camera.zoom);
            },
            onError: (_) => clearFix('GPS nedostupan'),
            onDone: () => clearFix('GPS zaustavljen'),
          );
    } catch (_) {
      clearFix('GPS nedostupan');
    } finally {
      starting = false;
    }
  }

  @override
  void dispose() {
    stream?.cancel();
    expiry?.cancel();
    map.dispose();
    super.dispose();
  }

  Future<void> add(LatLng point) async {
    final mark = await showDialog<RoadMark>(
      context: context,
      builder: (_) => MarkForm(point),
    );
    if (mark != null && mounted) await save([...marks, mark]);
  }

  Future<void> removeHole(RoadMark hole) async {
    if (!ready || hole.kind != Kind.hole || !marks.contains(hole)) return;
    await save([...marks]..remove(hole));
    if (!mounted || marks.contains(hole)) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: const Text('Oznaka rupe je uklonjena.'),
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: 'Vrati',
            onPressed: () {
              if (mounted && !marks.contains(hole)) save([...marks, hole]);
            },
          ),
        ),
      );
  }

  Future<void> inspect(RoadMark m) async {
    follow = false;
    map.move(m.point, 17);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(m.label),
        content: Text(
          m.kind == Kind.hole
              ? 'Da li je rupa uklonjena?'
              : 'Ručna oznaka na mapi',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Zatvori'),
          ),
          if (m.kind == Kind.hole)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'keep'),
              child: const Text('Još postoji'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'delete'),
            child: Text(m.kind == Kind.hole ? 'Da, ukloni' : 'Obriši oznaku'),
          ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    final next = [...marks]..remove(m);
    if (result == 'keep') {
      next.add(RoadMark(m.point, m.kind, m.detail, DateTime.now()));
    }
    await save(next);
  }

  Future<void> showMarks() async {
    final now = DateTime.now();
    final sorted = marks.reversed.toList()
      ..sort((a, b) => (b.due(now) ? 1 : 0) - (a.due(now) ? 1 : 0));
    final selected = await showModalBottomSheet<RoadMark>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            if (sorted.isEmpty)
              const ListTile(
                title: Text('Dugo pritisni mapu da dodaš oznaku.'),
              ),
            for (final m in sorted)
              ListTile(
                title: Text(m.label),
                subtitle: Text(
                  m.due(now)
                      ? 'Da li je rupa uklonjena?'
                      : '${m.point.latitude.toStringAsFixed(5)}, ${m.point.longitude.toStringAsFixed(5)}',
                ),
                onTap: () => Navigator.pop(ctx, m),
              ),
          ],
        ),
      ),
    );
    if (selected != null && mounted) await inspect(selected);
  }

  @override
  Widget build(BuildContext context) {
    final alerts = here == null ? null : nearby(here!, marks);
    final signs = alerts?.where((a) => a.mark.kind != Kind.hole);
    return Scaffold(
      appBar: AppBar(
        title: const Text('e-Suvozač'),
        actions: [
          Badge(
            isLabelVisible: marks.any((m) => m.due(DateTime.now())),
            child: TextButton.icon(
              onPressed: ready ? showMarks : null,
              icon: const Icon(Icons.list),
              label: Text('Oznake (${marks.length})'),
            ),
          ),
          const SizedBox(width: 14),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              color: const Color(0xff102939),
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${speed ?? '—'} km/h',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 30,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          status,
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                  const Text(
                    'Važeće ograničenje\nNepoznato',
                    textAlign: TextAlign.end,
                    style: TextStyle(color: Colors.white, fontSize: 16),
                  ),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .24,
              ),
              child: ListView(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                children: [
                  if (alerts != null)
                    for (final a in alerts)
                      if (a.mark.kind == Kind.hole)
                        HoleAlert(
                          key: ObjectKey(a.mark),
                          mark: a.mark,
                          meters: a.meters,
                          onRemove: ready ? removeHole : null,
                        ),
                  if (alerts == null || alerts.isEmpty || signs!.isNotEmpty)
                    ListTile(
                      leading: const Icon(Icons.radar),
                      title: Text(
                        alerts == null
                            ? 'Ručne oznake'
                            : alerts.isEmpty
                            ? 'Nema oznaka u krugu od 150 m'
                            : signs!
                                  .map((a) => '${a.mark.label} · ${a.meters} m')
                                  .join('  /  '),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
            const Text('Blizina ne potvrđuje ulicu ni smer.'),
            Expanded(
              child: FlutterMap(
                mapController: map,
                options: MapOptions(
                  initialCenter: const LatLng(44.815, 20.46),
                  initialZoom: 16,
                  maxZoom: 19,
                  onPositionChanged: (_, gesture) {
                    if (gesture) follow = false;
                  },
                  onLongPress: (_, point) {
                    if (ready) add(point);
                  },
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'rs.esuvozac.e_suvozac',
                    maxNativeZoom: 19,
                  ),
                  MarkerLayer(
                    markers: [
                      if (here != null)
                        Marker(
                          point: here!,
                          child: const Icon(
                            Icons.my_location,
                            color: Colors.blue,
                            size: 30,
                          ),
                        ),
                      for (final m in marks)
                        Marker(
                          point: m.point,
                          width: 44,
                          height: 44,
                          child: GestureDetector(
                            onTap: ready ? () => inspect(m) : null,
                            child: Tooltip(
                              message: m.label,
                              child: CircleAvatar(
                                backgroundColor: m.kind == Kind.hole
                                    ? Colors.deepOrange
                                    : Colors.teal.shade800,
                                foregroundColor: Colors.white,
                                child: switch (m.kind) {
                                  Kind.limit => Text(m.detail),
                                  Kind.school => const Icon(Icons.school),
                                  Kind.hole => const Icon(Icons.warning_amber),
                                  Kind.other => const Icon(Icons.signpost),
                                },
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: Material(
                      color: Colors.white,
                      child: InkWell(
                        onTap: () => launchUrl(
                          Uri.parse('https://www.openstreetmap.org/copyright'),
                        ),
                        child: const Padding(
                          padding: EdgeInsets.all(5),
                          child: Text('© OpenStreetMap contributors'),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ListTile(
              title: const Text('Dug pritisak dodaje oznaku'),
              subtitle: const Text('Uređuj samo dok si parkiran.'),
              trailing: IconButton.filled(
                tooltip: 'Prati lokaciju',
                onPressed: locate,
                icon: const Icon(Icons.my_location),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
