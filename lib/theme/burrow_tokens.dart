import 'package:flutter/material.dart';

import '../models/book.dart';

/// burrow design tokens — Material 3 Expressive.
///
/// One place for the shape scale, format tonal roles and layout constants so
/// screens stay coherent instead of drifting into uniform radii everywhere.
abstract final class Burrow {
  /// Brand green from the splash screen. Carries through onboarding.
  static const Color brandGreen = Color(0xFF2E6E4E);

  // -- Onboarding ------------------------------------------------------------
  ///
  /// The first-run flow is a fixed light brand surface, even when the user
  /// previews Dark or OLED inside the theme step. These tokens keep the
  /// cream page, ink, and cards independent of the app theme so system bars
  /// and the progress ring cannot flip under the user.
  static const Color onboardingSurface = Color(0xFFF4F6F1);
  static const Color onboardingInk = Colors.black;
  static const Color onboardingInkMuted = Color(0xB3000000);
  static const Color onboardingCard = Color(0xFFEDF1EA);
  static const Color onboardingCardSelected = Color(0xFFE3EBE4);
  static const Color onboardingCardBorder = Color(0x242E6E4E);

  // -- Shape scale (deliberately non-uniform across component classes) ------
  /// Extra-small: progress-bar tracks, format badges, small pills.
  static const double shapeXs = 6;

  /// Small: filter chips, menu items.
  static const double shapeSm = 12;

  /// Medium: grid book cards, list tiles.
  static const double shapeMd = 16;

  /// Large: Continue Reading hero card, FAB, search field.
  static const double shapeLg = 28;

  /// Extra-large: bottom sheets (book details, import options).
  static const double shapeXl = 32;

  static BorderRadius r(double radius) => BorderRadius.circular(radius);

  // -- Covers ----------------------------------------------------------------
  /// Every cover renders as a 2:3 portrait book frame.
  static const double coverAspectRatio = 2 / 3;

  // -- Layout -----------------------------------------------------------------
  static const double fabHeight = 60;
  static const double fabMargin = 16;

  /// Minimum bottom inset any scrolling content must reserve so the docked
  /// FAB never overlaps the last row of cards.
  static const double fabClearance = fabHeight + fabMargin + 28;

  /// Gap between the toast pill and the top of the FAB it stacks on.
  static const double toastGap = 12;

  // -- Format tonal roles -----------------------------------------------------
  ///
  /// Badges are tonal chips keyed to the earthy palette, not flat black
  /// rectangles. EPUB rides the brand's green container; TXT and PDF get
  /// sibling ochre/clay pairs tuned for AA contrast in both modes.
  static (Color bg, Color fg) formatTonal(
    ColorScheme scheme,
    BookFormat format,
  ) => switch (format) {
    BookFormat.epub => (scheme.primaryContainer, scheme.onPrimaryContainer),
    BookFormat.txt => (
      scheme.brightness == Brightness.light
          ? const Color(0xFFFFE3BC)
          : const Color(0xFF503B14),
      scheme.brightness == Brightness.light
          ? const Color(0xFF5A421A)
          : const Color(0xFFFFDDA4),
    ),
    BookFormat.pdf => (
      scheme.brightness == Brightness.light
          ? const Color(0xFFFFDACF)
          : const Color(0xFF5A2117),
      scheme.brightness == Brightness.light
          ? const Color(0xFF66241A)
          : const Color(0xFFFFB5A1),
    ),
    BookFormat.cbz || BookFormat.cbr => (
      scheme.brightness == Brightness.light
          ? const Color(0xFFE8D5F5)
          : const Color(0xFF3B1F54),
      scheme.brightness == Brightness.light
          ? const Color(0xFF5A2D82)
          : const Color(0xFFD4B8F0),
    ),
  };
}

/// Material 3 type scale, in sp.
///
/// Prefer `Theme.of(context).textTheme.<role>` for visible text. These tokens
/// exist for the few places that need a raw size, so those sizes stay on the
/// M3 scale instead of drifting to arbitrary values.
abstract final class BurrowType {
  static const double displayLarge = 57;
  static const double displayMedium = 45;
  static const double displaySmall = 36;
  static const double headlineLarge = 32;
  static const double headlineMedium = 28;
  static const double headlineSmall = 24;
  static const double titleLarge = 22;
  static const double titleMedium = 16;
  static const double titleSmall = 14;
  static const double bodyLarge = 16;
  static const double bodyMedium = 14;
  static const double bodySmall = 12;
  static const double labelLarge = 14;
  static const double labelMedium = 12;
  static const double labelSmall = 11;

  /// Heavier display weight used for the wordmark and hero titles.
  static const FontWeight emphasis = FontWeight.w800;
}
