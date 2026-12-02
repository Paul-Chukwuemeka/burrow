# EPUB pagination audit

Date: 2026-12-02

## Scope and verdict

Reviewed the Rust EPUB projection's consumers, `lib/services/paginator.dart`, `lib/utils/page_spans.dart`, and the reader's layout and pagination paths. This is an implementation review with targeted Flutter tests and synthetic probes, not a comparison against a browser or an EPUB conformance suite. Full EPUB pagination fidelity cannot be confirmed: the flattened text model intentionally does not preserve general block layout, and the bugs below violate even the reader's own page-coverage and measurement invariants.

The driver lays out each newline-delimited paragraph with Flutter `TextPainter`, uses its line metrics and hit testing to derive UTF-16 ranges, and accumulates lines against the page height less six pixels. It emits page slices, dropping boundary whitespace. Images are represented as placeholders with dimensions shared in principle by measurement and rendering. The reader uses synchronous and incremental instances of this driver and stores chapter-local offsets.

## Confirmed bugs

### P1 — Bidirectional text can lose characters

`lib/services/paginator.dart:274-296` probes the *left* edge of each visual line and treats the resulting logical offset as its beginning. This is not true for right-to-left runs. A Flutter probe using `('אבג דהו זחט יכל מנס עפצ קרש תאב ' * 20)`, width 100, height 80, font size 16 and `TextDirection.ltr` returned the first page as `[3, 19)`, losing the first three Hebrew characters. The reader itself currently passes LTR (`lib/screens/reader_screen.dart:1338-1345`), so this is not limited to a hypothetical RTL caller. With RTL direction the same probe began at offset 4 and also produced gaps containing non-whitespace. Investigate logical line boundaries via line-boundary APIs and test mixed-direction text and every paragraph/page transition for coverage.

### P1 — Whitespace-only chapters yield zero pages

`Paginator.paginate` special-cases only the empty string (`lib/services/paginator.dart:511-513`); whitespace-only nonempty text is discarded by `_buildNextPage` (`:169-183, 207-213`). A probe of three spaces returned an empty page list; `pageIndexFor` then returns -1 (`:542-552`). Empty chapters are also inconsistent across entry points: the incremental driver's `isDone` is immediately true for empty text, and `toPaginator()` returns no pages, whereas one-shot pagination returns `[0, 0)`. Test whitespace-only spine items, empty incremental chapters, and navigation across them; establish one consistent nonempty page-list invariant.

### P2 — Active search can invalidate measured line breaks

The paginator measures the original style runs only (`lib/services/paginator.dart:317-326`), while the current search match is rendered bold (`lib/utils/page_spans.dart:240-248`). When bold glyph widths differ, a match near a wrap boundary can change the rendered wrapping or height without repagination, potentially clipping or moving text inside an already assigned page. This is established by the differing styles in code; its visible impact depends on font and text. Test a real proportional font and a match at the end of a full page. Prefer a metric-neutral highlight or measure the active styling.

### P2 — Scaled blank lines use unscaled metrics

`ChapterPaginationDriver` accepts a `textScaler` for the main `TextPainter` (`lib/services/paginator.dart:65-76`), but `_lineHeightFor` constructs its blank-line probe without that scaler (`:436-442`). Consequently non-default scaling can underestimate the height of paragraph gaps. The reader currently explicitly uses no scaling, so this is an API-level defect rather than a demonstrated issue in the current reader path. Test non-unit and nonlinear scalers against rendered page height.

## Edge cases and fidelity limits to investigate

- The minimum page budget and unconditional acceptance of the first line (`lib/services/paginator.dart:186-195`) deliberately make progress when a line is taller than the viewport or first-page inset leaves insufficient room; this can overflow. Exercise very short viewports, large fonts, large inset, and images near page height. Distinguish unavoidable overflow from sizing defects.
- Measurement lays out whole paragraphs, while rendering lays out page substrings. Their context can affect bidirectional ordering, shaping, and line breaks; the general claim that slices wrap identically requires coverage beyond Latin/CJK tests. Check Arabic joining, mixed-direction punctuation, soft hyphens, combining sequences, and line breaks around inline images.
- Blank lines and whitespace are deliberately discarded at page boundaries, including leading blank lines. Check poetry, preformatted material, multiple intentional blank lines, and whitespace-only content against product expectations. Only ASCII space, tab, CR and LF are classified as whitespace (`:462-465`).
- A single extremely long paragraph is laid out in one synchronous operation despite chunked pagination; test responsiveness and memory with a large unbroken paragraph. `_fillPending` repeatedly sums its buffer and image lookup scans chapter images for each paragraph; profile image-heavy or highly fragmented chapters before assigning severity.
- Flattened style runs cannot reproduce general nested block geometry, list indentation, tables, CSS fragmentation rules, widows/orphans, or fixed-layout EPUBs. These are architectural fidelity limits, not individually reproduced regressions. Compare representative EPUBs against a reference renderer before claiming standards-level fidelity.
- Test missing, duplicate, unsorted, or unmatched image placeholders and style runs, and very narrow or zero-sized viewports. Measurement expects sorted image/run offsets; render construction has different handling for unmatched placeholders.

## Verification

`flutter test test/pagination_audit_probe_test.dart test/paginator_line_metrics_test.dart test/reader_image_sizing_test.dart` passed (11 tests). The temporary diagnostic probe was removed after collecting its output; it printed page ranges rather than asserting the known bugs. Existing tests cover selected graphemes, CJK, chunk consistency, line metrics, and image sizing, but passing them does not establish EPUB or bidi fidelity. No reference-renderer comparison or on-device audit was performed.

## Follow-ups after fixes

- The P1 and P2 findings in this audit were fixed and covered by regression tests in `test/paginator_line_metrics_test.dart` and `test/page_spans_test.dart`.
- The reader still hardcodes `TextDirection.ltr` at `lib/screens/reader_screen.dart:1343` and `:1394`, so right-to-left books render in left-to-right order. Page ranges are now logically correct, but document direction remains a separate fix.
- Bidi page slices can still reorder visually because each page renders its substring independently; measurement now matches logical line boundaries, not necessarily the reordering of a standalone slice.
- The current search match is now highlighted with colour and background strength only, never bold, so highlighting cannot change line breaks after pagination.

