import 'package:material_ui/material_ui.dart';
import 'school.dart';
import 'drive_alerts.dart';
import 'sign_lab.dart';
import 'sign_samples.dart';

class SchoolSettings extends StatefulWidget {
  const SchoolSettings(
    this.radiusKm, {
    super.key,
    this.sound = true,
    this.mode = AlertMode.off,
    this.onModeSaved,
    this.onPreview,
    this.onSoundSaved,
    this.location,
  });
  final double radiusKm;
  final bool sound;
  final AlertMode mode;
  final ValueChanged<AlertMode>? onModeSaved;
  final Future<bool> Function(AlertMode, String)? onPreview;
  final ValueChanged<bool>? onSoundSaved;
  final SampleLocation? Function()? location;
  @override
  State<SchoolSettings> createState() => _SchoolSettingsState();
}

class _SchoolSettingsState extends State<SchoolSettings> {
  late final input = TextEditingController(
    text: widget.radiusKm.toString().replaceFirst('.', ','),
  );
  String? error;
  late bool sound = widget.sound;
  late AlertMode mode = widget.mode;
  String? previewError;

  void submit() {
    final km = double.tryParse(input.text.trim().replaceFirst(',', '.'));
    if (km == null || !km.isFinite || km <= 0) {
      setState(() => error = 'Unesi broj veći od nule.');
      return;
    }
    widget.onSoundSaved?.call(sound);
    widget.onModeSaved?.call(mode);
    Navigator.pop(context, km);
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Podešavanja'),
    scrollable: true,
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.camera_alt_outlined),
          title: const Text('Proba čitanja znakova'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => SignLab(location: widget.location),
            ),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Zvuk pri prekoračenju brzine'),
          value: sound,
          onChanged: (value) => setState(() => sound = value),
        ),
        DropdownButtonFormField<AlertMode>(
          initialValue: mode,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Prilazak znakovima i rupama',
          ),
          items: [
            for (final m in AlertMode.values)
              DropdownMenuItem(value: m, child: Text(m.label)),
          ],
          onChanged: (m) => setState(() {
            mode = m!;
            previewError = null;
          }),
        ),
        if (mode != AlertMode.off && widget.onPreview != null)
          TextButton.icon(
            icon: const Icon(Icons.volume_up),
            label: const Text('Isprobaj upozorenje'),
            onPressed: () async {
              final selected = mode;
              final ok = await widget.onPreview!(
                selected,
                'Ispred je zona škole.',
              );
              if (mounted && selected == mode) {
                setState(
                  () => previewError = ok
                      ? null
                      : selected == AlertMode.voice
                      ? 'Proveri da li je instaliran srpski glas za rad van mreže. Ako nije dostupan, koristi se ton.'
                      : 'Zvuk nije dostupan.',
                );
              }
            },
          ),
        if (previewError != null) Text(previewError!),
        const SizedBox(height: 12),
        Text('Zona škole', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        const Text(
          'Ako izostane znak kraja, aplikacija prestaje da prikazuje zonu na ovoj udaljenosti vazdušnom linijom od prvog ulaznog znaka.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: input,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Udaljenost od ulaza',
            suffixText: 'km',
            border: const OutlineInputBorder(),
            errorText: error,
          ),
          onSubmitted: (_) => submit(),
        ),
        TextButton(
          onPressed: () => setState(() {
            input.text = SchoolTracker.defaultRadiusKm.toStringAsFixed(0);
            error = null;
          }),
          child: const Text('Vrati na 2 km'),
        ),
        const Divider(),
        Text(
          'Procena brzine · Srbija',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const Text(
          'Za putnički automobil bez posebnih ograničenja. Podaci mogu biti zastareli. Izgrađenost područja samo približno ukazuje na naselje. Prati znakove.',
        ),
        const SizedBox(height: 6),
        const Text(
          '© OpenStreetMap contributors · ODbL\nGeofabrik · 26.12.2026.',
          style: TextStyle(fontSize: 12),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Otkaži'),
      ),
      FilledButton(onPressed: submit, child: const Text('Sačuvaj')),
    ],
  );
}
