import 'dart:async';
import 'live_signs.dart';
import 'sign_samples.dart';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart'
    show rootBundle, MethodChannel, PlatformException;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'mark_form.dart';
import 'map_view.dart';
import 'map_tracking.dart';
import 'map_motion.dart';
import 'road_mark.dart';
import 'sign_proposal.dart';
import 'proposal_review.dart';
import 'approach.dart';
import 'drive_alerts.dart';
import 'signal_cycles.dart';
import 'signal_focus.dart';
import 'signal_history_view.dart';
import 'signal_panel.dart';
import 'road_limits.dart';
import 'settlements.dart';
import 'restrictions.dart';
import 'pothole_sign.dart';
import 'school.dart';
import 'school_settings.dart';
import 'school_marker.dart';
import 'speed_marker.dart';
import 'limit_display.dart';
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
  const MapWheelZoom({super.key});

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
      motionTimer?.cancel();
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
  static const hintKey = 'map.addMarkHintDismissed';
  bool showHint = false;
  bool cameraOnly = false;
  List<RoadMark> marks = [];
  final proposals = <SignProposal>[];
  static const proposalKey = 'cameraProposals.v1';
  bool proposalsReady = false;
  Future<void> proposalWrites = Future.value();
  bool ready = false, starting = false;
  final tracking = MapTracking();
  final vehicle = ValueNotifier<VehiclePose?>(null);
  Timer? motionTimer;
  DateTime? lastDirection;

  void animateFix(Position pos) {
    motionTimer?.cancel();
    final age = DateTime.now().difference(pos.timestamp);
    if (heading != null) lastDirection = pos.timestamp;
    final recent =
        lastDirection != null &&
        pos.timestamp.difference(lastDirection!) < MapMotion.horizon;
    final motion = MapMotion(
      here!,
      heading: heading ?? (recent ? vehicle.value?.bearing : null),
      speed: pos.speed,
      accuracy: pos.accuracy,
      initialAge: age.isNegative ? Duration.zero : age,
      from: vehicle.value?.point,
    );
    final watch = Stopwatch()..start();
    void paintPosition() {
      final pose = motion.at(watch.elapsed);
      vehicle.value = pose;
      if (mapReady) tracking.followPosition(map, pose.point);
      if (pose.bearing == null) motionTimer?.cancel();
    }

    paintPosition();
    if (motion.bearing != null) {
      motionTimer = Timer.periodic(
        const Duration(milliseconds: 50),
        (_) => paintPosition(),
      );
    }
  }

  StreamSubscription<Position>? stream;
  Timer? expiry;
  LatLng? here;
  int? speed;
  double? heading;
  RoadIndex? roads;
  final roadCourse = RoadCourse();
  final roadTrack = RoadTrack();
  SettlementTracker? settlements;

  Future<void> loadSettlements() async {
    try {
      final data = await rootBundle.loadString('assets/serbia.settlements');
      if (mounted) settlements = SettlementTracker(data);
    } catch (error) {
      debugPrint('Indeks naselja nije dostupan: $error');
    }
  }

  JunctionIndex? junctions;
  final signalApproach = SignalApproach();
  SignalSite? signalSite;
  final signalHistory = SignalHistory();
  LatLng? inspectedSignal;
  Set<LatLng> signalPoints = {};
  void updateSignalPoints() {
    if (!mounted) return;
    final next = signalHistory.events.map((e) => e.site.point).toSet();
    if (next.length == signalPoints.length && next.containsAll(signalPoints)) {
      return;
    }
    setState(() => signalPoints = next);
  }

  void openSignal(LatLng point) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SignalPanel(signalHistory, point),
    );
  }

  bool signalReady = false;
  static const signalKey = 'signalHistory.v1';
  Future<void> signalWrites = Future.value();

  void persistSignals() {
    final data = jsonEncode(signalHistory.events);
    signalWrites = signalWrites
        .then((_) => prefs.setString(signalKey, data))
        .catchError((Object _) => message('Istorija semafora nije sačuvana.'));
  }

  void recordSignals(
    String session,
    SignalSite? site,
    DateTime time,
    Map<SignalDirection, String> phases,
  ) {
    if (signalReady && signalHistory.record(session, site, time, phases)) {
      updateSignalPoints();
      persistSignals();
    }
  }

  final restrictions = Restrictions();
  final warning = OverspeedWarning();
  final approach = ApproachTracker();
  bool sound = true;
  AlertMode alertMode = AlertMode.off;
  final driveAlerts = DriveAlerts();
  static const alertChannel = MethodChannel('rs.esuvozac/alerts');

  int? effectiveSpeed(DateTime now) {
    final road = restrictions.effective(roadLimit)?.kmh;
    final entry = tracker.active;
    if (entry == null ||
        !marks.contains(entry.mark) ||
        schoolPhase(now, entry.entered) == null) {
      return road;
    }
    final school = entry.mark.schoolSpeed!;
    return road == null ? school : math.min(road, school);
  }

  Future<void> playWarning() async {
    try {
      await alertChannel.invokeMethod<void>('overspeed');
    } on PlatformException catch (e) {
      debugPrint('Zvuk upozorenja: $e');
    }
  }

  Future<bool> playApproach(AlertMode mode, String text) async {
    if (mode == AlertMode.off) return false;
    try {
      return await alertChannel.invokeMethod<bool>('approach', {
            'voice': mode == AlertMode.voice,
            'text': text,
          }) ??
          false;
    } on PlatformException catch (e) {
      debugPrint('Upozorenje na prilazak: $e');
      return false;
    }
  }

  Future<void> loadJunctions() async {
    try {
      final index = JunctionIndex(
        await rootBundle.load('assets/serbia.junctions'),
      );
      if (mounted) junctions = index;
    } catch (_) {
      message('Raskrsnice nisu učitane. Ručni znakovi ostaju samo podsetnici.');
    }
  }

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
            manualSchool: tracker.inSchoolZone,
            track: roadTrack,
            fixTime: lastFix,
          );
    roadLimit = settlements?.apply(roadLimit) ?? roadLimit;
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
    loadSettlements();
    loadJunctions();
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
      final data = jsonDecode(await prefs.getString(signalKey) ?? '[]') as List;
      final loaded = data.map((e) => SignalEvent.fromJson(e)).toList();
      signalHistory.events.addAll(loaded);
      updateSignalPoints();
      signalReady = true;
    } catch (_) {
      message('Istorija semafora nije učitana. Beleženje je isključeno.');
    }
    try {
      final dismissed = await prefs.getBool(hintKey) ?? false;
      if (mounted) setState(() => showHint = !dismissed);
    } catch (_) {
      if (mounted) setState(() => showHint = true);
    }
    try {
      final km = await prefs.getDouble(radiusKey);
      sound = await prefs.getBool('overspeedSound') ?? true;
      final savedMode = await prefs.getString('approachMode');
      alertMode = AlertMode.values.firstWhere(
        (m) => m.name == savedMode,
        orElse: () => AlertMode.off,
      );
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
    try {
      final data =
          jsonDecode(await prefs.getString(proposalKey) ?? '[]') as List;
      final loaded = data.map((p) => SignProposal.fromJson(p)).toList();
      if (mounted) {
        setState(() {
          proposals.addAll(loaded.where((p) => !marks.any(p.matches)));
          proposalsReady = true;
        });
      }
    } catch (_) {
      message(
        'Predlozi kamere nisu učitani. Automatsko mapiranje je isključeno.',
      );
    }
  }

  void persistProposals() {
    final data = jsonEncode(proposals);
    proposalWrites = proposalWrites
        .then((_) => prefs.setString(proposalKey, data))
        .catchError((Object _) => message('Predlozi kamere nisu sačuvani.'));
  }

  void observeSigns(List<SignProposal> incoming) {
    if (!mounted || !ready || !proposalsReady) return;
    var changed = false;
    for (final item in incoming) {
      if (item.mergeInto(proposals, marks)) changed = true;
    }
    if (!changed) return;
    setState(() {});
    persistProposals();
  }

  Future<void> reviewProposal(SignProposal p) async {
    if (!ready || pending != null || !proposals.contains(p)) return;
    final result = await showDialog<ReviewResult>(
      context: context,
      builder: (_) => ProposalReview(p),
    );
    if (!mounted || result == null || !ready) return;
    final accepted = result.accepted;
    if (accepted != null) {
      await save([...marks, accepted]);
      if (!mounted || !marks.contains(accepted)) return;
    }
    setState(() => proposals.removeWhere((item) => item.mark == p.mark));
    persistProposals();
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
      if (mounted) {
        setState(() {
          marks = next;
          restrictions.retain(next);
          final previous = proposals.length;
          proposals.removeWhere((p) => next.any(p.matches));
          if (previous != proposals.length) persistProposals();
        });
      }
    } catch (_) {
      message('Izmena nije sačuvana.');
    } finally {
      if (mounted) setState(() => ready = true);
    }
  }

  void clearFix(String reason, {bool permissionMissing = false}) {
    motionTimer?.cancel();
    if (mounted) vehicle.value = null;
    tracker.resetMotion();
    approach.reset();
    roadCourse.reset();
    signalApproach.reset();
    signalSite = null;
    roadTrack.reset();
    settlements?.reset();
    restrictions.reset();
    warning.update(null, null);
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

  void toggleTracking() {
    setState(() => tracking.setEnabled(needsPermission || !tracking.enabled));
    if (tracking.enabled) locate();
  }

  Future<void> locate({bool automatic = false, bool refresh = false}) async {
    if (starting) return;
    if (!refresh &&
        here != null &&
        lastFix != null &&
        DateTime.now().difference(lastFix!) < const Duration(seconds: 10)) {
      tracking.followPosition(map, vehicle.value?.point ?? here!);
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
            locationSettings: AndroidSettings(
              accuracy: LocationAccuracy.bestForNavigation,
              intervalDuration: const Duration(milliseconds: 500),
              distanceFilter: 0,
            ),
          ).listen(
            (pos) {
              if (!mounted) return;
              if (here != null &&
                  lastFix != null &&
                  !pos.timestamp.isAfter(lastFix!)) {
                return;
              }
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
                settlements?.update(here!, pos.timestamp, pos.accuracy);
                tracker.update(marks, here!, pos.timestamp, pos.accuracy);
                if (junctions != null) {
                  restrictions.update(
                    marks,
                    junctions!.near(here!),
                    here!,
                    pos.timestamp,
                    pos.accuracy,
                  );
                }
                final course = roadCourse.update(
                  here!,
                  pos.timestamp,
                  pos.accuracy,
                  pos.speed,
                );
                heading =
                    pos.speed >= 1.5 &&
                        pos.heading >= 0 &&
                        pos.heading < 360 &&
                        pos.headingAccuracy > 0 &&
                        pos.headingAccuracy <= 45
                    ? pos.heading
                    : course;
                fixAccuracy = pos.accuracy;
                signalSite = signalApproach.locate(
                  junctions?.near(here!) ?? const <Junction>[],
                  here!,
                  pos.timestamp,
                  pos.accuracy,
                  pos.speed,
                  heading,
                );
                approach.update(
                  marks,
                  here!,
                  pos.timestamp,
                  accuracy: pos.accuracy,
                  heading: heading,
                  speedMps: pos.speed,
                );
                updateRoad();
                speed = pos.speed.isFinite && pos.speed >= 0
                    ? (pos.speed * 3.6).round()
                    : null;
                status = 'GPS ±${pos.accuracy.round()} m';
              });
              if (warning.update(
                    pos.accuracy <= 20 ? speed : null,
                    effectiveSpeed(DateTime.now()),
                  ) &&
                  sound) {
                playWarning();
              } else if (alertMode != AlertMode.off &&
                  WidgetsBinding.instance.lifecycleState ==
                      AppLifecycleState.resumed &&
                  age.inMilliseconds >= 0 &&
                  age.inMilliseconds <= 2000 &&
                  pos.accuracy <= 15) {
                final text = driveAlerts.next(
                  approach.alerts,
                  here!,
                  pos.timestamp,
                  speed,
                  heading,
                );
                if (text != null) unawaited(playApproach(alertMode, text));
              }
              animateFix(pos);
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
    motionTimer?.cancel();
    vehicle.dispose();
    map.dispose();
    super.dispose();
  }

  Future<void> add(LatLng point) async {
    final mark = await showDialog<RoadMark>(
      context: context,
      builder: (_) => MarkForm(point),
    );
    if (mark == null || !mounted) return;
    if (mark.kind == Kind.school || mark.kind.restriction) {
      setState(() {
        pending = mark;
        tracking.setEnabled(false);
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
    setState(() => tracking.setEnabled(false));
    map.move(m.point, 17);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(m.label),
        content: Text(
          m.kind == Kind.hole
              ? 'Da li je rupa uklonjena?'
              : m.kind.restriction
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
          if (m.kind.restriction)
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

  Future<void> dismissHint() async {
    try {
      await prefs.setBool(hintKey, true);
      if (mounted) setState(() => showHint = false);
    } catch (_) {
      message('Sakrivanje uputstva nije sačuvano.');
    }
  }

  void showHelp() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text('Pomoć'),
        scrollable: true,
        content: const Text(
          'Dug pritisak na mapu dodaje oznaku. Uređuj samo dok si parkiran.\n\n'
          'Izaberi vrstu oznake i prati uputstvo za smer ako se pojavi. '
          'Sačuvane oznake pronaći ćeš u spisku „Oznake“.\n\n'
          'Dodirni kompas da vratiš sever na vrh mape, a dugme ispod njega za svoju lokaciju. '
          'Klizačem menjaš zum.\n\n'
          'Dodirni znak u zaglavlju za detalje o procenjenom ograničenju brzine.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Zatvori'),
          ),
        ],
      ),
    );
  }

  SampleLocation? sampleLocation() {
    final point = here, fix = lastFix;
    if (point == null ||
        fix == null ||
        DateTime.now().difference(fix).inSeconds >= 10) {
      return null;
    }
    return {
      'latitude': point.latitude,
      'longitude': point.longitude,
      'fixUtc': fix.toUtc().toIso8601String(),
      'accuracyMeters': fixAccuracy,
      'headingDegrees': heading,
      'speedKmh': speed,
      'mappedLimitKmh': roadLimit?.kmh,
      'limitSource': roadLimit?.source,
    };
  }

  int? cameraLimit, lastDisplayedLimit;
  final liveKey = GlobalKey<LiveSignsState>();
  Future<void> showSettings() async {
    await liveKey.currentState?.stop();
    if (!mounted) return;
    var newSound = sound;
    var newMode = alertMode;
    final km = await showDialog<double>(
      context: context,
      builder: (_) => SchoolSettings(
        tracker.radiusKm,
        sound: sound,
        mode: alertMode,
        onModeSaved: (mode) => newMode = mode,
        onPreview: playApproach,
        location: sampleLocation,
        onSoundSaved: (value) => newSound = value,
      ),
    );
    if (km == null || !mounted) return;
    try {
      await prefs.setDouble(radiusKey, km);
      await prefs.setBool('overspeedSound', newSound);
      await prefs.setString('approachMode', newMode.name);
      if (mounted) {
        setState(() {
          tracker.radiusKm = km;
          sound = newSound;
          alertMode = newMode;
        });
      }
    } catch (_) {
      message('Podešavanje nije sačuvano.');
    }
  }

  Future<void> showMarks() async {
    final now = DateTime.now();
    final sorted = marks.reversed.toList()
      ..sort((a, b) => (b.due(now) ? 1 : 0) - (a.due(now) ? 1 : 0));
    final selected = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.traffic),
              title: const Text('Ciklusi semafora'),
              subtitle: Text(
                signalReady
                    ? 'Zapisi: ${signalHistory.events.length} · Pregled zaustavlja kameru'
                    : 'Istorija nije dostupna',
              ),
              enabled: signalReady,
              onTap: () => Navigator.pop(ctx, signalHistory),
            ),
            if (proposals.isNotEmpty)
              const ListTile(
                title: Text('Predlozi kamere · pregledaj dok si parkiran'),
              ),
            for (final p in proposals.reversed)
              ListTile(
                leading: Icon(
                  Icons.photo_camera,
                  color: p.agreement == null
                      ? Colors.deepPurple
                      : Colors.amber.shade800,
                ),
                title: Text(p.mark.label),
                subtitle: Text(
                  '${p.agreement == null ? "Predlog" : "Precizirana lokacija"} · Sesije: ${p.sessions} · ${p.mark.bearing!.round() % 360}° · ${p.point.latitude.toStringAsFixed(5)}, ${p.point.longitude.toStringAsFixed(5)}',
                ),
                enabled: pending == null,
                onTap: () => Navigator.pop(ctx, p),
              ),
            if (sorted.isEmpty && proposals.isEmpty)
              const ListTile(title: Text('Nema sačuvanih oznaka.')),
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
    if (!mounted) return;
    if (selected is SignProposal) await reviewProposal(selected);
    if (selected is RoadMark) await inspect(selected);
    if (selected is SignalHistory) {
      await liveKey.currentState?.stop();
      if (!mounted) return;
      final point = await Navigator.push<LatLng>(
        context,
        MaterialPageRoute(
          builder: (_) => SignalHistoryView(
            signalHistory,
            onDelete: (key) {
              signalHistory.remove(key);
              updateSignalPoints();
              if (mounted && inspectedSignal == key.site.point) {
                setState(() => inspectedSignal = null);
              }
              persistSignals();
            },
          ),
        ),
      );
      if (point != null && mounted) {
        setState(() {
          tracking.setEnabled(false);
          inspectedSignal = point;
        });
        map.move(point, 18);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final alerts = approach.alerts.where((a) => marks.contains(a.mark));
    final now = DateTime.now();
    final entry = tracker.active;
    final school =
        entry != null &&
            marks.contains(entry.mark) &&
            schoolPhase(now, entry.entered) != null
        ? entry
        : null;
    final signs = alerts.where((a) => a.mark.kind != Kind.hole);
    final displayedRoad = restrictions.effective(roadLimit);
    final maximum = effectiveSpeed(now);
    if (maximum != lastDisplayedLimit) {
      cameraLimit = null;
      lastDisplayedLimit = maximum;
    }
    final over = speed != null && maximum != null && speed! > maximum;
    return Scaffold(
      appBar: AppBar(
        title: const Text('e-Suvozač'),
        actions: [
          Badge(
            isLabelVisible:
                proposals.isNotEmpty || marks.any((m) => m.due(DateTime.now())),
            label: proposals.isEmpty ? null : Text('${proposals.length}'),
            child: TextButton.icon(
              onPressed: ready ? showMarks : null,
              icon: const Icon(Icons.list),
              label: Text('Oznake (${marks.length})'),
            ),
          ),
          IconButton(
            tooltip: 'Pomoć',
            onPressed: showHelp,
            icon: const Icon(Icons.help_outline),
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
                          style: TextStyle(
                            color: over ? Colors.amber : Colors.white,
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
                  if (cameraLimit != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'Kamera',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            '$cameraLimit',
                            style: TextStyle(
                              color: maximum != null && maximum != cameraLimit
                                  ? Colors.amber
                                  : Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (restrictions.ban != null)
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: RestrictionSign(Kind.noPassing),
                    ),
                  if (school != null || displayedRoad != null)
                    LimitDisplay(
                      settlementEntry: settlements?.inside,
                      road: displayedRoad,
                      schoolSpeed: school?.mark.schoolSpeed,
                      phase: school == null
                          ? null
                          : schoolPhase(now, school.entered),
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
            if (alerts.isNotEmpty) ...[
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .24,
                ),
                child: ListView(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  children: [
                    for (final a in alerts)
                      if (a.mark.kind == Kind.hole)
                        HoleAlert(
                          key: ObjectKey(a.mark),
                          mark: a.mark,
                          meters: a.meters,
                          onRemove: ready ? removeHole : null,
                        ),
                    if (signs.isNotEmpty)
                      ListTile(
                        leading: const Icon(Icons.radar),
                        title: Text(
                          signs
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
            ],
            Expanded(
              child: LiveSigns(
                key: liveKey,
                signalSite: () {
                  if (lastFix == null) return null;
                  final age = DateTime.now().difference(lastFix!);
                  return age.isNegative || age > const Duration(seconds: 3)
                      ? null
                      : signalSite;
                },
                onSignals: recordSignals,
                onProposals: observeSigns,
                onLimit: (value) {
                  if (mounted && cameraLimit != value) {
                    setState(() => cameraLimit = value);
                  }
                },
                onCameraOnly: (value) {
                  if (mounted && value != cameraOnly) {
                    setState(() => cameraOnly = value);
                  }
                },
                location: sampleLocation,
                map: FlutterMap(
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
                      final wasTracking = tracking.enabled;
                      tracking.handle(event);
                      if (tracking.enabled != wasTracking) setState(() {});
                      final shown = vehicle.value?.point;
                      if (shown != null &&
                          tracking.needsCenter(event.camera, shown)) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          final current = vehicle.value?.point;
                          if (mounted &&
                              current != null &&
                              tracking.needsCenter(map.camera, current)) {
                            tracking.followPosition(map, current);
                          }
                        });
                      }
                      viewTimer?.cancel();
                      viewTimer = Timer(
                        const Duration(milliseconds: 350),
                        saveView,
                      );
                    },
                    maxZoom: 19,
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
                        for (final point in signalPoints)
                          Marker(
                            point: point,
                            rotate: true,
                            width: 44,
                            height: 44,
                            child: Tooltip(
                              message: 'Semafori · opažanja i procena',
                              child: GestureDetector(
                                onTap: () => openSignal(point),
                                child: CircleAvatar(
                                  backgroundColor: point == inspectedSignal
                                      ? Colors.indigo
                                      : Colors.blueGrey,
                                  child: const Icon(
                                    Icons.traffic,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        for (final p in proposals)
                          Marker(
                            point: p.point,
                            rotate: true,
                            width: 36,
                            height: 36,
                            child: Tooltip(
                              message:
                                  '${p.agreement == null ? "Predlog" : "Precizirana lokacija"} · ${p.mark.label}',
                              child: GestureDetector(
                                onTap: !ready || pending != null
                                    ? null
                                    : () => reviewProposal(p),
                                child: CircleAvatar(
                                  backgroundColor: p.agreement == null
                                      ? Colors.deepPurple
                                      : Colors.amber,
                                  child: Icon(
                                    Icons.photo_camera,
                                    color: p.agreement == null
                                        ? Colors.white
                                        : Colors.black,
                                    size: 20,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (pending != null && !marks.contains(pending))
                          Marker(
                            point: pending!.point,
                            width: 62,
                            height: 60,
                            rotate: true,
                            child: pending!.kind.restriction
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
                        for (final m in marks)
                          Marker(
                            point: m.point,
                            width: m.kind == Kind.school || m.kind.restriction
                                ? 62
                                : 44,
                            height: m.kind == Kind.school || m.kind.restriction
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
                                  Kind.limit ||
                                  Kind.endLimit ||
                                  Kind.noPassing ||
                                  Kind.endPassing ||
                                  Kind.endAll => SpeedMarker(mark: m),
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
                    ValueListenableBuilder<VehiclePose?>(
                      valueListenable: vehicle,
                      builder: (_, pose, _) => IgnorePointer(
                        child: MarkerLayer(
                          markers: [
                            if (pose != null)
                              Marker(
                                point: pose.point,
                                width: 42,
                                height: 42,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color:
                                        pose.estimated && pose.bearing == null
                                        ? Colors.blueGrey
                                        : Colors.blue.shade700,
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 3,
                                    ),
                                    boxShadow: const [
                                      BoxShadow(
                                        blurRadius: 5,
                                        color: Colors.black38,
                                      ),
                                    ],
                                  ),
                                  child: Transform.rotate(
                                    angle: (pose.bearing ?? 0) * math.pi / 180,
                                    child: Icon(
                                      pose.bearing == null
                                          ? Icons.my_location
                                          : Icons.navigation,
                                      size: 26,
                                      color: Colors.white,
                                      semanticLabel: pose.estimated
                                          ? 'Procenjena lokacija'
                                          : 'GPS lokacija',
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const MapWheelZoom(),
                    const MapCompass(),
                    Align(
                      alignment: Alignment.topRight,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 68, right: 12),
                        child: MapFollowButton(
                          active: tracking.enabled && !needsPermission,
                          onPressed: toggleTracking,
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
                            Uri.parse(
                              'https://www.openstreetmap.org/copyright',
                            ),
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
            ),
            if (!cameraOnly && pending != null)
              ListTile(
                title: Text(
                  pending!.kind.restriction
                      ? 'Dodirni ulicu u smeru važenja znaka'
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
            else if (!cameraOnly && showHint)
              ListTile(
                title: const Text('Dug pritisak dodaje oznaku'),
                subtitle: const Text('Uređuj samo dok si parkiran.'),
                trailing: IconButton(
                  tooltip: 'Sakrij uputstvo',
                  onPressed: dismissHint,
                  icon: const Icon(Icons.close),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
