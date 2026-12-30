import 'sign_ocr.dart';
import 'vision.dart';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'sign_reader.dart';
import 'speed_marker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'sign_samples.dart';
import 'sample_gallery.dart';

Future<ui.Image> _example() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(const Color(0xffb9d5de), BlendMode.src);
  const center = Offset(240, 160);
  canvas.drawCircle(center, 110, Paint()..color = const Color(0xffce141e));
  canvas.drawCircle(center, 87, Paint()..color = Colors.white);
  final text = TextPainter(
    text: const TextSpan(
      text: '50',
      style: TextStyle(
        color: Colors.black,
        fontSize: 100,
        fontWeight: FontWeight.bold,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  text.paint(canvas, center - Offset(text.width / 2, text.height / 2));
  text.dispose();
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(480, 320);
  } finally {
    picture.dispose();
  }
}

class SignLab extends StatefulWidget {
  const SignLab({super.key, this.location});
  final SampleLocation? Function()? location;
  @override
  State<SignLab> createState() => _SignLabState();
}

class _SignLabState extends State<SignLab> {
  bool busy = false;
  ui.Image? image;
  String? message;
  final speeds = <int>[];
  static const key = 'collectSignSamples';
  bool collect = false;
  SharedPreferences? prefs;
  Detector model = Detector.basic;
  List<String> localIds = [];
  List<SignCandidate> found = [];
  double? progress;

  Future<void> selectLocal([String? existing]) async {
    if (busy || prefs == null) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final id = existing ?? await Detector.importLocal();
      if (id == null || !mounted) return;
      if (existing != null) await Detector.verifyLocal(id);
      if (!mounted) return;
      if (!await prefs!.setString(Detector.key, id)) {
        throw const FormatException();
      }
      localIds = {id, ...localIds}.toList();
      model = Detector.selected(prefs!);
      found = [];
      speeds.clear();
      image?.dispose();
      image = null;
      message =
          'Izabran je model ${id.substring(6, 18)} za kameru i fotografije.';
    } catch (_) {
      message =
          'Uvoz ili provera modela nije uspela. Proveri .esmodel paket i slobodan prostor. Prethodni izbor je zadržan.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> selectModel(Detector? choice) async {
    if (choice == null || busy || choice == model) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      var imported = false;
      if (!await choice.installed()) {
        if (!mounted) return;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('Preuzmi ${choice.title}?'),
            scrollable: true,
            content: Text(
              'Hugging Face · ${choice.repo}\n${(choice.bytes / 1000000).toStringAsFixed(1)} MB. Posle preuzimanja analiza radi lokalno.\n\n${choice == Detector.yolo23 ? "STOP, zabrane, semafori i odabrane brzine. Model kartica navodi CC BY 4.0, a ONNX metapodaci AGPL-3.0." : "Pronalazi znakove i semafore bez određivanja vrste znaka ili boje svetla. Apache-2.0."}',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Otkaži'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Uvezi ONNX'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Preuzmi'),
              ),
            ],
          ),
        );
        if (confirmed == null || !mounted) return;
        if (!confirmed) {
          imported = await choice.importFile();
          if (!imported) return;
        }
      }
      if (!imported) {
        await choice.install((p) {
          if (mounted && p - (progress ?? -1) >= .01) {
            setState(() => progress = p);
          }
        });
      }
      if (!mounted) return;
      await Detector.release();
      await prefs!.setString(Detector.key, choice.version);
      model = choice;
      found = [];
      speeds.clear();
      image?.dispose();
      image = null;
      message = '${choice.title} je izabran za fotografije i kameru uživo.';
    } catch (e) {
      message = e is FormatException
          ? 'Provera modela nije uspela. Prethodni izbor je zadržan.'
          : 'Preuzimanje nije uspelo. Proveri internet i slobodan prostor.';
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          progress = null;
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((value) async {
      final versions = await Detector.localVersions().catchError(
        (_) => <String>[],
      );
      if (mounted) {
        setState(() {
          prefs = value;
          model = Detector.selected(value);
          localIds = versions;
          if (model == Detector.custom && !localIds.contains(model.version)) {
            model = Detector.basic;
          }
          collect = value.getBool(key) ?? false;
        });
      }
    });
  }

  @override
  void dispose() {
    if (model != Detector.basic) Detector.release();
    image?.dispose();
    super.dispose();
  }

  Future<void> scan(ImageSource? source) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
      speeds.clear();
      found = [];
    });
    ui.Image? photo;
    final started = DateTime.now();
    final location = collect && source == ImageSource.camera
        ? widget.location?.call()
        : null;
    final candidates = <SignCandidate>[];
    try {
      if (source == null) {
        photo = await _example();
      } else {
        final file = await ImagePicker().pickImage(
          source: source,
          maxWidth: 1600,
          maxHeight: 1600,
          requestFullMetadata: false,
        );
        if (file == null || !mounted) return;
        final codec = await ui.instantiateImageCodec(await file.readAsBytes());
        try {
          photo = (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      }
      final timer = Stopwatch()..start();
      final data = await photo.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (model != Detector.basic) {
        candidates.addAll(
          await model.detect(
            Uint8List.sublistView(data!),
            photo.width,
            photo.height,
            live: false,
          ),
        );
        speeds.addAll(
          candidates.map((c) => c.attributes['kmh']).whereType<int>(),
        );
      } else {
        final rings = await compute(findRings, (
          pixels: data!.buffer.asUint8List(),
          width: photo.width,
          height: photo.height,
        ));
        if (!mounted) return;
        if (rings.isNotEmpty) {
          final reader = TextRecognizer();
          try {
            for (final ring in rings) {
              final candidate = await classifyRing(photo, ring, reader);
              candidates.add(candidate);
              final speed = candidate.attributes['kmh'] as int?;
              if (!mounted) return;
              if (speed != null) speeds.add(speed);
            }
          } finally {
            await reader.close();
          }
        }
      }
      if (!mounted) return;
      found = candidates;
      message = candidates.isEmpty
          ? 'Nema pouzdane detekcije. Probaj bliži snimak znaka spreda.'
          : '${model.title} · ${timer.elapsedMilliseconds} ms';
      if (collect && source != null) {
        timer.stop();
        try {
          final store = await SignSamples.open();
          await store.save(
            photo,
            candidates,
            source: source.name,
            location: location,
            started: started,
            model: model.version,
            elapsedMs: timer.elapsedMilliseconds,
          );
          message =
              '$message\nSačuvan kadar · kandidata: ${candidates.length} · ${location == null ? "bez GPS-a" : "sa GPS-om"}';
        } catch (e) {
          message =
              '$message\n${e.toString().contains("quota") ? "Zbirka je puna. Proveri limit u zbirci." : "Kadar nije sačuvan."}';
        }
      }
    } catch (e) {
      speeds.clear();
      message = 'Obrada nije uspela. Proveri sliku ili izaberi drugi detektor.';
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          image?.dispose();
          image = photo;
        });
      } else {
        photo?.dispose();
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Proba čitanja znakova')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Izabrani model koristi i kamera na mapi. Isprobaj ga na jednoj slici dok si parkiran. Rezultat ne menja ograničenje ni upozorenja na mapi.',
          ),
          const SizedBox(height: 16),
          DropdownButton<String>(
            value: model.version,
            isExpanded: true,
            items: [
              for (final d in Detector.values.where(
                (d) => d != Detector.custom,
              ))
                DropdownMenuItem(value: d.version, child: Text(d.title)),
              for (final id in localIds)
                DropdownMenuItem(
                  value: id,
                  child: Text('Moj model · ${id.substring(6, 18)}'),
                ),
            ],
            onChanged: busy || prefs == null
                ? null
                : (id) {
                    if (id == null) return;
                    if (localIds.contains(id)) {
                      selectLocal(id);
                    } else {
                      selectModel(
                        Detector.values.firstWhere(
                          (d) => d != Detector.custom && d.version == id,
                        ),
                      );
                    }
                  },
          ),
          Text(switch (model) {
            Detector.custom =>
              'Lokalni model. Izaberi drugu verziju iz liste za povratak.',
            Detector.basic => 'Crveni krugovi i brojevi od 10 do 130.',
            Detector.yolo23 =>
              'Probno prepoznavanje znakova i svetala. Jednosmerna ulica još nije podržana.',
            Detector.tiny =>
              'Pronalazi znakove i semafore bez čitanja sadržaja.',
          }),
          OutlinedButton.icon(
            onPressed: busy || prefs == null ? null : () => selectLocal(),
            icon: const Icon(Icons.file_open),
            label: const Text('Uvezi moj model (.esmodel)'),
          ),
          const Text(
            'Uvozi samo pakete iz svoje laboratorije. Ranije verzije ostaju dostupne u listi.',
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Čuvaj pojedinačne slike za učenje'),
            subtitle: const Text(
              'Važi samo za fotografisanje i galeriju ovde. Čuva slike i bez detekcija, isečke i dostupan GPS pri fotografisanju. Kamera na mapi ima svoj režim čuvanja.',
            ),
            value: collect,
            onChanged: busy || prefs == null
                ? null
                : (v) async {
                    if (await prefs!.setBool(key, v) && mounted) {
                      setState(() => collect = v);
                    }
                  },
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: busy
                  ? null
                  : () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const SampleGallery(),
                      ),
                    ),
              icon: const Icon(Icons.collections_outlined),
              label: const Text('Zbirka i izvoz'),
            ),
          ),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: busy ? null : () => scan(ImageSource.camera),
                icon: const Icon(Icons.camera_alt_outlined),
                label: const Text('Fotografiši'),
              ),
              OutlinedButton.icon(
                onPressed: busy ? null : () => scan(ImageSource.gallery),
                icon: const Icon(Icons.photo_outlined),
                label: const Text('Galerija'),
              ),
              TextButton(
                onPressed: busy ? null : () => scan(null),
                child: const Text('Isprobaj na primeru'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (busy) LinearProgressIndicator(value: progress),
          if (progress != null)
            Text('Preuzimanje · ${(progress! * 100).round()}%'),
          if (!busy && image != null)
            SizedBox(
              height: 220,
              child: FittedBox(
                fit: BoxFit.contain,
                child: SizedBox(
                  width: image!.width.toDouble(),
                  height: image!.height.toDouble(),
                  child: Stack(
                    children: [
                      RawImage(image: image),
                      for (final (i, c) in found.indexed)
                        Positioned.fromRect(
                          rect: c.box,
                          child: Container(
                            alignment: Alignment.topLeft,
                            decoration: BoxDecoration(
                              border: Border.all(
                                width: image!.width / 220,
                                color: Colors.amber,
                              ),
                            ),
                            child: FittedBox(
                              child: Text(
                                ' ${i + 1} ',
                                style: TextStyle(
                                  color: Colors.black,
                                  backgroundColor: Colors.amber,
                                  fontSize: image!.width / 20,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          if (!busy)
            for (final (i, c) in found.indexed)
              Text('${i + 1}. ${description(c)}'),
          if (!busy && message != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(message!),
            ),
          if (!busy)
            Wrap(
              spacing: 12,
              children: [
                for (final speed in speeds) SpeedSign('$speed', size: 68),
              ],
            ),
          const Divider(height: 36),
          const Text(
            'Slika ostaje na telefonu. Procenat je ocena modela. Proveri svako očitavanje.',
          ),
        ],
      ),
    ),
  );
}
