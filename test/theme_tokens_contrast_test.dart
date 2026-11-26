import 'dart:math' as math;

import 'package:burrow/models/book.dart';
import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/theme/burrow_tokens.dart';
import 'package:burrow/theme/feature_tokens.dart';
import 'package:burrow/theme/onboarding_palette.dart';
import 'package:burrow/theme/reference_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// WCAG 2.2 relative luminance of an opaque colour.
double _luminance(Color c) {
  double channel(double value) => value <= 0.04045
      ? value / 12.92
      : math.pow((value + 0.055) / 1.055, 2.4).toDouble();

  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

/// Contrast ratio of [fg] over [bg], flattening any alpha on [fg].
double _ratio(Color fg, Color bg) {
  final flat = Color.alphaBlend(fg, bg);
  final a = _luminance(flat);
  final b = _luminance(bg);
  final hi = math.max(a, b);
  final lo = math.min(a, b);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  final light = ColorScheme.fromSeed(seedColor: BurrowReference.brandGreen);
  final dark = ColorScheme.fromSeed(
    seedColor: BurrowReference.brandGreen,
    brightness: Brightness.dark,
  );
  final oled = dark.copyWith(
    surface: BurrowReference.oledSurface,
    surfaceContainerLow: BurrowReference.oledSurfaceLow,
    surfaceContainer: BurrowReference.oledSurfaceContainer,
    surfaceContainerHigh: BurrowReference.oledSurfaceHigh,
    surfaceContainerHighest: BurrowReference.oledSurfaceHighest,
  );

  test('contrast helper sanity', () {
    expect(
      _ratio(const Color(0xFF000000), const Color(0xFFFFFFFF)),
      closeTo(21, 0.1),
    );
    expect(_ratio(Colors.white, Colors.white), closeTo(1, 0.001));
  });

  group('format badges clear AA in light, dark, and OLED', () {
    for (final (name, scheme) in [
      ('light', light),
      ('dark', dark),
      ('oled', oled),
    ]) {
      for (final format in BookFormat.values) {
        test('$name ${format.name}', () {
          final (bg, fg) = BurrowFeature.formatTonal(scheme, format);
          expect(
            _ratio(fg, bg),
            greaterThanOrEqualTo(4.5),
            reason: '$name ${format.name} badge contrast',
          );
        });
      }
    }
  });

  group('onboarding light brand surface clears AA', () {
    for (final (name, foreground, background) in [
      ('ink on surface', Burrow.onboardingInk, Burrow.onboardingSurface),
      ('ink on card', Burrow.onboardingInk, Burrow.onboardingCard),
      ('muted on surface', Burrow.onboardingInkMuted, Burrow.onboardingSurface),
      ('muted on card', Burrow.onboardingInkMuted, Burrow.onboardingCard),
    ]) {
      test(name, () {
        expect(_ratio(foreground, background), greaterThanOrEqualTo(4.5));
      });
    }
  });

  group('onboarding dark and OLED palette clears AA', () {
    for (final (name, scheme) in [('dark', dark), ('oled', oled)]) {
      final palette = OnboardingPalette(scheme);
      final pairs = <String, (Color, Color)>{
        'ink on surface': (palette.ink, palette.surface),
        'muted on surface': (palette.muted, palette.surface),
        'accent on surface': (palette.accent, palette.surface),
        'onAccent on accent': (palette.onAccent, palette.accent),
        'panel ink on panel': (palette.panelInk, palette.panel),
        'filled CTA ink on CTA': (palette.filledCtaInk, palette.filledCta),
        'error ink on circle': (palette.errorInk, palette.errorCircle),
      };
      pairs.forEach((label, pair) {
        test('$name $label', () {
          expect(_ratio(pair.$1, pair.$2), greaterThanOrEqualTo(4.5));
        });
      });
    }
  });

  group('reader themes clear AA for custom pairs', () {
    for (final mode in ReaderThemeMode.values) {
      final theme = ReaderTheme.byMode(mode);
      final pairs = <String, (Color, Color)>{
        'text on page': (theme.text, theme.background),
        'text on chrome': (theme.text, theme.chrome),
        'muted on page': (theme.muted, theme.background),
        'muted on chrome': (theme.muted, theme.chrome),
        'accent on page': (theme.accent, theme.background),
        'accent on chrome': (theme.accent, theme.chrome),
        'text on selection': (theme.text, theme.selection),
      };
      pairs.forEach((label, pair) {
        test('${mode.name} $label', () {
          expect(
            _ratio(pair.$1, pair.$2),
            greaterThanOrEqualTo(4.5),
            reason: '${mode.name} $label',
          );
        });
      });
    }
  });

  group('OLED system roles keep tonal contrast', () {
    final pairs = <String, (Color, Color)>{
      'onSurface on surface': (oled.onSurface, oled.surface),
      'onSurfaceVariant on low': (
        oled.onSurfaceVariant,
        oled.surfaceContainerLow,
      ),
      'primary on surface': (oled.primary, oled.surface),
      'onPrimaryContainer on primaryContainer': (
        oled.onPrimaryContainer,
        oled.primaryContainer,
      ),
      'error on surface': (oled.error, oled.surface),
    };
    pairs.forEach((label, pair) {
      test(label, () {
        expect(_ratio(pair.$1, pair.$2), greaterThanOrEqualTo(4.5));
      });
    });
    test('outline clears 3:1 for borders', () {
      expect(_ratio(oled.outline, oled.surface), greaterThanOrEqualTo(3));
    });
  });
}
