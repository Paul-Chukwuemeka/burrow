import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/onboarding_palette.dart';
import 'shape_radii.dart';

export 'shape_radii.dart' show onboardingShapes, ShapeRadii;

/// Set to false in tests so continuous rotation does not block pumpAndSettle.
/// Production keeps the full 24-second turn.
bool enableContinuousOnboardingMotion = true;

/// Diameter of the outer cookie relative to the hero cookie.
const double outerScale = 1.20;

/// One full turn of the outer cookie, in the direction opposite to the hero.
const Duration outerRotationDuration = Duration(seconds: 60);

/// Breathing amplitude of the outer cookie (scale goes 1.0 -> 1 + value).
const double outerBreathAmplitude = 0.03;

/// Largest possible outer cookie diameter relative to the inner cookie.
const double outerCookieMaxScale = outerScale * (1 + outerBreathAmplitude);

/// Duration of one outer breathing cycle.
const Duration outerBreathDuration = Duration(seconds: 7);

/// Opacity of the outer cookie in dark mode so it stays subtle but visible.
const double outerCookieDarkOpacity = 0.35;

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

/// Long-lived animation state for the onboarding shape.
///
/// Held by the onboarding screen (not by the shape widget) so the rotation,
/// breathing and morph controllers survive the page AnimatedSwitcher disposing
/// and recreating its children.
class CookieMotion {
  CookieMotion(this.vsync)
    : rotation = AnimationController(
        vsync: vsync,
        duration: const Duration(seconds: 24),
      )..repeat(),
      breathe = AnimationController(
        vsync: vsync,
        duration: const Duration(seconds: 3),
      )..repeat(reverse: true),
      morph = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: 500),
      );

  final TickerProvider vsync;
  final AnimationController rotation;
  final AnimationController breathe;
  final AnimationController morph;

  ShapeRadii displayed = cookieRadii();
  ShapeRadii from = cookieRadii();
  ShapeRadii target = cookieRadii();

  void morphTo(ShapeRadii next) {
    if (next == target) return;
    from = displayed;
    target = next;
    morph
      ..reset()
      ..forward();
  }

  ShapeRadii currentRadii() =>
      from.lerpTo(target, Curves.easeInOutCubic.transform(morph.value));

  void dispose() {
    rotation.dispose();
    breathe.dispose();
    morph.dispose();
  }
}

/// A larger cookie drawn behind the hero. Reuses [CookiePainter] and the
/// hero's radii, rotates the opposite way and breathes gently.
class _OuterCookie extends StatefulWidget {
  const _OuterCookie({
    required this.radii,
    required this.size,
    required this.color,
  });

  final ShapeRadii radii;
  final double size;
  final Color color;

  @override
  State<_OuterCookie> createState() => _OuterCookieState();
}

class _OuterCookieState extends State<_OuterCookie>
    with TickerProviderStateMixin {
  late final AnimationController _rotation = AnimationController(
    vsync: this,
    duration: outerRotationDuration,
  );
  late final AnimationController _breathe = AnimationController(
    vsync: this,
    duration: outerBreathDuration,
  );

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
    final size = widget.size * outerScale;
    final reduceMotion =
        MediaQuery.disableAnimationsOf(context) ||
        !enableContinuousOnboardingMotion;
    final shape = AspectRatio(
      aspectRatio: 1,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: CookiePainter(
            radii: widget.radii,
            color: widget.color,
            repaint: reduceMotion ? null : _rotation,
          ),
        ),
      ),
    );
    Widget child = shape;
    if (!reduceMotion) {
      child = AnimatedBuilder(
        animation: _breathe,
        child: child,
        builder: (context, child) => Transform.scale(
          scale: 1 + outerBreathAmplitude * _breathe.value,
          child: child,
        ),
      );
      child = AnimatedBuilder(
        animation: _rotation,
        child: child,
        builder: (context, child) => Transform.rotate(
          // Negative angle: opposite direction to the hero.
          angle: -_rotation.value * math.pi * 2,
          child: child,
        ),
      );
    }
    return RepaintBoundary(child: child);
  }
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
    this.motion,
  });

  final ShapeRadii radii;
  final Widget icon;
  final double size;

  /// Change this to crossfade the icon when the page changes.
  final Object? iconKey;

  /// Optional long-lived controllers. When supplied, they are not disposed by
  /// this widget, so rotation survives page changes.
  final CookieMotion? motion;

  @override
  State<AnimatedCookie> createState() => _AnimatedCookieState();
}

class _AnimatedCookieState extends State<AnimatedCookie>
    with TickerProviderStateMixin {
  late final AnimationController _rotation =
      widget.motion?.rotation ??
            AnimationController(
              vsync: this,
              duration: const Duration(seconds: 24),
            )
        ..repeat();
  late final AnimationController _breathe =
      widget.motion?.breathe ??
            AnimationController(
              vsync: this,
              duration: const Duration(seconds: 3),
            )
        ..repeat(reverse: true);

  /// Gentle vertical float for the whole badge. Calm and slow: one cycle in
  /// six seconds, three pixels up and down.
  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  )..repeat(reverse: true);

  bool get _ownsControllers => widget.motion == null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !enableContinuousOnboardingMotion) {
      _rotation.stop();
      _breathe.stop();
      _float.stop();
      _rotation.value = 0;
      _breathe.value = 0;
      _float.value = 0;
    } else {
      if (!_rotation.isAnimating) _rotation.repeat();
      if (!_breathe.isAnimating) _breathe.repeat(reverse: true);
      if (!_float.isAnimating) _float.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _float.dispose();
    if (_ownsControllers) {
      _rotation.dispose();
      _breathe.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = OnboardingPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final outerColor = scheme.brightness == Brightness.dark
        ? scheme.primary.withValues(alpha: outerCookieDarkOpacity)
        : scheme.primaryContainer;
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
    final badge = SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          OverflowBox(
            alignment: Alignment.center,
            minWidth: widget.size * outerScale,
            maxWidth: widget.size * outerScale,
            minHeight: widget.size * outerScale,
            maxHeight: widget.size * outerScale,
            child: _OuterCookie(
              radii: widget.radii,
              size: widget.size,
              color: outerColor,
            ),
          ),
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
    );
    return RepaintBoundary(
      child: Semantics(
        container: true,
        excludeSemantics: true,
        child: reduceMotion
            ? badge
            : AnimatedBuilder(
                animation: _float,
                child: badge,
                builder: (context, child) => Transform.translate(
                  offset: Offset(0, -3 * _float.value),
                  child: child,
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
    this.motion,
  });

  final ShapeRadii radii;
  final Widget icon;
  final double size;

  /// Long-lived controllers supplied by the onboarding screen. When omitted
  /// this widget owns its own, which is fine for isolated previews/tests.
  final CookieMotion? motion;

  @override
  State<AnimatedShapeMorph> createState() => _AnimatedShapeMorphState();
}

class _AnimatedShapeMorphState extends State<AnimatedShapeMorph>
    with SingleTickerProviderStateMixin {
  static const Duration _morphDuration = Duration(milliseconds: 500);

  late final AnimationController _ownedMorph = AnimationController(
    vsync: this,
    duration: _morphDuration,
  );
  AnimationController get _morph => widget.motion?.morph ?? _ownedMorph;
  bool get _ownsMorph => widget.motion == null;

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
    final motion = widget.motion;
    if (motion != null) {
      _from = motion.from;
      _target = motion.target;
      _displayed = motion.displayed;
    }
  }

  void _onMorphTick() {
    final next = _from.lerpTo(
      _target,
      Curves.easeInOutCubic.transform(_morph.value),
    );
    if (next != _displayed) {
      setState(() => _displayed = next);
      widget.motion?.displayed = next;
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
    final motion = widget.motion;
    if (motion != null) {
      motion.from = _from;
      motion.target = _target;
    }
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
    _morph.removeListener(_onMorphTick);
    if (_ownsMorph) _morph.dispose();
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
      motion: widget.motion,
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
