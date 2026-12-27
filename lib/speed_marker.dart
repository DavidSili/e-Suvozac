import 'dart:math' as math;
import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';
import 'road_mark.dart';

class SpeedMarker extends StatelessWidget {
  const SpeedMarker({super.key, required this.mark});
  final RoadMark mark;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      if (mark.kind == Kind.limit)
        SpeedSign(mark.detail)
      else
        RestrictionSign(mark.kind, number: mark.detail),
      if (mark.bearing != null)
        Positioned(
          right: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xff102939),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Transform.rotate(
              angle:
                  mark.bearing! * math.pi / 180 +
                  MapCamera.of(context).rotationRad,
              child: const Icon(
                Icons.navigation,
                size: 19,
                color: Colors.white,
              ),
            ),
          ),
        ),
    ],
  );
}

class RestrictionSign extends StatelessWidget {
  const RestrictionSign(this.kind, {super.key, this.number = ''});
  final Kind kind;
  final String number;
  @override
  Widget build(BuildContext context) {
    final end = kind != Kind.noPassing;
    return Tooltip(
      message: kind.title,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white,
          border: Border.all(
            color: end ? Colors.black87 : const Color(0xffce141e),
            width: end ? 1.5 : 4,
          ),
          boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 3)],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (kind == Kind.endLimit)
              Text(
                number,
                style: const TextStyle(
                  color: Colors.black54,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            if (kind == Kind.noPassing || kind == Kind.endPassing)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.directions_car_filled,
                    size: 17,
                    color: end ? Colors.black45 : Colors.red,
                  ),
                  Icon(
                    Icons.directions_car_filled,
                    size: 17,
                    color: end ? Colors.black45 : Colors.black,
                  ),
                ],
              ),
            if (end)
              Transform.rotate(
                angle: -math.pi / 4,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(
                    3,
                    (_) => Container(
                      width: 38,
                      height: 2,
                      color: Colors.black87,
                      margin: const EdgeInsets.symmetric(vertical: 1),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class SpeedSign extends StatelessWidget {
  const SpeedSign(this.number, {super.key, this.size = 44});
  final String number;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Colors.white,
      border: Border.all(color: const Color(0xffce141e), width: size * 0.11),
      boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 3)],
    ),
    child: FittedBox(
      child: Text(
        number,
        maxLines: 1,
        style: TextStyle(
          color: Colors.black,
          fontSize: size * 0.54,
          fontWeight: FontWeight.w800,
          height: 1,
          letterSpacing: -1,
        ),
      ),
    ),
  );
}
