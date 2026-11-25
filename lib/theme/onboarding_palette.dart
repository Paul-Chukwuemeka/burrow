import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'burrow_tokens.dart';

/// Colors for the first-run flow, derived from the current app theme.
///
/// Light keeps the original cream and forest green brand. Dark and OLED use
/// the app's dark scheme so switching a theme inside onboarding is reflected
/// everywhere, including the system bars.
class OnboardingPalette {
  const OnboardingPalette(this.scheme);

  final ColorScheme scheme;

  static OnboardingPalette of(BuildContext context) =>
      OnboardingPalette(Theme.of(context).colorScheme);

  bool get dark => scheme.brightness == Brightness.dark;

  Color get surface => dark ? scheme.surface : Burrow.onboardingSurface;
  Color get ink => dark ? scheme.onSurface : Burrow.onboardingInk;
  Color get muted =>
      dark ? scheme.onSurfaceVariant : Burrow.onboardingInkMuted;

  Color get card =>
      dark ? scheme.surfaceContainerLow : Burrow.onboardingCard;
  Color get cardSelected =>
      dark ? scheme.primaryContainer : Burrow.onboardingCardSelected;
  Color get cardBorder =>
      dark ? scheme.outlineVariant : Burrow.onboardingCardBorder;

  Color get accent => scheme.primary;
  Color get onAccent => scheme.onPrimary;
  Color get track => scheme.primary.withValues(alpha: 0.2);

  Color get panel => dark ? scheme.primaryContainer : Burrow.brandGreen;
  Color get panelInk => dark ? scheme.onPrimaryContainer : Colors.white;

  Color get filledCta => dark ? scheme.primary : Colors.white;
  Color get filledCtaInk => dark ? scheme.onPrimary : Burrow.brandGreen;

  Color get tonalCta =>
      dark ? scheme.secondaryContainer : Colors.white.withValues(alpha: 0.22);
  Color get tonalCtaInk =>
      dark ? scheme.onSecondaryContainer : Colors.white;

  Color get textCta => dark
      ? scheme.onPrimaryContainer.withValues(alpha: 0.88)
      : const Color(0xCCFFFFFF);

  Color get disabledCta => dark
      ? scheme.primary.withValues(alpha: 0.28)
      : Colors.white.withValues(alpha: 0.14);
  Color get disabledCtaInk => dark
      ? scheme.onPrimary.withValues(alpha: 0.72)
      : Colors.white.withValues(alpha: 0.85);

  Color get errorCircle =>
      dark ? scheme.errorContainer : const Color(0xFFFFDAD6);
  Color get errorInk => dark ? scheme.onErrorContainer : const Color(0xFF410002);

  /// Pinned overlay is only needed for the fixed light brand surface. In dark
  /// mode the app's own system UI builder would show light icons anyway.
  SystemUiOverlayStyle get overlay => SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    statusBarBrightness: dark ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
  );
}
