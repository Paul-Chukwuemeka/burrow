# UI change checklist

Use this for every pull request that changes a screen, component, or shared
token. Keep the answer in the PR description.

## State coverage

- [ ] The change lists which of `AsyncPhase` applies: initial load, ready,
      empty, refreshing, submitting, success, error, offline, stale with
      error.
- [ ] A loader stops when the work ends, fails, or is cancelled.
- [ ] A failure has recovery copy, and Retry where repeating is safe.
- [ ] Loaded content is not replaced by a spinner during a refresh.
- [ ] A repeated submit cannot run twice.

## Semantics and input

- [ ] The control uses the right role: button, link, checkbox, radio group,
      or switch.
- [ ] A custom selector exposes a name, selected state, and action.
- [ ] Transient feedback is announced once as a live region.
- [ ] Pointer, keyboard, and screen reader paths reach the same action.
- [ ] Hit areas are at least 48dp on Android, or the visual element sits
      inside a 48dp target.

## Tokens

- [ ] Colours come from `ColorScheme` or a named token layer. No new raw hex
      outside `reference_tokens.dart`.
- [ ] Radii come from `BurrowComponents`. No new bare component radius.
- [ ] Text uses `textTheme` roles or `BurrowType`, not an arbitrary size.
- [ ] New custom pairs are added to `test/theme_tokens_contrast_test.dart`.

## Adaptive behaviour

- [ ] The layout is checked at compact, medium, and expanded widths, plus
      short landscape.
- [ ] Text at 200 percent does not clip, overlap, or hide an action.
- [ ] The selected tab, filters, search, scroll position, and open pane
      survive a width-class change.
- [ ] Back behaviour is defined for compact routes and expanded panes.

## Motion

- [ ] Every new duration goes through `motionDuration` or `MotionTokens`.
- [ ] Reduced motion keeps the feedback and removes the movement.
- [ ] No animation delays an action or keeps running after disposal.

## Evidence

- [ ] `flutter analyze` has no new issues.
- [ ] `flutter test` passes, or the unrelated failures are named.
- [ ] A golden or state test covers the changed visual, or the PR says why
      one is not practical.
- [ ] Manual accessibility items from `docs/accessibility-checklist.md` that
      this change touches are checked or marked untested.
