import 'package:flutter/material.dart';

import 'burrow_tokens.dart';

/// Component aliases: one named radius or shape per component class.
///
/// Screens and the theme read these instead of picking a step from the shape
/// scale themselves. Changing a component's geometry then happens in one
/// place, and a reviewer can see why two surfaces differ.
abstract final class BurrowComponents {
  /// Filter and choice chips. The M3 small chip step, kept compact so the
  /// chip reads as a rounded rectangle rather than a pill.
  static const double chip = 8;

  /// Filter and choice chips use a full pill, not a rounded rectangle.
  static const OutlinedBorder chipShape = StadiumBorder();

  /// Grid and list book cards, menu rows, reader rows.
  static const double card = Burrow.shapeMd;

  /// Continue-reading hero card and search field.
  static const double heroCard = Burrow.shapeLg;

  /// Floating action button.
  static const double fab = Burrow.shapeLg;

  /// Modal bottom sheets and the supporting pane.
  static const double sheet = Burrow.shapeXl;

  /// Snackbar and toast pills.
  static const double snackbar = Burrow.shapeSm + 4;

  /// Popup menus and context menus.
  static const double menu = Burrow.shapeMd + 4;

  /// Dialogs.
  static const double dialog = Burrow.shapeLg;

  /// Format badges and progress-bar ends.
  static const double badge = Burrow.shapeXs;

  /// Author initials avatar. Flutter has no cookie border, so the six-sided
  /// M3E cookie is approximated with a rounded star.
  static const OutlinedBorder authorAvatarShape = StarBorder(
    points: 6,
    innerRadiusRatio: 0.75,
    pointRounding: 0.5,
    valleyRounding: 0.5,
  );

  /// Tonal container behind empty and error illustrations.
  static const double illustration = Burrow.shapeXl;

  // Library control group: sort, layout and filter segments in the toolbar.

  /// Height of one control segment.
  static const double libraryControlHeight = 48;

  /// Gap between segments in the group.
  static const double libraryControlGap = 4;

  /// Inset before the icon and after the label inside a segment.
  static const double libraryControlPadding = 16;

  /// Leading glyph size in a segment.
  static const double libraryControlIconSize = 18;

  /// Space between the glyph and the label.
  static const double libraryControlLabelGap = 8;

  /// Minimum width of the icon-only filter segment.
  static const double libraryControlIconOnlyWidth = 56;

  /// Corner radius where two segments meet.
  static const double libraryControlTight = 6;

  /// Corner radius on the outer end of the leading and trailing segments.
  static const double libraryControlPill = 26;

  /// Corner radius used by every segment when the group wraps.
  static const double libraryControlWrapped = 12;

  /// Corner radius an active segment uses on the side facing the group.
  static const double libraryControlActive = 12;
}
