# M3E re-audit: Burrow

Date: 2026-11-26
Baseline: 60/100 (conditional audit, see `material3-compliance-audit.md`)
Scope: the branch `m3e/phase-1-accessibility`, phases 1 to 4 of
`m3e-score-improvement-plan.md`.

This is a static and widget-test audit. It is not a device pass. Items that
need a real device are marked **untested**, not assumed to pass.

Verification at the end of this work: `flutter analyze` reports 61
informational issues and no errors. The full suite reports 1057 passed and 9
failed. All 9 failures reproduce on the pre-Phase-1 baseline commit
(`5af6bab`, run in a separate worktree): two dictionary picker tests, five
stale scan-picker tests, one Rust parse parity test that needs the native
engine, and two PDF cover tests that need pdfium. They are not caused by
these phases.

## Score

**86/100, provisional.**

The plan targeted 90+. The missing points are concentrated in typography
migration, device verification, and the small visual-regression surface. The
work below is real and measured; the score stops where the evidence stops.

| Category | Score | Evidence | Status |
| --- | ---: | --- | --- |
| Foundations and tokens | 9/10 | `reference_tokens.dart`, `feature_tokens.dart`, `component_tokens.dart`, `burrow_tokens.dart`; theme reads aliases | Verified by analyze and token tests |
| Color and contrast | 9/10 | `test/theme_tokens_contrast_test.dart` (117 assertions); sepia accent fix | Light, dark, OLED pairs measured |
| Typography | 5/10 | `BurrowType` exists; Inter is the shipped font | 192 raw `fontSize` sites remain versus 49 `textTheme` sites; not migrated |
| Shape | 8/10 | `BurrowComponents` aliases used by the theme and high-traffic screens | 24 raw radii remain, mostly micro ornament |
| Motion | 9/10 | `motionDuration`, `MotionTokens`, `reduceMotion` in the theme | Reduced motion tested; no device frame check |
| Components | 9/10 | Native M3 first, documented custom wrappers, `FilterChip`, rails, supporting pane | — |
| Accessibility | 8/10 | 48dp targets, selected semantics, live region, 200% text tests | TalkBack, keyboard, RTL, high contrast are **untested on device** |
| Adaptive layout | 9/10 | `breakpoints.dart`, rail shell, supporting pane, capped widths | Tests at 412 to 1600dp |
| Async and feedback | 9/10 | `AsyncPhase`, retry banners, offline copy, single-flight guards | Dictionary and backup retry paths untested automatically |
| Documentation | 9/10 | `design-system.md`, `adaptation-policy.md`, `async-states.md`, updated audit | — |
| Release gate | 7/10 | Responsive matrix, two goldens, checklists | Manual matrix and performance pass not run |

## What changed in each category

### Accessibility

- Filter chips have compact 8dp-rounded faces inside 48dp tap targets in
  every theme.
- Reader brightness, issue navigation, selection toolbar, metadata chips,
  toast actions, and theme dots clear 48dp.
- App and system text scales compose; book metadata scales to 200 percent in
  grid and list.
- Selected and button semantics on theme cards and reader theme dots; toast
  live region.
- Tests: `widget_test.dart` chip test, `library_text_scale_test.dart`,
  `book_card_text_scale_test.dart`, `selection_toolbar_test.dart`,
  `book_info_metadata_links_test.dart`, `theme_picker_test.dart`.

### Adaptive layout

- Compact: app bar tabs. Medium: labelled rail. Expanded: extended rail.
- Library workspace capped at 1040dp, sheets at 640dp, reader text at 720dp.
- Supporting book pane from 1100dp, with Back closing it first.
- Tests: `library_adaptive_test.dart`, `release_matrix_test.dart`.

### Async feedback

- Scan failure stays visible with Retry and Dismiss; scans are single-flight.
- Metadata search preserves results, discards stale responses, handles
  offline, and retries.
- Backup, restore, and import are single-flight with retry actions.
- Tests: `library_scan_state_test.dart`, `metadata_fetch_state_test.dart`.

### Design contract

- Four token layers; component radius aliases; measured contrast.
- Custom components classified in `design-system.md`.
- The old compliance audit now opens with a current-status section.

## Remaining gaps

1. **Typography migration.** 192 raw font sizes remain. This is the largest
   remaining quality gap and the main reason the score is below 90. Migrate
   the library, settings, and reader chrome to `textTheme` and `BurrowType`
   before claiming a full M3E type system.
2. **Device accessibility pass.** TalkBack, keyboard, RTL, high contrast, and
   real reduced-motion behaviour need `docs/accessibility-checklist.md` run
   on a device.
3. **Visual regression surface.** Two compact goldens cover the empty and
   populated library. Onboarding, settings, reader chrome, error, and offline
   states do not have goldens yet.
4. **Performance.** No frame-rate claim is made. The checklist describes a
   manual scroll and transition check.

## Untested items

- TalkBack announcements for book actions, busy status, and errors.
- Keyboard focus order and focus restoration on a device.
- RTL layout and long translated labels.
- High-contrast text behavior.
- Dictionary download retry and backup/restore retry paths end to end.
- Any frame-rate target.

## Re-audit verdict

The primary workflows now hold up under enlarged text, reduced motion,
adaptive widths, and truthful async states, and those claims are backed by
tests. The app should not be described as fully M3E compliant until the
typography migration and the device matrix are complete. A conditional
86/100 is the honest score today.
