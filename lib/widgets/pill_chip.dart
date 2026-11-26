import 'package:flutter/material.dart';

import '../theme/component_tokens.dart';
import '../theme/motion.dart';

/// A compact filter chip built as an M3-style custom surface.
///
/// The native chip sizes its label intrinsically and cannot spread a check and
/// title across the face. This keeps the same semantics and native ink
/// feedback, but uses an explicit row so the check and label can sit around
/// each other. The leading slot is always present, so selection never reflows.
class PillChip extends StatelessWidget {
  const PillChip({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.icon,
  });

  final String label;
  final VoidCallback onTap;
  final bool selected;

  /// Optional leading glyph shown while unselected, for sort and layout
  /// chips. It is replaced by the check when selected.
  final IconData? icon;

  static const double _slot = 18;
  static const double _gap = 4;
  static const double _minLabelWidth = 48;
  static const double _maxLabelWidth = 288;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = selected
        ? scheme.secondaryContainer
        : scheme.surfaceContainerHighest;
    final foreground = selected
        ? scheme.onSecondaryContainer
        : scheme.onSurfaceVariant;

    final Widget? glyph;
    if (selected) {
      glyph = Icon(Icons.check, size: 14, color: foreground);
    } else if (icon != null) {
      glyph = Icon(icon, size: 16, color: foreground);
    } else {
      glyph = null;
    }

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        shape: BurrowComponents.chipShape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: AnimatedContainer(
            duration: motionDuration(context, MotionTokens.effectsFast),
            curve: MotionTokens.effectsCurve,
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: _slot,
                  height: _slot,
                  child: Center(child: glyph ?? const SizedBox.shrink()),
                ),
                const SizedBox(width: _gap),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: _minLabelWidth,
                    maxWidth: _maxLabelWidth,
                  ),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      letterSpacing: 0.15,
                      color: foreground,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
