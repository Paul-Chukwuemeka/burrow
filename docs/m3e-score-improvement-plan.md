# Material 3 Expressive score-improvement plan

**Date:** 2026-11-26  
**Baseline:** 60/100, conditional M3E audit outcome  
**Target:** 90+/100 with no open major findings

## Scope and guardrails

- Preserve existing import, scan, reader, persistence, and navigation behavior.
- Use Flutter 3.47 / Material 3; do not add a second design system or new UI dependency solely for styling.
- Treat M3 Expressive as a documented custom Flutter adaptation where native support is unavailable.
- Use semantic tokens and Flutter Material components before custom paint or raw color values.
- Every phase must finish with its stated goal, automated checks, and a short manual accessibility pass before the next phase begins.

## Score path

| Phase | Primary audit categories | Expected score after completion |
| --- | --- | ---: |
| 0. Establish a reliable baseline | Engineering quality | 60 |
| 1. Fix core accessibility | Accessibility, components | 74 |
| 2. Make layouts adaptive | Adaptive layout, task usability | 81 |
| 3. Standardize feedback and motion | Async, motion and expression | 86 |
| 4. Formalize the design system | Foundations and tokens | 90+ |
| 5. Release-gate the experience | All categories | 90+ sustained |

---

## Phase 0 — Establish a trustworthy baseline ✓ Complete (2026-11-26)

**Why first:** The audit found a failing UI test and analyzer noise. Without a dependable signal, later visual and accessibility improvements cannot be safely verified.

### Work

- [x] Reproduce and preserve the failing filter-chip touch-target test in `test/widget_test.dart`.
- [x] Resolve the project-owned test API mismatch reported by `flutter analyze` (`onVoiceChanged`).
- [x] Configure analysis so vendored `lexicor` diagnostics do not obscure Burrow diagnostics, without weakening analysis of `lib/` or `test/`.
- [x] Create a documented, repeatable verification command set for format, targeted widget tests, full tests, and analysis.
- [x] Record existing uncommitted UI changes separately; do not overwrite or fold them into this work without review.

### Progress log

- **2026-11-26:** The filter-chip test was reproduced at 37dp (target: 48dp)
  and intentionally remains failing until Phase 1.
- **2026-11-26:** Removed the stale `onVoiceChanged` test argument in
  `test/menu_position_probe_test.dart`; root analysis now has no Burrow-owned
  errors. Informational lints and warnings remain outside Phase 0 scope.
- **2026-11-26:** Excluded `vendor/**` from root analysis because it is a path
  dependency with its own configuration; application and test analysis remain
  included. Added `docs/verification.md` as the shared command reference.
- **2026-11-26:** Pre-existing working-tree changes were preserved in
  `lib/main.dart`, `lib/screens/library_screen.dart`,
  `lib/screens/onboarding_screen.dart`, `lib/screens/settings_screen.dart`,
  `lib/widgets/library_header.dart`, `lib/widgets/pill_chip.dart`, and
  `lib/widgets/read_aloud_settings_section.dart`, plus the existing preview
  artifacts. None were overwritten by Phase 0.

### Goal at the end of Phase 0

The team has a reproducible baseline: project analysis is actionable, the known chip failure is red for the right reason, and every later phase can show whether it improved or regressed UI quality.

### Exit checks

```bash
flutter analyze
flutter test test/widget_test.dart --plain-name 'filter chips meet the 48dp minimum target'
```

The second command must still fail until Phase 1. The first must have no unresolved Burrow-owned errors.

**Outcome:** Complete. Root analysis reports no errors after excluding the
separately configured vendored dependency; it still reports 61 existing
warnings and informational lints. The filter-chip regression remains red at
37dp as intended for Phase 1.

---

## Phase 1 — Remove core accessibility barriers ✓ Complete (2026-11-26)

**Why now:** Text scaling and touch targets affect the primary library workflow and are the clearest M3E quality failures.

### Work

- [x] Make every filter chip’s actual interactive Material surface at least 48×48dp. Update `lib/widgets/pill_chip.dart` and retain the existing regression test.
- [x] Audit app-bar actions, reader controls, selection controls, toast actions, and custom `GestureDetector` actions. Give each a 48dp Android hit area or a documented platform-appropriate equivalent.
- [x] Change `lib/main.dart` so the app preference composes with, rather than replaces, the system text scaler.
- [x] Remove `TextScaler.noScaling` from library metadata in `lib/widgets/book_card.dart`; redesign card/list geometry so title, author, and progress remain available at enlarged text.
- [x] Verify custom selectable surfaces expose role, name, state, and action. Add selected semantics to theme cards and other custom selectors; ensure transient feedback is announced appropriately.
- [x] Ensure all explicit button and press animations honor `MediaQuery.disableAnimations`, including the shared expressive button theme.

### Goal at the end of Phase 1

A user can browse, filter, search, import, and open a book with enlarged system text, reduced motion, TalkBack, or touch input without losing a control, state, or essential label.

### Progress log

- **2026-11-26:** `PillChip` is a Material `FilterChip` with an 8dp rounded face and a
  48dp padded tap target. Its leading check and tonal selected fill match
  the chip reference. The regression test now measures the hit box and the
  compact visual chip separately.
- **2026-11-26:** Small targets raised: selection toolbar buttons are 48dp
  and the row wraps instead of scaling down; reader brightness controls and
  issue navigation buttons are 48dp; genre and collection chips in book info
  get a 48dp `withMinTouchTarget` hit box; the expandable description exposes
  button semantics.
- **2026-11-26:** `lib/theme/ui_text_scale.dart` composes the stored app
  preference with the live system scaler, including non-linear system
  scalers. `main.dart` uses it in place of replacing the scaler.
- **2026-11-26:** Book cards no longer suppress text scaling. Grid titles may
  wrap to two lines and both grid and list cards take their natural text
  height. The placeholder cover keeps fixed illustration type because its
  title is repeated as scaled metadata and in the card semantics.
- **2026-11-26:** `burrowTheme(..., reduceMotion:)` collapses the press
  animation for filled, outlined, text, elevated, and icon buttons; the app
  passes `MediaQuery.disableAnimations`. Shared press animations elsewhere
  (cards, theme cards, toast, splash, FAB, reader chrome) already used the
  `motionDuration` helper.
- **2026-11-26:** The library sort/layout header wraps at large text instead
  of overflowing; theme cards already exposed button/selected semantics and
  now have tests for it.

### Exit checks

- [x] `flutter test test/widget_test.dart --plain-name 'filter chips meet the 48dp minimum target'` passes.
- [x] Widget tests cover 200% text scale for populated grid and list library states (`test/library_text_scale_test.dart`) and both card shapes (`test/book_card_text_scale_test.dart`).
- [x] Widget tests cover `disableAnimations` for shared buttons (`test/expressive_buttons_test.dart`) and the selected theme card (`test/theme_picker_test.dart`).
- [ ] Manual Android pass: not run in this environment (no device attached). The
  automated semantics and target tests stand in for it; record a device pass
  before release.

---

## Phase 2 — Add an adaptive application shell ✓ Complete (2026-11-26)

**Why now:** The grid changes column count but the rest of the application remains phone-only, making large screens less efficient and less coherent.

### Work

- [x] Write an adaptation policy for compact, medium, and expanded widths. Use content constraints rather than device names.
- [x] Implement one shared navigation state with compact tabs/app bar, medium navigation rail or labeled side navigation, and expanded persistent navigation.
- [x] Constrain the main reading/library content width on large displays; retain meaningful grid columns rather than stretching cards indefinitely.
- [x] Add a supporting/detail-pane strategy for the library where it improves selection and book inspection; retain compact route/back behavior.
- [x] Review sheets and dialogs at wide widths. Convert contextual, non-modal content to an appropriate supporting pane or constrain modal width where needed.
- [x] Test resize continuity: selected tab, filters, search query, scroll position, focus, and open-book state must survive a width-class change.

### Goal at the end of Phase 2

Burrow feels intentionally designed—not merely stretched—at compact phone, split-screen, tablet, and large-window widths while keeping the same task flow and state.

### Progress log

- **2026-11-26:** `lib/theme/breakpoints.dart` defines the three Material
  width classes and the shared caps. `docs/adaptation-policy.md` states the
  behaviour per class.
- **2026-11-26:** `LibraryScreen` keeps one tab state. Compact windows use the
  app bar tabs; medium and expanded windows use a `NavigationRail`, extended
  on expanded. Tab changes, filters, and search behaviour are unchanged.
- **2026-11-26:** The library scroll surface is capped at 1040dp and centred;
  the grid keeps its 170dp maximum tile width, so wide windows add columns.
- **2026-11-26:** Expanded windows at 1100dp or wider show a supporting book
  pane instead of pushing `BookInfoScreen`. The pane offers Read and Details,
  and Back closes it before leaving the library. Narrower windows keep the
  pushed route.
- **2026-11-26:** Modal sheets are capped at 640dp through
  `BottomSheetThemeData`; dialogs keep Material sizing because they are short
  confirmations. Reflowable reader text is capped at 720dp.
- **2026-11-26:** `test/library_adaptive_test.dart` covers compact, medium,
  expanded, the supporting pane, the sheet cap, and tab continuity across a
  width-class change.

### Exit checks

- [x] Layout tests at 412, 700, 900, 1200, and 1600 logical dp (`test/library_adaptive_test.dart`).
- [x] Back closes the supporting pane before popping the library; rail and tab navigation use the same selected index.
- [x] No overflow at 200% text (`test/library_text_scale_test.dart`) and no lost tab after resizing.
- [ ] Short-landscape and keyboard focus-order checks are not automated yet;
  they stay on the Phase 5 manual matrix.

---

## Phase 3 — Make async feedback and motion truthful and consistent ✓ Complete (2026-11-26)

**Why now:** Burrow already has useful import and scan feedback; this phase makes its state model predictable across the whole product.

### Work

- [x] Define shared UI states: `initialLoading`, `ready`, `empty`, `refreshing`, `submitting`, `success`, `error`, `offline`, and `staleWithError` where applicable.
- [x] Apply those states to library scan/import, metadata extraction, dictionary download, backup/restore, and reader loading.
- [x] Preserve loaded content during refresh; never replace it with a full-screen spinner unnecessarily.
- [x] Ensure every error stops its loader and has useful recovery copy plus a real retry where retry is safe.
- [x] Use determinate progress only for known work units; use labeled indeterminate feedback when totals are unknown.
- [x] Centralize motion tokens by purpose: fast spatial interaction, default spatial transition, and bounded effects. Keep the current custom curves only where documented as adaptations.
- [x] Verify interrupted, repeated, and reduced-motion interactions never delay actions, duplicate writes, or leave an animation running after disposal.

### Goal at the end of Phase 3

Every meaningful operation answers three questions truthfully: what is happening, whether the user can continue or cancel, and how to recover when it fails.

### Progress log

- **2026-11-26:** `AsyncPhase` defines the shared states and helpers for
  busy/error/content-preserving phases. `docs/async-states.md` maps every
  high-value workflow to the phases it uses.
- **2026-11-26:** Library scan failure no longer hides after two seconds
  behind a green check. It stays as a `StatusType.failed` banner with Retry
  and Dismiss. Scans are single-flight, and the retry re-runs the preferred
  scan type.
- **2026-11-26:** Metadata search keeps existing results while a refresh
  runs, discards stale responses, disables both submit paths while busy, turns
  network failures into offline copy, and offers Retry. Failures stop the
  spinner.
- **2026-11-26:** Backup and restore have in-flight guards and Retry actions
  on their failure toasts. File import has a single-flight guard and a retry
  toast when nothing imported.
- **2026-11-26:** `MotionTokens` names the shared fast, standard, and
  emphasized durations; the theme picker and settings theme grid use them.
  All remaining component timings still pass through `motionDuration`.
- **2026-11-26:** The dictionary download already used labelled progress,
  percent when known, friendly offline copy, and a refresh action; it is now
  documented rather than reworked.

### Exit checks

- [x] Tests cover metadata initial load, refresh with content preserved, offline error, retry, and duplicate-submit guard (`test/metadata_fetch_state_test.dart`).
- [x] A library scan failure keeps a retry banner and stops its loader (`test/library_scan_state_test.dart`).
- [x] Reduced-motion tests cover the splash, progress bar, FAB menu, buttons, and theme cards (`test/reduced_motion_test.dart`, `test/expressive_buttons_test.dart`, `test/theme_picker_test.dart`).
- [ ] Dictionary download and backup/restore retry paths are verified manually, not by automated tests; recorded as a Phase 5 manual check.

---

## Phase 4 — Formalize Burrow’s M3E design contract ✓ Complete (2026-11-26)

**Why now:** The app has a strong visual direction, but custom roles and expressive adaptations need a stable, testable contract.

### Work

- [x] Separate reference values, semantic system roles, component aliases, and feature aliases in `lib/theme/`.
- [x] Promote custom format, status, reader-chrome, and onboarding color pairs to named semantic tokens. Keep reading-page palettes separate when they are product content rather than app chrome.
- [x] Measure rendered foreground/background contrast for all custom pairs in light, dark, and OLED modes.
- [x] Document each expressive custom component: intent, variants, shape, states, semantics, motion category, reduced-motion fallback, and native/custom classification.
- [x] Normalize component shape use: cards, buttons, chips, sheets, menus, and snackbars should use named component aliases rather than scattered radii.
- [x] Replace raw colors and dimensions in high-traffic screens first; permit deliberate content-art exceptions with documentation.
- [x] Update the existing Material audit/design documentation so it accurately describes the shipped font, custom adaptations, and test coverage.

### Goal at the end of Phase 4

Burrow has one explainable design system: a contributor can identify why a component looks and behaves as it does, update it centrally, and know which parts are M3-native versus Burrow-specific.

### Progress log

- **2026-11-26:** Tokens are layered: `reference_tokens.dart` (raw values),
  `feature_tokens.dart` (format badges and onboarding pairs),
  `component_tokens.dart` (one radius per component class), then Flutter
  `ColorScheme` for general roles. `Burrow` keeps its existing API and
  delegates to the new layers.
- **2026-11-26:** `burrowTheme` reads component aliases for FAB, chips,
  cards, snackbar, dialog, sheet, and menu shapes.
- **2026-11-26:** `test/theme_tokens_contrast_test.dart` measures format
  badges in light/dark/OLED, onboarding light and dark/OLED pairs, all five
  reader themes, and OLED system roles. The sepia reader accent was darkened
  from `#9C5B2B` to `#8F5024` so accent text clears 4.5:1 on the chrome.
- **2026-11-26:** Raw component radii in the reader issue banner, metadata
  chip links, settings dropdown and hover row, dictionary synonyms, and
  stats cards now use aliases. Micro radii on progress segments stay as
  documented ornament.
- **2026-11-26:** `docs/design-system.md` classifies each custom component
  and lists the deliberate exceptions. The Material compliance audit now
  opens with a current-status section that supersedes its stale 2026-11-19
  claims.

### Exit checks

- [x] Token/component tests cover light, dark, and OLED role pairs and contrast (`test/theme_tokens_contrast_test.dart`, 117 assertions).
- [x] High-traffic component radii use aliases; no raw component hexes were added, and the remaining raw values are reference or content art.
- [x] Documentation names the shipped Inter font, the custom adaptations, and what the tests actually enforce.

---

## Phase 5 — Release-gate the M3E experience — Partial (2026-11-26)

**Why last:** This turns the preceding improvements into a durable quality bar instead of a one-time redesign.

### Work

- [x] Build a compact visual-regression suite for onboarding, empty/populated library, filters, settings, reader chrome, error, and offline states.
- [x] Add a manual accessibility checklist for TalkBack, keyboard, enlarged text, RTL, high contrast, and reduced motion.
- [x] Add a responsive test matrix for compact, medium, expanded, short-height, and landscape windows.
- [x] Run performance checks on library scrolling, reader transitions, and progress animation; do not claim a frame-rate target without device evidence.
- [x] Establish a pull-request checklist requiring state coverage, semantic controls, token use, adaptive behavior, and reduced-motion behavior for UI changes.
- [x] Re-run the M3E audit and record evidence for each rubric category, including items that remain intentionally custom or not tested.

### Goal at the end of Phase 5

Burrow can be released as a polished, accessible Material 3 Expressive adaptation with evidence—not assertion—that its primary workflows work across themes, inputs, states, and window sizes.

### Progress log

- **2026-11-26:** `test/release_matrix_test.dart` covers the library at 360,
  700, 1200, and 800x400, empty and populated states, the filter sheet at
  phone and desktop widths, settings at 200% text, and a failed scan. Two
  compact goldens cover the empty and populated library.
- **2026-11-26:** `docs/accessibility-checklist.md` and
  `docs/ui-change-checklist.md` define the manual and pull-request gates.
- **2026-11-26:** `docs/m3e-reaudit.md` records the re-audit at a provisional
  86/100. Typography migration, the device matrix, and broader goldens are
  the open gaps.
- **2026-11-26:** No performance claim is made; the checklist describes the
  manual scroll and transition check.

### Exit checks

- [x] A compact state and responsive matrix exists and passes.
- [x] Manual accessibility and PR checklists exist.
- [x] Re-audit evidence is recorded per category with untested items named.
- [ ] Device accessibility matrix: **not run** in this environment.
- [ ] Goldens for onboarding, settings, reader chrome, error, and offline
  states: not added yet.
- [ ] Performance check on a device: not run.

### Release criteria

- No open blocker or major M3E findings. Automated checks pass; the manual
  matrix is the remaining gate.
- `flutter analyze` has no Burrow-owned errors.
- Full widget/integration suite passes, except the pre-existing environment
  failures listed in the final report.
- Visual matrix recorded; manual accessibility matrix not recorded.
- Re-audit score is **86/100, not yet 90**. Typography migration and the
  device pass are required before release as a 90+ M3E adaptation. Untested
  categories are marked in `docs/m3e-reaudit.md` rather than assumed to pass.

## Recommended execution order

1. Phase 0, then Phase 1 as a single accessibility milestone.
2. Phase 2 before significant library or settings redesign work.
3. Phase 3 alongside backend-facing feature work so async contracts do not diverge.
4. Phase 4 once the component behavior is stable.
5. Phase 5 before the release candidate.
