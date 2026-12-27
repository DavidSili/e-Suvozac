import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'road_mark.dart';

class SchoolMarker extends StatelessWidget {
  const SchoolMarker({super.key, required this.mark});
  final RoadMark mark;

  @override
  Widget build(BuildContext context) {
    final entry = mark.sign == SchoolSign.entry;
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 34,
          height: 52,
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(width: 1.5),
            borderRadius: BorderRadius.circular(3),
            boxShadow: const [
              BoxShadow(
                color: Colors.black38,
                blurRadius: 3,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                height: 18,
                child: FittedBox(
                  child: Text(
                    'ЗОНА\nШКОЛЕ',
                    softWrap: false,
                    textAlign: TextAlign.center,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      color: Colors.black,
                      fontSize: 7.5,
                      height: 1.1,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
              SizedBox(height: 2),
              CustomPaint(size: Size.square(26), painter: _SchoolChildren()),
            ],
          ),
        ),
        if (mark.sign != null)
          Positioned(
            right: 0,
            top: 0,
            child: Container(
              decoration: BoxDecoration(
                color: entry
                    ? const Color(0xff08743e)
                    : const Color(0xffbe2026),
                border: Border.all(color: Colors.white, width: 1.5),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Icon(
                entry ? Icons.check : Icons.close,
                size: 17,
                color: Colors.white,
              ),
            ),
          ),
        if (mark.bearing != null)
          Positioned(
            right: 0,
            bottom: 2,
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
}

class _SchoolChildren extends CustomPainter {
  const _SchoolChildren();
  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()..color = Colors.black;
    canvas.drawRect(Offset.zero & size, ink);
    canvas.drawRect(
      (Offset.zero & size).deflate(1),
      Paint()..color = const Color(0xffe5ef39),
    );
    canvas.drawCircle(const Offset(8, 6), 2.1, ink);
    canvas.drawCircle(const Offset(18, 9), 1.8, ink);
    ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(8, 9)
        ..lineTo(6, 14)
        ..lineTo(3, 13)
        ..moveTo(9, 9)
        ..lineTo(11, 14)
        ..lineTo(16, 12)
        ..moveTo(18, 12)
        ..lineTo(21, 14)
        ..lineTo(23, 12)
        ..moveTo(10, 15)
        ..lineTo(8, 20)
        ..lineTo(5, 18)
        ..moveTo(10, 15)
        ..lineTo(13, 18)
        ..lineTo(13, 23)
        ..moveTo(17, 16)
        ..lineTo(16, 21)
        ..lineTo(15, 22)
        ..moveTo(18, 16)
        ..lineTo(21, 19)
        ..lineTo(22, 17),
      ink,
    );
    ink.style = PaintingStyle.fill;
    canvas.drawPath(
      Path()
        ..moveTo(7, 8)
        ..lineTo(10, 8)
        ..lineTo(13, 16)
        ..lineTo(7, 16)
        ..close(),
      ink,
    );
    canvas.drawRect(const Rect.fromLTWH(16, 11, 4, 6), ink);
    canvas.drawRect(const Rect.fromLTWH(2, 14, 4, 3), ink);
  }

  @override
  bool shouldRepaint(_SchoolChildren oldDelegate) => false;
}
