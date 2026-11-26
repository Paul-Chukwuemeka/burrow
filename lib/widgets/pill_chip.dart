import 'package:flutter/material.dart';

import '../theme/burrow_tokens.dart';
import '../theme/component_tokens.dart';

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

    return FilterChip(
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      // A compact rounded rectangle with a leading check when selected. The
      // visual face is smaller than the tap target, so chips read like the
      // rest of the filter controls without shrinking the hit box.
      shape: RoundedRectangleBorder(
        borderRadius: Burrow.r(BurrowComponents.chip),
      ),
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
      selectedColor: scheme.secondaryContainer,
      checkmarkColor: scheme.onSecondaryContainer,
      iconTheme: IconThemeData(
        color: selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
      ),
      labelStyle: TextStyle(
        fontWeight: FontWeight.w700,
        fontSize: 13,
        letterSpacing: 0.15,
        color: selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
      ),
      side: BorderSide(
        color: selected
            ? scheme.secondaryContainer
            : scheme.outline.withValues(alpha: 0.6),
      ),
    );
  }
}
