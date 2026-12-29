import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/component_tokens.dart';
import '../theme/motion.dart';
import 'press_morph.dart';

/// One segment of the library toolbar's connected control group.
///
/// The caller supplies the segment's [corners] so the group can keep the
/// positional radii of an M3 Expressive connected button group: a pill on the
/// outer leading edge, tight corners where segments meet, and a pill on the
/// outer trailing edge.
class LibraryControlButton extends StatelessWidget {
  const LibraryControlButton({
    super.key,
    required this.icon,
    required this.onTap,
    required this.corners,
    this.label,
    this.active = false,
    this.morphActive = false,
    this.semanticsLabel,
  });

  final IconData icon;
  final VoidCallback onTap;
  final BorderRadiusGeometry corners;
  final String? label;
  final bool active;

  /// Keeps the morph shape while a popup or sheet opened by this segment is
  /// visible, without changing its selected styling.
  final bool morphActive;
  final String? semanticsLabel;

  /// Label style shared by the rendered text and the group's width
  /// measurement, so the wrap threshold matches what is drawn.
  static const TextStyle labelStyle = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
    height: 1.1,
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = active
        ? scheme.secondaryContainer
        : scheme.surfaceContainerHighest;
    final foreground = active
        ? scheme.onSecondaryContainer
        : scheme.onSurfaceVariant;
    final text = label;
    final semantics = semanticsLabel ?? label ?? '';

    final button = Semantics(
      button: true,
      selected: active,
      label: semantics,
      excludeSemantics: true,
      child: PressMorphSurface(
        onTap: onTap,
        active: active || morphActive,
        restShape: RoundedRectangleBorder(borderRadius: corners),
        builder: (context, shape, pressed) => AnimatedContainer(
          duration: motionDuration(context, MotionTokens.effectsFast),
          curve: MotionTokens.effectsCurve,
          constraints: const BoxConstraints(
            minHeight: BurrowComponents.libraryControlHeight,
            minWidth: BurrowComponents.libraryControlIconOnlyWidth,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: BurrowComponents.libraryControlPadding,
          ),
          decoration: BoxDecoration(color: background),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: text == null
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              Icon(
                icon,
                size: BurrowComponents.libraryControlIconSize,
                color: foreground,
              ),
              if (text != null) ...[
                const SizedBox(width: BurrowComponents.libraryControlLabelGap),
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: LibraryControlGroup.maxLabelWidth,
                    ),
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: labelStyle.copyWith(color: foreground),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    return text == null && semantics.isNotEmpty
        ? Tooltip(message: semantics, child: button)
        : button;
  }
}

/// The library toolbar's three connected segments: sort, layout and filter.
///
/// The group measures its labels with the active text scaler and swaps to
/// uniform [BurrowComponents.libraryControlWrapped] corners as soon as the
/// three segments would not fit on one line. Measuring first avoids a
/// post-frame rebuild and keeps the corner switch exactly at the wrap point.
class LibraryControlGroup extends StatelessWidget {
  const LibraryControlGroup({
    super.key,
    required this.sortLabel,
    required this.sortIcon,
    required this.onSort,
    this.layoutLabel,
    this.layoutIcon,
    this.onLayout,
    required this.filterActiveCount,
    required this.onFilter,
    this.sortKey,
    this.sortOpen = false,
    this.filterOpen = false,
  });

  final String sortLabel;
  final IconData sortIcon;
  final VoidCallback onSort;
  final String? layoutLabel;
  final IconData? layoutIcon;
  final VoidCallback? onLayout;
  final int filterActiveCount;
  final VoidCallback onFilter;
  final Key? sortKey;
  final bool sortOpen;
  final bool filterOpen;

  /// Cap on a single label's measured and rendered width.
  static const double maxLabelWidth = 200;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wrapped = !_fitsOnOneLine(context, constraints.maxWidth);
        final filterActive = filterActiveCount > 0;
        final showLayout = onLayout != null;

        final leading = wrapped
            ? _all(BurrowComponents.libraryControlWrapped)
            : const BorderRadiusDirectional.only(
                topStart: Radius.circular(BurrowComponents.libraryControlPill),
                bottomStart: Radius.circular(
                  BurrowComponents.libraryControlPill,
                ),
                topEnd: Radius.circular(BurrowComponents.libraryControlTight),
                bottomEnd: Radius.circular(
                  BurrowComponents.libraryControlTight,
                ),
              );
        final middle = _all(
          wrapped
              ? BurrowComponents.libraryControlWrapped
              : BurrowComponents.libraryControlTight,
        );
        final trailing = wrapped
            ? _all(BurrowComponents.libraryControlWrapped)
            : BorderRadiusDirectional.only(
                topStart: Radius.circular(
                  filterActive
                      ? BurrowComponents.libraryControlActive
                      : BurrowComponents.libraryControlTight,
                ),
                bottomStart: Radius.circular(
                  filterActive
                      ? BurrowComponents.libraryControlActive
                      : BurrowComponents.libraryControlTight,
                ),
                topEnd: const Radius.circular(
                  BurrowComponents.libraryControlPill,
                ),
                bottomEnd: const Radius.circular(
                  BurrowComponents.libraryControlPill,
                ),
              );

        return Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: BurrowComponents.libraryControlGap,
          runSpacing: BurrowComponents.libraryControlLabelGap,
          children: [
            LibraryControlButton(
              key: sortKey,
              icon: sortIcon,
              label: sortLabel,
              corners: leading,
              onTap: onSort,
              morphActive: sortOpen,
              semanticsLabel: 'Sort by $sortLabel',
            ),
            if (showLayout)
              LibraryControlButton(
                icon: layoutIcon!,
                label: layoutLabel,
                corners: middle,
                onTap: onLayout!,
                semanticsLabel: '$layoutLabel view',
              ),
            LibraryControlButton(
              icon: Icons.filter_list,
              corners: trailing,
              active: filterActive,
              morphActive: filterOpen,
              onTap: onFilter,
              semanticsLabel:
                  'Filters${filterActive ? ' ($filterActiveCount active)' : ''}',
            ),
          ],
        );
      },
    );
  }

  static BorderRadiusGeometry _all(double radius) =>
      BorderRadius.circular(radius);

  /// True when the three segments plus their two gaps fit in [maxWidth].
  bool _fitsOnOneLine(BuildContext context, double maxWidth) {
    if (!maxWidth.isFinite) return true;
    final showLayout = onLayout != null;
    final total =
        _labelSegmentWidth(context, sortLabel) +
        (showLayout ? _labelSegmentWidth(context, layoutLabel!) : 0) +
        BurrowComponents.libraryControlIconOnlyWidth +
        BurrowComponents.libraryControlGap * (showLayout ? 2 : 1);
    return total <= maxWidth;
  }

  double _labelSegmentWidth(BuildContext context, String label) {
    final width =
        BurrowComponents.libraryControlPadding * 2 +
        BurrowComponents.libraryControlIconSize +
        BurrowComponents.libraryControlLabelGap +
        _labelWidth(context, label);
    return math.max(width, BurrowComponents.libraryControlIconOnlyWidth);
  }

  double _labelWidth(BuildContext context, String label) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: DefaultTextStyle.of(
          context,
        ).style.merge(LibraryControlButton.labelStyle),
      ),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      maxLines: 1,
      ellipsis: '\u2026',
    )..layout(maxWidth: maxLabelWidth);
    return math.min(painter.width, maxLabelWidth);
  }
}
