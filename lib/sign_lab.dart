import 'sign_ocr.dart';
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

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((value) {
      if (mounted) {
        setState(() {
          prefs = value;
          collect = value.getBool(key) ?? false;
        });
      }
    });
  }

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  Future<void> scan(ImageSource? source) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
      speeds.clear();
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
      if (!mounted) return;
      message = speeds.isEmpty
          ? 'Nema pouzdanog očitavanja. Probaj bliži snimak znaka spreda.'
          : 'Moguća ograničenja · ${timer.elapsedMilliseconds} ms';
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
            model: 'red-ring-v1+mlkit-latin-16.0.1',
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
      message = 'Obrada nije uspela. Proveri kameru ili izaberi drugu sliku.';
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
            'Koristi dok si parkiran. Rezultat je probni i ne menja ograničenje ni upozorenja na mapi.',
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Čuvaj za učenje'),
            subtitle: const Text(
              'Čuva cele fotografije, čak i bez detekcija, i isečke. Za kameru čuva i dostupnu GPS lokaciju pre snimanja. Primer se ne čuva.',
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
          if (busy) const LinearProgressIndicator(),
          if (!busy && image != null)
            RawImage(image: image, height: 220, fit: BoxFit.contain),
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
            'Tražim crveni krug i broj od 10 do 130 u koracima od 10. Fotografija se obrađuje na telefonu.',
          ),
        ],
      ),
    ),
  );
}
