import 'dart:async';
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:material_ui/material_ui.dart';
import 'live_frame.dart';
import 'scene_filter.dart';
import 'detection_tracker.dart';
import 'sign_ocr.dart';
import 'vision.dart';
import 'sign_samples.dart';
import 'sign_proposal.dart';
import 'sign_position.dart';
import 'signal_focus.dart';
import 'signal_capture.dart';
import 'signal_cycles.dart';
import 'collection_stats.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'camera_menu.dart';
import 'sign_lab.dart';

class LiveSigns extends StatefulWidget {
  const LiveSigns({
    super.key,
    required this.location,
    required this.onLimit,
    required this.onProposals,
    required this.signalSite,
    required this.onSignals,
    required this.map,
    required this.onCameraOnly,
  });
  final ValueChanged<bool> onCameraOnly;
  final Widget map;
  final ValueChanged<int?> onLimit;
  final ValueChanged<List<SignProposal>> onProposals;
  final SignalSite? Function() signalSite;
  final void Function(
    String,
    SignalSite?,
    DateTime,
    Map<SignalDirection, String>,
  )
  onSignals;
  final SampleLocation? Function() location;
  @override
  LiveSignsState createState() => LiveSignsState();
}

class LiveSignsState extends State<LiveSigns> with WidgetsBindingObserver {
  CameraController? camera;
  bool starting = false, preview = true, collecting = false;
  CameraLayout layout = CameraLayout.map;
  late SharedPreferences preferences;
  void changeLayout(CameraLayout next) {
    if (!mounted || camera == null) return;
    setState(() {
      layout = next;
      preview = true;
    });
    widget.onCameraOnly(next == CameraLayout.camera);
    unawaited(next.save(preferences));
  }

  Future<void>? processing, closing;
  final clock = Stopwatch();
  int last = -250, frames = 0, saved = 0, elapsed = 0;
  LivePasses passes = LivePasses();
  Detector model = Detector.basic;
  SignSamples? store;
  SeenSigns? seen;
  int storedBytes = 0, skipped = 0;
  final collectionClock = Stopwatch();
  Timer? diagnosticEnd;
  String? routeId;
  bool periodic = false;
  RouteSampler routeSampler = RouteSampler();
  SceneFilter scenes = SceneFilter();
  Duration get timeLimit =>
      routeId == null ? const Duration(minutes: 1) : RouteSampler.limit;
  int lastSample = -1000;
  ui.Image? image;
  List<SignCandidate> candidates = [];
  DetectionTracker tracker = DetectionTracker();
  List<ConfirmedSign> confirmed = [];
  SignalDirection direction = SignalDirection.all;
  SignalFocus focus = SignalFocus.empty;
  Timer? expiry;
  TripReport? report;
  bool saveFailed = false;
  int generation = 0;
  String? mappingSession;
  SignalCapture? signalCapture;
  final firstSight = Expando<SignProposal>();
  bool foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        (state == AppLifecycleState.inactive && camera != null)) {
      unawaited(stop());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(stop(disposing: true));
    super.dispose();
  }

  void notify(String msg) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> stop({bool disposing = false, bool manual = false}) async {
    diagnosticEnd?.cancel();
    if (!disposing) widget.onLimit(null);
    generation++;
    final active = camera;
    camera = null;
    clock.stop();
    collectionClock.stop();
    image?.dispose();
    image = null;
    candidates = [];
    expiry?.cancel();
    confirmed = [];
    focus = SignalFocus.empty;
    tracker = DetectionTracker();
    if (!disposing && mounted && active != null) {
      widget.onCameraOnly(false);
      setState(() {});
    }
    if (active == null) {
      await closing;
      return;
    }
    final finished = report;
    report = null;
    closing = release(active);
    await closing;
    closing = null;
    if (!disposing && mounted) setState(() {});
    if (finished == null || finished.mode == CameraMode.preview) return;
    final summary = finished.summary(
      clock.elapsed,
      saved,
      storedBytes,
      skipped,
      saveFailed,
    );
    try {
      final prefs = await SharedPreferences.getInstance();
      await TripReport.store(prefs, summary);
    } catch (e) {
      debugPrint('Izveštaj: $e');
    }
    if (disposing ||
        !mounted ||
        !foreground ||
        camera != null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (manual) {
      await showTripReport(context, summary);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Kamera zaustavljena'),
          action: SnackBarAction(
            label: 'Izveštaj',
            onPressed: () {
              if (mounted) showTripReport(context, summary);
            },
          ),
        ),
      );
    }
  }

  Future<void> release(CameraController active) async {
    try {
      if (active.value.isStreamingImages) await active.stopImageStream();
    } catch (e) {
      debugPrint('Camera stream: $e');
    }
    try {
      await active.dispose();
    } catch (e) {
      debugPrint('Camera dispose: $e');
    }
    await processing;
    final capture = signalCapture;
    if (capture != null) {
      await capture.close();
      saved = capture.saved;
      storedBytes = capture.bytes;
      skipped = capture.dropped;
      saveFailed = capture.failed;
      signalCapture = null;
    }
    if (model != Detector.basic) await Detector.release();
    if (store != null && collectionClock.elapsedMilliseconds > 0) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await CollectionStats.read(
          prefs,
        ).add(prefs, storedBytes, collectionClock.elapsedMilliseconds, skipped);
      } catch (e) {
        debugPrint('Statistika sesije nije sačuvana: $e');
      }
    }
    collectionClock.reset();
    store = null;
    seen = null;
  }

  Future<void> start() async {
    final settings = await SharedPreferences.getInstance();
    if (!mounted || !foreground) return;
    final title = cameraModelName(settings);
    final usage = cameraUsage();
    var selectedDirection = SignalDirection.all;
    final choice = await showDialog<Object>(
      context: context,
      builder: (ctx) => CameraMenu(
        initialLayout: CameraLayout.read(settings),
        onDirectionChanged: (d) => selectedDirection = d,
        onLayoutChanged: (value) => unawaited(value.save(settings)),
        model: title,
        usage: usage,
        reports: TripReport.history(settings),
        change: () => Navigator.pop(ctx, true),
      ),
    );
    if (!mounted) return;
    if (choice == true) {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => SignLab(location: widget.location),
        ),
      );
      if (mounted && foreground) await start();
      return;
    }
    final mode = choice as CameraMode?;
    if (!mounted ||
        mode == null ||
        !foreground ||
        starting ||
        closing != null) {
      return;
    }
    final session = ++generation;
    direction = selectedDirection;
    mappingSession =
        mode == CameraMode.route ||
            mode == CameraMode.collect ||
            mode == CameraMode.signals
        ? DateTime.now().toUtc().toIso8601String()
        : null;
    preferences = settings;
    layout = CameraLayout.read(settings);
    if (layout != CameraLayout.map) preview = true;
    final save = mode != CameraMode.preview;
    routeId = mode == CameraMode.route
        ? DateTime.now().toUtc().toIso8601String()
        : null;
    periodic = mode == CameraMode.diagnostic || mode == CameraMode.route;
    routeSampler = RouteSampler();
    scenes = SceneFilter();
    lastSample = -1000;
    setState(() => starting = true);
    CameraController? pending;
    try {
      final devices = await availableCameras();
      if (!mounted || generation != session) return;
      final back = devices.where(
        (d) => d.lensDirection == CameraLensDirection.back,
      );
      if (back.isEmpty) {
        notify('Kamera na poleđini telefona nije dostupna.');
        return;
      }
      final controller = CameraController(
        back.first,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      pending = controller;
      await controller.initialize();
      if (!mounted || generation != session || !foreground) return;
      collecting = save;
      final prefs = settings;
      model = Detector.selected(prefs);
      if (mode == CameraMode.signals && model == Detector.basic) {
        notify('Za učenje semafora izaberi YOLO model umesto krugova i OCR-a.');
        return;
      }
      if (!await model.installed()) {
        notify('Izaberi dostupan detektor u Podešavanjima.');
        return;
      }
      storedBytes = 0;
      skipped = 0;
      if (save) {
        store = await SignSamples.open();
        if (mode != CameraMode.signals &&
            !periodic &&
            (prefs.getBool(filterKey) ?? true)) {
          seen = await SeenSigns.load(store!, model: model.version);
        }
        if (!mounted || generation != session || !foreground) return;
      }
      last = -250;
      frames = 0;
      saved = 0;
      elapsed = 0;
      passes = LivePasses();
      clock
        ..reset()
        ..start();
      await controller.startImageStream((frame) {
        final now = clock.elapsedMilliseconds;
        if (camera != controller ||
            processing != null ||
            now - last < 250 ||
            !foreground) {
          return;
        }
        last = now;
        processing = process(
          controller,
          frame,
          session,
          now,
        ).whenComplete(() => processing = null);
      });
      if (!mounted || generation != session || !foreground) return;
      report = TripReport(detectorTitle(model), mode);
      if (mode == CameraMode.signals) {
        signalCapture = SignalCapture(store!, mappingSession!, model.version, () {
          if (mounted && generation == session) {
            collecting = false;
            notify(
              'Čuvanje semafora je prekinuto. Proveri zbirku i slobodan prostor.',
            );
          }
        });
      }
      saveFailed = false;
      camera = controller;
      widget.onCameraOnly(layout == CameraLayout.camera);
      if (periodic) {
        diagnosticEnd = Timer(timeLimit, () {
          if (mounted && generation == session) unawaited(stop());
        });
      } else if (save) {
        collectionClock.start();
      }
      pending = null;
      controller.addListener(() {
        if (camera == controller && controller.value.hasError) {
          notify('Prekinuta je veza sa kamerom.');
          unawaited(stop());
        }
      });
    } catch (e) {
      if (mounted && generation == session) {
        notify(
          e is CameraException && e.code.contains('Access')
              ? 'Dozvoli pristup kameri u Android podešavanjima aplikacije.'
              : 'Kamera nije dostupna. Zatvori druge aplikacije koje je koriste.',
        );
      }
    } finally {
      if (pending != null) await release(pending);
      if (mounted) setState(() => starting = false);
    }
  }

  Future<void> process(
    CameraController controller,
    CameraImage input,
    int session,
    int now,
  ) async {
    final started = DateTime.now();
    final location = collecting ? widget.location() : null;
    final site = location == null ? null : widget.signalSite();
    final timer = Stopwatch()..start();
    ui.Image? photo;
    try {
      final orientation = switch (controller.value.deviceOrientation) {
        DeviceOrientation.portraitUp => 0,
        DeviceOrientation.landscapeLeft => 90,
        DeviceOrientation.portraitDown => 180,
        DeviceOrientation.landscapeRight => 270,
      };
      final frame = await compute(
        model == Detector.basic ? convertFrame : convertPixels,
        (
          w: input.width,
          h: input.height,
          rotation:
              (controller.description.sensorOrientation - orientation) % 360,
          planes: [
            for (final p in input.planes)
              (bytes: p.bytes, row: p.bytesPerRow, step: p.bytesPerPixel ?? 1),
          ],
        ),
      );
      if (!mounted || generation != session) return;
      final results = <SignCandidate>[];
      if (model != Detector.basic) {
        results.addAll(
          await model.detect(
            frame.pixels,
            frame.width,
            frame.height,
            live: true,
          ),
        );
        if (!mounted || generation != session) return;
      }
      final sample =
          periodic &&
          collecting &&
          (routeId != null
              ? routeSampler.due(now)
              : now < timeLimit.inMilliseconds && now - lastSample >= 1000);
      if (preview || frame.rings.isNotEmpty || results.isNotEmpty || sample) {
        final completer = Completer<ui.Image>();
        ui.decodeImageFromPixels(
          frame.pixels,
          frame.width,
          frame.height,
          ui.PixelFormat.rgba8888,
          completer.complete,
        );
        photo = await completer.future;
      }
      if (frame.rings.isNotEmpty) {
        final reader = TextRecognizer();
        try {
          for (final ring in frame.rings) {
            if (!mounted || generation != session) return;
            results.add(await classifyRing(photo!, ring, reader));
          }
        } finally {
          await reader.close();
        }
      }
      if (!mounted || generation != session) return;
      final stable = tracker.update(
        results,
        now,
        view: (frame.width, frame.height, orientation),
      );
      final reading = cameraSpeedReading(results, stable);
      final trip = mappingSession;
      final lights = SignalFocus.select(
        results,
        stable.map((s) => s.sign),
        frame.width,
        frame.height,
        SignalDirection.all,
      );
      if (trip != null && collecting) {
        widget.onSignals(trip, site, started, lights.phases);
      }
      if (signalCapture == null &&
          trip != null &&
          location != null &&
          stable.isNotEmpty) {
        final proposals = <SignProposal>[];
        for (final hit in stable) {
          if (hit.sign.code == 'RS:II-30' && reading.clear) continue;
          final proposal = SignProposal.observe(
            hit.sign,
            location,
            started,
            trip,
          );
          if (proposal == null) continue;
          final sample = SignFrame.capture(
            hit.sign,
            location,
            started,
            frame.width,
          );
          final start = firstSight[hit.sequence];
          if (start == null) {
            final initial = proposal.sampled(sample);
            firstSight[hit.sequence] = initial;
            proposals.add(initial);
          } else {
            final updated = start.sampled(start.passes.single.first, sample);
            if (updated.passes.single.estimate != null) proposals.add(updated);
          }
        }
        if (proposals.isNotEmpty) widget.onProposals(proposals);
      }
      if (reading.clear || reading.speed != null) widget.onLimit(reading.speed);
      report?.record(
        stable
            .where(
              (s) =>
                  s.fresh && (signalCapture == null || isSignal(s.sign.code)),
            )
            .map((s) => s.sign),
        elapsedMs: now,
        hasCandidates: signalCapture == null
            ? results.isNotEmpty
            : results.any((s) => isSignal(s.code)),
        hasConfirmation: signalCapture == null
            ? stable.isNotEmpty
            : stable.any((s) => isSignal(s.sign.code)),
      );
      elapsed = timer.elapsedMilliseconds;
      final capture = signalCapture;
      if (capture != null) {
        capture.add(
          now,
          photo,
          results,
          lights,
          started,
          location,
          elapsed,
          results.any((s) => isSignal(s.code)) ? lighting(frame.pixels) : '',
        );
        saved = capture.saved;
      }
      final diagnostic = periodic && routeId == null;
      final newSign =
          collecting &&
          capture == null &&
          !diagnostic &&
          stable.any((s) => s.fresh) &&
          scenes.hasNewSign(stable.map((s) => s.sign));
      final reason = collecting && routeId != null
          ? routeSampler.observe(
              results.map(asRing).toList(),
              now,
              newSign: newSign,
            )
          : null;
      if (collecting &&
          capture == null &&
          (routeId != null
              ? reason != null
              : periodic
              ? sample
              : passes.observe(results.map(asRing).toList(), now) || newSign)) {
        lastSample = now;
        try {
          final light = lighting(frame.pixels);
          final speeds = results
              .map((s) => s.attributes['kmh'] as int?)
              .toList();
          if (seen?.match(location, speeds, light) == true ||
              (!diagnostic &&
                  !scenes.accept(
                    frame,
                    orientation,
                    results,
                    speed: location?['speedKmh'] as num?,
                    newSign: newSign,
                  ))) {
            skipped++;
          } else {
            if (!mounted || generation != session) return;
            await store!.save(
              photo!,
              results,
              source: routeId != null
                  ? 'route'
                  : periodic
                  ? 'diagnostic'
                  : 'live',
              routeId: routeId,
              captureReason: reason?.name,
              started: started,
              location: location,
              model: model.version,
              lighting: light,
              elapsedMs: elapsed,
            );
            saved++;
            storedBytes += store!.lastBytes;
            seen?.match(location, speeds, light, record: true);
          }
        } catch (e) {
          saveFailed = true;
          collecting = false;
          collectionClock.stop();
          if (mounted && generation == session) {
            notify(
              'Čuvanje je zaustavljeno. Proveri zbirku i slobodan prostor.',
            );
          }
        }
      }
      if (!mounted || generation != session) return;
      setState(() {
        frames++;
        candidates = results;
        confirmed = stable;
        focus = direction == SignalDirection.all
            ? lights
            : SignalFocus.select(
                results,
                stable.map((s) => s.sign),
                frame.width,
                frame.height,
                direction,
              );
        expiry?.cancel();
        if (results.isNotEmpty) {
          expiry = Timer(const Duration(milliseconds: 1200), () {
            if (mounted && generation == session) {
              setState(() {
                confirmed = [];
                focus = SignalFocus.empty;
                candidates = [];
              });
            }
          });
        }
        image?.dispose();
        image = preview ? photo : null;
        if (preview) photo = null;
      });
    } catch (e) {
      if (mounted && generation == session) {
        notify('Obrada kadra nije uspela. Kamera je zaustavljena.');
        unawaited(stop());
      }
    } finally {
      photo?.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = camera != null;
    final fps = frames * 1000 / (clock.elapsedMilliseconds + 1);
    final img = image;
    final frame = img == null
        ? const Center(child: CircularProgressIndicator())
        : FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: img.width.toDouble(),
              height: img.height.toDouble(),
              child: Stack(
                children: [
                  RawImage(image: img),
                  for (final c in candidates)
                    Positioned.fromRect(
                      rect: c.box,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: focus.highlight.contains(c)
                                ? Colors.lightBlueAccent
                                : isSignal(c.code)
                                ? Colors.white54
                                : confirmed.any((s) => s.sign == c)
                                ? Colors.tealAccent
                                : Colors.amber,
                            width: 7,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
    final filterLabel = direction == SignalDirection.all
        ? ''
        : ' · Semafori: ${direction.title}';
    final details =
        '${fps.toStringAsFixed(1)} FPS · $elapsed ms · potvrđeno: ${confirmed.length}$filterLabel';
    final labels = confirmed
        .where((s) => !isSignal(s.sign.code))
        .take(2)
        .map((s) => '${description(s.sign)}${s.approaching ? " · bliže" : ""}');
    final activeLayout = on ? layout : CameraLayout.map;
    final picker = LayoutPicker(
      current: layout,
      compact: true,
      onSelected: changeLayout,
    );
    return DriveLayout(
      map: widget.map,
      layout: activeLayout,
      panel: activeLayout != CameraLayout.map
          ? Material(
              color: const Color(0xff102939),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  frame,
                  Align(
                    alignment: Alignment.topRight,
                    child: Material(
                      color: Colors.black54,
                      shape: const CircleBorder(),
                      child: picker,
                    ),
                  ),
                  Align(
                    alignment: Alignment.topLeft,
                    child: Material(
                      color: Colors.black54,
                      shape: const CircleBorder(),
                      child: IconButton(
                        tooltip: 'Zaustavi kameru',
                        onPressed: () => stop(manual: true),
                        icon: const Icon(
                          Icons.stop_circle,
                          color: Colors.redAccent,
                        ),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: ColoredBox(
                      color: Colors.black87,
                      child: SizedBox(
                        width: double.infinity,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          child: Text(
                            [
                              if (focus.labels.isNotEmpty)
                                focus.labels.join('  •  '),
                              collecting
                                  ? 'Sačuvano: $saved · $details'
                                  : details,
                              ...labels,
                            ].join('\n'),
                            maxLines: focus.labels.isEmpty ? 3 : 5,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            )
          : Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Material(
                  elevation: 3,
                  color: on ? const Color(0xff102939) : Colors.white,
                  borderRadius: BorderRadius.circular(on ? 14 : 28),
                  clipBehavior: Clip.antiAlias,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: on ? 'Zaustavi kameru' : 'Kamera uživo',
                              onPressed: starting || closing != null
                                  ? null
                                  : on
                                  ? () => stop(manual: true)
                                  : start,
                              icon: starting
                                  ? const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Icon(
                                      on
                                          ? Icons.stop_circle
                                          : Icons.videocam_outlined,
                                      color: on
                                          ? Colors.redAccent
                                          : Colors.teal.shade800,
                                    ),
                            ),
                            if (on) ...[
                              picker,
                              Text(
                                collecting
                                    ? '${signalCapture != null
                                          ? "Semafori"
                                          : routeId != null
                                          ? "Ruta"
                                          : periodic
                                          ? "Test"
                                          : "Čuvam"} · $saved'
                                    : 'Uživo',
                                style: const TextStyle(color: Colors.white),
                              ),
                              IconButton(
                                tooltip: preview
                                    ? 'Sakrij kadar'
                                    : 'Prikaži kadar',
                                onPressed: () =>
                                    setState(() => preview = !preview),
                                icon: Icon(
                                  preview
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (on && preview && img != null)
                          SizedBox(width: 145, height: 130, child: frame),
                        if (on)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 3, 8, 9),
                            child: SizedBox(
                              width: 138,
                              child: Text(
                                [
                                  '${model.title} · $details',
                                  ...focus.labels,
                                  ...labels,
                                ].join('\n'),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

// Keep the same map element and controller when the camera starts or stops.
class DriveLayout extends StatelessWidget {
  const DriveLayout({
    super.key,
    required this.map,
    required this.panel,
    required this.layout,
  });
  final Widget map, panel;
  final CameraLayout layout;
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      FractionallySizedBox(
        alignment: Alignment.bottomCenter,
        heightFactor: layout == CameraLayout.split ? 0.5 : 1,
        child: Offstage(offstage: layout == CameraLayout.camera, child: map),
      ),
      FractionallySizedBox(
        alignment: Alignment.topCenter,
        heightFactor: layout == CameraLayout.split ? 0.5 : 1,
        child: panel,
      ),
    ],
  );
}
