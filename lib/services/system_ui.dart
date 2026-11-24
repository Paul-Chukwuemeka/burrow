import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// App-wide system UI default: hide the status bar, keep the navigation bar
/// reachable. Applied at startup and restored when a screen that takes over
/// the system UI (the reader) goes away.
Future<void> applyDefaultSystemUi() {
  return SystemChrome.setEnabledSystemUIMode(
    SystemUiMode.manual,
    overlays: const <SystemUiOverlay>[SystemUiOverlay.bottom],
  );
}

/// MaterialApp builder that lets every screen draw edge to edge. SafeArea and
/// padding queries see zero system insets, while keyboard insets stay intact.
Widget fullBleedBuilder(BuildContext context, Widget? child) =>
    MediaQuery.removePadding(
      context: context,
      removeTop: true,
      removeBottom: true,
      removeLeft: true,
      removeRight: true,
      child: child ?? const SizedBox.shrink(),
    );
