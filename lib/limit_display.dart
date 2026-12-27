import 'package:material_ui/material_ui.dart';
import 'road_limits.dart';
import 'school.dart';
import 'speed_marker.dart';

class LimitDisplay extends StatelessWidget {
  const LimitDisplay({
    super.key,
    this.road,
    this.schoolSpeed,
    this.phase,
    this.settlementEntry,
  }) : assert(road != null || schoolSpeed != null);

  final RoadLimit? road;
  final bool? settlementEntry;
  final int? schoolSpeed;
  final SchoolPhase? phase;

  int get speed =>
      schoolSpeed != null && (road == null || schoolSpeed! <= road!.kmh)
      ? schoolSpeed!
      : road!.kmh;

  void showDetails(BuildContext context) {
    final details = [
      if (road != null)
        road!.timed
            ? 'Procena za Srbiju · ${road!.kmh} km/h\n${road!.source}'
            : road!.source == 'Sačuvan znak'
            ? 'Ručna oznaka · ${road!.kmh} km/h\nProcena do sledeće prepoznate raskrsnice ili prestanka ograničenja.'
            : 'Procena za Srbiju\n${road!.source} · ${road!.kmh} km/h',
      if (settlementEntry != null)
        settlementEntry!
            ? 'GPS procenjuje prolazak pored znaka za početak naselja (III-24) prema OSM podacima.'
            : 'GPS procenjuje prolazak pored znaka za kraj naselja (III-24.1). Proveri ograničenje na putu.',
      if (schoolSpeed != null)
        'Zona škole · $schoolSpeed km/h\nČlan 163 ZOBS-a · svakog dana od 07:00 do 21:00, osim ako znak određuje drugačije.',
      if (phase == SchoolPhase.morning) 'Dodatni oprez od 06:55 do 07:00.',
      if (phase == SchoolPhase.evening)
        'Dodatni oprez zbog ranijeg ulaska, do izlaska iz zone ili najkasnije do 21:05.',
      if (schoolSpeed != null && road != null && schoolSpeed != road!.kmh)
        'Prikazana je niža od dve vrednosti.',
      'Proveri znakove na putu. Podaci mogu biti nepotpuni ili zastareli.',
    ];
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        scrollable: true,
        title: Text('Ograničenje · $speed km/h'),
        content: Text(details.join('\n\n')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Zatvori'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Procenjeno ograničenje $speed km/h. Prikaži detalje',
    child: InkWell(
      onTap: () => showDetails(context),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 9),
            child: SpeedSign('$speed', size: 64),
          ),
          if (road?.source == 'Sačuvan znak' ||
              schoolSpeed != null ||
              road?.timed == true)
            Positioned(
              top: 1,
              right: 0,
              child: ExcludeSemantics(
                child: Column(
                  spacing: 4,
                  children: [
                    if (road?.source == 'Sačuvan znak')
                      _indicator(Icons.bookmark, Colors.amber),
                    if (schoolSpeed != null)
                      _indicator(Icons.school, Colors.amber),
                    if (road?.timed == true || schoolSpeed != null)
                      _indicator(Icons.schedule, Colors.white),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _indicator(IconData icon, Color color) {
    const background = Color(0xff102939);
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: icon == Icons.schedule ? background : null,
      ),
      child: Icon(
        icon,
        size: 18,
        color: color,
        shadows: icon == Icons.schedule
            ? null
            : const [
                Shadow(color: background, offset: Offset(-1, 0)),
                Shadow(color: background, offset: Offset(1, 0)),
                Shadow(color: background, offset: Offset(0, -1)),
                Shadow(color: background, offset: Offset(0, 1)),
              ],
      ),
    );
  }
}
