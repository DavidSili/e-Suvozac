import 'dart:math' as math;
import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';
import 'road_mark.dart';
import 'sign_proposal.dart';

typedef ReviewResult = ({RoadMark? accepted});

class ProposalReview extends StatefulWidget {
  const ProposalReview(this.proposal, {super.key});
  final SignProposal proposal;
  @override
  State<ProposalReview> createState() => _ProposalReviewState();
}

class _ProposalReviewState extends State<ProposalReview> {
  late final mark = widget.proposal.mark;
  late LatLng point = widget.proposal.point;
  bool? town;
  @override
  Widget build(BuildContext context) {
    final p = widget.proposal;
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
      title: Text(mark.label),
      content: SizedBox(
        width: 400,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Sesije: ${p.sessions} · Smer: ${mark.bearing!.round() % 360}°',
            ),
            if (p.score != null)
              Text('Najviša ocena modela: ${(p.score! * 100).round()}%'),
            Text(
              p.agreement == null
                  ? 'Prikazan je položaj vozila. Još nema dovoljno saglasnih procena.'
                  : 'Procena duž puta iz ${p.agreement!.count} saglasnih sesija. Proveri mesto znaka.',
            ),
            const Text(
              'Strelica pokazuje smer vožnje. Dodirni mapu da označiš mesto znaka.',
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 210,
              child: FlutterMap(
                options: MapOptions(
                  initialCenter: p.point,
                  initialZoom: 18,
                  maxZoom: 19,
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                  ),
                  onTap: (_, pos) => setState(() => point = pos),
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
                      Marker(
                        point: point,
                        width: 36,
                        height: 36,
                        child: IgnorePointer(
                          child: CircleAvatar(
                            backgroundColor: Colors.deepPurple,
                            child: Transform.rotate(
                              angle: mark.bearing! * math.pi / 180,
                              child: const Icon(
                                Icons.navigation,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Align(
                    alignment: Alignment.bottomRight,
                    child: ColoredBox(
                      color: Colors.white,
                      child: Text(
                        '© OpenStreetMap contributors',
                        style: TextStyle(fontSize: 10, color: Colors.black),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (mark.sign == SchoolSign.entry)
              DropdownButtonFormField<bool>(
                decoration: const InputDecoration(labelText: 'Položaj škole'),
                items: const [
                  DropdownMenuItem(value: true, child: Text('U naselju')),
                  DropdownMenuItem(value: false, child: Text('Van naselja')),
                ],
                onChanged: (v) => setState(() => town = v),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Kasnije'),
        ),
        TextButton(
          onPressed: () =>
              Navigator.pop<ReviewResult>(context, (accepted: null)),
          child: const Text('Odbaci'),
        ),
        FilledButton(
          onPressed: mark.sign == SchoolSign.entry && town == null
              ? null
              : () => Navigator.pop<ReviewResult>(context, (
                  accepted: RoadMark(
                    point,
                    mark.kind,
                    mark.detail,
                    DateTime.now(),
                    sign: mark.sign,
                    inTown: town,
                    bearing: mark.bearing,
                  ),
                )),
          child: const Text('Potvrdi'),
        ),
      ],
    );
  }
}
