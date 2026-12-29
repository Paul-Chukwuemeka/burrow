import 'package:flutter/material.dart';

import 'motion.dart';

/// Material 3 Expressive rules for common and icon buttons.
///
/// Expressive buttons are fully round at rest and morph to a square-ish shape
/// while pressed. The default (small) height is 40dp, the medium height is
/// 56dp, labels use the label-large scale at an emphasized weight, padding is
/// 16dp leading and trailing, and leading or trailing icons are 20dp.
abstract final class ExpressiveButtons {
  static const double smallHeight = 40;
  static const double mediumHeight = 56;
  static const double iconSize = 20;
  static const double pressedRadius = 8;

  static const EdgeInsetsGeometry padding = EdgeInsets.symmetric(
    horizontal: 16,
    vertical: 10,
  );

  /// How long the round-to-square press morph takes.
  static const Duration morphDuration = MotionTokens.spatialFast;

  static const OutlinedBorder restShape = StadiumBorder();

  static final OutlinedBorder pressedShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(pressedRadius),
  );

  static final WidgetStateProperty<OutlinedBorder> shape =
      WidgetStateProperty.resolveWith<OutlinedBorder>(
        (states) =>
            states.contains(WidgetState.pressed) ||
                states.contains(WidgetState.selected)
            ? pressedShape
            : restShape,
      );

  /// The pressed shape for a custom rest shape, keeping any border side.
  static OutlinedBorder pressedShapeFor(
    OutlinedBorder rest, {
    double radius = pressedRadius,
  }) => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(radius),
    side: rest.side,
  );

  /// Applies the shared press morph and reduced-motion duration to a
  /// [ButtonStyle] built locally with colors or sizing overrides.
  static ButtonStyle withPressMorph(
    BuildContext context,
    ButtonStyle style, {
    OutlinedBorder rest = restShape,
    OutlinedBorder? pressed,
    bool active = false,
  }) {
    final pressedShape = pressed ?? pressedShapeFor(rest);
    return style.copyWith(
      shape: WidgetStateProperty.resolveWith<OutlinedBorder>(
        (states) =>
            active ||
                states.contains(WidgetState.pressed) ||
                states.contains(WidgetState.selected)
            ? pressedShape
            : rest,
      ),
      animationDuration: motionDuration(context, morphDuration),
    );
  }

  /// Shared geometry and type for every common button style.
  ///
  /// [reduceMotion] collapses the press animation to zero while keeping the
  /// shape states, so the control still answers the finger instantly.
  static ButtonStyle common({
    double minHeight = smallHeight,
    bool reduceMotion = false,
  }) => ButtonStyle(
    minimumSize: WidgetStatePropertyAll<Size>(Size(64, minHeight)),
    padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(padding),
    iconSize: const WidgetStatePropertyAll<double>(iconSize),
    shape: shape,
    animationDuration: reduceMotion ? Duration.zero : morphDuration,
    textStyle: const WidgetStatePropertyAll<TextStyle>(
      TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        height: 20 / 14,
      ),
    ),
  );

  static FilledButtonThemeData filled({
    double minHeight = smallHeight,
    bool reduceMotion = false,
  }) => FilledButtonThemeData(
    style: common(minHeight: minHeight, reduceMotion: reduceMotion),
  );

  static OutlinedButtonThemeData outlined({
    double minHeight = smallHeight,
    bool reduceMotion = false,
  }) => OutlinedButtonThemeData(
    style: common(minHeight: minHeight, reduceMotion: reduceMotion),
  );

  static TextButtonThemeData text({
    double minHeight = smallHeight,
    bool reduceMotion = false,
  }) => TextButtonThemeData(
    style: common(minHeight: minHeight, reduceMotion: reduceMotion),
  );

  static ElevatedButtonThemeData elevated({
    double minHeight = smallHeight,
    bool reduceMotion = false,
  }) => ElevatedButtonThemeData(
    style: common(minHeight: minHeight, reduceMotion: reduceMotion),
  );

  /// Small icon buttons keep a 24dp glyph and the same press morph.
  static IconButtonThemeData icon({bool reduceMotion = false}) =>
      IconButtonThemeData(
        style:
            IconButton.styleFrom(
              minimumSize: const Size(40, 40),
              padding: const EdgeInsets.all(8),
              iconSize: 24,
              tapTargetSize: MaterialTapTargetSize.padded,
            ).copyWith(
              shape: shape,
              animationDuration: reduceMotion ? Duration.zero : morphDuration,
            ),
      );
}
