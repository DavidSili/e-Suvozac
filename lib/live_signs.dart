import 'dart:async';
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:material_ui/material_ui.dart';
import 'live_frame.dart';
import 'sign_ocr.dart';
import 'vision.dart';
import 'sign_samples.dart';
import 'collection_stats.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'camera_menu.dart';
import 'sign_lab.dart';

class LiveSigns extends StatefulWidget {
  const LiveSigns({super.key, required this.location});
  final SampleLocation? Function() location;
  @override
  LiveSignsState createState() => LiveSignsState();
}

class LiveSignsState extends State<LiveSigns> with WidgetsBindingObserver {
  CameraController? camera;
  bool starting = false, preview = true, collecting = false;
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
  Duration get timeLimit =>
      routeId == null ? const Duration(minutes: 1) : RouteSampler.limit;
  int lastSample = -1000;
  ui.Image? image;
  List<SignCandidate> candidates = [];
  TripReport? report;
  bool saveFailed = false;
  int generation = 0;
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
    generation++;
    final active = camera;
    camera = null;
    clock.stop();
    collectionClock.stop();
    image?.dispose();
    image = null;
    candidates = [];
    if (!disposing && mounted && active != null) setState(() {});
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
      await prefs.setString(TripReport.key, summary);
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
    final choice = await showDialog<Object>(
      context: context,
      builder: (ctx) => CameraMenu(
        model: title,
        usage: usage,
        previous: settings.getString(TripReport.key),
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
    final save = mode != CameraMode.preview;
    routeId = mode == CameraMode.route
        ? DateTime.now().toUtc().toIso8601String()
        : null;
    periodic = mode == CameraMode.diagnostic || mode == CameraMode.route;
    routeSampler = RouteSampler();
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
        notify('Zadnja kamera nije dostupna.');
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
      if (!await model.installed()) {
        notify('Izaberi dostupan detektor u Podešavanjima.');
        return;
      }
      storedBytes = 0;
      skipped = 0;
      if (save) {
        store = await SignSamples.open();
        if (!periodic && (prefs.getBool(filterKey) ?? true)) {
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
      saveFailed = false;
      camera = controller;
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
      if (!mounted || generation != session) return;
      report?.record(results);
      elapsed = timer.elapsedMilliseconds;
      final reason = collecting && routeId != null
          ? routeSampler.observe(results.map(asRing).toList(), now)
          : null;
      if (collecting &&
          (routeId != null
              ? reason != null
              : periodic
              ? sample
              : passes.observe(results.map(asRing).toList(), now))) {
        lastSample = now;
        try {
          final light = lighting(frame.pixels);
          final speeds = results
              .map((s) => s.attributes['kmh'] as int?)
              .toList();
          if (seen?.match(location, speeds, light) == true) {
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
    return Align(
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
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              on ? Icons.stop_circle : Icons.videocam_outlined,
                              color: on
                                  ? Colors.redAccent
                                  : Colors.teal.shade800,
                            ),
                    ),
                    if (on) ...[
                      Text(
                        collecting
                            ? '${routeId != null
                                  ? "Ruta"
                                  : periodic
                                  ? "Test"
                                  : "Čuvam"} · $saved'
                            : 'Uživo',
                        style: const TextStyle(color: Colors.white),
                      ),
                      IconButton(
                        tooltip: preview ? 'Sakrij kadar' : 'Prikaži kadar',
                        onPressed: () => setState(() => preview = !preview),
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
                  SizedBox(
                    width: 145,
                    height: 130,
                    child: FittedBox(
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
                                      color: Colors.amber,
                                      width: 7,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (on)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 3, 8, 9),
                    child: SizedBox(
                      width: 138,
                      child: Text(
                        '${model.title} · ${fps.toStringAsFixed(1)} FPS\n$elapsed ms · detekcije: ${candidates.length}${candidates.isEmpty ? "" : "\n${candidates.take(2).map(description).join("\n")}"}',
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
    );
  }
}
