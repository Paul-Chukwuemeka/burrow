import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A cookie-shaped badge behind a leading icon on highlighted cards.
///
/// Ten soft lobes read as a scalloped badge without needing an image asset.
class ScallopBadge extends StatelessWidget {
  const ScallopBadge({super.key, required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 40,
      height: 40,
      child: ClipPath(
        clipper: const _ScallopClipper(lobes: 10),
        child: ColoredBox(
          color: color,
          child: Center(child: child),
        ),
      ),
    );
  }
}

class _ScallopClipper extends CustomClipper<Path> {
  const _ScallopClipper({this.lobes = 10});

  final int lobes;

  @override
  Path getClip(Size size) {
    final center = size.center(Offset.zero);
    final outer = size.shortestSide / 2;
    final inner = outer * 0.86;
    final steps = lobes * 2;
    final path = Path();
    for (var i = 0; i < steps; i++) {
      final angle = (i / steps) * math.pi * 2 - math.pi / 2;
      final radius = i.isEven ? outer : inner;
      final point =
          center + Offset(math.cos(angle) * radius, math.sin(angle) * radius);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant _ScallopClipper oldClipper) =>
      oldClipper.lobes != lobes;
}
