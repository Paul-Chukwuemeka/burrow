import 'package:flutter/material.dart';

import '../theme/motion.dart';
import '../theme/touch_target.dart';

/// A 48x48 icon button whose shape morphs from a circle to a squircle while
/// pressed.
///
/// The reader chrome mixes circles and full pills. This button owns the circle
/// half of that language: a tonal container at rest, a filled container for the
/// one emphasized action, and a square-ish squircle for the moment of press.
class ReaderCircleButton extends StatefulWidget {
  const ReaderCircleButton({
    super.key,
    required this.icon,
    required this.label,
    this.onPressed,
    this.filled = false,
    this.selected = false,
    this.flat = false,
  });

  final Widget icon;

  /// Tooltip and semantics label. Kept short because it doubles as the
  /// accessible name.
  final String label;

  final VoidCallback? onPressed;

  /// Use the strongest button treatment (primary container) for the one
  /// emphasized action in a region.
  final bool filled;

  /// Use the selected container treatment for toggle actions such as the
  /// bookmark.
  final bool selected;

  /// Draw no tonal container or outline, only the icon and its state layer.
  /// Used for icon buttons that sit inside another pill, where a nested
  /// container would read as a second control.
  final bool flat;

  @override
  State<ReaderCircleButton> createState() => _ReaderCircleButtonState();
}

class _ReaderCircleButtonState extends State<ReaderCircleButton> {
  static const Duration _pressDuration = Duration(milliseconds: 150);
  static const double _restRadius = 24;
  static const double _pressedRadius = 16;

  bool _pressed = false;

  Color _background(ColorScheme scheme) {
    if (widget.flat) return Colors.transparent;
    if (widget.onPressed == null) {
      return scheme.surfaceContainerHighest.withValues(alpha: 0.38);
    }
    if (widget.filled) {
      return scheme.primary.withValues(alpha: 0.88);
    }
    if (widget.selected) {
      return scheme.primaryContainer.withValues(alpha: 0.88);
    }
    return scheme.secondaryContainer.withValues(alpha: 0.88);
  }

  Color _foreground(ColorScheme scheme) {
    if (widget.flat) {
      return widget.onPressed == null
          ? scheme.onSurface.withValues(alpha: 0.38)
          : scheme.onSurfaceVariant;
    }
    if (widget.onPressed == null) {
      return scheme.onSurface.withValues(alpha: 0.38);
    }
    if (widget.filled) return scheme.onPrimary;
    if (widget.selected) return scheme.onPrimaryContainer;
    return scheme.onSecondaryContainer;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = motionDuration(context, _pressDuration);
    return Semantics(
      button: true,
      enabled: widget.onPressed != null,
      selected: widget.selected ? true : null,
      label: widget.label,
      child: Tooltip(
        message: widget.label,
        excludeFromSemantics: true,
        child: SizedBox(
          width: kMinTouchTarget,
          height: kMinTouchTarget,
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: _pressed ? _pressedRadius : _restRadius),
            duration: duration,
            curve: Curves.easeOut,
            builder: (context, radius, child) {
              final side = widget.flat
                  ? BorderSide.none
                  : BorderSide(
                      color: scheme.outlineVariant.withValues(alpha: 0.5),
                    );
              final shape = radius >= _restRadius - 0.1
                  ? CircleBorder(side: side)
                  : RoundedSuperellipseBorder(
                      borderRadius: BorderRadius.circular(radius),
                      side: side,
                    );
              return Material(
                color: _background(scheme),
                shape: shape,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  customBorder: shape,
                  onTap: widget.onPressed,
                  onHighlightChanged: (value) {
                    if (_pressed == value) return;
                    setState(() => _pressed = value);
                  },
                  child: Center(
                    child: IconTheme.merge(
                      data: IconThemeData(color: _foreground(scheme)),
                      child: widget.icon,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
