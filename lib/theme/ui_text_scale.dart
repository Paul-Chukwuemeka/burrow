import 'package:flutter/material.dart';

/// Combines Burrow's UI text-size preference with the platform text scaler.
///
/// The app preference multiplies the base font size, then the system scaler
/// applies its own (possibly non-linear) accessibility scaling on top. That
/// keeps a user's Android font-size setting effective even when they also
/// choose a Burrow UI scale, instead of replacing one preference with the
/// other.
TextScaler composeTextScaler(TextScaler system, double appScaleFactor) {
  if (appScaleFactor == 1.0) return system;
  return _ComposedTextScaler(system, appScaleFactor);
}

class _ComposedTextScaler extends TextScaler {
  const _ComposedTextScaler(this.system, this.appScaleFactor);

  final TextScaler system;
  final double appScaleFactor;

  @override
  double scale(double fontSize) => system.scale(fontSize * appScaleFactor);

  @override
  // Required by the TextScaler interface; the deprecated getter only feeds
  // legacy widgets, which is why this adapter avoids it elsewhere.
  // ignore: deprecated_member_use
  double get textScaleFactor => system.textScaleFactor * appScaleFactor;
}
