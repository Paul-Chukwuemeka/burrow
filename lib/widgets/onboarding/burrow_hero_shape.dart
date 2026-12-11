import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_new_shapes/material_new_shapes.dart';

import '../../theme/motion.dart';

/// One oversized Material 3 Expressive shape that turns slowly behind the
/// welcome copy.
///
/// The shape is drawn in a single [CustomPainter] from a normalized
/// [RoundedPolygon]. A single [AnimationController] drives the idle rotation
/// and repaints the painter directly, so the widget tree is not rebuilt per
/// frame.
class BurrowHeroShape extends StatefulWidget {
  const BurrowHeroShape({
    super.key,
    this.shape,
    this.rotationDuration = const Duration(seconds: 48),
    this.animate = true,
    this.morphProgress,
  });

  /// Defaults to the nine-sided Material cookie.
  final RoundedPolygon? shape;

  /// Time for one full idle turn.
  final Duration rotationDuration;

  /// Test seam. False freezes the shape at its start angle.
  final bool animate;

  /// Optional 0 to 1 animation that morphs the cookie into a circle and
  /// shrinks it toward the top of the screen. The welcome page uses this as
  /// the hand-off into the next step's ring container.
  final Animation<double>? morphProgress;

  @override
  State<BurrowHeroShape> createState() => _BurrowHeroShapeState();
}

class _BurrowHeroShapeState extends State<BurrowHeroShape>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotation;
  bool? _running;

  @override
  void initState() {
    super.initState();
    _rotation = AnimationController(
      vsync: this,
      duration: widget.rotationDuration,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant BurrowHeroShape oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rotationDuration != widget.rotationDuration) {
      _rotation.duration = widget.rotationDuration;
      if (_running ?? false) _rotation.repeat();
    }
    if (oldWidget.animate != widget.animate) {
      _running = null;
      _sync();
    }
  }

  void _sync() {
    final running = widget.animate && !shouldReduceMotion(context);
    if (_running == running) return;
    _running = running;
    if (running) {
      _rotation.repeat();
    } else {
      _rotation.stop();
      _rotation.value = 0;
    }
  }

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: CustomPaint(
        painter: _HeroShapePainter(
          shape: widget.shape ?? MaterialShapes.cookie9Sided,
          morphProgress: widget.morphProgress,
          color: scheme.primaryContainer,
          rotation: _rotation,
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _HeroShapePainter extends CustomPainter {
  _HeroShapePainter({
    required this.shape,
    required this.color,
    required this.rotation,
    this.morphProgress,
  }) : _path = shape.toPath(),
       _morph = morphProgress == null
           ? null
           : Morph(shape, MaterialShapes.circle),
       super(
         repaint: morphProgress == null
             ? rotation
             : Listenable.merge([rotation, morphProgress]),
       );

  final RoundedPolygon shape;
  final Color color;
  final Animation<double> rotation;
  final Animation<double>? morphProgress;
  final Path _path;
  final Morph? _morph;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final raw = morphProgress?.value ?? 0;
    // Spring-like travel: overshoots slightly, then settles.
    final spring = Curves.easeOutBack.transform(raw.clamp(0.0, 1.0));
    final path = _morph?.toPath(progress: spring.clamp(0.0, 1.0)) ?? _path;
    final scale = size.shortestSide * (1 - 0.82 * spring);
    canvas.save();
    canvas.translate(
      size.width / 2,
      size.height / 2 - size.height * 0.34 * spring,
    );
    canvas.rotate(rotation.value * 2 * math.pi);
    canvas.scale(scale);
    canvas.translate(-0.5, -0.5);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..isAntiAlias = true,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HeroShapePainter oldDelegate) =>
      oldDelegate.shape != shape ||
      oldDelegate.color != color ||
      oldDelegate.morphProgress != morphProgress;
}
