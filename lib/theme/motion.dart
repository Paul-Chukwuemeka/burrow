import 'package:flutter/material.dart';

/// Named motion durations by purpose.
///
/// Screens pass one of these through [motionDuration] instead of writing
/// ad-hoc millisecond literals, so reduced motion and pacing stay coherent.
abstract final class MotionTokens {
  /// Quick state feedback: press, hover, selection highlight.
  static const Duration fast = Duration(milliseconds: 120);

  /// Default spatial transition: cards, chips, theme changes, sheets.
  static const Duration standard = Duration(milliseconds: 220);

  /// Larger entrances: menu stagger, splash hand-off, page affordances.
  static const Duration emphasized = Duration(milliseconds: 380);
}

/// True when the platform asks the app to reduce motion.
///
/// Flutter exposes this through [MediaQueryData.disableAnimations]. A missing
/// MediaQuery is treated as "no preference" so callers never throw in tests.
bool shouldReduceMotion(BuildContext context) =>
    MediaQuery.maybeOf(context)?.disableAnimations ?? false;

/// Returns [normal] unless the user asked for reduced motion.
///
/// Reduced motion is implemented by collapsing the duration to zero. That
/// keeps every existing curve and animation in place while making the change
/// instant, which is what accessibility settings ask for.
Duration motionDuration(BuildContext context, Duration normal) =>
    shouldReduceMotion(context) ? Duration.zero : normal;
