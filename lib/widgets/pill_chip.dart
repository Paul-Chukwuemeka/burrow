import 'package:flutter/material.dart';

import '../theme/component_tokens.dart';
import '../theme/motion.dart';

/// A compact Material filter chip used for filter and sort controls.
///
/// The leading check sits inside a permanently reserved inset instead of an
/// avatar slot, so selecting a chip never changes its width or moves its
/// label. Unselected chips keep the same inset and centre their label.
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

  static const double _glyphLeft = 6;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final effects = AnimationStyle(
      duration: motionDuration(context, MotionTokens.effectsFast),
      curve: MotionTokens.effectsCurve,
      reverseDuration: motionDuration(context, MotionTokens.effectsFast),
      reverseCurve: MotionTokens.effectsCurve,
    );

    final Widget? glyph;
    if (selected) {
      glyph = Icon(Icons.check, size: 14, color: scheme.onSecondaryContainer);
    } else if (icon != null) {
      glyph = Icon(icon, size: 16, color: scheme.onSurfaceVariant);
    } else {
      glyph = null;
    }

    final chip = FilterChip(
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      // Full pill chips. The face stays compact inside the 48dp tap target.
      shape: BurrowComponents.chipShape,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      // Symmetric inset: 12dp outer + 12dp label padding on each side. The
      // glyph is painted over the left inset, so it never affects geometry.
      labelPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      label: Text(
        label,
        textAlign: TextAlign.center,
        overflow: TextOverflow.ellipsis,
      ),
      // Surface pills with no outline. The selected chip keeps its tonal
      // fill so the check is not the only state cue.
      backgroundColor: scheme.surfaceContainerHighest,
      selectedColor: scheme.secondaryContainer,
      labelStyle: TextStyle(
        fontWeight: FontWeight.w700,
        fontSize: 13,
        letterSpacing: 0.15,
        color: selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
      ),
      side: BorderSide.none,
      chipAnimationStyle: ChipAnimationStyle(
        selectAnimation: effects,
        avatarDrawerAnimation: effects,
      ),
    );

    if (glyph == null) return chip;

    return Stack(
      alignment: Alignment.center,
      children: [
        chip,
        Positioned(
          left: _glyphLeft,
          top: 0,
          bottom: 0,
          child: IgnorePointer(
            child: ExcludeSemantics(child: Center(child: glyph)),
          ),
        ),
      ],
    );
  }
}
