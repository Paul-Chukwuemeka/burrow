import 'package:flutter/physics.dart';

/// Spring roles for library multi-select state changes.
abstract final class SelectionSprings {
  /// Spatial selection spring: slight overshoot, settles quickly.
  static final SpringDescription selection = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 420,
    ratio: 0.8,
  );
}
