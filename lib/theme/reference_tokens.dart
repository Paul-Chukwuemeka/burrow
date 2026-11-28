import 'package:flutter/material.dart';

/// Raw reference values for Burrow's brand and deliberately custom content.
///
/// These are the only literals below the semantic layer. Components should
/// read feature or component tokens instead of these values directly.
abstract final class BurrowReference {
  /// Brand green from the splash screen. Carries through onboarding.
  static const Color brandGreen = Color(0xFF2E6E4E);

  // -- Onboarding (fixed light brand surface) --------------------------------
  static const Color onboardingSurface = Color(0xFFF4F6F1);
  static const Color onboardingInk = Colors.black;
  static const Color onboardingInkMuted = Color(0xB3000000);
  static const Color onboardingCard = Color(0xFFEDF1EA);
  static const Color onboardingCardSelected = Color(0xFFE3EBE4);
  static const Color onboardingCardBorder = Color(0x242E6E4E);
  static const Color onboardingErrorCircle = Color(0xFFFFDAD6);
  static const Color onboardingErrorInk = Color(0xFF410002);

  // -- OLED surface ladder ---------------------------------------------------
  static const Color oledSurface = Colors.black;
  static const Color oledSurfaceLow = Color(0xFF0A0A0A);
  static const Color oledSurfaceContainer = Color(0xFF111111);
  static const Color oledSurfaceHigh = Color(0xFF1A1A1A);
  static const Color oledSurfaceHighest = Color(0xFF222222);

  // -- Format badge pairs (light) -------------------------------------------
  static const Color txtBadgeLightBg = Color(0xFFFFE3BC);
  static const Color txtBadgeLightFg = Color(0xFF5A421A);
  static const Color pdfBadgeLightBg = Color(0xFFFFDACF);
  static const Color pdfBadgeLightFg = Color(0xFF66241A);
  static const Color comicBadgeLightBg = Color(0xFFE8D5F5);
  static const Color comicBadgeLightFg = Color(0xFF5A2D82);

  // -- Format badge pairs (dark) --------------------------------------------
  static const Color txtBadgeDarkBg = Color(0xFF503B14);
  static const Color txtBadgeDarkFg = Color(0xFFFFDDA4);
  static const Color pdfBadgeDarkBg = Color(0xFF5A2117);
  static const Color pdfBadgeDarkFg = Color(0xFFFFB5A1);
  static const Color comicBadgeDarkBg = Color(0xFF3B1F54);
  static const Color comicBadgeDarkFg = Color(0xFFD4B8F0);
}
