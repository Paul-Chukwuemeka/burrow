import 'package:flutter/material.dart';

import '../theme/burrow_tokens.dart';
import '../theme/component_tokens.dart';
import '../theme/expressive_buttons.dart';
import '../theme/touch_target.dart';
import 'pill_chip.dart';

/// The three list controls shown on the Books tab: filters, sort and layout.
///
/// One tonal capsule holds three different actions, so they read as a single
/// toolbar rather than three floating buttons. The filter is an icon-only
/// action that turns primary-tonal while filters are applied, sort stays quiet
/// as a secondary action, and the layout control carries a secondary-tonal
/// fill because it always names the active view mode.
class LibraryControlGroup extends StatelessWidget {
  const LibraryControlGroup({
    super.key,
    required this.activeFilterCount,
    required this.onFilterTap,
    required this.sortLabel,
    required this.sortIcon,
    this.sortChipKey,
    required this.onSortTap,
    required this.layoutLabel,
    required this.layoutIcon,
    required this.onLayoutTap,
  });

  final int activeFilterCount;
  final VoidCallback onFilterTap;

  final String sortLabel;
  final IconData sortIcon;

  /// Anchor for the sort popup, kept so the menu opens under its control.
  final Key? sortChipKey;
  final VoidCallback onSortTap;

  final String layoutLabel;
  final IconData layoutIcon;
  final VoidCallback onLayoutTap;

  static const double _filterSize = kMinTouchTarget;
  static const double _iconSize = ExpressiveButtons.iconSize;
  static const double _iconGap = 6;
  static const double _segmentPadding = 12;
  static const double _controlGap = 4;
  static const double _containerPadding = 6;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final filtersActive = activeFilterCount > 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Labels follow the inherited text scaler. Cap them to the room left
        // after the fixed parts when accessibility text is large, so all
        // three controls stay on one comfortable row.
        final sortTextWidth = _toolbarLabelWidth(context, sortLabel);
        final layoutTextWidth = _toolbarLabelWidth(context, layoutLabel);
        final fixedWidth =
            _filterSize +
            2 * _controlGap +
            2 * _containerPadding +
            2 * (2 * _segmentPadding + _iconSize + _iconGap);
        final available = constraints.maxWidth - fixedWidth;
        final measured = sortTextWidth + layoutTextWidth;
        final factor = (available < measured && measured > 0)
            ? (available / measured).clamp(0.0, 1.0)
            : 1.0;

        return Semantics(
          container: true,
          child: Material(
            color: scheme.surfaceContainerHigh,
            shape: BurrowComponents.chipShape,
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: _containerPadding,
                vertical: 2,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _filterControl(scheme, filtersActive),
                  const SizedBox(width: _controlGap),
                  _labelledControl(
                    context: context,
                    scheme: scheme,
                    controlKey: sortChipKey,
                    label: sortLabel,
                    labelWidth: sortTextWidth * factor,
                    icon: sortIcon,
                    onTap: onSortTap,
                    semanticsLabel: 'Sort by $sortLabel',
                  ),
                  const SizedBox(width: _controlGap),
                  _labelledControl(
                    context: context,
                    scheme: scheme,
                    label: layoutLabel,
                    labelWidth: layoutTextWidth * factor,
                    icon: layoutIcon,
                    onTap: onLayoutTap,
                    semanticsLabel: '$layoutLabel view',
                    selected: true,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Toolbar labels reserve less width than standalone chips: their leading
  /// icons already identify the action, and this keeps the group compact
  /// without shrinking the touch targets.
  double _toolbarLabelWidth(BuildContext context, String label) =>
      measurePillLabelWidth(
        context,
        label,
        fontSize: BurrowType.labelLarge,
        weight: FontWeight.w600,
        minWidth: 32,
        maxWidth: 120,
      );

  Widget _filterControl(ColorScheme scheme, bool active) {
    return IconButton(
      onPressed: onFilterTap,
      tooltip: active ? 'Filters ($activeFilterCount active)' : 'Filters',
      isSelected: active,
      icon: Badge(
        label: active ? Text('$activeFilterCount') : null,
        isLabelVisible: active,
        backgroundColor: scheme.primary,
        textColor: scheme.onPrimary,
        textStyle: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
        child: const Icon(Icons.tune_rounded, size: _iconSize),
      ),
      style: IconButton.styleFrom(
        minimumSize: const Size(_filterSize, _filterSize),
        maximumSize: const Size(_filterSize, _filterSize),
        padding: EdgeInsets.zero,
        backgroundColor: active ? scheme.primaryContainer : Colors.transparent,
        foregroundColor: active
            ? scheme.onPrimaryContainer
            : scheme.onSurfaceVariant,
      ),
    );
  }

  Widget _labelledControl({
    required BuildContext context,
    required ColorScheme scheme,
    Key? controlKey,
    required String label,
    required double labelWidth,
    required IconData icon,
    required VoidCallback onTap,
    required String semanticsLabel,
    bool selected = false,
  }) {
    final background = selected
        ? scheme.secondaryContainer
        : Colors.transparent;
    final foreground = selected
        ? scheme.onSecondaryContainer
        : scheme.onSurfaceVariant;

    return Semantics(
      key: controlKey,
      button: true,
      label: semanticsLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          minimumSize: const Size(0, kMinTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: _segmentPadding),
          backgroundColor: background,
          foregroundColor: foreground,
          textStyle: const TextStyle(
            fontSize: BurrowType.labelLarge,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(icon, size: _iconSize),
            const SizedBox(width: _iconGap),
            SizedBox(
              width: labelWidth,
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
