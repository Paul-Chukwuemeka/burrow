# Burrow design system contract

Burrow follows Material 3 and uses Material 3 Expressive treatment where the
Flutter SDK supports it. Some parts are native Material widgets, some are
thin wrappers, and a few are custom. This document says which is which, and
where the tokens live.

## Token layers

| Layer | File | Holds |
| --- | --- | --- |
| Reference | `lib/theme/reference_tokens.dart` | Raw brand hexes, onboarding palette, OLED surface ladder, format badge pairs |
| Feature aliases | `lib/theme/feature_tokens.dart` | Named product pairs: format badges, onboarding semantic roles |
| Component aliases | `lib/theme/component_tokens.dart` | One radius per component class: chip, card, hero card, sheet, snackbar, menu, dialog, badge |
| System roles | Flutter `ColorScheme` | Every general foreground/background pair in the app chrome |
| Shape and type scale | `lib/theme/burrow_tokens.dart` | Non-uniform shape scale and the M3 type scale in sp |

Screens read system roles or component aliases. New UI code should not
introduce a raw hex or a bare radius; add a named alias instead. Content art
(cover gradients, highlight colours, reader page palettes) is the documented
exception.

## Shape map

| Component | Alias | Value |
| --- | --- | --- |
| Filter chip | `BurrowComponents.chipShape` | Full pill (`StadiumBorder`) |
| Grid/list card, menu row | `BurrowComponents.card` | 16 |
| Hero card, search field | `BurrowComponents.heroCard` | 28 |
| FAB | `BurrowComponents.fab` | 28 (rest shape is `StadiumBorder`; 28 and a full circle match on a 56dp FAB) |
| Bottom sheet | `BurrowComponents.sheet` | 32 |
| Snackbar / toast | `BurrowComponents.snackbar` | 16 |
| Popup menu | `BurrowComponents.menu` | 20 |
| Dialog | `BurrowComponents.dialog` | 28 |
| Badge, progress end | `BurrowComponents.badge` | 6 |

These are deliberate brand steps, slightly larger than the M3 baseline. They
are named, applied centrally, and documented as an adaptation rather than a
claim of exact M3 conformance.

## Type

The app ships static Inter for UI text through `ThemeData.fontFamily`, with
an optional user override from Settings. The M3 2021 type scale stays intact.
`BurrowType` mirrors the scale for the few places that need a raw size.
Reader fonts are a separate, product-specific choice.

## Components

| Component | Class | Intent | Semantics | Motion |
| --- | --- | --- | --- | --- |
| `FilterChip` via `PillChip` | `PressMorphSurface` with `Semantics` | Filter and sort | Full pill, no border, surfaceContainerHighest face with tonal selected fill, fixed leading slot, 14dp check only when selected, bounded centred label, 48dp tap target | Spring press and release plus pill-to-radius-8 press morph, bounded fast effects for selection, instant under reduced motion |
| Sort popup | `showSortPopup` + `PressMorphSurface` cards | Choose the sort field and direction on the library and group screens | Anchored below the sort chip, no scrim or blur, order toggle with button and toggled state, option cards with button and selected state, 48dp targets | Scale and fade from the anchor's top-right over 200ms, arrow rotation, card rest-radius-to-8 press morph, instant under reduced motion |
| Common, icon, and FAB buttons | Native M3, `ExpressiveButtons.withPressMorph`, and `ExpressiveFab` | Primary and secondary actions, including add FABs | Native button role and label | Round-to-squircle (`StadiumBorder` or `CircleBorder` to radius 8) press morph over `MotionTokens.spatialFast`, instant under reduced motion |
| `BookCard` / `BookListCard` | Custom layout around M3 `Material` + `InkWell` | Library browsing | Merged button label with title, author, progress; cover art excluded | `PressableScale`, instant under reduced motion |
| `BookSupportingPane` | Custom | Expanded-window book inspection | Header semantics, native buttons | None |
| `ThemePicker` cards | Custom selectors (onboarding) | Theme choice | Button role, selected state, visible label | Scale and colour, instant under reduced motion |
| Reader theme dots | Custom selectors | Reader mood | Button role, selected state | None |
| Reader chrome | Custom floating top and bottom panels | Navigation, search, progress, and secondary reading commands | Back, Search, and More are native buttons with tooltips and 48dp targets; the top bar keeps one row and moves contents, bookmark, read-aloud, zoom, and comic preview into a native popup menu; the bottom bar is one progress strip with a tappable page label | Opacity transition through `motionDuration`, instant under reduced motion |
| Reader display settings | M3 bottom sheet with native `Slider`, `Switch`, dropdown, and segmented buttons | Theme, typography, brightness, and format layout | Native controls and labels; brightness lives here instead of the chrome | Theme-managed |
| `StatusBanner` | Custom async status | Scan/import progress and failure | Text status; Retry/Dismiss are native buttons | None |
| `BurrowToast` | Custom overlay | Transient confirmation | Live region announcement | Slide and fade, instant under reduced motion |
| `SegmentedProgressBar` | Custom painter | Reading progress | Value exposed by surrounding card/pane labels | Paint-only, no timer |
| Selection toolbar | M3 `IconButton` row | Word actions | Tooltips and native buttons | Theme-managed |

Custom components are Burrow adaptations, not official Material components.
Native Material widgets are used wherever the behaviour matches.

## Reader chrome

The reader chrome is two floating panels, not full-width bars. The top panel
holds back, the book title, Search, Read aloud when available, and a single
More button. More opens a native menu with contents, bookmark, zoom, comic
preview, and display settings. The bottom panel holds one progress strip:
the page or chapter label, a whole-book percentage for reflowable books, and
the scrubber. Brightness is a control inside display settings because it is
adjusted rarely and should not fence in the page. Both panels use the large
card shape, stay inside the safe area, and cap at the reader measure width on
large windows.

## Motion

Motion follows the Material 3 Expressive decision table: spatial motion moves
geometry, effects motion changes colour or opacity and stays bounded. The
named tokens live in `lib/theme/motion.dart`:

- Fast spatial press and selection feedback uses `MotionTokens.spatialFast`
  (120ms) with `Easing.emphasizedDecelerate`.
- Local state and colour changes use `MotionTokens.effectsFast` (120ms) with
  `Easing.standardDecelerate`, which does not overshoot near text.
- Container and sheet movement uses the standard and emphasized durations.

`ChipMotionGroup` drives chip presses with `SpringSimulation` from
`lib/theme/chip_springs.dart`. Press-in is a fast, critically damped spring,
so the chip contracts under the finger. Release is a spatial spring that
carries the current velocity and overshoots slightly before settling. Nearby
chips nudge with the same spring. Labels and hit boxes do not move. The
stiffness and ratio values are a labelled Burrow adaptation of the M3
Expressive spring roles, not an official Flutter MotionScheme.

`motionDuration(context, duration)` collapses any of these to zero when
`MediaQuery.disableAnimations` is set. The chip's `ChipAnimationStyle`,
`PressMorphSurface`, `ExpressiveFab`, and `PressableScale` all use this path,
so reduced motion keeps the selected state and the press feedback without
movement.

### Button press morph

Button-family surfaces are fully rounded at rest and tighten to a
`RoundedRectangleBorder` with radius 8 while pressed or active. Active means
selected, toggled on, the current option in a group, or a trigger whose popup,
menu, sheet, or dialog is still open. A popup trigger therefore keeps the morph
shape until its surface closes, not only under the finger. Native buttons
resolve this through `ExpressiveButtons.shape` and `WidgetState.pressed` or
`WidgetState.selected`; local `ButtonStyle` overrides call
`ExpressiveButtons.withPressMorph`, which also accepts an `active` flag.
Custom surfaces use `PressMorphSurface` with its `active` flag, which animates
shape with `ShapeBorder.lerp` over `MotionTokens.spatialFast` and keeps the
full rectangular hit target even when the resting shape is a circle. The press
morph follows the pointer down until pointer up or cancel, so a tooltip or
gesture takeover cannot drop it while the finger is still held down. `ExpressiveFab` wraps `RawMaterialButton` for regular and extended
FABs and preserves the 56dp target, tooltip, Hero, and disabled semantics.
Rest radii stay as documented above; connected segments and compound pills
keep their group container and tighten only the pressed segment's clipped
fill. The morph never changes padding, constraints, label layout, or hit box.

Deliberate exclusions keep their existing press behavior: content cards and
list rows, navigation rails and tabs, non-interactive badges and tags, popup
menu rows, media thumbnails, sliders and scrubbers, and settings toggle rows.

## Contrast and tests

`test/theme_tokens_contrast_test.dart` computes WCAG contrast for:

- format badge pairs in light, dark, and OLED
- onboarding light brand pairs, including muted text
- onboarding dark and OLED pairs
- every reader theme: page, chrome, muted, accent, selection
- OLED system role pairs, including outlines at 3:1

`test/expressive_buttons_test.dart`, `test/reduced_motion_test.dart`,
`test/theme_picker_test.dart`, and `test/library_text_scale_test.dart` cover
the expressive shapes, reduced motion, selector semantics, and text scaling.
These tests do not replace a device pass for TalkBack, keyboard, or RTL.

## Deliberate exceptions

- Placeholder cover typography ignores the system text scale because it is
  fixed-aspect artwork. The title remains available as scaled metadata and in
  the card semantics.
- Format badge pairs and onboarding fixed-light colours are hand tuned, not
  seed-derived. They are measured and tested.
- Reader page colours and highlight colours are product content. Reader
  chrome derives from a `ColorScheme` seeded from the reader accent.
- Micro radii (2–4dp) on progress segments and ornamental lines are not
  component shapes.
