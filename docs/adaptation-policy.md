# Adaptive layout policy

Burrow adapts to the available window width, not to a device name. A
landscape phone, a split-screen tablet, and a resized desktop window all
resolve to the same three classes. The thresholds and shared constants live
in `lib/theme/breakpoints.dart`.

## Width classes

| Class | Width | Navigation | Library layout |
| --- | --- | --- | --- |
| Compact | under 600dp | App bar with three tabs | One column, scrolls full width |
| Medium | 600dp to 839dp | Navigation rail, icon above label | One column, capped at the workspace width |
| Expanded | 840dp and up | Extended rail with labels | Column plus a supporting book pane |

### Compact

- The library stays a single scrolling surface with the app bar tabs.
- Opening a book opens `BookInfoScreen` as a pushed route with a normal
  back action.
- Bottom sheets rise from the bottom edge.

### Medium

- A `NavigationRail` replaces the app bar tabs. The rail keeps the same
  three destinations and the same selected index. Switching tabs clears the
  search query, exactly as compact does.
- Opening a book still pushes a full route. There is no room for a second
  pane beside the list.

### Expanded

- The rail extends to show icon and label.
- Selecting a book opens a supporting pane on the right with cover, title,
  author, progress, and the two primary actions (Read, Details). The list
  keeps its scroll position and selection.
- A pushed route (reader, book info, settings) keeps the compact back
  behaviour.

## Content widths

- The library workspace is capped at `kWorkspaceMaxWidth` (1040dp) and
  centred. Grid columns keep their 200dp maximum tile width, so wider windows
  add columns instead of stretching covers.
- Modal sheets are capped at `kSheetMaxWidth` (640dp) and centred over the
  dimmed background.
- Reflowable reader text is capped at `kReaderMeasureMaxWidth` (720dp) and
  centred, so long lines do not stretch across a desktop window.
- Dialogs keep Material's intrinsic sizing. The app's dialogs are short
  confirmation and input dialogs, so no extra cap is needed.
- The supporting pane appears only when the window is at least
  `kSupportingPaneMinWidth` (1100dp) wide, so the grid never gets squeezed.

## Resize continuity

A width-class change must not reset state. The selected tab, active filters,
sort mode, search query, scroll position, and open book pane survive a resize
because they live in screen state rather than in the layout widgets. Widget
tests in `test/library_adaptive_test.dart` pin this behaviour at 360, 700,
900, and 1400dp.

The release matrix in `test/release_matrix_test.dart` checks nine form
factors at DPR 1.0: 360x800 phone, 412x948 foldable cover, 206x915 split
screen (all compact); 800x1280 tablet portrait, 700x900 medium tablet,
800x400 short landscape (all medium); and 1280x800 tablet landscape,
884x1104 foldable inner, and 1200x900 desktop (all expanded). Each case
asserts no render overflow and the expected navigation widget.

## Not covered yet

- Onboarding remains a centered, single-column flow at every width. It is a
  short first-run task and does not need a rail.
- The reader keeps its own pagination measure; only the surrounding chrome
  follows the classes above.
