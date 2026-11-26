import 'package:flutter/material.dart';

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
    return FilterChip(
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: true,
      // Pin the chip's geometry instead of inheriting the ambient ChipTheme.
      // Material's default chip is 32dp tall before theme padding, which can
      // fall below the 48dp touch minimum. These values make the actual
      // Material surface 48dp tall in every theme.
      visualDensity: VisualDensity.standard,
      padding: EdgeInsets.zero,
      labelPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      avatar: icon == null ? null : Icon(icon, size: 18),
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
        color: selected
            ? scheme.onSecondaryContainer
            : scheme.onSurfaceVariant,
      ),
      side: BorderSide(
        color: selected ? scheme.secondaryContainer : scheme.outline,
      ),
    );
  }
}
