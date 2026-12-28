import 'package:flutter/material.dart';

import '../theme/expressive_buttons.dart';
import '../theme/motion.dart';

typedef PressMorphBuilder =
    Widget Function(BuildContext context, OutlinedBorder shape, bool pressed);

/// A Material surface whose shape tightens while its [InkWell] is pressed.
///
/// Callers keep their own [Semantics], [Tooltip], sizing, and layout. The
/// surface owns the [Material] clip, shape animation, and ink feedback so the
/// press state cancels and restores through the same gesture path as a native
/// button.
class PressMorphSurface extends StatefulWidget {
  const PressMorphSurface({
    super.key,
    required this.onTap,
    required this.builder,
    this.restShape = ExpressiveButtons.restShape,
    this.pressedShape,
    this.active = false,
    this.color,
    this.elevation = 0,
    this.clipBehavior = Clip.antiAlias,
    this.onLongPress,
    this.onHighlightChanged,
  });

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final PressMorphBuilder builder;
  final OutlinedBorder restShape;
  final OutlinedBorder? pressedShape;

  /// Whether the control is in an active or selected state. Active controls
  /// keep the pressed shape until they become inactive.
  final bool active;
  final Color? color;
  final double elevation;
  final Clip clipBehavior;
  final ValueChanged<bool>? onHighlightChanged;

  @override
  State<PressMorphSurface> createState() => _PressMorphSurfaceState();
}

class _PressMorphSurfaceState extends State<PressMorphSurface> {
  bool _pressed = false;
  final Set<int> _pointersDown = {};

  bool get _enabled => widget.onTap != null || widget.onLongPress != null;

  void _handleHighlight(bool value) {
    if (mounted && value != _pressed) {
      setState(() => _pressed = value);
    }
    widget.onHighlightChanged?.call(value);
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (!_enabled || !mounted) return;
    if (_pointersDown.add(event.pointer)) {
      setState(() {});
    }
  }

  void _handlePointerEnd(PointerEvent event) {
    if (!_pointersDown.remove(event.pointer)) return;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final pressedShape =
        widget.pressedShape ??
        ExpressiveButtons.pressedShapeFor(widget.restShape);
    final morphed = _pressed || _pointersDown.isNotEmpty || widget.active;
    final duration = motionDuration(context, MotionTokens.spatialFast);
    final direction = Directionality.maybeOf(context);
    final color = widget.color ?? Colors.transparent;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handlePointerDown,
      onPointerUp: _handlePointerEnd,
      onPointerCancel: _handlePointerEnd,
      child: Material(
        color: Colors.transparent,
        elevation: widget.elevation,
        clipBehavior: Clip.none,
        animationDuration: duration,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: morphed ? 1 : 0),
          duration: duration,
          curve: Curves.fastOutSlowIn,
          builder: (context, progress, _) {
            final OutlinedBorder shape;
            if (progress <= 0) {
              shape = widget.restShape;
            } else if (progress >= 1) {
              shape = pressedShape;
            } else {
              shape =
                  ShapeBorder.lerp(widget.restShape, pressedShape, progress)
                      as OutlinedBorder;
            }
            return InkWell(
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              customBorder: shape,
              onHighlightChanged: _handleHighlight,
              child: Ink(
                decoration: ShapeDecoration(color: color, shape: shape),
                child: ClipPath(
                  clipper: ShapeBorderClipper(
                    shape: shape,
                    textDirection: direction,
                  ),
                  clipBehavior: widget.clipBehavior,
                  child: widget.builder(context, shape, morphed),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
