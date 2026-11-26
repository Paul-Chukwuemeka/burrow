# Material 3 compliance audit: Burrow

Date: 2026-11-19
Branch: `audit/material3-compliance`
Scope: static audit of `lib/`, `pubspec.yaml`, `design/`, and the design assertions in `test/`.

## Current status (2026-11-26)

This section supersedes the 2026-11-19 verdict and any earlier claim it
contradicts. The rest of the document is kept as the historical audit.

- **Reduced motion:** implemented. Every animated component routes its
  duration through `motionDuration` or the named `MotionTokens`, and the app
  passes `MediaQuery.disableAnimations` into `burrowTheme`, so button morphs
  settle instantly. Tested in `reduced_motion_test.dart` and
  `expressive_buttons_test.dart`.
- **Touch targets:** filter chips, reader brightness and issue controls,
  selection toolbar actions, metadata chips, toast actions, and theme dots
  clear 48dp. Tested where the widget is directly pumpable.
- **Semantics:** theme cards and theme dots expose button and selected state;
  the toast is a live region; custom selectors have labels. Tested for the
  onboarding theme cards.
- **Type tokens:** `BurrowType` holds the M3 scale. The shipped UI font is
  static Inter, with a user override. The "Roboto Flex bundled" claim in
  `design/library-redesign.md` was corrected.
- **Color:** custom pairs are layered into reference, feature, and component
  tokens. Reader muted text and accent text clear 4.5:1 in all five themes;
  the sepia accent was darkened from `#9C5B2B` to `#8F5024`.
  `test/theme_tokens_contrast_test.dart` measures format badges, onboarding
  light/dark/OLED pairs, every reader theme, and OLED system roles.
- **Shape:** grid cards use `shapeMd`; component radii come from
  `BurrowComponents` aliases rather than scattered literals.
- **Navigation:** compact windows keep the app bar tabs; medium and expanded
  windows use a navigation rail, with a supporting book pane on wide
  windows. See `docs/adaptation-policy.md`.
- **Async feedback:** scan, import, metadata, dictionary, backup, restore,
  and reader loading use the shared `AsyncPhase` contract in
  `docs/async-states.md`, with retries where repeating is safe.
- **Design contract:** `docs/design-system.md` classifies every custom
  component as native, wrapper, or adaptation and records the exceptions.

Remaining work is the release gate: visual regression, the manual
accessibility matrix, and a re-audit score (Phase 5 of
`docs/m3e-score-improvement-plan.md`).

## Fix status (updated 2026-11-19)

The P0 and P1 fixes from section 6 are implemented and merged into `main`,
with a final review pass on top. The commit trail is in `git log`; the merge
commit is `Merge Material 3 compliance fixes`.

- M1 reduced motion: fixed. `motionDuration` collapses animated durations to
  zero when `MediaQuery.disableAnimations` is true.
- C2 reader muted contrast: fixed. All five themes now clear 4.5:1 on both the
  page and the chrome.
- A2 touch targets: fixed. A 48dp minimum hit box is enforced by
  `withMinTouchTarget` and explicit button constraints.
- A1 and A3 semantics: fixed. The toast is a live region and custom selectors
  expose button and selected states.
- C1 reader color roles: partly fixed. Component surfaces come from a
  `ColorScheme` derived from the reader accent. The reading-content palette
  stays custom by design.
- S1 grid card radius: fixed. Cards use `Burrow.shapeMd`.
- T1 and T2 type tokens: partly fixed. `BurrowType` holds the M3 scale and 34
  exact-value raw sizes were migrated. Off-scale sizes such as 13 remain.
- T3 and D1 documentation: fixed. The design doc now names Inter and states
  what the tests actually enforce.

A final review pass found and fixed four gaps in those claims: OLED muted text
was tuned against the old chrome hex rather than the new M3 surface and has
been lightened; the two `GestureDetector` controls now use
`HitTestBehavior.opaque` so the expanded hit box is actually tappable; eight
remaining animation durations now pass through `motionDuration`; and the
splash and onboarding controllers restart after their duration is set to zero.

Remaining nits are listed under "Deferred minors" in the ledger.

This is a static audit. I did not run the app on a device or take screenshots. I checked contrast by computing WCAG relative luminance from the hex values in code. I used the Material 3 and Material 3 Expressive token tables published on m3.material.io, cross checked against the MD3 token reference and the Saglitz Design knowledge base entry last verified 2026-07-08.

## 1. Verdict

The library, onboarding, and home UI follow Material 3 and Material 3 Expressive well. The theme is seeded, tokenized, and uses M3 color roles consistently. The reader is a separate story. It uses a hardcoded palette that bypasses the M3 `ColorScheme`, and it carries most of the real problems.

The highest priority issues are accessibility, not style. Reduced motion is not handled anywhere. Reader secondary text fails WCAG AA in every reader theme. Many touch targets are below 48dp, and several custom controls do not expose a button or selected state to screen readers.

The design documents also overstate what is shipped. The library redesign doc calls the type scale "Roboto Flex variable font, bundled", but the app ships static Inter. It calls the shape and accessibility contract "test-enforced", but the tests only cover placeholder contrast, chip height, and a few semantics nodes.

| Pillar | Status | Short reason |
| --- | --- | --- |
| Color and theming | Partial | Strong M3 in library, custom palette in reader |
| Typography | Partial | M3 text theme intact, but 185 raw font sizes and a stale doc |
| Shape | Partial | Centralized tokens, but values and component mapping drift |
| Elevation and surfaces | Compliant | Flat cards, tonal containers, almost no ad hoc shadows |
| Motion | Partial | Some M3 easing, many bespoke curves, no reduced motion |
| Components | Partial | Mostly M3 widgets, several custom reimplementations |
| Accessibility | Needs work | Contrast, touch targets, semantics, reduced motion |

Definitions used in this report:

- `[critical]` blocks a claim of M3 compliance.
- `[important]` should be fixed before the app is called M3 Expressive compliant.
- `[nit]` is a cleanup item that does not block.

## 2. Baseline used

Material 3 Expressive corner scale, in dp: none 0, extra small 4, small 8, medium 12, large 16, large increased 20, extra large 28, extra large increased 32, extra extra large 48, full pill.

Default component mapping: chips small, cards medium, FAB large, menus small, dialogs and bottom sheets extra large, snackbars extra small, buttons full.

M3 baseline type scale, in sp: display 57/45/36, headline 32/28/24, title 22/16/14, body 16/14/12, label 14/12/11. Material 3 Expressive adds emphasized styles with heavier weights.

M3 color: roles from a seed, not hardcoded hexes in components. Light and dark schemes come from one seed. WCAG AA target is 4.5:1 for normal text and 3:1 for large text.

M3 motion: spring based physics in Expressive, with legacy easing tokens `emphasized`, `emphasizedDecelerate`, `emphasizedAccelerate`, `standard`, `standardDecelerate`, `standardAccelerate` and durations from 50ms to 1000ms. Reduced motion must fall back to fades or the standard scheme.

M3 components: minimum touch target 48 by 48dp, with the visual element allowed to be smaller. Top level destinations normally use `NavigationBar` or `NavigationRail`.

## 3. What follows Material 3, confirmed

### 3.1 Theme foundation

`lib/main.dart:271` sets `useMaterial3: true`. Light and dark schemes come from `ColorScheme.fromSeed(seedColor: Color(0xFF2E6E4E))` at lines 119 to 139. A brand seed is fully M3 compliant because `fromSeed` generates the tonal palettes.

`lib/main.dart:268` to 319 themes the AppBar, FAB, Chip, Card, SnackBar, BottomSheet, progress indicators, popup menu, and divider from M3 roles. Line 273 uses `InkSparkle.splashFactory`, and line 290 uses `RoundedSuperellipseBorder`. Both are Expressive touches.

No deprecated M2 color roles are used. There is no `primaryVariant`, `background`, or `onBackground` from `ColorScheme`, and no `withOpacity`. All 75 alpha adjustments use `withValues(alpha:)`, which is the current API.

### 3.2 Color in the library UI

M3 roles are used consistently: `scheme.surface` on the AppBar, `scheme.surfaceContainerLow` on cards and sheets, `scheme.outlineVariant` on chips and dividers, `scheme.primaryContainer` on progress tracks, `scheme.surfaceContainerHigh` on popup menus, and `scheme.scrim` for scrims. Examples are `lib/main.dart:275` to 319, `lib/widgets/book_card.dart:306` to 315, `lib/screens/library_screen.dart:1803` and 2436, and `lib/screens/stats_screen.dart:416` to 777.

The EPUB format badge uses `primaryContainer / onPrimaryContainer`, a correct role pair, at `lib/theme/burrow_tokens.dart:52`.

### 3.3 Shape, elevation, and surfaces

Shape tokens are centralized in `lib/theme/burrow_tokens.dart:12` to 24 and used across screens. Cards use `elevation: 0` plus `surfaceContainerLow` at `lib/main.dart:287` to 294. That is textbook M3 tonal elevation. Tonal container roles are used widely for chips, bars, and fills. The only notable shadows in the library area are small custom shadows in the reader, covered in section 4.

### 3.4 Motion

Several animations use M3 easing tokens. `progress_bar.dart:33` to 34 uses 600ms with `Easing.emphasizedDecelerate`. The reader cover dissolve at `reader_screen.dart:4807` uses 750ms with `Easing.emphasizedAccelerate`. The onboarding and header staggers use `Easing.emphasizedDecelerate` at `onboarding_screen.dart:94` and `library_header.dart:154` to 163. Durations are mostly inside the M3 100ms to 700ms band.

### 3.5 Typography foundation

`lib/main.dart:272` applies the chosen font family on top of Flutter's default M3 `Typography.material2021`, so role sizes and line heights stay at the M3 baseline. There is no custom `textTheme` override. `lib/main.dart:111` to 114 routes the user text scale through `MediaQuery`, so accessibility scaling is preserved.

There are 45 uses of `textTheme.<role>`. The doc aligned details are real: `book_card.dart:33` to 37 uses `bodySmall` at 12.5 with weight 700, `library_header.dart:41` uses `headlineSmall` with weight 800 and letter spacing minus 0.5, and `book_cover.dart:187` to 220 implements the 15sp to 8.5sp auto fit placeholder title.

### 3.6 Components

Standard M3 widgets are used widely: `FilledButton`, `OutlinedButton`, `TextButton`, `IconButton`, `SegmentedButton`, `Switch`, `CheckboxListTile`, `AlertDialog`, `SimpleDialog`, `PopupMenuButton`, `ListTile`, `CircularProgressIndicator`, and `showModalBottomSheet` in 41 places. `squishy_button.dart:67` to 111 is a good Expressive example because it wraps M3 buttons in a press animation and honors the color scheme.

### 3.7 Accessibility wins

`page_scrubber.dart:102` to 109 exposes full slider semantics with label, value, increased value, decreased value, and increase and decrease actions. `pill_chip.dart:21` to 25 and `library_filter_widgets.dart:65` to 69 enforce a 48 by 48 minimum. `widget_test.dart:657` asserts the chip minimum, and lines 626 to 649 assert placeholder text contrast. `library_screen.dart:1875` marks section headers with `Semantics(header: true)`.

## 4. All outliers

### 4.1 Color

| ID | Severity | Location | Finding |
| --- | --- | --- | --- |
| C1 | `[important]` | `reader_settings.dart:55` to 137, plus most reader widgets | The reader uses a parallel palette of `background`, `chrome`, `text`, `muted`, `accent`, and `selection`, all hardcoded. `ColorScheme` appears once in the reader, at `reader_screen.dart:4110`. Reader app bars, sheets, buttons, progress indicators, and dialogs do not honor the M3 theme. |
| C2 | `[important]` | `reader_settings.dart:89` to 137 and small text sites in `toc_sheet.dart`, `settings_sheet.dart`, `reader_screen.dart` | Reader `muted` text is below 4.5:1 in all five themes. It is used at 11sp to 14sp for captions, hints, TOC entries, and steppers. See the table in section 7. |
| C3 | `[nit]` | `burrow_tokens.dart:53` to 76 | TXT, PDF, and CBZ badge pairs are hand picked hexes, not roles from the green seed. All six pairs pass AAA at 7.16:1 to 8.83:1, so there is no accessibility problem. |
| C4 | `[nit]` | `main.dart:128` to 132 | OLED overrides replace M3 dark surfaces with black and near black values. Text contrast is actually higher than the M3 baseline, but the tonal ladder is compressed and the scheme is internally mixed because other dark surface roles stay generated. |
| C5 | `[nit]` | `book_card.dart:293`, 376 to 377 | Cover progress uses `Colors.black` and `Colors.white` while other screens use `scheme.scrim`. A neutral scrim over arbitrary book art is defensible, but it is inconsistent. |
| C6 | `[nit]` | `book_cover.dart:54` to 306, `highlight_palette.dart:6` to 11, `library_tile_widgets.dart:18` to 22 | Cover gradients, highlight colors, and avatar hues are custom decorative colors. They are domain art, not M3 roles. |

### 4.2 Typography

| ID | Severity | Location | Finding |
| --- | --- | --- | --- |
| T1 | `[important]` | 185 `fontSize:` declarations in `lib/screens` and `lib/widgets` versus 45 `textTheme` uses | Raw sizes dominate. Off scale sizes include 7, 8, 9, 10, 13, 15, and 18. M3 role sizes are 11, 12, 14, 16, 22, 24, 32, 36, 45, and 57. |
| T2 | `[important]` | `burrow_tokens.dart` | No type tokens exist. Shape, layout, and format tones are tokenized, but type roles, weights, and sizes are not. The design doc presents a type scale as a deliverable, yet there is no single place that holds it. |
| T3 | `[important]` | `design/library-redesign.md:23`, 103 to 112 versus `reader_settings.dart:198`, `main.dart:266` to 272, `pubspec.yaml` | The doc claims "Roboto Flex variable font, bundled". The code ships Inter static weights. No Roboto Flex asset exists. The only mention in code is a migration comment that discards the old value at `reader_settings.dart:496`. |
| T4 | `[important]` | 13 sites including `library_state_widgets.dart:111`, 372 and `book_card.dart:341`, 358 | Weight 800 is used on section headers and small badges, not just display text. M3 `headlineSmall` is weight 400 and `titleMedium` is 500. Expressive allows heavier display weights, but not everywhere. |
| T5 | `[nit]` | `library_header.dart:43`, `book_card.dart:342`, 359, `book_cover.dart:167`, `settings_screen.dart:575` | Custom letter spacing and line heights detach text from M3 roles. The wordmark has three different treatments: `headlineSmall` w800 in the header, Fraunces 42 w600 on splash, and 56/34 w700 in onboarding. |
| T6 | `[nit]` | `reader_settings.dart:204`, `pubspec.yaml` | Roboto is offered in the UI font picker but no Roboto asset is declared. It resolves to the system font on Android and falls back elsewhere. |

### 4.3 Shape, elevation, and motion

| ID | Severity | Location | Finding |
| --- | --- | --- | --- |
| S1 | `[important]` | `book_card.dart:48`, 52, 162, 166 | Grid cards hardcode radius 6. The token table at `burrow_tokens.dart:17` and the design doc at line 81 assign `shapeMd` 16 to grid book cards. Code and contract disagree, and 6 is on neither scale. |
| S2 | `[nit]` | `burrow_tokens.dart:12` to 24 | Token values sit one step above the M3 baseline: 6/12/16/28/32 versus 4/8/12/16/28. This is acceptable Expressive customization because it is named, documented, and applied consistently. The weak point is that `shapeLg` 28 and `shapeXl` 32 differ by only 4dp, so the hero card and bottom sheet read almost the same. |
| S3 | `[nit]` | `main.dart:278` to 317 | Component shape mapping drifts from the M3 table: FAB 28 versus M3 large 16, chips 12 versus small 8, snackbar 16 versus extra small 4, popup menu 20 versus small 8, bottom sheets 32 which is a valid Expressive extra large increased. Reader sheets use 20, so sheet geometry is inconsistent. |
| S4 | `[nit]` | `library_state_widgets.dart:98`, `settings_screen.dart:633`, and many hardcoded 8/12/16 radii | Off scale values 36 and 18 pass through the token helper. Many other radii equal a token value but bypass the token, so a future scale change will drift. |
| S5 | `[nit]` | `selection_toolbar.dart:81` to 86, `read_aloud_card.dart:60` to 66, `reader_screen.dart:3553`, `library_screen.dart:2443` | Hand rolled shadows and ad hoc elevations, including an `elevation: 6` banner, depart from the flat tonal treatment used elsewhere. |
| M1 | `[important]` | No `MediaQuery.disableAnimations` reference in `lib/` or `test/` | Reduced motion is not handled. The `disableAnimations` field in `zoom_controller.dart` is a local test seam and is never wired to the platform setting. Hero flights, squishes, staggers, and progress fills all run at full strength. |
| M2 | `[important]` | `design/library-redesign.md:118` versus `book_card.dart:471`, `squishy_button.dart:40`, `toast.dart:131`, `splash_screen.dart:25`, and others | The doc claims all timings use `Easing.emphasized*`. Many use `Curves.easeOutBack`, `easeOutCubic`, or `easeOut` instead. The 800ms splash fade exceeds the M3 duration ceiling of about 700ms. |

### 4.4 Components and accessibility

| ID | Severity | Location | Finding |
| --- | --- | --- | --- |
| A1 | `[important]` | `toast.dart:8` to 12, 120 to 184 | The toast is an `OverlayEntry` pill, not a `SnackBar`. It has no live region, so screen readers do not announce messages. Its action is a `TextButton` with `tapTargetSize: shrinkWrap` and a 36dp minimum. The `snackBarTheme` in `main.dart:295` is configured but never used. |
| A2 | `[important]` | `read_aloud_card.dart:47`, 71 to 101; `reader_screen.dart:1790` to 1815; `settings_sheet.dart:212` to 381; `settings_screen.dart:307` to 338; five selection bars; `library_screen.dart:2657`; `library_filter_widgets.dart:411` to 425 | Many targets are below 48dp: 40dp player buttons, 32dp search previous and next, compact density steppers, 36dp Select all and toast actions, a roughly 28dp folder note, a tiny Show more control, and 28dp to 30dp author and series links. |
| A3 | `[important]` | `onboarding/theme_picker.dart:52` to 114, `settings_sheet.dart:674` to 708, `library_sheet_widgets.dart:37` to 45 and 142 to 153, `library_filter_widgets.dart:411` | Custom `GestureDetector` selectors and raw `InkWell` rows lack `Semantics(button: true)` or `Semantics(selected:)`. There are 9 `Semantics(` nodes in the whole app and 0 explicit `Tooltip(` widgets. There are 52 `tooltip:` properties, but many icon buttons still have none. |
| A4 | `[nit]` | `reader_screen.dart:3672` to 3703, 1755, 4647; `settings_sheet.dart:212` to 381; `library_filter_widgets.dart:33` to 39 | Several icon buttons lack tooltips, including the reader top bar contents, search, bookmark, and comic preview buttons. |
| A5 | `[nit]` | `pill_chip.dart:24` to 36 | A custom `Material` plus `InkWell` pill replaces `FilterChip` or `ChoiceChip`. There are 0 uses of M3 chips in the app. The custom chip has correct semantics and 48dp constraints, so this is a maintainability outlier rather than an accessibility one. |
| A6 | `[nit]` | `progress_bar.dart:9` to 40, `settings_sheet.dart:212` to 393, 167 to 200 | A custom `CustomPaint` progress bar has no progress semantics. Font size, line height, and margin use icon steppers instead of `Slider`. A `DropdownButton` is used instead of `DropdownMenu`. |
| A7 | `[nit]` | `library_header.dart:37`, 112 to 132; `library_screen.dart:1698` | Top level navigation uses a `TabBar` in a `SliverAppBar`, not M3 `NavigationBar`. The component itself is M3, and for three peer tabs this is defensible. |
| A8 | `[nit]` | `toc_sheet.dart:619` to 627, `highlight_actions_sheet.dart:66` to 72 | Delete uses hardcoded red instead of `scheme.error`, and in the highlight sheet it uses the reader accent. |
| A9 | `[nit]` | `library_filter_widgets.dart:13` to 54, `settings_screen.dart:466` | Three search fields use `TextField` with `InputDecoration` instead of M3 `SearchBar`. A refresh `IconButton` is nested inside a tappable `ListTile`. |

### 4.5 Documentation

| ID | Severity | Location | Finding |
| --- | --- | --- | --- |
| D1 | `[important]` | `design/library-redesign.md:5`, 141 to 155 | The doc says every named token and widget is real and test enforced. Tests cover placeholder contrast, 48dp chips, and a few semantics nodes. There are no assertions for shape tokens, type roles, or font family. |
| D2 | `[nit]` | `design/onboarding-redesign.md:108` to 112 | A typography picker is listed as a Track B step. A UI font picker exists in settings and a reader font list exists, but no onboarding typography step is implemented. |

## 5. In depth analysis

### 5.1 The reader is a second design system

This is the root cause behind C1, C2, A3, and part of A5 and A8. Git history shows the accent tinted reader chrome was a deliberate recent change, including commit `3ae2bc0` "Give reader chrome and sheets an accent-tinted surface color", and there is an untracked `chrome-preview.html` exploring it. So this is a product decision, not an accident.

The problem is scope. A reading app is right to keep a custom color set for the page itself, because sepia, dark, dusk, and OLED reading surfaces are not defined by M3. But the reader also uses that palette for its app bars, bottom sheets, dialogs, buttons, progress indicators, tab bars, and steppers. Those are M3 components, and M3 says to style them with roles, not hexes.

The consequences are concrete:

- The reader ignores light and dark `ColorScheme`, so system contrast settings and any future dynamic color work will not reach it.
- `scheme.error` is not available, so destructive actions get an accent or a hardcoded red.
- `snackBarTheme`, `bottomSheetTheme`, and `chipTheme` in `main.dart` are bypassed inside the reader.
- The `muted` role was tuned by eye and fails AA everywhere. The table in section 7 shows 2.83:1 in sepia, 2.97:1 in light, 3.09:1 in dark, 3.42:1 in dusk, and 4.10:1 in OLED. It is used at 11sp to 14sp, which is normal text, so AA needs 4.5:1.

Recommendation: keep `ReaderTheme` for the page background, page text, selection tint, and reading font. Derive the chrome and sheet colors from `ColorScheme` containers that match the reader mood, and expose reader `muted` as an on-surface variant role with at least 4.5:1. At minimum, raise `muted` contrast in all five themes now.

### 5.2 Accessibility is the real compliance gap

M1, A1, A2, and A3 together matter more than the shape or font issues.

Reduced motion has no implementation at all. A user who asks the OS to reduce motion still gets the full hero cover flight, the springy squish, the staggered grid entrance, and the progress fill. M3 Expressive explicitly requires falling back to the standard scheme or simple fades. This is a small code change: read `MediaQuery.disableAnimations` once at the top of the animated widgets and swap curves and durations.

Touch targets are inconsistent. The library chips are tested at 48dp, but the player buttons are 40dp, the reader search arrows are 32dp, and several `Select all` buttons are 36dp. M3 allows a smaller visual element inside a 48dp hit box, so the fix is to expand the hit box rather than redraw the icons.

Screen reader support is thin. Nine `Semantics` nodes for an app this size is low. The custom toast has no live region, so important messages are silent. The theme cards, theme dots, and collection picker tile show selection with color only. Adding `Semantics(button: true, selected: ...)` and a live region to the toast would close the biggest gaps.

### 5.3 The type scale exists but is not the system in use

T1 to T4 and D1 describe one issue: the M3 text theme is configured but mostly bypassed.

Flutter applies the M3 2021 type scale when `useMaterial3` is true, and 45 call sites use it correctly. But 185 call sites set a raw font size. Many of those sizes, such as 13, 15, and 18, are not M3 role sizes. No type tokens exist, so there is no single place to change a role. Weight 800 is applied to small badges and section headers, which Expressive does not call for.

The design doc makes this worse by naming a font that is not shipped. The wordmark has three different treatments across the header, splash, and onboarding screens. Recommendation: add type roles to `burrow_tokens.dart`, migrate the highest traffic screens first, and correct the design doc to say Inter.

### 5.4 Shape is coherent but misaligned with its own spec

S1 is the clearest contradiction. The token table and the design doc both say grid cards use `shapeMd` 16, while `book_card.dart` hardcodes 6 in both the `DecoratedBox` and the `Material` shape. Radius 6 belongs to badges and progress segments, not cards.

The token values themselves are defensible. M3 Expressive added 20, 32, and 48 to the corner scale and encourages expressive, non uniform shapes. Burrow's 6/12/16/28/32 is a shifted version of that scale, and it is centralized and consistently named. The problem is the component mapping: FAB at 28 when M3 says 16, chips at 12 when M3 says 8, snackbar at 16 when M3 says 4. These can stay if they are documented as brand choices, but the current doc claims they follow the standard table.

### 5.5 The motion story is stronger than the motion contract

M3 easing is used in the most important animations, including the progress bar, the reader cover dissolve, and the onboarding staggers. The design doc claims all timings use `Easing.emphasized*`, but several use `Curves.easeOutBack` and `easeOutCubic`. A springy press is a valid Expressive choice, so the curves are not the problem. The problem is that the written contract is false and reduced motion is missing. Recommendation: update the doc to distinguish M3 token curves from brand curves, and wire reduced motion.

## 6. Prioritized fix plan

P0, before calling the app M3 compliant:

1. Add reduced motion handling using `MediaQuery.disableAnimations` (M1).
2. Raise reader `muted` to at least 4.5:1 in all five themes (C2).
3. Expand all sub 48dp touch targets to 48dp hit boxes (A2).

P1, before calling the app M3 Expressive:

4. Add `Semantics(button, selected)` to custom selectors and a live region to the toast (A1, A3).
5. Map reader chrome and sheets to M3 roles derived from the accent seed (C1).
6. Fix the grid card radius to `shapeMd` (S1).
7. Add type tokens and migrate the top five screens by usage (T1, T2).
8. Correct the design docs for Roboto Flex, test enforcement, and easing (T3, D1, M2).

P2, cleanup:

9. Derive badge colors from the tonal palette or document them as a deliberate exception (C3).
10. Align component shape mapping to the Expressive scale or document the deviations (S3).
11. Replace custom chips, steppers, and progress bar with M3 widgets where practical (A5, A6).
12. Remove off scale radii and token duplication (S4), and use `scheme.error` for delete (A8).

## 7. Appendix: measured contrast

WCAG relative luminance formula, computed from the hex values in code. AA normal text needs 4.5:1. AA large text needs 3:1.

Format badges, all pass AA and reach AAA:

| Pair | Ratio |
| --- | --- |
| TXT light `#FFE3BC` on `#5A421A` | 7.61:1 |
| PDF light `#FFDACF` on `#66241A` | 8.83:1 |
| CBZ light `#E8D5F5` on `#5A2D82` | 7.16:1 |
| TXT dark `#503B14` on `#FFDDA4` | 8.16:1 |
| PDF dark `#5A2117` on `#FFB5A1` | 7.43:1 |
| CBZ dark `#3B1F54` on `#D4B8F0` | 7.89:1 |

Reader primary text passes easily in every theme, from 10.29:1 in dusk to 16.77:1 in OLED. Reader muted text is the failure:

| Theme | muted on chrome | muted on page | Verdict |
| --- | --- | --- | --- |
| light | 2.97:1 | 3.32:1 | fails AA normal text |
| sepia | 2.83:1 | 3.06:1 | fails AA normal text |
| dark | 3.09:1 | 3.65:1 | fails AA normal text |
| OLED | 3.70:1 | 4.10:1 | fails AA normal text |
| dusk | 2.85:1 | 3.42:1 | fails AA normal text |

Reader accent on chrome passes everywhere, from 4.05:1 in sepia to 8.29:1 in OLED. Text over selection tint passes from 5.07:1 in dusk to 8.11:1 in light.

## 8. Sources

- Material 3 shape corner radius scale, typography type scale tokens, color system and motion guidance: m3.material.io.
- MD3 Typography, Shape, Elevation, and Motion reference: `hamen/material-3-skill` on GitHub.
- Material 3 and Material 3 Expressive knowledge base entry, last verified 2026-07-08: saglitz.com/design/material-3.
