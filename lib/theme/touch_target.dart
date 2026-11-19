import 'package:flutter/material.dart';

/// The Material 3 minimum touch target, in density independent pixels.
const double kMinTouchTarget = 48;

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
