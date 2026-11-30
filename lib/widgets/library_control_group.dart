import 'package:flutter/material.dart';

import '../theme/component_tokens.dart';
import '../theme/touch_target.dart';
import 'pill_chip.dart';

/// The three list controls shown on the Books tab: filters, sort and layout.
///
/// They share one pill surface so the relationship between them is visible
/// and the group keeps a single footprint in the content header. The filter
/// segment leads with an icon only, matching the compact control style, while
/// sort and layout keep a glyph and a label like their standalone chip form.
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

  /// Anchor for the sort popup, kept so the menu opens under its segment.
  final Key? sortChipKey;
  final VoidCallback onSortTap;

  final String layoutLabel;
  final IconData layoutIcon;
  final VoidCallback onLayoutTap;

  static const double _slot = 18;
  static const double _gap = 4;
  static const double _filterWidth = 52;
  static const double _dividerWidth = 1;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final filtersActive = activeFilterCount > 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        // The two labels are measured with the inherited text scaler. When
        // accessibility text is large, cap them to the space left after the
        // fixed segments so the whole group stays on one line.
        final sortLabelWidth = measurePillLabelWidth(context, sortLabel);
        final layoutLabelWidth = measurePillLabelWidth(context, layoutLabel);
        final fixedWidth =
            _filterWidth + 2 * _dividerWidth + 2 * (_slot + _gap);
        final available = constraints.maxWidth - fixedWidth;
        final measured = sortLabelWidth + layoutLabelWidth;
        final factor = (available < measured && measured > 0)
            ? (available / measured).clamp(0.0, 1.0)
            : 1.0;
        final sortWidth = sortLabelWidth * factor;
        final layoutWidth = layoutLabelWidth * factor;

        return Semantics(
          container: true,
          child: Material(
            color: scheme.surfaceContainerHighest,
            shape: BurrowComponents.chipShape,
            clipBehavior: Clip.antiAlias,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _filterSegment(context, scheme, filtersActive),
                const _SegmentDivider(),
                _labelledSegment(
                  context: context,
                  scheme: scheme,
                  segmentKey: sortChipKey,
                  label: sortLabel,
                  labelWidth: sortWidth,
                  icon: sortIcon,
                  onTap: onSortTap,
                  semanticsLabel: 'Sort by $sortLabel',
                ),
                const _SegmentDivider(),
                _labelledSegment(
                  context: context,
                  scheme: scheme,
                  label: layoutLabel,
                  labelWidth: layoutWidth,
                  icon: layoutIcon,
                  onTap: onLayoutTap,
                  semanticsLabel: '$layoutLabel view',
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _filterSegment(BuildContext context, ColorScheme scheme, bool active) {
    final foreground = active
        ? scheme.onPrimaryContainer
        : scheme.onSurfaceVariant;
    return Semantics(
      button: true,
      label: 'Filters${active ? ' ($activeFilterCount active)' : ''}',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: active ? scheme.primaryContainer : Colors.transparent,
        ),
        child: withMinTouchTarget(
          SizedBox(
            width: _filterWidth,
            child: InkWell(
              onTap: onFilterTap,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(Icons.tune_rounded, size: 20, color: foreground),
                  if (active)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '$activeFilterCount',
                          style: TextStyle(
                            color: scheme.onPrimary,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            height: 1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _labelledSegment({
    required BuildContext context,
    required ColorScheme scheme,
    Key? segmentKey,
    required String label,
    required double labelWidth,
    required IconData icon,
    required VoidCallback onTap,
    required String semanticsLabel,
  }) {
    final foreground = scheme.onSurfaceVariant;
    final width = _slot + _gap + labelWidth;
    return Semantics(
      key: segmentKey,
      button: true,
      label: semanticsLabel,
      child: withMinTouchTarget(
        SizedBox(
          width: width,
          child: InkWell(
            onTap: onTap,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                SizedBox(
                  width: _slot,
                  child: Icon(icon, size: 16, color: foreground),
                ),
                SizedBox(
                  width: labelWidth,
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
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

class _SegmentDivider extends StatelessWidget {
  const _SegmentDivider();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 1,
      height: kMinTouchTarget,
      child: Center(
        child: Container(
          width: 1,
          height: 20,
          color: scheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
    );
  }
}
