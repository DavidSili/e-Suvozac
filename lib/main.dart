import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'mark_form.dart';
import 'map_view.dart';
import 'road_mark.dart';
import 'road_limits.dart';
import 'pothole_sign.dart';
import 'school.dart';
import 'school_settings.dart';
import 'school_marker.dart';
import 'speed_marker.dart';
import 'package:timezone/data/latest.dart' as tzdata;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tzdata.initializeTimeZones();
  final view = await SavedView.load(SharedPreferencesAsync());
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal),
      home: Dashboard(view: view),
    ),
  );
}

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
    leading: const PotholeSign(),
    title: Text('Rupa · $meters m'),
    trailing: TextButton(
      onPressed: onRemove == null ? null : () => onRemove!(mark),
      child: const Text('Nema više rupe'),
    ),
  );
}

class MapWheelZoom extends StatelessWidget {
  const MapWheelZoom({super.key, this.onZoom});
  final VoidCallback? onZoom;

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerSignal: (event) {
      if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {
        final map = MapController.of(context);
        final camera = map.camera;
        final zoom = camera.clampZoom(
          camera.zoom - event.scrollDelta.dy.sign * 0.5,
        );
        onZoom?.call();
        map.move(camera.focusedZoomCenter(event.localPosition, zoom), zoom);
      });
    },
    child: const SizedBox.expand(),
  );
}

class MapZoomSlider extends StatelessWidget {
  const MapZoomSlider({super.key});

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final map = MapController.of(context);
    final min = camera.minZoom ?? 0.0;
    final max = camera.maxZoom ?? 19.0;
    if (max <= min) return const SizedBox.shrink();
    // Reserve the upper half for street detail (roughly zoom 15–19).
    final scale = math.log(16);
    double zoomAt(double position) =>
        min + (max - min) * (math.log(1 + 15 * position) / scale);
    final fraction = (camera.zoom.clamp(min, max) - min) / (max - min);
    final position = (math.exp(scale * fraction) - 1) / 15;
    return Padding(
      padding: const EdgeInsets.only(top: 124, right: 12, bottom: 8),
      child: Align(
        alignment: Alignment.topRight,
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxHeight < 80) return const SizedBox.shrink();
            final height = constraints.maxHeight.clamp(80.0, 226.0);
            return Material(
              color: Colors.white,
              elevation: 3,
              shape: const StadiumBorder(),
              child: SizedBox(
                width: 48,
                height: height,
                child: Column(
                  children: [
                    if (height >= 150) const SizedBox(height: 8),
                    if (height >= 150)
                      const Icon(Icons.add, color: Colors.teal),
                    Expanded(
                      child: RotatedBox(
                        quarterTurns: 3,
                        child: Semantics(
                          label: 'Nivo zuma',
                          child: Slider(
                            value: position.clamp(0.0, 1.0),
                            semanticFormatterCallback: (value) =>
                                zoomAt(value).toStringAsFixed(1),
                            onChanged: (value) =>
                                map.move(map.camera.center, zoomAt(value)),
                          ),
                        ),
                      ),
                    ),
                    if (height >= 150)
                      const Icon(Icons.remove, color: Colors.teal),
                    if (height >= 150) const SizedBox(height: 8),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class MapCompass extends StatelessWidget {
  const MapCompass({super.key});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topRight,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Material(
        shape: const CircleBorder(),
        color: Colors.white,
        elevation: 3,
        child: IconButton(
          tooltip: 'Vrati sever na vrh',
          onPressed: () => MapController.of(context).rotate(0),
          icon: Transform.rotate(
            angle: MapCamera.of(context).rotationRad,
            child: const Icon(Icons.navigation, color: Colors.red, size: 28),
          ),
        ),
      ),
    ),
  );
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key, this.view = SavedView.fallback});
  final SavedView view;
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> with WidgetsBindingObserver {
  final map = MapController();
  Timer? viewTimer;
  bool mapReady = false;
  DateTime? lastFix;

  Future<void> saveView() async {
    viewTimer?.cancel();
    if (!mapReady) return;
    final camera = map.camera;
    try {
      await SavedView(camera.center, camera.zoom, camera.rotation).save(prefs);
    } catch (error) {
      debugPrint('Prikaz mape nije sačuvan: $error');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mapReady) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      saveView();
    }
    if (state == AppLifecycleState.paused) {
      follow = false;
      stream?.cancel();
      stream = null;
    }
    if (state == AppLifecycleState.resumed) {
      locate(automatic: true, refresh: true);
    }
  }

  RoadMark? pending;
  final tracker = SchoolTracker();
  static const radiusKey = 'school.radiusKm';
  Timer? clock;
  final prefs = SharedPreferencesAsync();
  List<RoadMark> marks = [];
  bool ready = false, follow = false, starting = false;
  StreamSubscription<Position>? stream;
  Timer? expiry;
  LatLng? here;
  int? speed;
  double? heading;
  RoadIndex? roads;
  RoadLimit? roadLimit;
  DateTime? timedEntry;
  double? fixAccuracy;
  bool roadLoadFailed = false;

  Future<void> loadRoads() async {
    try {
      final index = RoadIndex(await rootBundle.load('assets/serbia.roads'));
      if (!mounted) return;
      setState(() {
        roads = index;
        updateRoad();
      });
    } catch (error) {
      debugPrint('Indeks puteva nije dostupan: $error');
      if (mounted) setState(() => roadLoadFailed = true);
    }
  }

  void updateRoad() {
    roadLimit = here == null || fixAccuracy == null
        ? null
        : roads?.lookup(
            here!,
            accuracy: fixAccuracy!,
            heading: heading,
            entered: timedEntry,
          );
    if (roadLimit?.timed == true) {
      timedEntry ??= lastFix;
    } else {
      timedEntry = null;
    }
  }

  String status = 'Provera lokacije…';
  bool needsPermission = false;
  StreamSubscription<ServiceStatus>? serviceChanges;
  @override
  void initState() {
    super.initState();
    serviceChanges = Geolocator.getServiceStatusStream().listen((_) {
      if (mounted &&
          mapReady &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        locate(automatic: true, refresh: true);
      }
    }, onError: (_) {});
    WidgetsBinding.instance.addObserver(this);
    loadRoads();
    restore();
    clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (tracker.inSchoolZone) setState(() {});
      if (timedEntry != null && DateTime.now().second == 0) {
        setState(updateRoad);
      }
    });
  }

  Future<void> restore() async {
    try {
      final km = await prefs.getDouble(radiusKey);
      if (km != null && km.isFinite && km > 0) tracker.radiusKm = km;
    } catch (_) {
      message('Koristi se podrazumevani prag od 2 km.');
    }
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

  void clearFix(String reason, {bool permissionMissing = false}) {
    tracker.resetMotion();
    if (mounted) {
      setState(() {
        here = null;
        speed = null;
        heading = null;
        fixAccuracy = null;
        roadLimit = null;
        timedEntry = null;
        status = reason;
        needsPermission = permissionMissing;
      });
    }
  }

  Future<void> openPermissions() async {
    try {
      if (await Geolocator.openAppSettings()) return;
    } catch (_) {
      // Some Android variants do not expose the application details screen.
    }
    message('U podešavanjima aplikacije izaberi Dozvole → Lokacija.');
  }

  Future<void> locate({bool automatic = false, bool refresh = false}) async {
    if (starting) return;
    follow = !automatic || pending == null;
    if (!refresh &&
        here != null &&
        lastFix != null &&
        DateTime.now().difference(lastFix!) < const Duration(seconds: 10)) {
      if (follow) map.move(here!, map.camera.zoom);
      if (stream != null) return;
    }
    starting = true;
    try {
      await stream?.cancel();
      expiry?.cancel();
      clearFix('Tražim signal…');
      var p = await Geolocator.checkPermission();
      if (!automatic && p == LocationPermission.denied) {
        p = await Geolocator.requestPermission();
      }
      if (p != LocationPermission.whileInUse &&
          p != LocationPermission.always) {
        clearFix('Dozvoli lokaciju', permissionMissing: true);
        return;
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        clearFix('GPS je isključen');
        return;
      }
      if (!mounted) return;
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
                lastFix = pos.timestamp;
                tracker.update(marks, here!, pos.timestamp, pos.accuracy);
                heading =
                    pos.speed >= 1.5 &&
                        pos.heading >= 0 &&
                        pos.heading < 360 &&
                        pos.headingAccuracy > 0 &&
                        pos.headingAccuracy <= 45
                    ? pos.heading
                    : null;
                fixAccuracy = pos.accuracy;
                updateRoad();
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
    WidgetsBinding.instance.removeObserver(this);
    serviceChanges?.cancel();
    viewTimer?.cancel();
    stream?.cancel();
    clock?.cancel();
    expiry?.cancel();
    map.dispose();
    super.dispose();
  }

  Future<void> add(LatLng point) async {
    final mark = await showDialog<RoadMark>(
      context: context,
      builder: (_) => MarkForm(point),
    );
    if (mark == null || !mounted) return;
    if (mark.kind == Kind.school || mark.kind == Kind.limit) {
      setState(() {
        pending = mark;
        follow = false;
      });
    } else {
      await save([...marks, mark]);
    }
  }

  Future<void> setMarkDirection(LatLng reference) async {
    final start = pending;
    if (start == null || !ready) return;
    if (const Distance().as(LengthUnit.Meter, start.point, reference) < 5) {
      message('Dodirni ulicu bar 5 m od znaka da odrediš smer.');
      return;
    }
    final directed = start.directedTo(reference);
    await save([...marks.where((m) => m != start), directed]);
    if (mounted && marks.contains(directed)) setState(() => pending = null);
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
              : m.kind == Kind.limit
              ? (m.bearing == null
                    ? 'Smer nije podešen.'
                    : 'Smer vožnje: ${m.bearing!.round() % 360}° od severa.')
              : m.schoolSpeed != null
              ? '${m.inTown! ? "U naselju" : "Van naselja"} · ${m.schoolSpeed} km/h\n07:00–21:00 · svaki dan\nOprez od 06:55 i do izlaska, najduže do 21:05 za raniji ulazak.'
              : 'Ručna oznaka na mapi',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Zatvori'),
          ),
          if (m.kind == Kind.limit)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'direction'),
              child: Text(m.bearing == null ? 'Odredi smer' : 'Promeni smer'),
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
    if (result == 'direction') {
      setState(() => pending = m);
      return;
    }
    final next = [...marks]..remove(m);
    if (result == 'keep') {
      next.add(RoadMark(m.point, m.kind, m.detail, DateTime.now()));
    }
    await save(next);
  }

  Future<void> showSettings() async {
    final km = await showDialog<double>(
      context: context,
      builder: (_) => SchoolSettings(tracker.radiusKm),
    );
    if (km == null || !mounted) return;
    try {
      await prefs.setDouble(radiusKey, km);
      if (mounted) setState(() => tracker.radiusKm = km);
    } catch (_) {
      message('Podešavanje nije sačuvano.');
    }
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
    final alerts = here == null ? null : nearby(here!, marks, heading: heading);
    final now = DateTime.now();
    final entry = tracker.active;
    final school =
        entry != null &&
            marks.contains(entry.mark) &&
            schoolPhase(now, entry.entered) != null
        ? entry
        : null;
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
          IconButton(
            tooltip: 'Podešavanja',
            onPressed: ready ? showSettings : null,
            icon: const Icon(Icons.settings_outlined),
          ),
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
                        if (needsPermission)
                          TextButton.icon(
                            onPressed: openPermissions,
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                              padding: EdgeInsets.zero,
                            ),
                            icon: const Icon(Icons.settings_outlined, size: 17),
                            label: Text(
                              status,
                              style: const TextStyle(
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          )
                        else
                          Text(
                            status,
                            style: const TextStyle(color: Colors.white70),
                          ),
                      ],
                    ),
                  ),
                  if (school != null &&
                      (roadLimit == null ||
                          school.mark.schoolSpeed! <= roadLimit!.kmh))
                    Text(
                      '${switch (schoolPhase(now, school.entered)) {
                        SchoolPhase.regular => "Zona škole · procena",
                        SchoolPhase.morning => "Oprez pre 07:00",
                        _ => "Oprez do 21:05",
                      }}\n${school.mark.schoolSpeed} km/h',
                      textAlign: TextAlign.end,
                      style: const TextStyle(color: Colors.amber, fontSize: 16),
                    )
                  else if (roadLimit != null)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${roadLimit!.kmh} km/h',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 25,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          roadLimit!.source,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          school != null
                              ? 'Procena · zona škole'
                              : 'Procena · Srbija',
                          style: const TextStyle(
                            color: Colors.amber,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    )
                  else
                    Text(
                      roadLoadFailed
                          ? 'Podaci o putu\nnedostupni'
                          : 'Ograničenje\nNepoznato',
                      textAlign: TextAlign.end,
                      style: const TextStyle(color: Colors.white, fontSize: 16),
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
                  initialCenter: widget.view.center,
                  initialZoom: widget.view.zoom,
                  initialRotation: widget.view.rotation,
                  onMapReady: () {
                    mapReady = true;
                    locate(automatic: true);
                  },
                  onMapEvent: (event) {
                    if (!mounted || !mapReady) return;
                    viewTimer?.cancel();
                    viewTimer = Timer(
                      const Duration(milliseconds: 350),
                      saveView,
                    );
                  },
                  maxZoom: 19,
                  onPositionChanged: (_, gesture) {
                    if (gesture) follow = false;
                  },
                  onTap: (_, point) => setMarkDirection(point),
                  onLongPress: (_, point) {
                    if (ready && pending == null) add(point);
                  },
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'rs.esuvozac.e_suvozac',
                    maxNativeZoom: 19,
                  ),
                  PolylineLayer(
                    polylines: [
                      for (final m in marks)
                        if (m.end != null)
                          Polyline(
                            points: [m.point, m.end!],
                            color: Colors.deepOrange,
                            strokeWidth: 5,
                          ),
                    ],
                  ),
                  MarkerLayer(
                    markers: [
                      if (pending != null && !marks.contains(pending))
                        Marker(
                          point: pending!.point,
                          width: 62,
                          height: 60,
                          rotate: true,
                          child: pending!.kind == Kind.limit
                              ? SpeedMarker(mark: pending!)
                              : SchoolMarker(mark: pending!),
                        ),
                      for (final m in marks)
                        if (m.end != null)
                          Marker(
                            point: m.end!,
                            child: GestureDetector(
                              onTap: () => inspect(m),
                              child: const Icon(
                                Icons.flag,
                                color: Colors.deepOrange,
                              ),
                            ),
                          ),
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
                          width: m.kind == Kind.school || m.kind == Kind.limit
                              ? 62
                              : 44,
                          height: m.kind == Kind.school || m.kind == Kind.limit
                              ? 60
                              : 44,
                          rotate: m.kind != Kind.other,
                          child: GestureDetector(
                            onTap: !ready
                                ? null
                                : pending != null
                                ? () => setMarkDirection(m.point)
                                : () => inspect(m),
                            child: Tooltip(
                              message: m.label,
                              child: switch (m.kind) {
                                Kind.school => SchoolMarker(mark: m),
                                Kind.hole => const PotholeSign(),
                                Kind.limit => SpeedMarker(mark: m),
                                Kind.other => CircleAvatar(
                                  backgroundColor: Colors.teal.shade800,
                                  foregroundColor: Colors.white,
                                  child: const Icon(Icons.signpost),
                                ),
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                  MapWheelZoom(onZoom: () => follow = false),
                  const MapCompass(),
                  Align(
                    alignment: Alignment.topRight,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 68, right: 12),
                      child: Material(
                        shape: const CircleBorder(),
                        color: Colors.white,
                        elevation: 3,
                        child: IconButton(
                          tooltip: 'Moja lokacija',
                          onPressed: () => locate(),
                          icon: Icon(
                            Icons.my_location,
                            color: here != null
                                ? Colors.blue
                                : Colors.teal.shade800,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const MapZoomSlider(),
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
            if (pending != null)
              ListTile(
                title: Text(
                  pending!.kind == Kind.limit
                      ? 'Dodirni ulicu u smeru važenja ograničenja'
                      : pending!.sign == SchoolSign.exit
                      ? 'Dodirni ulicu odakle vozilo dolazi do znaka'
                      : 'Dodirni ulicu ispred znaka u smeru ulaska',
                ),
                subtitle: const Text('Biraš samo smer vožnje.'),
                trailing: TextButton(
                  onPressed: ready
                      ? () => setState(() => pending = null)
                      : null,
                  child: const Text('Otkaži'),
                ),
              )
            else
              const ListTile(
                title: Text('Dug pritisak dodaje oznaku'),
                subtitle: Text('Uređuj samo dok si parkiran.'),
              ),
          ],
        ),
      ),
    );
  }
}
