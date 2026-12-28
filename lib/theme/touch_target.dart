import 'package:flutter/material.dart';

import 'breakpoints.dart';

/// The Material 3 minimum touch target, in density independent pixels.
const double kMinTouchTarget = 48;

/// Visual diameter of a circular selection action on [sizeClass].
///
/// Compact windows use a 65dp icon button while the theme's padded tap
/// target keeps at least a 48dp touch area. Larger windows keep a 60dp or
/// 70dp button so the row does not crowd the grid on tablets.
double selectionActionSize(WindowSizeClass sizeClass) => switch (sizeClass) {
  WindowSizeClass.compact => 65,
  WindowSizeClass.medium => 60,
  WindowSizeClass.expanded => 70,
};

/// Glyph size that scales with [selectionActionSize].
double selectionActionIconSize(WindowSizeClass sizeClass) =>
    selectionActionSize(sizeClass) / 2;

/// Space between selection action buttons, scaled with their size.
double selectionActionGap(WindowSizeClass sizeClass) =>
    selectionActionSize(sizeClass) / 6;

/// Gives [child] a hit box of at least 48 by 48 without changing how the
/// visible element is drawn.
///
/// M3 allows a visual element smaller than 48 as long as the tappable area
/// clears the minimum. Use this around a small GestureDetector or InkWell
/// instead of making the icon or text itself larger.
Widget withMinTouchTarget(Widget child) => ConstrainedBox(
  constraints: const BoxConstraints(
    minWidth: kMinTouchTarget,
    minHeight: kMinTouchTarget,
  ),
  child: child,
);
