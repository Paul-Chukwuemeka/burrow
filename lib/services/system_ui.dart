import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// App-wide system UI default: show the status and navigation bars, and let
/// the app draw edge to edge behind them. Applied at startup and restored when
/// a screen that takes over the system UI (the reader) goes away.
Future<void> applyDefaultSystemUi() {
  return SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
}

/// MaterialApp builder that lets every screen draw edge to edge. SafeArea and
/// padding queries see zero system insets, while keyboard insets stay intact.
///
/// It also paints the system bars transparent with icons that match the
/// current theme. Without this the status bar keeps the platform's opaque
/// black background above the app content.
Widget fullBleedBuilder(BuildContext context, Widget? child) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final iconBrightness = dark ? Brightness.light : Brightness.dark;

  return AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: iconBrightness,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: iconBrightness,
      systemNavigationBarDividerColor: Colors.transparent,
    ),
    child: MediaQuery.removePadding(
      context: context,
      removeTop: true,
      removeBottom: true,
      removeLeft: true,
      removeRight: true,
      child: child ?? const SizedBox.shrink(),
    ),
  );
}
