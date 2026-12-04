import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';

import '../theme/motion.dart';

/// Material 3 expressive loading indicator.
///
/// The 2024 M3 loading indicator morphs a filled shape through a fixed
/// sequence: burst, scallop, pentagon, egg, star, rounded square and oval.
/// Flutter only ships the circular arc variant, so this widget implements the
/// shape sequence directly. Each shape is a radial profile sampled around the
/// circle; consecutive profiles are blended with an eased radius so the
/// outline flows instead of cross-fading.
///
/// The whole shape also turns once per two morph passes, which keeps the loop
/// seamless while the outline changes. Reduced motion freezes the indicator on
/// a single rounded shape and keeps the loading semantics.
class M3LoadingIndicator extends StatefulWidget {
  const M3LoadingIndicator({
    super.key,
    this.size = 40,
    this.color,
    this.semanticsLabel,
  });

  /// Side length of the square that holds the shape.
  final double size;

  /// Fill color. Defaults to [ColorScheme.primary].
  final Color? color;

  /// Accessible name for the indicator.
  final String? semanticsLabel;

  @override
  State<M3LoadingIndicator> createState() => _M3LoadingIndicatorState();
}

class _M3LoadingIndicatorState extends State<M3LoadingIndicator>
    with SingleTickerProviderStateMixin {
  /// Two morph passes and exactly one full turn, so the loop does not jump.
  static const Duration _loop = Duration(milliseconds: 8400);

  late final AnimationController _controller;
  bool _reducedMotion = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _loop)..repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = shouldReduceMotion(context);
    if (reduced == _reducedMotion) return;
    _reducedMotion = reduced;
    if (reduced) {
      _controller
        ..stop()
        ..value = 0;
    } else {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: widget.semanticsLabel,
      role: SemanticsRole.loadingSpinner,
      child: SizedBox.square(
        dimension: widget.size,
        child: CustomPaint(
          painter: _ShapeMorphPainter(
            animation: _reducedMotion ? null : _controller,
            color: widget.color ?? Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

class _ShapeMorphPainter extends CustomPainter {
  _ShapeMorphPainter({required this.animation, required this.color})
    : super(repaint: animation);

  final Animation<double>? animation;
  final Color color;

  /// Enough samples that a twelve-point burst keeps clean tips at 40 dp.
  static const int _samples = 240;

  /// Shape held when the platform asks for reduced motion.
  static const int _staticShape = 5;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide / 2;
    final center = size.center(Offset.zero);
    final shapes = _ShapeProfiles.sequence;

    final Animation<double>? animation = this.animation;
    final double t = animation?.value ?? 0;
    final double rotation = animation == null ? 0 : t * 2 * math.pi;

    final int from;
    final int to;
    final double blend;
    if (animation == null) {
      from = _staticShape;
      to = _staticShape;
      blend = 0;
    } else {
      final position = (t * 2 * shapes.length) % shapes.length;
      from = position.floor() % shapes.length;
      to = (from + 1) % shapes.length;
      blend = Curves.easeInOutCubic.transform(position - position.floor());
    }

    final path = Path();
    for (var i = 0; i < _samples; i++) {
      final angle = 2 * math.pi * i / _samples;
      final start = shapes[from](angle);
      final end = shapes[to](angle);
      final r = (start + (end - start) * blend) * radius;
      final direction = angle + rotation;
      final point =
          center + Offset(math.cos(direction) * r, math.sin(direction) * r);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(_ShapeMorphPainter oldDelegate) =>
      oldDelegate.animation != animation || oldDelegate.color != color;
}

/// Radius of each shape at an angle, normalised so the outline reaches the
/// edge of the box.
abstract final class _ShapeProfiles {
  static double Function(double angle) burst({
    required int points,
    required double inner,
    required double sharpness,
    double rotation = 0,
  }) {
    return (angle) {
      final lobe = 0.5 + 0.5 * math.cos(points * (angle + rotation));
      return inner + (1 - inner) * math.pow(lobe, sharpness);
    };
  }

  static double Function(double angle) scallop({
    int lobes = 10,
    double amplitude = 0.07,
  }) {
    return (angle) => 1 - amplitude + amplitude * math.cos(lobes * angle);
  }

  static double Function(double angle) polygon({
    required int sides,
    required double round,
    double rotation = 0,
  }) {
    final segment = 2 * math.pi / sides;
    final base = math.cos(math.pi / sides);
    return (angle) {
      final local = ((angle + rotation) % segment) - segment / 2;
      final sharp = base / math.cos(local);
      return sharp + (1 - sharp) * round;
    };
  }

  static double Function(double angle) ellipse({
    required double rx,
    required double ry,
    double rotation = 0,
  }) {
    final cosRotation = math.cos(rotation);
    final sinRotation = math.sin(rotation);
    return (angle) {
      final cos = math.cos(angle);
      final sin = math.sin(angle);
      final x = cos * cosRotation + sin * sinRotation;
      final y = -cos * sinRotation + sin * cosRotation;
      return 1 / math.sqrt((x / rx) * (x / rx) + (y / ry) * (y / ry));
    };
  }

  /// The reference sequence from the M3 loading indicator guidance.
  static final List<double Function(double angle)> sequence = [
    burst(points: 12, inner: 0.72, sharpness: 2.0),
    scallop(lobes: 10, amplitude: 0.09),
    polygon(sides: 5, round: 0.18, rotation: -math.pi / 2),
    ellipse(rx: 1, ry: 0.82, rotation: 0.35),
    burst(points: 8, inner: 0.7, sharpness: 2.2),
    polygon(sides: 4, round: 0.56, rotation: math.pi / 4),
    ellipse(rx: 0.82, ry: 1, rotation: -0.35),
  ];
}
