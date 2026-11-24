import 'package:flutter/material.dart';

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
  static const Duration morphDuration = Duration(milliseconds: 200);

  static const OutlinedBorder restShape = StadiumBorder();

  static final OutlinedBorder pressedShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(pressedRadius),
  );

  static final WidgetStateProperty<OutlinedBorder> shape =
      WidgetStateProperty.resolveWith<OutlinedBorder>(
        (states) => states.contains(WidgetState.pressed)
            ? pressedShape
            : restShape,
      );

  /// Shared geometry and type for every common button style.
  static ButtonStyle common({double minHeight = smallHeight}) => ButtonStyle(
    minimumSize: WidgetStatePropertyAll<Size>(Size(64, minHeight)),
    padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(padding),
    iconSize: const WidgetStatePropertyAll<double>(iconSize),
    shape: shape,
    animationDuration: morphDuration,
    textStyle: const WidgetStatePropertyAll<TextStyle>(
      TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        height: 20 / 14,
      ),
    ),
  );

  static FilledButtonThemeData filled({double minHeight = smallHeight}) =>
      FilledButtonThemeData(style: common(minHeight: minHeight));

  static OutlinedButtonThemeData outlined({double minHeight = smallHeight}) =>
      OutlinedButtonThemeData(style: common(minHeight: minHeight));

  static TextButtonThemeData text({double minHeight = smallHeight}) =>
      TextButtonThemeData(style: common(minHeight: minHeight));

  static ElevatedButtonThemeData elevated({double minHeight = smallHeight}) =>
      ElevatedButtonThemeData(style: common(minHeight: minHeight));

  /// Small icon buttons keep a 24dp glyph and the same press morph.
  static IconButtonThemeData icon() => IconButtonThemeData(
    style: IconButton.styleFrom(
      minimumSize: const Size(40, 40),
      padding: const EdgeInsets.all(8),
      iconSize: 24,
      tapTargetSize: MaterialTapTargetSize.padded,
    ).copyWith(shape: shape, animationDuration: morphDuration),
  );
}
