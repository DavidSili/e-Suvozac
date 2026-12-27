import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';
import 'road_mark.dart';

class MarkForm extends StatefulWidget {
  const MarkForm(this.point, {super.key});
  final LatLng point;
  @override
  State<MarkForm> createState() => _MarkFormState();
}

class _MarkFormState extends State<MarkForm> {
  Kind kind = Kind.limit;
  bool? inTown;
  SchoolSign sign = SchoolSign.entry;
  final input = TextEditingController();
  final form = GlobalKey<FormState>();
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    title: const Text('Nova oznaka'),
    scrollable: true,
    content: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<Kind>(
            isExpanded: true,
            initialValue: kind,
            items: [
              for (final k in Kind.values)
                DropdownMenuItem(
                  value: k,
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(k.title)),
                ),
            ],
            onChanged: (k) => setState(() {
              kind = k!;
              input.clear();
            }),
          ),
          if (kind == Kind.school) ...[
            SegmentedButton<SchoolSign>(
              segments: const [
                ButtonSegment(value: SchoolSign.entry, label: Text('Početak')),
                ButtonSegment(value: SchoolSign.exit, label: Text('Kraj')),
              ],
              selected: {sign},
              onSelectionChanged: (s) => setState(() => sign = s.first),
            ),
            if (sign == SchoolSign.entry) ...[
              DropdownButtonFormField<bool>(
                initialValue: inTown,
                decoration: const InputDecoration(labelText: 'Položaj zone'),
                items: const [
                  DropdownMenuItem(value: true, child: Text('U naselju')),
                  DropdownMenuItem(value: false, child: Text('Van naselja')),
                ],
                onChanged: (v) => setState(() => inTown = v),
                validator: (v) => v == null ? 'Izaberi položaj zone' : null,
              ),
            ],
            if (sign == SchoolSign.entry && inTown != null)
              Text('${inTown! ? 30 : 50} km/h · svakog dana 07:00–21:00'),
            Text(
              sign == SchoolSign.entry
                  ? 'Sledeći dodir određuje samo smer ulaska. Kraj zone se unosi zasebno.'
                  : 'Sledeći dodir označava odakle vozilo prilazi znaku kraja zone.',
            ),
          ],
          if (kind == Kind.limit || kind == Kind.endLimit || kind == Kind.other)
            TextFormField(
              key: ValueKey(kind),
              controller: input,
              decoration: InputDecoration(
                labelText: kind.restriction
                    ? 'Brzina na znaku (km/h)'
                    : 'Naziv znaka',
              ),
              keyboardType: kind.restriction
                  ? TextInputType.number
                  : TextInputType.text,
              maxLength: kind.restriction ? 3 : 40,
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Unesi vrednost';
                }
                if (kind.restriction &&
                    (!RegExp(r'^[1-9][0-9]{0,2}$').hasMatch(value) ||
                        int.parse(value) > 130)) {
                  return 'Unesi brzinu od 1 do 130';
                }
                return null;
              },
            ),
          if (kind.restriction)
            const Text('Zatim dodirni ulicu u smeru vožnje za koji važi znak.'),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Odustani'),
      ),
      FilledButton(
        onPressed: () {
          if (form.currentState!.validate()) {
            Navigator.pop(
              context,
              RoadMark(
                widget.point,
                kind,
                input.text.trim(),
                DateTime.now(),
                inTown: kind == Kind.school && sign == SchoolSign.entry
                    ? inTown
                    : null,
                sign: kind == Kind.school ? sign : null,
              ),
            );
          }
        },
        child: Text(
          kind == Kind.school || kind.restriction ? 'Odredi smer' : 'Sačuvaj',
        ),
      ),
    ],
  );
}
