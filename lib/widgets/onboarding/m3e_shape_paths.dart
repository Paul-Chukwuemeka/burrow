import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The Material 3 Expressive shape families used by the onboarding field.
enum M3eShapeKind { cookie, clover, burst, pill, squircle, arch }

/// Builds one expressive shape inside [rect].
///
/// Radial shapes use the largest square that fits [rect], so they stay inside
/// the box for non-square inputs.
Path m3eShapePath(M3eShapeKind kind, Rect rect) {
  return switch (kind) {
    M3eShapeKind.cookie => _radial(
      rect,
      (angle) => 0.86 + 0.14 * math.cos(10 * angle),
    ),
    M3eShapeKind.clover => _radial(
      rect,
      (angle) => 0.76 + 0.24 * math.pow(math.cos(2 * angle).abs(), 0.7),
    ),
    M3eShapeKind.burst => _radial(
      rect,
      (angle) =>
          0.66 + 0.34 * math.pow(0.5 + 0.5 * math.cos(12 * angle), 1.6),
    ),
    M3eShapeKind.pill => Path()
      ..addRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(rect.shortestSide / 2)),
      ),
    M3eShapeKind.squircle => _squircle(rect),
    M3eShapeKind.arch => Path()
      ..addRRect(
        RRect.fromRectAndCorners(
          rect,
          topLeft: Radius.circular(rect.width / 2),
          topRight: Radius.circular(rect.width / 2),
          bottomLeft: Radius.circular(rect.width * 0.12),
          bottomRight: Radius.circular(rect.width * 0.12),
        ),
      ),
  };
}

Path _radial(Rect rect, double Function(double angle) radiusAt) {
  final center = rect.center;
  final radius = rect.shortestSide / 2;
  const steps = 120;
  final path = Path();
  for (var i = 0; i < steps; i++) {
    final angle = (i / steps) * math.pi * 2 - math.pi / 2;
    final r = radius * radiusAt(angle);
    final point = center + Offset(math.cos(angle) * r, math.sin(angle) * r);
    if (i == 0) {
      path.moveTo(point.dx, point.dy);
    } else {
      path.lineTo(point.dx, point.dy);
    }
  }
  return path..close();
}

Path _squircle(Rect rect) {
  final center = rect.center;
  final rx = rect.width / 2;
  final ry = rect.height / 2;
  const exponent = 0.5;
  const steps = 120;
  final path = Path();
  for (var i = 0; i < steps; i++) {
    final t = (i / steps) * math.pi * 2;
    final cos = math.cos(t);
    final sin = math.sin(t);
    final x = cos.sign * math.pow(cos.abs(), exponent);
    final y = sin.sign * math.pow(sin.abs(), exponent);
    final point = Offset(center.dx + x * rx, center.dy + y * ry);
    if (i == 0) {
      path.moveTo(point.dx, point.dy);
    } else {
      path.lineTo(point.dx, point.dy);
    }
  }
  return path..close();
}
