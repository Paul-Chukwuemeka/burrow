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
  final Color? color;
  final double elevation;
  final Clip clipBehavior;
  final ValueChanged<bool>? onHighlightChanged;

  @override
  State<PressMorphSurface> createState() => _PressMorphSurfaceState();
}

class _PressMorphSurfaceState extends State<PressMorphSurface> {
  bool _pressed = false;

  void _handleHighlight(bool value) {
    if (mounted && value != _pressed) {
      setState(() => _pressed = value);
    }
    widget.onHighlightChanged?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final shape = _pressed
        ? (widget.pressedShape ?? ExpressiveButtons.pressedShapeFor(widget.restShape))
        : widget.restShape;
    return Material(
      color: widget.color ?? Colors.transparent,
      elevation: widget.elevation,
      shape: shape,
      clipBehavior: widget.clipBehavior,
      animationDuration: motionDuration(context, MotionTokens.spatialFast),
      child: InkWell(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        customBorder: shape,
        onHighlightChanged: _handleHighlight,
        child: widget.builder(context, shape, _pressed),
      ),
    );
  }
}
