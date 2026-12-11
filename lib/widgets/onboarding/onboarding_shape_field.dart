import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/onboarding_palette.dart';
import 'm3e_shape_paths.dart';

/// A quiet field of Material 3 Expressive shapes behind the welcome copy.
///
/// The shapes are decorative. They drift on a long loop, fade in once with a
/// small stagger, and turn into a single static frame when the platform asks
/// for reduced motion or when [animate] is false.
class OnboardingShapeField extends StatefulWidget {
  const OnboardingShapeField({
    super.key,
    this.animate = true,
    this.shapeCount = 8,
    this.seed = 11,
  });

  /// Set false in widget tests so `pumpAndSettle` is not blocked by a loop.
  final bool animate;

  final int shapeCount;
  final int seed;

  @override
  State<OnboardingShapeField> createState() => _OnboardingShapeFieldState();
}

class _OnboardingShapeFieldState extends State<OnboardingShapeField>
    with TickerProviderStateMixin {
  static const _anchors = <Offset>[
    Offset(-0.82, -0.68),
    Offset(0.78, -0.74),
    Offset(0.9, 0.0),
    Offset(-0.9, 0.1),
    Offset(0.72, 0.62),
    Offset(-0.7, 0.66),
    Offset(0.18, -0.95),
    Offset(-0.2, 0.9),
  ];

  late final AnimationController _entrance;
  late final AnimationController _drift;
  late List<_ShapeSpec> _specs;
  bool? _motionOn;

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _drift = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 24),
    );
    _specs = _buildSpecs();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant OnboardingShapeField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seed != widget.seed ||
        oldWidget.shapeCount != widget.shapeCount) {
      _specs = _buildSpecs();
    }
    if (oldWidget.animate != widget.animate) {
      _motionOn = null;
      _syncMotion();
    }
  }

  void _syncMotion() {
    final on = widget.animate && !shouldReduceMotion(context);
    if (_motionOn == on) return;
    _motionOn = on;
    if (on) {
      if (_entrance.status == AnimationStatus.dismissed) {
        _entrance.forward();
      }
      if (!_drift.isAnimating) {
        _drift.repeat();
      }
    } else {
      _drift.stop();
      _entrance.stop();
      _drift.value = 0.3;
      _entrance.value = 1;
    }
  }

  List<_ShapeSpec> _buildSpecs() {
    final random = math.Random(widget.seed);
    const kinds = <M3eShapeKind>[
      M3eShapeKind.cookie,
      M3eShapeKind.clover,
      M3eShapeKind.burst,
      M3eShapeKind.pill,
      M3eShapeKind.squircle,
      M3eShapeKind.arch,
    ];
    return List.generate(widget.shapeCount, (i) {
      final base = _anchors[i % _anchors.length];
      return _ShapeSpec(
        kind: kinds[i % kinds.length],
        anchor: base.translate(
          (random.nextDouble() * 2 - 1) * 0.04,
          (random.nextDouble() * 2 - 1) * 0.04,
        ),
        size: 44 + random.nextDouble() * 76,
        rotation: (random.nextDouble() * 2 - 1) * 0.35,
        phase: random.nextDouble(),
        driftX: 6 + random.nextDouble() * 6,
        driftY: 6 + random.nextDouble() * 6,
        alpha: 0.06 + random.nextDouble() * 0.06,
        filled: i % 4 == 0,
      );
    });
  }

  @override
  void dispose() {
    _entrance.dispose();
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = OnboardingPalette.of(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: Listenable.merge([_entrance, _drift]),
          builder: (context, _) => SizedBox.expand(
            child: CustomPaint(
              painter: _ShapeFieldPainter(
                specs: _specs,
                drift: _drift.value,
                entrance: _entrance.value,
                filledColor: palette.accent,
                outlineColor: palette.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShapeSpec {
  const _ShapeSpec({
    required this.kind,
    required this.anchor,
    required this.size,
    required this.rotation,
    required this.phase,
    required this.driftX,
    required this.driftY,
    required this.alpha,
    required this.filled,
  });

  final M3eShapeKind kind;
  final Offset anchor;
  final double size;
  final double rotation;
  final double phase;
  final double driftX;
  final double driftY;
  final double alpha;
  final bool filled;
}

class _ShapeFieldPainter extends CustomPainter {
  const _ShapeFieldPainter({
    required this.specs,
    required this.drift,
    required this.entrance,
    required this.filledColor,
    required this.outlineColor,
  });

  final List<_ShapeSpec> specs;
  final double drift;
  final double entrance;
  final Color filledColor;
  final Color outlineColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    for (var i = 0; i < specs.length; i++) {
      final spec = specs[i];
      final local = ((entrance - i * 0.04) / 0.72).clamp(0.0, 1.0);
      if (local <= 0) continue;

      final side = math.min(spec.size, size.shortestSide * 0.36);
      final half = side / 2;
      final rawX = (spec.anchor.dx + 1) / 2 * size.width;
      final rawY = (spec.anchor.dy + 1) / 2 * size.height;
      final center = Offset(
        size.width < side ? size.width / 2 : rawX.clamp(half, size.width - half),
        size.height < side
            ? size.height / 2
            : rawY.clamp(half, size.height - half),
      );
      final wave = math.sin(2 * math.pi * (drift + spec.phase));
      final offset = center.translate(spec.driftX * wave, spec.driftY * wave);
      final rect = Rect.fromCenter(
        center: offset,
        width: side * (0.96 + 0.04 * local),
        height: side * (0.96 + 0.04 * local),
      );
      final path = m3eShapePath(spec.kind, rect);

      canvas.save();
      canvas.translate(offset.dx, offset.dy);
      canvas.rotate(spec.rotation + wave * 0.10);
      canvas.translate(-offset.dx, -offset.dy);
      if (spec.filled) {
        canvas.drawPath(
          path,
          Paint()
            ..color = filledColor.withValues(alpha: spec.alpha * local)
            ..style = PaintingStyle.fill,
        );
      } else {
        canvas.drawPath(
          path,
          Paint()
            ..color = outlineColor.withValues(alpha: 0.10 * local)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ShapeFieldPainter oldDelegate) =>
      oldDelegate.drift != drift ||
      oldDelegate.entrance != entrance ||
      oldDelegate.filledColor != filledColor ||
      oldDelegate.outlineColor != outlineColor ||
      oldDelegate.specs != specs;
}
