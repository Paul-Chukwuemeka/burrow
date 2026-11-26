import 'package:flutter/material.dart';

import '../theme/component_tokens.dart';
import '../theme/motion.dart';
import 'book_card.dart';

/// A compact Material filter chip used for filter and sort controls.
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
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // A small leading check drawn in the avatar slot. Using an avatar keeps
    // the check at a fixed size instead of scaling it with the chip height.
    final Widget? leading = selected
        ? Icon(Icons.check, size: 14, color: scheme.onSecondaryContainer)
        : icon == null
        ? null
        : Icon(icon, size: 16, color: scheme.onSurfaceVariant);

    final effects = AnimationStyle(
      duration: motionDuration(context, MotionTokens.effectsFast),
      curve: MotionTokens.effectsCurve,
      reverseDuration: motionDuration(context, MotionTokens.effectsFast),
      reverseCurve: MotionTokens.effectsCurve,
    );

    return PressableScale(
      child: FilterChip(
        selected: selected,
        onSelected: (_) => onTap(),
        showCheckmark: false,
        // Full pill chips with a leading check when selected. The visual face
        // stays compact inside the 48dp tap target.
        shape: BurrowComponents.chipShape,
        visualDensity: VisualDensity.standard,
        materialTapTargetSize: MaterialTapTargetSize.padded,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        labelPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        avatar: leading,
        // Keep the leading icon in a tight slot. The chip's default avatar box
        // is as tall as the chip, which leaves a wide gap before the label.
        avatarBoxConstraints: const BoxConstraints.tightFor(
          width: 18,
          height: 18,
        ),
        label: Text(label, overflow: TextOverflow.ellipsis),
        // Surface pills with no outline. The selected chip keeps its tonal
        // fill so the check is not the only state cue.
        backgroundColor: scheme.surfaceContainerHighest,
        selectedColor: scheme.secondaryContainer,
        checkmarkColor: scheme.onSecondaryContainer,
        iconTheme: IconThemeData(
          color: selected
              ? scheme.onSecondaryContainer
              : scheme.onSurfaceVariant,
        ),
        labelStyle: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 13,
          letterSpacing: 0.15,
          color: selected
              ? scheme.onSecondaryContainer
              : scheme.onSurfaceVariant,
        ),
        side: BorderSide.none,
        chipAnimationStyle: ChipAnimationStyle(
          selectAnimation: effects,
          avatarDrawerAnimation: effects,
        ),
      ),
    );
  }
}
