import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/onboarding_palette.dart';
import 'shape_radii.dart';

export 'shape_radii.dart' show onboardingShapes, ShapeRadii;

/// Set to false in tests so continuous rotation does not block pumpAndSettle.
/// Production keeps the full 24-second turn.
bool enableContinuousOnboardingMotion = true;

/// Paints a polar curve from a sampled radius list, centred in [size].
class CookiePainter extends CustomPainter {
  CookiePainter({required this.radii, required this.color, super.repaint});

  final ShapeRadii radii;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // The paint area is square. R is chosen so the largest sampled radius
    // (R * max(radii)) fits exactly inside it: no clipped, flattened lobes.
    final side = math.min(size.width, size.height);
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = radii.reduce(math.max);
    final r0 = side / 2 / maxRadius;
    final path = Path();
    for (var i = 0; i < kCookieSamples; i++) {
      final angle = (i / kCookieSamples) * math.pi * 2;
      final r = r0 * radii[i];
      final point = center + Offset(math.cos(angle) * r, math.sin(angle) * r);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(CookiePainter oldDelegate) =>
      oldDelegate.radii != radii || oldDelegate.color != color;
}

/// A slowly rotating, softly breathing onboarding shape with a centred
/// book icon. Only the shape rotates; the icon stays upright and pulses.
class AnimatedCookie extends StatefulWidget {
  const AnimatedCookie({
    super.key,
    required this.radii,
    required this.icon,
    this.size = 240,
    this.iconKey,
  });

  final ShapeRadii radii;
  final Widget icon;
  final double size;

  /// Change this to crossfade the icon when the page changes.
  final Object? iconKey;

  @override
  State<AnimatedCookie> createState() => _AnimatedCookieState();
}

class _AnimatedCookieState extends State<AnimatedCookie>
    with TickerProviderStateMixin {
  late final AnimationController _rotation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  )..repeat();
  late final AnimationController _breathe = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  )..repeat(reverse: true);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !enableContinuousOnboardingMotion) {
      _rotation.stop();
      _breathe.stop();
      _rotation.value = 0;
      _breathe.value = 0;
    } else {
      if (!_rotation.isAnimating) _rotation.repeat();
      if (!_breathe.isAnimating) _breathe.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _rotation.dispose();
    _breathe.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = OnboardingPalette.of(context);
    final reduceMotion =
        MediaQuery.disableAnimationsOf(context) ||
        !enableContinuousOnboardingMotion;

    final shape = AspectRatio(
      aspectRatio: 1,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: CookiePainter(
            radii: widget.radii,
            color: palette.accent,
            // Only the painter repaints on each rotation frame.
            repaint: reduceMotion ? null : _rotation,
          ),
        ),
      ),
    );
    final rotating = reduceMotion
        ? shape
        : AnimatedBuilder(
            animation: _rotation,
            child: shape,
            builder: (context, child) => Transform.rotate(
              angle: _rotation.value * math.pi * 2,
              child: child,
            ),
          );
    final themedIcon = IconTheme.merge(
      data: IconThemeData(color: palette.onAccent),
      child: widget.icon,
    );
    final icon = AnimatedSwitcher(
      duration: motionDuration(context, const Duration(milliseconds: 500)),
      child: KeyedSubtree(
        key: ValueKey<Object?>(widget.iconKey),
        child: themedIcon,
      ),
    );
    return RepaintBoundary(
      child: Semantics(
        container: true,
        excludeSemantics: true,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              rotating,
              if (reduceMotion)
                icon
              else
                AnimatedBuilder(
                  animation: _breathe,
                  child: icon,
                  builder: (context, child) => Transform.scale(
                    scale: 1 + 0.06 * _breathe.value,
                    child: child,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Morphs between onboarding shapes by lerping their sampled radii.
class AnimatedShapeMorph extends StatefulWidget {
  const AnimatedShapeMorph({
    super.key,
    required this.radii,
    required this.icon,
    required this.size,
  });

  final ShapeRadii radii;
  final Widget icon;
  final double size;

  @override
  State<AnimatedShapeMorph> createState() => _AnimatedShapeMorphState();
}

class _AnimatedShapeMorphState extends State<AnimatedShapeMorph> {
  late ShapeRadii _from = widget.radii;
  late ShapeRadii _to = widget.radii;
  int _generation = 0;

  @override
  void didUpdateWidget(covariant AnimatedShapeMorph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.radii != widget.radii) {
      _from = _to;
      _to = widget.radii;
      _generation++;
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion =
        MediaQuery.disableAnimationsOf(context) ||
        !enableContinuousOnboardingMotion;
    if (reduceMotion || _from == _to) {
      return AnimatedCookie(
        radii: _to,
        icon: widget.icon,
        iconKey: _generation,
        size: widget.size,
      );
    }
    // A new Key restarts the tween on each page change while the rotation
    // keeps running inside AnimatedCookie.
    return TweenAnimationBuilder<double>(
      key: ValueKey<int>(_generation),
      tween: Tween<double>(begin: 0, end: 1),
      duration: motionDuration(context, const Duration(milliseconds: 500)),
      curve: Curves.easeInOutCubic,
      builder: (context, t, _) => AnimatedCookie(
        radii: _from.lerpTo(_to, t),
        icon: widget.icon,
        iconKey: _generation,
        size: widget.size,
      ),
    );
  }
}

/// A static cookie at a fixed angle, useful for golden tests and manual
/// visual checks of lobe regularity. No animation and no icon.
class CookieAtAngle extends StatelessWidget {
  const CookieAtAngle({
    super.key,
    required this.angle,
    required this.radii,
    required this.color,
    this.size = 280,
  });

  final double angle;
  final ShapeRadii radii;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: Transform.rotate(
          angle: angle,
          child: AspectRatio(
            aspectRatio: 1,
            child: CustomPaint(
              painter: CookiePainter(radii: radii, color: color),
            ),
          ),
        ),
      ),
    );
  }
}
