import 'package:flutter/physics.dart';

/// Spring descriptions for chip press feedback.
///
/// These are a Burrow adaptation of the M3 Expressive spring roles: the
/// press-in is a fast effects spring with no overshoot, and the release is a
/// default spatial spring that carries momentum and overshoots slightly.
///
/// The numeric values are not an official Flutter MotionScheme. They are
/// kept here so they are named, tunable in one place, and clearly custom.
abstract final class ChipSprings {
  /// Fast, critically damped: contract under the finger without bouncing.
  static final SpringDescription pressIn =
      SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: 3800,
        ratio: 1.0,
      );

  /// Default spatial: returns to rest with a small, bounded overshoot.
  static final SpringDescription release =
      SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: 380,
        ratio: 0.7,
      );
}
