import 'dart:math' as math;

/// Number of sampled points in each onboarding polar shape.
const int kCookieSamples = 360;

/// One onboarding shape: [kCookieSamples] radii in the range (0, 1],
/// multiplied by the widget radius at paint time.
///
/// Keeping shapes as radius lists lets a page change lerp them element by
/// element instead of trying to morph two Path objects.
class ShapeRadii extends Iterable<double> {
  const ShapeRadii(this._values) : assert(_values.length == kCookieSamples);

  final List<double> _values;

  /// Builds a radius list from a per-sample function.
  factory ShapeRadii.generate(double Function(int index) f) =>
      ShapeRadii(List<double>.generate(kCookieSamples, f));

  @override
  Iterator<double> get iterator => _values.iterator;

  @override
  int get length => kCookieSamples;

  double operator [](int index) => _values[index];

  /// Element-by-element interpolation used for the page morph.
  ShapeRadii lerpTo(ShapeRadii other, double t) => ShapeRadii(
    List<double>.generate(
      kCookieSamples,
      (i) => _values[i] + (other[i] - _values[i]) * t,
    ),
  );
}

/// Nine soft lobes, like a slightly scalloped cookie.
///
/// k is the lobe count and a is the modulation depth. a = 0.06 gives a
/// gently wavy edge with rounded lobes, never spikes.
ShapeRadii cookieRadii({int k = 9, double a = 0.06}) => ShapeRadii.generate(
  (i) => 1 + a * math.cos(k * (i / kCookieSamples) * math.pi * 2),
);

/// A four-leaf clover for a later page, with deeper modulation.
ShapeRadii cloverRadii() => ShapeRadii.generate(
  (i) => 1 + 0.16 * math.cos(4 * (i / kCookieSamples) * math.pi * 2),
);

/// A plain circle.
ShapeRadii circleRadii() => ShapeRadii.generate((_) => 1.0);

/// A wide, flat pill-ish shape: flattened top and bottom, rounded sides.
ShapeRadii pillRadii() => ShapeRadii.generate((i) {
  final t = (i / kCookieSamples) * math.pi * 2;
  return 1 / (1 + 0.22 * math.pow(math.sin(t), 2));
});

/// The ordered shapes for the onboarding pages. Page 0 is the cookie.
List<ShapeRadii> onboardingShapes() => [
  cookieRadii(),
  cloverRadii(),
  pillRadii(),
  circleRadii(),
  cookieRadii(k: 6, a: 0.09),
];
