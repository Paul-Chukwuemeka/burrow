import 'package:flutter/material.dart';

import '../theme/component_tokens.dart';
import '../theme/motion.dart';

/// A compact Material filter chip used for filter and sort controls.
///
/// The leading avatar slot is always present. An unselected chip holds an
/// invisible placeholder there; a selected chip shows the check. This keeps
/// chip widths fixed and the label centred in both states.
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

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final effects = AnimationStyle(
      duration: motionDuration(context, MotionTokens.effectsFast),
      curve: MotionTokens.effectsCurve,
      reverseDuration: motionDuration(context, MotionTokens.effectsFast),
      reverseCurve: MotionTokens.effectsCurve,
    );

    final Widget leading;
    if (selected) {
      leading = Icon(Icons.check, size: 14, color: scheme.onSecondaryContainer);
    } else if (icon != null) {
      leading = Icon(icon, size: 16, color: scheme.onSurfaceVariant);
    } else {
      leading = const SizedBox(width: _slot, height: _slot);
    }

    return FilterChip(
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      // Full pill chips. The face stays compact inside the 48dp tap target.
      shape: BurrowComponents.chipShape,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      // Left inset: 12 outer + 18 avatar + 4 label. Right inset: 12 + 22,
      // so the label stays centred whether the slot shows a check or nothing.
      labelPadding: const EdgeInsets.only(
        left: 4,
        right: 22,
        top: 2,
        bottom: 2,
      ),
      avatar: leading,
      avatarBoxConstraints: const BoxConstraints.tightFor(
        width: _slot,
        height: _slot,
      ),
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
  }
}
