import 'package:flutter/material.dart';

/// Small flat illustration of a stack of books with a leaf sprig, drawn in
/// code so it stays crisp at any density and needs no image asset.
class BookStackIllustration extends StatelessWidget {
  const BookStackIllustration({super.key, this.size = const Size(200, 166)});

  final Size size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'A stack of books with leaves',
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: CustomPaint(painter: _BookStackPainter()),
      ),
    );
  }
}

class _BookStackPainter extends CustomPainter {
  static const _panel = Color(0xFFE7F0E6);
  static const _pages = Color(0xFFF0EAD8);
  static const _shadow = Color(0x1F23331F);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = _panel);

    final cx = size.width / 2;
    final cy = size.height / 2;

    _drawBook(canvas, Offset(cx, cy + 27), 86, 18, -0.04, const Color(0xFF5E7358));
    _drawBook(canvas, Offset(cx + 2, cy + 10), 92, 18, 0.035, const Color(0xFF84977B));
    _drawBook(canvas, Offset(cx - 1, cy - 7), 84, 18, -0.03, const Color(0xFF6F7F6A));
    _drawBook(canvas, Offset(cx + 1, cy - 24), 78, 17, 0.05, const Color(0xFF98A88C));

    _drawLeaves(canvas, Offset(cx + 30, cy - 30));
  }

  void _drawBook(
    Canvas canvas,
    Offset center,
    double width,
    double height,
    double angle,
    Color cover,
  ) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);

    final coverRect = Rect.fromCenter(
      center: Offset.zero,
      width: width,
      height: height,
    );
    final coverRRect = RRect.fromRectAndRadius(
      coverRect,
      const Radius.circular(3),
    );

    canvas.drawRRect(
      coverRRect.shift(const Offset(1, 2)),
      Paint()..color = _shadow,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: const Offset(2, 0),
          width: width - 7,
          height: height - 4,
        ),
        const Radius.circular(2),
      ),
      Paint()..color = _pages,
    );
    canvas.drawRRect(coverRRect, Paint()..color = cover);
    canvas.drawLine(
      Offset(-width / 2 + 5, -height / 2 + 2),
      Offset(-width / 2 + 5, height / 2 - 2),
      Paint()
        ..color = cover.withValues(alpha: 0.65)
        ..strokeWidth = 2,
    );

    canvas.restore();
  }

  void _drawLeaves(Canvas canvas, Offset origin) {
    final stem = Paint()
      ..color = const Color(0xFF4F6B4A)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;

    canvas.drawLine(
      origin,
      origin + const Offset(-18, -30),
      stem,
    );

    final leaf = Paint()..color = const Color(0xFF6F8C64);
    final leafLight = Paint()..color = const Color(0xFF91A982);
    for (final spec in [
      (const Offset(-6, -10), -0.5, leaf),
      (const Offset(-13, -20), 0.5, leafLight),
      (const Offset(-18, -28), -0.35, leaf),
      (const Offset(-4, -3), 0.6, leafLight),
    ]) {
      canvas.save();
      canvas.translate(origin.dx + spec.$1.dx, origin.dy + spec.$1.dy);
      canvas.rotate(spec.$2);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 9, height: 18),
        spec.$3,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
