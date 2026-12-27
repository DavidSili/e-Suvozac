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
      Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white,
          border: Border.all(color: const Color(0xffce141e), width: 5),
          boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 3)],
        ),
        child: FittedBox(
          child: Text(
            mark.detail,
            maxLines: 1,
            style: const TextStyle(
              color: Colors.black,
              fontSize: 23,
              fontWeight: FontWeight.w800,
              height: 1,
              letterSpacing: -1,
            ),
          ),
        ),
      ),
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
