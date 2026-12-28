import 'package:flutter/material.dart';

import '../theme/breakpoints.dart';
import '../theme/motion.dart';
import '../theme/touch_target.dart';

/// One actuator in a [SelectionActionBar].
class SelectionAction {
  const SelectionAction({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.filled = false,
    this.destructive = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  /// Draws a tonal filled circle behind the icon instead of a bare glyph.
  final bool filled;

  /// Uses the error container colors for a destructive action.
  final bool destructive;
}

/// Floating button group shown above the bottom edge while items are
/// selected, matching the main library and archive toolbars. Slides up on
/// enter and back down on exit.
class SelectionActionBar extends StatelessWidget {
  const SelectionActionBar({
    super.key,
    required this.visible,
    required this.actions,
  });

  final bool visible;
  final List<SelectionAction> actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sizeClass = windowSizeClass(context);
    final actionSize = selectionActionSize(sizeClass);
    final actionIconSize = selectionActionIconSize(sizeClass);
    final actionGap = selectionActionGap(sizeClass);
    final actionConstraints = BoxConstraints(
      minWidth: actionSize,
      minHeight: actionSize,
    );

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: AnimatedSwitcher(
        duration: motionDuration(context, MotionTokens.emphasized),
        switchInCurve: MotionTokens.spatialCurve,
        switchOutCurve: MotionTokens.spatialCurve,
        transitionBuilder: (child, animation) => SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(animation),
          child: FadeTransition(opacity: animation, child: child),
        ),
        child: visible
            ? KeyedSubtree(
                key: const ValueKey('selection-toolbar'),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: SafeArea(
                    top: false,
                    child: Center(
                      heightFactor: 1,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Semantics(
                          container: true,
                          label: 'Selection actions',
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (var i = 0; i < actions.length; i++) ...[
                                if (i > 0) SizedBox(width: actionGap),
                                _buildButton(
                                  actions[i],
                                  scheme,
                                  actionIconSize,
                                  actionConstraints,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              )
            : const SizedBox.shrink(key: ValueKey('selection-toolbar-hidden')),
      ),
    );
  }

  Widget _buildButton(
    SelectionAction action,
    ColorScheme scheme,
    double iconSize,
    BoxConstraints constraints,
  ) {
    final style = action.destructive
        ? IconButton.styleFrom(
            backgroundColor: scheme.errorContainer,
            foregroundColor: scheme.onErrorContainer,
          )
        : null;
    if (action.filled || action.destructive) {
      return IconButton.filledTonal(
        icon: Icon(action.icon),
        iconSize: iconSize,
        tooltip: action.tooltip,
        style: style,
        onPressed: action.onPressed,
        constraints: constraints,
      );
    }
    return IconButton(
      icon: Icon(action.icon),
      iconSize: iconSize,
      tooltip: action.tooltip,
      onPressed: action.onPressed,
      constraints: constraints,
    );
  }
}
