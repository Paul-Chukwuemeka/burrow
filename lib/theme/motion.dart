import 'package:flutter/material.dart';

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
