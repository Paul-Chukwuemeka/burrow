import 'package:flutter/material.dart';

import '../theme/expressive_buttons.dart';
import '../theme/motion.dart';

class _DefaultFabHeroTag {
  const _DefaultFabHeroTag();
}

/// A floating action button whose shape follows the shared press morph.
///
/// [RawMaterialButton] is the same Material primitive Flutter's
/// [FloatingActionButton] uses. It exposes [onHighlightChanged] and a
/// configurable shape animation duration, so the FAB keeps native ink,
/// semantics, and tooltip behavior while respecting reduced motion.
class ExpressiveFab extends StatefulWidget {
  const ExpressiveFab({
    super.key,
    required this.onPressed,
    required this.child,
    this.tooltip,
    this.heroTag = defaultHeroTag,
    this.backgroundColor,
    this.foregroundColor,
    this.elevation = 6,
  }) : isExtended = false,
       extendedLabel = null;

  const ExpressiveFab.extended({
    super.key,
    required this.onPressed,
    required Widget icon,
    required Widget label,
    this.tooltip,
    this.heroTag = defaultHeroTag,
    this.backgroundColor,
    this.foregroundColor,
    this.elevation = 6,
  }) : child = icon,
       extendedLabel = label,
       isExtended = true;

  static const Object defaultHeroTag = _DefaultFabHeroTag();

  final VoidCallback? onPressed;
  final Widget child;
  final Widget? extendedLabel;
  final String? tooltip;
  final Object? heroTag;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final double elevation;
  final bool isExtended;

  @override
  State<ExpressiveFab> createState() => _ExpressiveFabState();
}

class _ExpressiveFabState extends State<ExpressiveFab> {
  bool _pressed = false;
  final Set<int> _pointersDown = {};

  void _handleHighlight(bool value) {
    if (mounted && value != _pressed) {
      setState(() => _pressed = value);
    }
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (widget.onPressed == null || !mounted) return;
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fabTheme = theme.floatingActionButtonTheme;
    final background =
        widget.backgroundColor ??
        fabTheme.backgroundColor ??
        scheme.primaryContainer;
    final foreground =
        widget.foregroundColor ??
        fabTheme.foregroundColor ??
        scheme.onPrimaryContainer;
    final held = _pressed || _pointersDown.isNotEmpty;
    final shape = held
        ? ExpressiveButtons.pressedShapeFor(ExpressiveButtons.restShape)
        : ExpressiveButtons.restShape;
    final labelStyle = (theme.textTheme.labelLarge ?? const TextStyle())
        .copyWith(color: foreground);

    final child = widget.isExtended
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              widget.child,
              const SizedBox(width: 8),
              widget.extendedLabel!,
            ],
          )
        : widget.child;

    Widget result = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handlePointerDown,
      onPointerUp: _handlePointerEnd,
      onPointerCancel: _handlePointerEnd,
      child: RawMaterialButton(
        onPressed: widget.onPressed,
        onHighlightChanged: _handleHighlight,
        elevation: widget.elevation,
        focusElevation: widget.elevation,
        hoverElevation: widget.elevation + 2,
        highlightElevation: widget.elevation,
        disabledElevation: widget.elevation,
        constraints: widget.isExtended
            ? const BoxConstraints.tightFor(height: 56)
            : const BoxConstraints.tightFor(width: 56, height: 56),
        padding: widget.isExtended
            ? const EdgeInsetsDirectional.only(start: 18, end: 20)
            : EdgeInsets.zero,
        fillColor: background,
        textStyle: labelStyle,
        shape: shape,
        animationDuration: motionDuration(context, MotionTokens.spatialFast),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );

    if (widget.tooltip != null) {
      result = Tooltip(message: widget.tooltip!, child: result);
    }
    if (widget.heroTag != null) {
      result = Hero(tag: widget.heroTag!, child: result);
    }
    return MergeSemantics(child: result);
  }
}
