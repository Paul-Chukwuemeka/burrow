import 'package:flutter/material.dart';

import '../models/book.dart';
import 'reference_tokens.dart';

/// Feature-level color pairs: things Burrow shows that M3 has no role for.
///
/// Format badges and the fixed light onboarding surface are product content,
/// not generic UI chrome. Keeping them here means a screen asks for a named
/// pair instead of assembling hexes.
abstract final class BurrowFeature {
  /// Tonal badge pair for a book format, tuned for AA contrast in both modes.
  static (Color bg, Color fg) formatTonal(
    ColorScheme scheme,
    BookFormat format,
  ) {
    final light = scheme.brightness == Brightness.light;
    return switch (format) {
      BookFormat.epub => (scheme.primaryContainer, scheme.onPrimaryContainer),
      BookFormat.txt => light
          ? (BurrowReference.txtBadgeLightBg, BurrowReference.txtBadgeLightFg)
          : (BurrowReference.txtBadgeDarkBg, BurrowReference.txtBadgeDarkFg),
      BookFormat.pdf => light
          ? (BurrowReference.pdfBadgeLightBg, BurrowReference.pdfBadgeLightFg)
          : (BurrowReference.pdfBadgeDarkBg, BurrowReference.pdfBadgeDarkFg),
      BookFormat.cbz || BookFormat.cbr => light
          ? (
              BurrowReference.comicBadgeLightBg,
              BurrowReference.comicBadgeLightFg,
            )
          : (
              BurrowReference.comicBadgeDarkBg,
              BurrowReference.comicBadgeDarkFg,
            ),
    };
  }
}
