# Button Press Morphing Implementation Plan

> **For agentic workers:** Execute this plan inline, task by task. Do not dispatch subagents. Keep the task list visible in the session and commit production code after each task; test files are never staged or committed.

**Goal:** Every button-like surface in Burrow follows the Material 3 Expressive press convention already used by the common buttons: its shape tightens while pressed, then returns to rest. Replace one-off shape logic with shared tokens and primitives without changing layout, hit targets, semantics, business logic, or reduced-motion behavior.

**Architecture:** `ExpressiveButtons` owns the rest shape, pressed shape, and a `ButtonStyle` helper for native Material buttons. `PressMorphSurface` owns the Material shape animation and `InkWell` highlight for custom surfaces. `ExpressiveFab` owns the same behavior for FABs over `RawMaterialButton`, keeping Hero, tooltip, and semantics. Native buttons resolve shape through `WidgetState.pressed`; custom surfaces resolve it through `InkWell.onHighlightChanged`. `Material.animationDuration` drives the morph, so shape changes retarget from the current value and reduce to zero under reduced motion.

**Tech Stack:** Flutter, Dart, Material widgets, `flutter_test`.

**Source:** Button shape audit from 2026-12-28, recorded below.

## Global Constraints

- Implement on a new branch, for example `feat/button-press-morphing`.
- Do not commit any file under `test/` or ending in `_test.dart`. Update and run those files, but stage production code only.
- Do not stage unrelated modified or untracked files. The working tree contains unrelated in-progress work.
- Preserve semantics, labels, tooltips, selected/toggled state, callbacks, minimum hit targets, padding, and layout sizes.
- Preserve reduced motion: the pressed shape still changes immediately, with duration zero and no active ticker.
- Use `MotionTokens.spatialFast` (120ms) for the morph and Flutter Material's built-in shape interpolation, which uses `Curves.fastOutSlowIn`. Do not add a custom shape curve.
- Press state comes from `WidgetState.pressed` on native buttons or `InkWell.onHighlightChanged` on custom surfaces. Do not replace an `InkWell` with a `GestureDetector`.
- Keep existing secondary press motion: `ChipMotionGroup` chip springs and the onboarding `Squishy` squash remain. Shape morphing is added underneath them.
- Do not morph cards, content cards, list rows, navigation destinations, non-interactive badges, popup menu rows, media thumbnails, sliders/scrubbers, or style-only color changes.

## Review Focus

- No button-shaped `styleFrom` override still replaces the themed pressed shape with one static shape.
- A press followed by pointer cancel, drag-out, or widget disposal returns or stays at rest without a stuck state or a `setState` after dispose error.
- A quick tap that releases mid-morph retargets smoothly from the current shape; Material handles this when the shape is rebuilt.
- Reduced-motion tests assert `Duration.zero` or inspect the final shape after one pump, with no pending animation ticker.
- Hit boxes stay the same size in every migration, including compact controls whose visible shape is inside a 48dp target.
- `Semantics` nodes keep the same role, label, enabled, selected, and toggled flags. All callbacks still fire once.
- Segmented controls mirror correctly in right-to-left text direction.
- FAB test finders migrate from `FloatingActionButton` to `ExpressiveFab`.

## Current State Audit

| Area | Files | Current state | Gap |
| --- | --- | --- | --- |
| Common and icon buttons | `lib/theme/expressive_buttons.dart`, `lib/theme/burrow_theme.dart` | Theme resolves `StadiumBorder` to `RoundedRectangleBorder` radius 8 while pressed; duration uses `MotionTokens.spatialFast` or zero. | Baseline convention. Keep and extend. |
| Native button overrides | `lib/widgets/onboarding/squishy_button.dart`, `lib/screens/onboarding_screen.dart`, `lib/screens/book_info_screen.dart` bottom bar, `lib/widgets/backup_preview_sheet.dart` | Explicit `StadiumBorder`, `CircleBorder`, or `RoundedRectangleBorder` in `styleFrom` or `.copyWith` bypass the themed pressed shape. | Remove overrides or apply the shared morph helper. |
| Partial local morphs | `ReaderCircleButton`, onboarding `_PressPill`, settings `_ThemeSwatch`, onboarding `_sourceOption` | Separate `TweenAnimationBuilder` or resolver code; pressed radii differ (16, 20, superellipse), durations differ, `_ThemeSwatch` also changes shape on selection. | Use shared 120ms morph and canonical pressed radius 8. Rest shapes stay circle/pill/existing radius. |
| Custom full-surface buttons | `PillChip`, `LibraryControlButton`, `SheetAction`, sort popup cards, read-aloud option cards, selection toolbar actions, settings `_AutoChip`, `_FontOption`, `_StepperButton`, `_SegmentedPill`, reader chapter chip, reader search result, book-info `_GlassIconButton` and collection chips | Static shapes or no shape state. | Route through `PressMorphSurface` and preserve target size and semantics. |
| FABs | `lib/widgets/library_header.dart` extended FAB; `lib/screens/library_screen.dart` collections FAB and main add FAB | `FloatingActionButton` uses static radius 28 or `StadiumBorder`; no press shape state. | Use `ExpressiveFab` with the same visual geometry and a morphing shape. |
| Deliberate exclusions | `BookCard`, `BookListCard`, `ContinueCard`, author/collection/smart-group tiles, setting rows, theme preview cards, `ListTile` pickers, `LibraryRail`, header tabs, `_TagChip`, metadata cards, popup menu rows, `PageScrubber`, reader comic thumbnails | Cards, rows, navigation, or non-button surfaces keep their existing press scale, container shape, or no morph. | Do not change. |

## Target Shape Contract

| Family | Rest shape | Pressed shape |
| --- | --- | --- |
| Filled, outlined, text, elevated, and all `IconButton` variants | `StadiumBorder` | `RoundedRectangleBorder` radius 8 |
| Floating action buttons, regular and extended | `StadiumBorder` (a 28dp radius on a 56dp FAB is the same circle) | `RoundedRectangleBorder` radius 8 |
| Filter and choice pills, reader chapter chip, onboarding source segments | `StadiumBorder` or the existing group segment shape | `RoundedRectangleBorder` radius 8 |
| Reader circle button, settings theme swatch, book-info glass icon button, selection color/underline circles | `CircleBorder` | `RoundedRectangleBorder` radius 8 |
| Rounded action and option surfaces (`SheetAction`, `_ActionButton`, `_FontOption`, `_SortOptionCard`, `_OrderCard`, `_OptionCard`, `_EngineCard`, reader search result, book-info collection chips) | Existing component radius (`12`, `16`, `20`, `22`, or `24`) | `RoundedRectangleBorder` radius 8 |
| Connected segments (`LibraryControlButton`, onboarding `_sourceOption`) | Group corners: outer end rounded, shared/inner edges tighter | Pressed segment becomes `RoundedRectangleBorder` radius 8; siblings and group geometry stay put |
| Compound controls (`_StepperPill`, `_SegmentedPill`) | Outer pill stays `StadiumBorder`; segments are clipped by the group | Pressed segment gets an inner radius-8 fill or ink shape inside the clipped pill; the outer pill does not jump |
| Onboarding `_PressPill` | `StadiumBorder` | `RoundedRectangleBorder` radius 8 |

### Press behavior rules

- Native `ButtonStyle` buttons use `WidgetState.pressed` and `ButtonStyle.animationDuration`. Local style overrides call `ExpressiveButtons.withPressMorph` so shape and reduced motion cannot drift.
- Custom surfaces use `PressMorphSurface` around their existing child layout. Its `Material` owns `shape`, `clipBehavior`, and `animationDuration`; its `InkWell` owns tap, long press, splash, highlight, and `onHighlightChanged`.
- Rest and pressed shapes keep any border side from the rest shape. `pressedShapeFor` copies `rest.side`.
- Press animation uses `motionDuration(context, MotionTokens.spatialFast)`. Under reduced motion it is `Duration.zero`, and the pressed shape resolves immediately.
- Morphing changes clipping only. Never animate padding, constraints, font size, icon size, or the hit box.
- Keep an outer `Semantics`, `Tooltip`, or `SizedBox` exactly where it is. `PressMorphSurface` does not add or remove semantics.
- Keep existing `AnimatedContainer` color transitions for selected states; let the surface's shape clipping animate separately.
- For a small visible control inside a larger target, keep the outer target size and animate only the inner visual. Examples: selection 32dp swatches inside 48dp targets and the 36dp `_AutoChip` inside its 48dp target.

---

### Task 1: Shared morph tokens and primitives

**Files:**
- Modify: `lib/theme/expressive_buttons.dart`
- Modify: `lib/theme/burrow_theme.dart` (FAB theme rest shape only)
- Create: `lib/widgets/press_morph.dart`
- Create: `lib/widgets/expressive_fab.dart`
- Test: `test/expressive_buttons_test.dart`, `test/press_morph_test.dart`, `test/expressive_fab_test.dart`

**Interfaces:**
- Consumes: `MotionTokens`, `motionDuration`, `ExpressiveButtons` existing shapes.
- Produces:
  - `ExpressiveButtons.pressedShapeFor(OutlinedBorder rest, {double radius = pressedRadius})`
  - `ExpressiveButtons.withPressMorph(BuildContext context, ButtonStyle style, {OutlinedBorder rest = restShape, OutlinedBorder? pressed})`
  - `PressMorphSurface({required VoidCallback? onTap, required PressMorphBuilder builder, OutlinedBorder restShape, OutlinedBorder? pressedShape, Color? color, double elevation, Clip clipBehavior, VoidCallback? onLongPress, ValueChanged<bool>? onHighlightChanged})`
  - `typedef PressMorphBuilder = Widget Function(BuildContext context, OutlinedBorder shape, bool pressed)`
  - `ExpressiveFab` and `ExpressiveFab.extended` with `defaultHeroTag`

- [ ] **Step 1: Extend `ExpressiveButtons` with the shared helper and tests**

Add `pressedShapeFor` returning `RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: rest.side)`. Add `withPressMorph` returning `style.copyWith(shape: WidgetStateProperty.resolveWith(...), animationDuration: motionDuration(context, morphDuration))`. It must use `pressedShapeFor(rest)` when `pressed` is null. Test rest, pressed, preserved side, custom rest shape, and reduced-motion duration zero.

- [ ] **Step 2: Write the failing `PressMorphSurface` tests**

Cover:
- Rest shape at idle; pressing changes the `Material.shape` to radius 8.
- Releasing, cancelling the gesture, and dragging out restore the rest shape.
- `onTap` still fires once; `onHighlightChanged` is forwarded.
- `animationDuration` is `MotionTokens.spatialFast` normally and zero under reduced motion.
- A pointer sequence that outlives the widget does not throw.
- The child size and hit rect are unchanged before, during, and after press.

- [ ] **Step 3: Implement `PressMorphSurface`**

In `lib/widgets/press_morph.dart`, hold `_pressed` in state. Resolve `shape = _pressed ? (pressedShape ?? ExpressiveButtons.pressedShapeFor(restShape)) : restShape`. Build:

```dart
Material(
  color: color,
  elevation: elevation,
  shape: shape,
  clipBehavior: clipBehavior,
  animationDuration: motionDuration(context, MotionTokens.spatialFast),
  child: InkWell(
    onTap: onTap,
    onLongPress: onLongPress,
    customBorder: shape,
    onHighlightChanged: _handleHighlight,
    child: builder(context, shape, _pressed),
  ),
)
```

`_handleHighlight` guards `mounted`, updates `_pressed` only when it changes, and forwards to `widget.onHighlightChanged`. Do not add a `TweenAnimationBuilder`; `Material` already interpolates `ShapeBorder` over `animationDuration`.

- [ ] **Step 4: Implement `ExpressiveFab` and tests**

Build `ExpressiveFab` over `RawMaterialButton` so `onHighlightChanged` is available. Use `shape: _pressed ? ExpressiveButtons.pressedShapeFor(ExpressiveButtons.restShape) : ExpressiveButtons.restShape` and `animationDuration: motionDuration(context, MotionTokens.spatialFast)`. Preserve tooltip, `MergeSemantics`, optional `Hero` when `heroTag != null`, 56dp minimum, extended padding `EdgeInsetsDirectional.only(start: 18, end: 20)`, icon/label layout, elevation, colors, and disabled colors. Expose a shared `defaultHeroTag` sentinel so callers that omit `heroTag` get the same default-FAB behavior, while `heroTag: null` disables the hero.

Update `burrowTheme.floatingActionButtonTheme.shape` to `ExpressiveButtons.restShape`. Test rest/pressed shapes, reduced motion, disabled state, hero enabled/disabled, tooltip, and unchanged 56dp target.

- [ ] **Step 5: Run checks and commit production files only**

Run `flutter analyze` and the three focused test files. Stage only `lib/theme/expressive_buttons.dart`, `lib/theme/burrow_theme.dart`, `lib/widgets/press_morph.dart`, and `lib/widgets/expressive_fab.dart`. Commit with `feat(theme): add shared button press morph primitives`.

---

### Task 2: Fix theme-bypassing native buttons and onboarding controls

**Files:**
- Modify: `lib/widgets/onboarding/squishy_button.dart`
- Modify: `lib/screens/onboarding_screen.dart`
- Modify: `lib/screens/book_info_screen.dart` (`_BottomBar` only)
- Modify: `lib/widgets/backup_preview_sheet.dart`
- Test: `test/onboarding_cta_test.dart`, `test/onboarding_test.dart`, `test/expressive_buttons_test.dart`, `test/backup_preview_sheet_test.dart`

**Interfaces:**
- Consumes: `ExpressiveButtons.withPressMorph`, `PressMorphSurface`.
- Produces: native button styles whose shape resolves through the shared pressed shape; `_PressPill` built on `PressMorphSurface`.

- [ ] **Step 1: Update onboarding CTA and source controls**

In `buildCta`, remove every explicit `shape: const StadiumBorder()` from `styleFrom` and pass each resulting style through `ExpressiveButtons.withPressMorph(context, style)`. Keep `minimumSize`, palette colors, typography, `Squishy` wrapper, and reduced-motion squash.

In `_openFileButton`, do the same. In `_sourceOption`, keep the outer rest radius (`Burrow.shapeLg`) on the outer edge and 8 on the inner edge, switch to directional start/end corners, and make the pressed shape the canonical radius 8. Use `ExpressiveButtons.withPressMorph` with the segment rest shape so both shape and reduced-motion duration are set.

Replace `_PressPill`'s local state and `TweenAnimationBuilder` with `PressMorphSurface` using a `StadiumBorder` rest shape and the canonical pressed shape. Keep the `SizedBox` sizing, `Semantics`, `Tooltip`, color, and callbacks outside. The circle back button remains a 56dp circle at rest and tightens to radius 8 while pressed.

- [ ] **Step 2: Update the remaining theme-bypassing native buttons**

In `book_info_screen.dart` `_BottomBar`, remove `shape: const CircleBorder()` from the `IconButton.styleFrom` call and `shape: RoundedRectangleBorder(...)` from the `FilledButton.styleFrom` call. Apply `ExpressiveButtons.withPressMorph` to each style so 56dp size and local colors stay unchanged.

In `backup_preview_sheet.dart`, replace the restore button's explicit radius-sm shape with `ExpressiveButtons.withPressMorph(context, style)` so it uses the expressive stadium rest shape and radius-8 pressed shape. Leave Cancel on the themed `TextButton`.

Run `rg -n "styleFrom[\\s\\S]{0,400}shape:" lib` and confirm no button `styleFrom` still supplies a static shape.

- [ ] **Step 3: Update and extend tests**

Update `test/onboarding_cta_test.dart`: pressed CTA resolves to `RoundedRectangleBorder` radius 8, rest stays `StadiumBorder`, reduced motion sets duration zero. Add assertions for `_sourceOption` pressed radius in both text directions, `_PressPill` press/release/cancel with unchanged 56dp hit box, `_BottomBar` icon and CTA pressed shapes, and restore-button pressed shape and semantics. Update any test that expected the old pressed stadium override.

- [ ] **Step 4: Run checks and commit production files only**

Run `flutter analyze` and the focused tests. Stage only the four production files. Commit with `fix(buttons): restore expressive press morph on themed buttons`.

---

### Task 3: Morph filter pills, library controls, and collection chips

**Files:**
- Modify: `lib/widgets/pill_chip.dart`
- Modify: `lib/widgets/library_control_button.dart`
- Modify: `lib/screens/book_info_screen.dart` (`_CollectionsSection` only)
- Test: `test/chip_style_test.dart`, `test/chip_motion_test.dart`, `test/library_adaptive_test.dart`, `test/library_selection_widget_test.dart`, `test/book_info_metadata_links_test.dart`

**Interfaces:**
- Consumes: `PressMorphSurface`, `BurrowComponents.chipShape`, `BurrowComponents.libraryControl*`.
- Produces: `PillChip` with press morph; `LibraryControlButton` rest shape from `BorderRadiusGeometry` corners; collection chips built on `PressMorphSurface`.

- [ ] **Step 1: Give `PillChip` a press morph**

Keep the 48dp minimum target, fixed-width measurement, 14dp check, selected/unselected colors, and `AnimatedContainer` color transition. Replace the static `Material(shape: BurrowComponents.chipShape)` + `InkWell` wrapper with `PressMorphSurface`: rest `BurrowComponents.chipShape`, pressed `ExpressiveButtons.pressedShape`, same `onTap`, child layout unchanged. Ensure the selected state remains a pill at rest; only press changes the shape. Keep `ChipMotionGroup` scaling outside the chip.

- [ ] **Step 2: Morph library control segments**

In `LibraryControlButton`, change `corners` to `BorderRadiusGeometry` and use `PressMorphSurface` with rest shape `RoundedRectangleBorder(borderRadius: corners)` and pressed shape radius 8. Keep segment constraints, padding, icon size, label cap, active colors, semantics, and tooltip unchanged. Keep color transitions for active state; paint the background through the surface/clip so ink remains visible.

In `LibraryControlGroup`, compute group corners with `BorderRadiusDirectional` start/end corners so outer pill ends follow text direction. Keep the existing measured wrap threshold and uniform wrapped radius. Pressing any segment morphs only that segment; siblings and spacing do not move.

- [ ] **Step 3: Replace static collection chips in book info**

Replace the `FilterChip` and `ActionChip` in `_CollectionsSection` with compact surfaces built on `PressMorphSurface`. Preserve the current 40dp height, selected collection check and primary-container colors, action chip outline, 8dp wrap spacing, labels, and button semantics. Use `StadiumBorder` at rest for both and radius 8 while pressed. Do not leave a native chip with a fixed radius-12 shape.

- [ ] **Step 4: Update and extend tests**

In `test/chip_style_test.dart`, keep the 48dp target and pill-face assertions, then press and hold to assert the pressed shape is radius 8; also assert reduced motion uses zero duration. In `test/chip_motion_test.dart`, verify previous scale behavior still runs with morph enabled. Add library control tests for rest corners, pressed radius 8, unchanged group width and wrap behavior, and RTL corner orientation. Add book-info collection tests for rest stadium, pressed radius 8, 40dp footprint, check icon, selected semantics, and Add action.

- [ ] **Step 5: Run checks and commit production files only**

Run `flutter analyze` and the focused tests. Stage only the three production files. Commit with `feat(buttons): morph chips and library controls on press`.

---

### Task 4: Unify circle icon buttons and selection actions

**Files:**
- Modify: `lib/widgets/reader_circle_button.dart`
- Modify: `lib/screens/book_info_screen.dart` (`_GlassIconButton` only)
- Modify: `lib/widgets/selection_toolbar.dart`
- Modify: `lib/widgets/settings_sheet.dart` (`_ThemeSwatch` only)
- Test: `test/reader_chapter_label_test.dart` (reader button coverage can live in a focused widget test), `test/selection_toolbar_test.dart`, `test/settings_sheet_test.dart`, `test/book_info_metadata_links_test.dart`, `test/reduced_motion_test.dart`

**Interfaces:**
- Consumes: `PressMorphSurface`.
- Produces: circle controls with `CircleBorder` rest shape and radius-8 pressed shape; selection actions with a radius-8 press fill or ink shape.

- [ ] **Step 1: Refactor `ReaderCircleButton`**

Remove its local `_pressed`, `_pressDuration`, `_restRadius`, `_pressedRadius`, and `TweenAnimationBuilder`. Build `PressMorphSurface` with rest `CircleBorder(side: side)` and pressed `RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: side)`; for `flat`, use `BorderSide.none`. Keep the 48dp box, `Semantics` (`button`, `enabled`, `selected`, `label`), `Tooltip`, colors, and `onPressed`. Keep `disabled` styling.

- [ ] **Step 2: Refactor glass icon and theme swatch buttons**

In `_GlassIconButton`, keep the 44dp box, tooltip, and 20dp icon. Use `PressMorphSurface` with `CircleBorder` at rest, radius 8 pressed, and the same semi-transparent surface color.

In `_ThemeSwatch`, remove the existing radius tween and the rule that makes selected swatches a squircle at rest. Rest shape is always `CircleBorder(side: side)`, with the selected border width preserved; pressed shape is radius 8 with the same side. Keep the 48dp target, selected check/icon, semantics, tooltip, and tap callback.

- [ ] **Step 3: Refactor selection toolbar buttons**

For `_SwatchButton` and `_UnderlineButton`, keep the 48dp `_SemanticTapTarget` and visual 32dp circle inside it. Use `PressMorphSurface` for the 48dp hit surface with a transparent color, rest `CircleBorder`, and pressed radius 8; inside the builder, animate the 32dp visual container's radius from 16 to 8 with `AnimatedContainer`, using `motionDuration(context, MotionTokens.spatialFast)` and `Curves.fastOutSlowIn`. Keep selected border width, check icon, label, and semantics.

For `_RemoveHighlightButton`, use `PressMorphSurface` with rest `CircleBorder` and pressed radius 8 so the pressed ink/state layer changes shape without adding a resting background. For `_ActionButton`, replace the fixed radius-16 `InkWell` with `PressMorphSurface` rest radius 16 and pressed radius 8. Preserve its width, height, tooltip, semantics, enabled opacity, and disabled callback behavior.

- [ ] **Step 4: Update and extend tests**

Add tests for `ReaderCircleButton` rest/pressed shape, flat and selected variants, 48dp size, disabled state, semantics, and zero-duration reduced motion. Add the same checks for `_GlassIconButton` and `_ThemeSwatch`, including that a selected swatch stays circular at rest. In selection toolbar tests, press swatch, underline, remove, and action controls and verify radius-8 pressed visuals, unchanged 48dp targets for compact controls, and preserved semantics.

- [ ] **Step 5: Run checks and commit production files only**

Run `flutter analyze` and the focused tests. Stage only the four production files. Commit with `feat(buttons): morph circle and selection controls on press`.

---

### Task 5: Morph settings controls

**Files:**
- Modify: `lib/widgets/settings_sheet.dart` (`_AutoChip`, `_StepperPill`, `_StepperButton`, `_SegmentedPill`, `_FontOption`; `_ThemeSwatch` is handled in Task 4)
- Test: `test/settings_sheet_test.dart`, `test/reduced_motion_test.dart`

**Interfaces:**
- Consumes: `PressMorphSurface`.
- Produces: morphing Auto chip, stepper segment press fills, segmented-pill segment press fills, and font option rows.

- [ ] **Step 1: Morph `_AutoChip`**

Keep the existing 48dp hit target and 36dp visual pill. Use `PressMorphSurface` with rest `StadiumBorder(side: ...)`, pressed radius 8 with the same side, existing selected colors, `Semantics` (`button`, `selected`, `label`, `onTap`), and `Tooltip`. The outer target size must not change.

- [ ] **Step 2: Morph compound stepper and segmented pill segments**

Keep `_StepperPill` and `_SegmentedPill` outer containers as `StadiumBorder` and keep their 48dp height and clipping. Route each interactive segment through `PressMorphSurface` inside the group clip: rest shape is a square/segment shape (`RoundedRectangleBorder` with zero radius inside the clipped pill), pressed shape is a radius-8 fill/ink shape. Preserve `_StepperButton` timer-based repeat, `_suppressTap`, pointer-up/cancel handling, semantics, and value text. Preserve segmented selection, dividers, equal-width Expanded segments, labels, and selected semantics.

- [ ] **Step 3: Morph `_FontOption`**

Replace its fixed radius-16 `Material` + `InkWell` with `PressMorphSurface` rest radius 16 and pressed radius 8. Keep the 56dp minimum, colors, selected state, preview text, semantics label/selected flag, and padding.

- [ ] **Step 4: Update and extend tests**

Pump the settings sheet with reduced motion off and on. Press and hold `_AutoChip`, a stepper button, a segmented option, and a font option; assert rest shape, radius-8 pressed shape, restored shape on release/cancel, unchanged dimensions and semantics, zero-duration reduced motion, and no active ticker after settling. Verify stepper hold-repeat still fires the same number of steps and still cancels on pointer cancel.

- [ ] **Step 5: Run checks and commit production files only**

Run `flutter analyze` and the focused tests. Stage only `lib/widgets/settings_sheet.dart`. Commit with `feat(settings): morph settings controls on press`.

---

### Task 6: Morph reader, sheet, popup, and sort action surfaces

**Files:**
- Modify: `lib/widgets/reader_chapter_progress.dart`
- Modify: `lib/screens/reader_screen.dart` (`_buildSearchResult` only)
- Modify: `lib/widgets/read_aloud_popup.dart` (`_EngineCard`, `_OptionCard`)
- Modify: `lib/widgets/library_sheet_widgets.dart` (`SheetAction`)
- Modify: `lib/widgets/sort_popup.dart` (`_OrderCard`, `_SortOptionCard`)
- Test: `test/reader_chapter_label_test.dart`, `test/selection_toolbar_test.dart`, `test/read_aloud_fallback_test.dart`, `test/library_sheet_widgets` coverage via existing sheet tests, `test/library_sort_persistence_test.dart`, plus a new focused morph test file

**Interfaces:**
- Consumes: `PressMorphSurface`.
- Produces: custom rounded action surfaces that keep their existing rest radius and morph to radius 8 while pressed.

- [ ] **Step 1: Morph reader chapter chip and search result**

In `ReaderChapterProgress`, keep the 36dp visual chip height, `Flexible` truncation, page count alignment, and semantics. Use `PressMorphSurface` with rest `StadiumBorder(side: ...)` and pressed radius 8 preserving the side. When `onTap` is null, it stays non-interactive and visually at rest.

In `reader_screen.dart` `_buildSearchResult`, replace the fixed radius-20 `Material` + `InkWell` with `PressMorphSurface` rest radius 20 and pressed radius 8. Preserve current/selected color, 56dp minimum height, 16dp padding, semantics label, and the callback that jumps to the result and dismisses search.

- [ ] **Step 2: Morph read-aloud engine and option cards**

In `read_aloud_popup.dart`, replace `_EngineCard`'s radius-22 surface and `_OptionCard`'s radius-`shapeSm` surface with `PressMorphSurface` using the existing rest radii and pressed radius 8. Keep toggled/selected semantics, 64dp/48dp heights, padding, colors, selection container animation, and badges.

- [ ] **Step 3: Morph `SheetAction`, sort order, and sort option cards**

In `SheetAction`, use `PressMorphSurface` with rest radius `BurrowComponents.card` (`shapeMd`) and pressed radius 8; preserve the 48dp icon circle, 12dp inner padding, label style, and semantics `button` label.

In `sort_popup.dart`, replace `_OrderCard`'s radius-22 `InkWell`/`Ink` surface with `PressMorphSurface` rest radius 22 and pressed radius 8, preserving 64dp height, toggled semantics, arrow rotation, and colors. Replace `_SortOptionCard`'s radius-12 surface with `PressMorphSurface` rest radius 12 and pressed radius 8, preserving 48dp height, selected semantics, selection color animation, and icon/text layout.

- [ ] **Step 4: Update and extend tests**

Add press/release/cancel tests for each surface family. Assert rest shape equals the old radius, pressed shape is radius 8, semantics flags and labels are unchanged, hit sizes are unchanged, selection/order state still updates once, and reduced motion uses zero duration. Verify chapter chip with a null `onTap` stays at rest and still announces no button action.

- [ ] **Step 5: Run checks and commit production files only**

Run `flutter analyze` and focused tests. Stage only the five production files. Commit with `feat(buttons): morph custom action surfaces on press`.

---

### Task 7: Migrate all FABs to `ExpressiveFab`

**Files:**
- Modify: `lib/widgets/library_header.dart`
- Modify: `lib/screens/library_screen.dart`
- Test: `test/fab_animation_test.dart`, `test/create_collection_dialog_test.dart`, `test/widget_test.dart`, `test/library_scan_scope_test.dart`, `test/library_header_archive_test.dart`, `test/reduced_motion_test.dart`

**Interfaces:**
- Consumes: `ExpressiveFab`, `ExpressiveFab.extended`.
- Produces: all three FAB sites using the shared morphing FAB; tests find `ExpressiveFab`.

- [ ] **Step 1: Migrate `FabMenuItem` extended FAB**

Replace `FloatingActionButton.extended` with `ExpressiveFab.extended`, keeping `heroTag: null`, icon size 20, label text, primary-container colors, `extendedPadding: const EdgeInsetsDirectional.only(start: 18, end: 20)`, and the surrounding opacity/translate/scale entrance and reduced-motion duration.

- [ ] **Step 2: Migrate library collection and add FABs**

In `library_screen.dart`, use `ExpressiveFab` for the collections FAB with tooltip `Create collection`, container colors, and 28dp add icon. Use `ExpressiveFab` for the main add FAB, keeping the color interpolation while the menu opens, disabled `onPressed` while `_busy`, tooltip switching between `Add book` and `Close add-book actions`, and the rotating add icon. Keep the menu action column, `FabMenuItem` list, background blur, and open/close behavior unchanged.

- [ ] **Step 3: Update test finders and add FAB morph coverage**

Replace `find.byType(FloatingActionButton)` with `find.byType(ExpressiveFab)` and update any widget-property assertions to read `ExpressiveFab` colors. Add tests for regular and extended FAB rest shape, pressed radius-8 shape, release/cancel restoration, reduced-motion zero duration, 56dp target, tooltip semantics, disabled state, and Hero enabled/disabled as configured by each site.

- [ ] **Step 4: Run checks and commit production files only**

Run `flutter analyze` and focused tests. Stage only the two production files. Commit with `feat(buttons): morph floating action buttons on press`.

---

### Task 8: Update design contract and run final verification

**Files:**
- Modify: `docs/design-system.md`
- Modify: `docs/verification.md`
- Test: all existing focused tests, plus any new morph tests

**Interfaces:**
- Consumes: completed primitives and migrations.
- Produces: updated shape and motion contract, updated verification commands, full verification evidence.

- [ ] **Step 1: Update the design system contract**

Update the shape map and components table to document:
- Pressed shape: `RoundedRectangleBorder` radius 8 for button-family surfaces.
- Rest shapes remain stadium, circle, or existing component radius.
- `PressMorphSurface` and `ExpressiveFab` are the shared custom implementations; `ExpressiveButtons.withPressMorph` is the native helper.
- Press morph uses `MotionTokens.spatialFast` and Material shape interpolation; reduced motion collapses it to zero.
- Cards, list rows, navigation destinations, badges, popup menu rows, media thumbnails, and sliders/scrubbers are deliberate exclusions and keep their current behavior.

- [ ] **Step 2: Update verification commands**

Add the new morph test files to the focused Material 3 Expressive checks in `docs/verification.md` and keep the full regression and golden workflow intact.

- [ ] **Step 3: Run final verification**

Run `flutter analyze`, the focused morph/button tests, onboarding, settings, library, reader, selection, and reduced-motion suites, then `flutter test` if time allows. Run `flutter test test/release_matrix_test.dart` and review golden diffs; regenerate only if a rest-state visual change is intentional and approved. Confirm no test file is staged. Inspect `git diff --cached --name-only` before each commit.

- [ ] **Step 4: Commit docs only**

Stage only `docs/design-system.md` and `docs/verification.md`. Commit with `docs: document button press morphing contract`.
