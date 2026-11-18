# Burrow — Page scrubber redesign

Date: 2026-11-18
Status: approved to begin

## Intent

The reader's bottom chrome currently shows a generic `Slider` plus a label. It
answers "where am I in the book?" but not "where am I in this chapter?", and it
looks like a stock control rather than part of the reader. Replace it with a
purpose-built scrubber that shows both levels of progress at once, with chapter
boundaries visible on the track itself.

## Prior art

- **Kindle:** bottom slider with dots for chapter markers, grey fill for
  progress, and a small triangle marking the start of the current reading
  session; page/location count and percent alongside.
- **Apple Books:** draggable bottom slider that navigates by page or chapter, a
  position indicator in scrolling mode, "page X of Y", and percent in Contents.
- **KOReader:** two bars — a thin chapter-progress bar at the top that shrinks
  toward the centre and a book-progress bar below, with chapter ticks, a
  session marker and time left.
- **Kobo:** header and footer display both chapter and book progress; progress
  bar with chapter markers and a next-chapter control.
- **CrossPort:** scrubber names the chapter as you drag, with undo for jumps and
  a toggle between percent and other units.
- **Takeaway:** no reader shows only one number. The strongest designs pair an
  overall book track with chapter-level detail through a second bar, ticks, a
  highlighted band, or a live drag label. This design uses ticks plus a band on
  a single slim track.

## Goals

- Show whole-book progress and current-chapter progress simultaneously, without
  a second bar competing for space.
- Make chapter boundaries and their relative lengths visible before the reader
  touches anything.
- Keep the existing jump behaviour (drag to seek, tap the label to type a page).
- Use the reader's theme colours and stay quiet enough to read past.

## Non-goals

- No new progress model in the database; nothing new is persisted.
- No session-start marker, time-left estimate, or chapter-map timeline.
- No chapter band for PDF or comics (see Decisions).
- No change to how pages are laid out, saved, or restored.

## Anti-goals

- A chunky second progress bar above the slider — the thing this replaces.
- Ticks so dense they turn into noise on books with many chapters.
- Any interaction that makes the reader accidentally jump while tapping the
  chrome to reveal/hide it.

## Decisions

From the design conversation:

- One continuous **track with chapter ticks**. A faint **band** highlights the
  current chapter between its two ticks.
- **Pill-shaped thumb**, replacing the stock circular thumb.
- **Thin metrics**: 4px track, 9px band, 2×9px ticks, 5×12px pill.
- The band follows the thumb while dragging and a tooltip names the hovered
  chapter and page.

My calls (not agreed explicitly — change if wrong):

- **EPUB/TXT only** get ticks and the band. Comics have no chapter map. PDF has
  an optional outline, but its nodes are nested and not guaranteed to cover the
  document, so PDF gets a plain track with no ticks or band. Revisit PDF outline
  ticks as a separate slice if wanted.
- **Hide ticks above ~20 chapters**, keeping the band. Below that, draw one tick
  at each chapter start. This avoids a solid comb on long books.
- The drag tooltip shows the chapter title (truncated) and the target page; the
  pill grows slightly and gains a shadow while dragging.
- The existing tappable label stays tappable for "Go to page". For EPUB it reads
  `Chapter N of M · <title>`; for PDF/comics it keeps its current text. A new
  right-hand readout shows `Book X%` above the track in every mode, so the old
  percent in the PDF/comic label is removed to avoid saying it twice.
- Below the track, EPUB reads `Page A of B` on the left and `Y% of chapter` on
  the right. PDF/comics leave that row empty: their page count stays in the
  tappable label above the track, so no number is said twice.
- On comics in a series, issue buttons already occupy the label row's right
  end, so `Book X%` moves to a slim dedicated row immediately above the track.
  In every other mode it sits at the right end of the label row.

## Interaction contract (resolved after builder check)

- **Drag is preview; release commits.** While the pointer moves, the pill,
  band, tooltip and readouts update locally, but the reader's jump code is not
  called. On pointer-up the new widget calls the existing `onChanged` callback
  **once** with the same value domain as the old `Slider` (EPUB: 0-based flat
  page; PDF/comic: 1-based page). This preserves the readiness-retarget logic
  in the callback and stops it fighting the finger mid-drag.
- **Shown target equals landed target.** When the hovered chapter is not ready,
  the tooltip shows the retargeted chapter-start page, not the raw hovered
  page. The band still highlights the hovered chapter's span.
- A tap without a drag does not seek; the label tap remains the way to type a
  page number.

## Constraints and existing code

- `ReaderScreenState` already has everything needed for EPUB (all paths relative
  to `lib/screens/reader_screen.dart`):
  - `_flatStart` prefix sums and `_flatTotal`, rebuilt by `_recomputeFlatIndexes()`
    (`:115-131`); chapter start = `_flatStart[c]`, chapter end =
    `_flatStart[c+1]-1` (last chapter: `_flatTotal-1`).
  - `_refAt(flatIndex)` (`:999-1021`) returns `(chapterIndex, pageIndex)` and
    skips zero-page chapters.
  - `_paginators[c].pages.length` is the chapter's page count;
    `_paginationReady[c]` tracks background layout.
  - `_doc.chapters[c].title` is the chapter title.
  - Placeholder chapters are possible during reflow. The current slider callback
    (`:3090-3100`) retargets to the chapter start when the destination chapter
    is not ready; the new control must keep calling the same callback so that
    behaviour is preserved.
- The chrome helper `_chrome(...)` (`:3538-3905`) is called four times: PDF
  (`:2512`), comic horizontal (`:2690`), comic vertical (`:2779`), EPUB
  (`:3090`). Values differ: EPUB is a **0-based flat page index**, PDF and comic
  are **1-based page numbers**. The new widget should keep the same value domain
  per mode — `onChanged` still receives the same numbers — so jump code is
  untouched.
- The brightness `Slider` is also inside the chrome (`:3771-3795`). Tests use
  `find.byType(Slider).last` for the page slider
  (`test/comic_issue_nav_widget_test.dart:192-215`); they must be updated to find
  the new widget. `test/comic_reader_widget_test.dart:208-236` asserts on the
  page label text.
- `SegmentedProgressBar` (`lib/widgets/progress_bar.dart:9-79`) is the existing
  `CustomPaint` pattern to follow. No `SliderComponentShape` exists in the repo.
- Theme colours: `ReaderSettings.colors` → `ReaderTheme` with `background`,
  `text`, `muted`, `accent` (`lib/models/reader_settings.dart:55-129,324`).
- Comic issue navigation and its label live in `_chrome` (`:3546-3565,
  3850-3877`) and must survive the swap.

## User flow

1. Open a book. The chrome shows one slim track. Chapter ticks and the current
   chapter band are visible for EPUB/TXT; PDF and comics show a plain track.
2. Read normally. The pill sits at the current position; the band moves as the
   reader crosses a chapter boundary.
3. Drag the pill. The band and tooltip follow; releasing jumps to the shown
   page. Dragging into an unready chapter keeps today's retarget-to-start
   behaviour.
4. Tap the label. The existing Go-to-page dialog opens and jumps as before.

## Visual and interaction spec

- Track: 4px high, rounded, `muted` at 0.3 opacity; filled portion `accent`.
- Band: 9px high, `accent` at ~0.16 alpha with a ~0.4 alpha border, spanning
  `_flatStart[c]` to `_flatStart[c+1]-1` in track coordinates.
- Ticks: 2px wide, 9px tall, `muted`, at each `_flatStart[c]` for `c > 0`;
  omitted entirely when chapter count exceeds ~20.
- Pill: 5×12px rounded rectangle, `accent` with a 1px `background` border.
  While dragging: ~7×15px plus a soft shadow.
- Tooltip (only while dragging): small dark bubble above the pill with chapter
  title and target page.
- Readouts: chapter/book above, page/chapter-percent below, in the reader's
  muted/text colours and small type (9–10px equivalent).
- Gesture: horizontal drag only; value derived from pointer x within track
  bounds and clamped. Tap alone does not seek. Accessibility: semantics with
  slider role, current/min/max values and increase/decrease actions.

## Done when

- EPUB/TXT chrome shows ticks, a highlighted current-chapter band, the pill
  thumb, and both progress readouts; the band follows drags.
- PDF and comic chrome still show correct page labels, issue navigation and a
  working plain track; no ticks or band appear.
- Large-chapter-count and unready-chapter cases render without exceptions and
  jumps still land correctly.
- Existing reader/chrome tests pass, with slider tests retargeted to the new
  widget and at least one test covering the band and chapter percentages.
