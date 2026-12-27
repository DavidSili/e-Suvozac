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
  final input = TextEditingController();
  final form = GlobalKey<FormState>();
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Nova oznaka'),
    scrollable: true,
    content: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<Kind>(
            initialValue: kind,
            items: [
              for (final k in Kind.values)
                DropdownMenuItem(value: k, child: Text(k.title)),
            ],
            onChanged: (k) => setState(() {
              kind = k!;
              input.clear();
            }),
          ),
          if (kind == Kind.limit || kind == Kind.other)
            TextFormField(
              key: ValueKey(kind),
              controller: input,
              decoration: InputDecoration(
                labelText: kind == Kind.limit
                    ? 'Brzina na znaku (km/h)'
                    : 'Naziv znaka',
              ),
              keyboardType: kind == Kind.limit
                  ? TextInputType.number
                  : TextInputType.text,
              maxLength: kind == Kind.limit ? 3 : 40,
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Unesi vrednost';
                }
                if (kind == Kind.limit &&
                    !RegExp(r'^[1-9][0-9]{0,2}$').hasMatch(value)) {
                  return 'Unesi pozitivan broj';
                }
                return null;
              },
            ),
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
              RoadMark(widget.point, kind, input.text.trim(), DateTime.now()),
            );
          }
        },
        child: const Text('Sačuvaj'),
      ),
    ],
  );
}
