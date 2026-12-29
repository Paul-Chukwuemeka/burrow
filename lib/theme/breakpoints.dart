import 'package:flutter/widgets.dart';

/// Material 3 window size classes used by Burrow's adaptive shell.
///
/// Thresholds follow the Material 3 guidance of compact, medium, and
/// expanded windows. They describe the available width, not a device name,
/// so a split-screen tablet and a landscape phone are handled the same way.
enum WindowSizeClass {
  /// Phones and narrow split-screen panes.
  compact,

  /// Tablets in portrait and small desktop windows.
  medium,

  /// Large tablets, desktop windows, and unfolded devices.
  expanded,
}

const double kCompactBreakpoint = 600;
const double kExpandedBreakpoint = 840;

WindowSizeClass windowSizeClassOf(double width) {
  if (width < kCompactBreakpoint) return WindowSizeClass.compact;
  if (width < kExpandedBreakpoint) return WindowSizeClass.medium;
  return WindowSizeClass.expanded;
}

/// Reads the size class from the current [MediaQuery].
WindowSizeClass windowSizeClass(BuildContext context) =>
    windowSizeClassOf(MediaQuery.sizeOf(context).width);

/// Largest width for the library workspace. Beyond this the content is
/// centred instead of stretching, so line lengths and card density stay
/// readable.
const double kWorkspaceMaxWidth = 1040;

/// Largest width for a modal dialog. Material 3 caps dialogs at 560 dp so a
/// single-field form does not stretch across a tablet or desktop window.
const double kDialogMaxWidth = 560;

/// Largest width for a modal sheet on medium and expanded windows.
const double kSheetMaxWidth = 640;

/// Largest width for running reader text; keeps a comfortable measure.
const double kReaderMeasureMaxWidth = 720;

/// Narrowest window that can show the library and a supporting book pane
/// without squeezing the grid below a usable width.
const double kSupportingPaneMinWidth = 1100;

/// Width of the supporting book pane on expanded windows.
const double kSupportingPaneWidth = 340;

/// Width of the collapsed library navigation rail.
const double kRailWidth = 51.2;

/// Width of the extended library navigation rail.
const double kExtendedRailWidth = 185.6;
