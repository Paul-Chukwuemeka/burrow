import 'package:flutter/material.dart';

import '../models/reader_settings.dart';
import 'breakpoints.dart';
import 'burrow_tokens.dart';
import 'component_tokens.dart';
import 'expressive_buttons.dart';

/// Material 3 Expressive-flavoured foundation: Inter sans for UI type,
/// generous corner radii, tonal surfaces, squircle-ish FABs and springy ink.
/// Common and icon buttons follow the shared expressive button rules so every
/// screen morphs the same way under the finger.
ThemeData burrowTheme(
  ColorScheme scheme, {
  String? uiFontFamily,
  bool reduceMotion = false,
}) {
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: uiFontFamily ?? kDefaultUiFont,
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      scrolledUnderElevation: 0,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: Burrow.r(BurrowComponents.fab),
      ),
    ),
    filledButtonTheme: ExpressiveButtons.filled(reduceMotion: reduceMotion),
    outlinedButtonTheme: ExpressiveButtons.outlined(reduceMotion: reduceMotion),
    textButtonTheme: ExpressiveButtons.text(reduceMotion: reduceMotion),
    elevatedButtonTheme: ExpressiveButtons.elevated(reduceMotion: reduceMotion),
    iconButtonTheme: ExpressiveButtons.icon(reduceMotion: reduceMotion),
    chipTheme: ChipThemeData(
      shape: BurrowComponents.chipShape,
      side: BorderSide(color: scheme.outlineVariant),
      labelPadding: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedSuperellipseBorder(
        borderRadius: Burrow.r(BurrowComponents.card),
      ),
      margin: EdgeInsets.zero,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: Burrow.r(BurrowComponents.snackbar),
      ),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: Burrow.r(BurrowComponents.dialog),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      showDragHandle: true,
      // Contextual sheets become reading-width panels on large windows
      // instead of stretching edge to edge.
      constraints: const BoxConstraints(maxWidth: kSheetMaxWidth),
      backgroundColor: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Burrow.r(BurrowComponents.sheet).topLeft,
        ),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearTrackColor: scheme.primaryContainer,
      circularTrackColor: scheme.primaryContainer,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: Burrow.r(BurrowComponents.menu),
      ),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant),
    navigationRailTheme: const NavigationRailThemeData(
      minWidth: kRailWidth,
      minExtendedWidth: kExtendedRailWidth,
    ),
  );
}
