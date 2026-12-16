import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';

import '../theme/motion.dart';

/// Material 3 expressive loading indicator.
///
/// The 2024 M3 loading indicator morphs a filled shape through a fixed
/// sequence. Flutter only ships the circular arc variant, so this widget
/// implements the shape sequence directly with four Material silhouettes:
/// square, four-sided cookie, pill and bun. Each shape is a radial profile
/// sampled around the circle; consecutive profiles are blended with an eased
/// radius so the outline flows instead of cross-fading.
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
  /// Time each shape holds before the next morph starts.
  static const Duration _shapeDuration = Duration(milliseconds: 600);

  /// Two morph passes and exactly one full turn, so the loop does not jump.
  static Duration get _loop =>
      _shapeDuration * (2 * _ShapeProfiles.sequence.length);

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
  static const int _staticShape = 0;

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

  /// Rounded square matching MaterialShapes.Square: corners sit on the
  /// diagonals, with a corner radius of 0.3 of the full side.
  static double Function(double angle) square() {
    const corner = 0.6;
    const straight = 1 - corner;
    const maxRadius = straight * math.sqrt2 + corner;
    return (angle) {
      final c = math.cos(angle).abs();
      final s = math.sin(angle).abs();
      final radius = s <= straight * c
          ? 1 / c
          : straight * (c + s) +
                math.sqrt(
                  straight * straight * (c + s) * (c + s) -
                      2 * straight * straight +
                      corner * corner,
                );
      return radius / maxRadius;
    };
  }

  /// Horizontal capsule with rounded ends, running along the diagonals.
  static double Function(double angle) pill() {
    const halfHeight = 0.814;
    const offset = 1 - halfHeight;
    const rotation = -math.pi / 4;
    return (angle) {
      final local = angle - rotation;
      final c = math.cos(local).abs();
      final s = math.sin(local).abs();
      if (s < 1e-9) return 1;
      if (c <= offset / halfHeight * s) return halfHeight / s;
      return offset * c +
          math.sqrt(
            math.max(0, halfHeight * halfHeight - offset * offset * s * s),
          );
    };
  }

  /// MaterialShapes.Bun: soft lobes on the diagonals, a shallow flat top and
  /// bottom, and the pinched waist on the horizontal axis.
  static double Function(double angle) bun() {
    const base = 0.72;
    const vertical = 0.11;
    const notch = 0.20;
    return (angle) {
      final cos2 = math.cos(2 * angle);
      final lobe = 0.5 + 0.5 * math.cos(4 * (angle - math.pi / 4));
      final verticalLift = math.max(0.0, -cos2);
      final waist = math.max(0.0, cos2);
      return base +
          (1 - base) * lobe +
          vertical * verticalLift * verticalLift -
          notch * math.pow(waist, 40);
    };
  }

  /// The four shapes the loader cycles through.
  static final List<double Function(double angle)> sequence = [
    square(),
    burst(points: 4, inner: 0.725, sharpness: 0.76, rotation: math.pi / 4),
    pill(),
    bun(),
  ];
}
