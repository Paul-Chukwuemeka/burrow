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
