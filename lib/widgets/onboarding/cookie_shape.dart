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
      switchInCurve: Curves.easeInOutCubic,
      switchOutCurve: Curves.easeInOutCubic,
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
///
/// The morph is time-based and owns one persistent controller. If the page
/// changes again mid-morph, the next tween starts from the radii currently on
/// screen, so the shape never snaps back to the previous page's outline.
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

class _AnimatedShapeMorphState extends State<AnimatedShapeMorph>
    with SingleTickerProviderStateMixin {
  static const Duration _morphDuration = Duration(milliseconds: 500);

  late final AnimationController _morph = AnimationController(
    vsync: this,
    duration: _morphDuration,
  );

  /// The last target. Used to detect a new page in didUpdateWidget.
  late ShapeRadii _target = widget.radii;

  /// The radii at the start of the current morph.
  late ShapeRadii _from = widget.radii;

  /// The radii actually shown right now, including any mid-morph value.
  late ShapeRadii _displayed = widget.radii;

  @override
  void initState() {
    super.initState();
    _morph.addListener(_onMorphTick);
  }

  void _onMorphTick() {
    final next = _from.lerpTo(
      _target,
      Curves.easeInOutCubic.transform(_morph.value),
    );
    if (next != _displayed) {
      setState(() => _displayed = next);
    }
  }

  @override
  void didUpdateWidget(covariant AnimatedShapeMorph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.radii == widget.radii) return;
    // Always start from what is currently painted, not from the previous
    // page's shape, so a mid-morph interruption is seamless.
    _from = _displayed;
    _target = widget.radii;
    _morph
      ..reset()
      ..forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _morph.duration = motionDuration(context, _morphDuration);
  }

  @override
  void dispose() {
    _morph
      ..removeListener(_onMorphTick)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedCookie(
      radii: _displayed,
      icon: widget.icon,
      // AnimatedCookie crossfades the icon over the same 500ms.
      iconKey: ValueKey<Widget>(widget.icon),
      size: widget.size,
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
