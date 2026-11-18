# Page Scrubber Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the reader's stock page slider with a purpose-built scrubber showing whole-book and in-chapter progress, chapter ticks, a highlighted current-chapter band and a pill thumb.

**Architecture:** A pure `ScrubberGeometry` helper owns all value/domain math so it can be unit-tested without Flutter. A `PageScrubber` widget paints the track, band, ticks and pill with `CustomPaint`, handles drag as a local preview and commits on pointer-up. `ReaderScreenState._chrome` keeps its existing jump callback and value domains; it only swaps presentation and supplies chapter metadata from `_flatStart`/`_refAt`.

**Tech Stack:** Flutter/Dart (SDK ^3.11.1), `CustomPaint` + `GestureDetector` + `Semantics`, `flutter_test` widget tests.

**Spec:** `docs/superpowers/specs/2026-11-18-page-scrubber-design.md`

## Global Constraints

- Dart SDK `^3.11.1`; no new dependencies (`pubspec.yaml:21-58`).
- Use `ReaderSettings.colors` (`ReaderTheme` has `background`, `text`, `muted`, `accent`); never hardcode palette values (`lib/models/reader_settings.dart:55-129,324`).
- Value domains are unchanged: EPUB/TXT = 0-based flat page index; PDF/comic = 1-based page number. The old `onChanged` callback (including its unready-chapter retarget) must still fire with those values.
- Exact metrics: 4px track, 9px band, 2×9px ticks, 5×12px pill, 7×15px pressed pill. Hide ticks when chapter count exceeds 20.
- Drag is preview only; `onChanged` fires exactly once on pointer-up, never during a drag update and never on a plain tap.
- No new persisted state, no changes to pagination, saving, or the go-to-page dialog.
- Docs under `docs/superpowers/` are gitignored: use `git add -f` for the spec and this plan.
- Tests run with `flutter test`. Work on a dedicated feature branch created for implementation; commit after each task.

## Review Focus

- **Unready/placeholder chapter during reflow:** the tooltip must show the retargeted chapter-start page and release must land there. Pinned in Task 2 (preview label is supplied by caller) and Task 3 (reader supplies the retargeting label).
- **More than 20 chapters:** ticks are hidden, band still drawn, no comb of marks. Pinned in Task 1 `visibleTicks` test.
- **Zero-page/single-page chapters and one-page books:** band span and value mapping must not divide by zero or invert. Pinned in Task 1 tests.
- **PDF/comic 1-based domain and comic issue buttons:** no off-by-one, no duplicated percent, issue nav unaffected. Pinned in Task 3 reader/comic tests.
- **Tapping the chrome to reveal/hide it:** must not seek. Pinned in Task 2 tap test.

---

### Task 1: Scrubber geometry helpers

**Files:**
- Create: `lib/widgets/scrubber_geometry.dart`
- Test: `test/scrubber_geometry_test.dart`

**Interfaces:**
- Consumes: nothing.
- Produces:
  ```dart
  class ScrubberGeometry {
    const ScrubberGeometry({required this.max, this.chapterStarts = const <int>[]});
    final int max;
    final List<int> chapterStarts;
    int clampValue(num value);                     // round, then clamp to [0, max]
    int valueAtOffset(double offsetX, double width); // clamp offset to track, map to value
    int chapterIndexFor(int value);                 // -1 when no start <= value
    ({int start, int end})? bandFor(int value);     // null when no chapter info
    List<int> visibleTicks();                       // starts > 0; empty when > 20 starts
  }
  ```

- [ ] **Step 1: Write the failing unit tests**

```dart
import 'package:burrow/widgets/scrubber_geometry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('clampValue rounds and clamps to the domain', () {
    final g = ScrubberGeometry(max: 100);
    expect(g.clampValue(1.6), 2);
    expect(g.clampValue(-5), 0);
    expect(g.clampValue(999), 100);
  });

  test('valueAtOffset maps a track offset to a value and clamps', () {
    final g = ScrubberGeometry(max: 100);
    expect(g.valueAtOffset(0, 100), 0);
    expect(g.valueAtOffset(50, 100), 50);
    expect(g.valueAtOffset(100, 100), 100);
    expect(g.valueAtOffset(150, 100), 100);
  });

  test('chapterIndexFor finds the containing chapter start', () {
    final g = ScrubberGeometry(max: 40, chapterStarts: [0, 10, 25]);
    expect(g.chapterIndexFor(-1), -1);
    expect(g.chapterIndexFor(0), 0);
    expect(g.chapterIndexFor(9), 0);
    expect(g.chapterIndexFor(10), 1);
    expect(g.chapterIndexFor(24), 1);
    expect(g.chapterIndexFor(25), 2);
  });

  test('bandFor spans the current chapter and ends at max for the last one', () {
    final g = ScrubberGeometry(max: 40, chapterStarts: [0, 10, 25]);
    expect(g.bandFor(5), (start: 0, end: 9));
    expect(g.bandFor(10), (start: 10, end: 24));
    expect(g.bandFor(25), (start: 25, end: 40));
    expect(ScrubberGeometry(max: 40).bandFor(10), isNull);
  });

  test('bandFor never inverts across zero-page chapters', () {
    final g = ScrubberGeometry(max: 40, chapterStarts: [0, 10, 10, 25]);
    final band = g.bandFor(10)!;
    expect(band.end, greaterThanOrEqualTo(band.start));
  });

  test('visibleTicks skips the first start and hides all ticks above 20 chapters', () {
    expect(
      ScrubberGeometry(max: 40, chapterStarts: [0, 10, 25]).visibleTicks(),
      [10, 25],
    );
    final many = List<int>.generate(21, (i) => i * 2);
    expect(ScrubberGeometry(max: 100, chapterStarts: many).visibleTicks(), isEmpty);
  });
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `flutter test test/scrubber_geometry_test.dart`
Expected: FAIL with "Target of URI doesn't exist: 'package:burrow/widgets/scrubber_geometry.dart'".

- [ ] **Step 3: Implement `ScrubberGeometry` in `lib/widgets/scrubber_geometry.dart`**

Implement exactly the signatures above. `bandFor` returns the span from the containing start to the next start minus one, or `max` for the last chapter; clamp `end` up to `start` so duplicate starts (zero-page chapters) never invert the band. Return null when `chapterStarts` is empty or no start is <= value. `visibleTicks` returns `chapterStarts.skip(1)` unless `chapterStarts.length > 20`, in which case it returns empty. Guard `width <= 0` by returning 0 from `valueAtOffset`.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `flutter test test/scrubber_geometry_test.dart`
Expected: PASS (6 tests).

- [ ] **Step 5: Commit**

```bash
git add lib/widgets/scrubber_geometry.dart test/scrubber_geometry_test.dart
git commit -m "feat: add scrubber geometry helpers"
```

---

### Task 2: PageScrubber widget

**Files:**
- Create: `lib/widgets/page_scrubber.dart`
- Test: `test/page_scrubber_widget_test.dart`

**Interfaces:**
- Consumes: `ScrubberGeometry` (Task 1), `ReaderTheme` from `package:burrow/models/reader_settings.dart`.
- Produces:
  ```dart
  class PageScrubber extends StatefulWidget {
    const PageScrubber({
      super.key,
      required this.value,
      required this.max,
      required this.theme,
      required this.onChanged,
      this.chapterStarts = const <int>[],
      this.previewLabel,
      this.semanticLabel,
    });
    final int value;
    final int max;
    final ReaderTheme theme;
    final ValueChanged<int> onChanged;
    final List<int> chapterStarts;
    final String Function(int value)? previewLabel;
    final String? semanticLabel;
  }
  ```
  During drag the widget updates an internal preview value for painting and the tooltip. On pointer-up it calls `onChanged` once with the preview value if it differs from `widget.value`.

- [ ] **Step 1: Write the failing widget tests**

```dart
import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/widgets/page_scrubber.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget pumpScrubber(int max, ValueChanged<int> onChanged, {List<int> starts = const [], String Function(int)? previewLabel}) {
  return MaterialApp(
    home: Scaffold(
      body: Center(
        child: PageScrubber(
          value: 0,
          max: max,
          theme: ReaderTheme.sepia,
          onChanged: onChanged,
          chapterStarts: starts,
          previewLabel: previewLabel,
          semanticLabel: 'Page 1 of ${max + 1}',
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('onChanged fires only on pointer-up with the final value', (tester) async {
    final values = <int>[];
    await tester.pumpWidget(pumpScrubber(100, values.add));
    final rect = tester.getRect(find.byType(PageScrubber));
    final gesture = await tester.startGesture(rect.center);
    await gesture.moveBy(Offset(rect.width * 0.25, 0));
    await tester.pump();
    expect(values, isEmpty);
    await gesture.up();
    await tester.pump();
    expect(values, [75]);
  });

  testWidgets('a tap does not seek', (tester) async {
    final values = <int>[];
    await tester.pumpWidget(pumpScrubber(100, values.add));
    await tester.tap(find.byType(PageScrubber));
    await tester.pump();
    expect(values, isEmpty);
  });

  testWidgets('drag shows the supplied preview label and clears it on release', (tester) async {
    await tester.pumpWidget(pumpScrubber(100, (_) {}, previewLabel: (v) => 'Ch 2 · p. $v'));
    final rect = tester.getRect(find.byType(PageScrubber));
    final gesture = await tester.startGesture(rect.center);
    await gesture.moveBy(Offset(rect.width * 0.25, 0));
    await tester.pump();
    expect(find.textContaining('Ch 2 · p.'), findsOneWidget);
    await gesture.up();
    await tester.pump();
    expect(find.textContaining('Ch 2 · p.'), findsNothing);
  });

  testWidgets('exposes a slider semantics node', (tester) async {
    await tester.pumpWidget(pumpScrubber(100, (_) {}));
    expect(find.bySemanticsLabel('Page 1 of 101'), findsOneWidget);
  });
}
```

Note: the gesture starts at the widget centre (x = 50% of width) and moves 25% further right, so it ends at 75% of the width and maps to value 75.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `flutter test test/page_scrubber_widget_test.dart`
Expected: FAIL with "Target of URI doesn't exist: 'package:burrow/widgets/page_scrubber.dart'".

- [ ] **Step 3: Implement `PageScrubber` in `lib/widgets/page_scrubber.dart`**

Build a `SizedBox(height: 24)` containing a `GestureDetector` around a `Stack` of `_ScrubberPainter` (via `CustomPaint`) and, while dragging, a dark tooltip bubble from `previewLabel(previewValue)`. Convert the drag's global x to a local offset with a `RenderBox` key and `ScrubberGeometry.valueAtOffset`. `onHorizontalDragStart`/`Update` set `_previewValue` only; `onHorizontalDragEnd` calls `onChanged` once when the value changed, then clears preview. Painter draws, in order: 4px inactive track, 4px accent fill to the current value, 9px band with 0.16/0.4 alpha accents from `bandFor`, 2×9px ticks from `visibleTicks`, and a 5×12px pill (7×15px while dragging) at the current value. Wrap in `Semantics(slider: true, label: semanticLabel, value: '${value + 1}', ...)` so `find.bySemanticsLabel` matches. Follow the `CustomPaint` pattern in `lib/widgets/progress_bar.dart:9-79` for the painter.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `flutter test test/page_scrubber_widget_test.dart`
Expected: PASS (4 tests).

- [ ] **Step 5: Commit**

```bash
git add lib/widgets/page_scrubber.dart test/page_scrubber_widget_test.dart
git commit -m "feat: add page scrubber widget"
```

---

### Task 3: Wire the scrubber into the reader chrome

**Files:**
- Modify: `lib/screens/reader_screen.dart:3538-3905` (`_chrome`) and call sites `:2500-2517`, `:2677-2693`, `:2766-2782`, `:3085-3101`; add a private preview-label helper near `_progressPercent()` (`:3341-3354`).
- Test: modify `test/reader_repagination_test.dart` (add one chrome test near `:566-595`), modify `test/comic_issue_nav_widget_test.dart:192-215`.

**Interfaces:**
- Consumes: `PageScrubber` (Task 2), `ScrubberGeometry` via the widget; existing `_flatStart`, `_refAt`, `_isChapterReady`, `_paginators`, `_doc`, `_flatPage`, `_flatTotal`.
- Produces: `_chrome` with these added named parameters:
  ```dart
  List<int> scrubberChapterStarts = const <int>[],
  String? scrubberBookPercent,
  String? scrubberChapterPercent,
  String Function(int value)? scrubberPreviewLabel,
  String? scrubberSemanticLabel,
  ```
  `sliderLabel` becomes optional and is the bottom-left readout; the bottom-right readout is `scrubberChapterPercent`. The brightness `Slider` and comic issue buttons stay where they are.

- [ ] **Step 1: Write the failing reader tests**

In `test/reader_repagination_test.dart`, after the existing repagination test, add a test that opens an EPUB, settles pagination, reveals the chrome with a centre tap, and asserts:
```dart
expect(find.byType(PageScrubber), findsOneWidget);
expect(find.textContaining('% of chapter'), findsOneWidget);
expect(find.textContaining('Book '), findsOneWidget);
```
Import `package:burrow/widgets/page_scrubber.dart`. Also assert the caller-supplied preview label resolves the hovered chapter:
```dart
final state = _readerState(tester)!;
final label = state.debugScrubberPreviewLabel(state.debugFlatStart[1]);
expect(label, contains('Ch 2'));
expect(label, contains('p. '));
```
Add `@visibleForTesting` getters `List<int> get debugFlatStart => _flatStart;` and `String debugScrubberPreviewLabel(int value) => _scrubberPreviewLabel(value);` on `ReaderScreenState` near the existing debug getters (`:1471-1538`).

In `test/comic_issue_nav_widget_test.dart:199`, replace `find.byType(Slider).last` with `find.byType(PageScrubber).first` and add the matching import; keep the drag and the `Batman 002` assertions unchanged.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `flutter test test/reader_repagination_test.dart test/comic_issue_nav_widget_test.dart`
Expected: FAIL — `PageScrubber` not found and the new text assertions unmatched.

- [ ] **Step 3: Implement the wiring in `lib/screens/reader_screen.dart`**

- Replace the page `Slider` block in `_chrome` (`:3887-3898`) with `PageScrubber(value: sliderValue, max: sliderMax, theme: theme, onChanged: onSliderChanged, chapterStarts: scrubberChapterStarts, previewLabel: scrubberPreviewLabel, semanticLabel: scrubberSemanticLabel)`. Leave the brightness `Slider` untouched.
- Add the top-right `scrubberBookPercent` to the label row; when `inSeries` (comic issue buttons occupy that row), render it instead as a slim right-aligned row immediately above the scrubber. Add the bottom row with `sliderLabel ?? ''` on the left and `scrubberChapterPercent ?? ''` on the right.
- EPUB call site: `scrubberChapterStarts: _flatStart`; `scrubberBookPercent` = book percent; `scrubberChapterPercent` = `(pageIndex + 1) / chapterPageCount` percent from `_refAt(_flatPage)` and `_paginators[c].pages.length`, or null when unavailable; `sliderLabel` = `Page ${_flatPage + 1} of $_flatTotal`; `scrubberSemanticLabel` = `'Page ${_flatPage + 1} of $_flatTotal'`.
- Add `_scrubberPreviewLabel(int flatValue)`: resolve `_refAt(flatValue)`, use `_flatStart[chapter]` when `!_isChapterReady(chapter)`, and return `'Ch ${chapter + 1} · $truncatedTitle · p. ${target + 1}'` with the title truncated at 24 characters. Pass it as `scrubberPreviewLabel` and expose the two `@visibleForTesting` getters used by the test.
- PDF and comic call sites: `scrubberChapterStarts` empty, no chapter percent, `scrubberBookPercent` = the percent they already compute, `sliderLabel: null`, semantic label `'Page $page of $count'`. Keep all existing `centerLabel`, `sliderMax`, `sliderValue` and `onSliderChanged` values exactly as they are.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `flutter test test/reader_repagination_test.dart test/comic_issue_nav_widget_test.dart`
Expected: PASS, including `reaching the last page of a non-final issue offers the next one`.

- [ ] **Step 5: Commit**

```bash
git add lib/screens/reader_screen.dart test/reader_repagination_test.dart test/comic_issue_nav_widget_test.dart
git commit -m "feat: wire page scrubber into reader chrome"
```

---

### Task 4: Full suite verification

**Files:** modify only if a test fails — `test/comic_reader_widget_test.dart:208-236` and `test/brightness_controller_test.dart:80,97-106` are the likely spots.

**Interfaces:**
- Consumes: all of Tasks 1–3.
- Produces: a green full suite on branch `page-scrubber-design`.

- [ ] **Step 1: Run the full test suite**

Run: `flutter test`
Expected: PASS. Any test finding the page `Slider` by `find.byType(Slider).last` must be retargeted to `find.byType(PageScrubber).first`; the brightness `Slider` remains the only `Slider` in the chrome. Label assertions such as `'Page 1 of 20'` must still hold.

- [ ] **Step 2: Fix only the failures found in Step 1, then re-run**

Run: `flutter test`
Expected: PASS with no skipped/newly disabled tests.

- [ ] **Step 3: Commit**

```bash
git add -u
git commit -m "test: update reader chrome tests for page scrubber"
```
