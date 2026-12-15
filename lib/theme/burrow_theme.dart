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
  final family = uiFontFamily ?? kDefaultUiFont;
  final base = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: family,
  );
  final textTheme = base.textTheme.apply(fontFamily: family);
  final filled = ExpressiveButtons.filled(reduceMotion: reduceMotion);
  final outlined = ExpressiveButtons.outlined(reduceMotion: reduceMotion);
  final text = ExpressiveButtons.text(reduceMotion: reduceMotion);
  final elevated = ExpressiveButtons.elevated(reduceMotion: reduceMotion);
  final icon = ExpressiveButtons.icon(reduceMotion: reduceMotion);

  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: family,
    textTheme: textTheme,
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: family),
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
    filledButtonTheme: FilledButtonThemeData(
      style: _withUiFont(filled.style, family),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: _withUiFont(outlined.style, family),
    ),
    textButtonTheme: TextButtonThemeData(
      style: _withUiFont(text.style, family),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: _withUiFont(elevated.style, family),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: _withUiFont(icon.style, family),
    ),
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
      constraints: const BoxConstraints(maxWidth: kDialogMaxWidth),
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

ButtonStyle? _withUiFont(ButtonStyle? style, String family) {
  if (style == null) return null;
  return style.copyWith(
    textStyle: WidgetStateProperty.resolveWith<TextStyle?>((states) {
      return style.textStyle?.resolve(states)?.copyWith(fontFamily: family);
    }),
  );
}
