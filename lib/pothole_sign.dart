import 'package:material_ui/material_ui.dart';

/// I-9 — neravan kolovoz zbog opasnog ulegnuća.
class PotholeSign extends StatelessWidget {
  const PotholeSign({super.key});

  @override
  Widget build(BuildContext context) =>
      const CustomPaint(size: Size.square(44), painter: _PotholePainter());
}

class _PotholePainter extends CustomPainter {
  const _PotholePainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 44, size.height / 44);
    final triangle = Path()
      ..moveTo(20, 5)
      ..quadraticBezierTo(22, 1.5, 24, 5)
      ..lineTo(41, 35)
      ..quadraticBezierTo(43, 39, 39, 39)
      ..lineTo(5, 39)
      ..quadraticBezierTo(1, 39, 3, 35)
      ..close();
    canvas.drawShadow(triangle, Colors.black, 2, false);
    canvas.drawPath(triangle, Paint()..color = Colors.white);
    canvas.drawPath(
      triangle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xffd71920),
    );
    final road = Path()
      ..moveTo(16, 24)
      ..lineTo(17, 24)
      ..cubicTo(20, 24, 19, 29, 22, 29)
      ..cubicTo(25, 29, 24, 24, 27, 24)
      ..lineTo(28, 24)
      ..lineTo(33, 33)
      ..lineTo(11, 33)
      ..close();
    canvas.drawPath(road, Paint()..color = Colors.black);
  }

  @override
  bool shouldRepaint(_PotholePainter oldDelegate) => false;
}
