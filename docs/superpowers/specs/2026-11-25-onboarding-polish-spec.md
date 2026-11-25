# Onboarding polish spec

Date: 2026-11-25
Source: on-device UI/UX review of the first-run flow (Android 16, 411 x 914 dp)
Plan: `docs/superpowers/plans/2026-11-25-onboarding-polish.md`

## Problem

The flow has strong brand craft on the welcome page, but later steps send
wrong signals and lose the casual premium feel. Confirmed on device:

1. Page 3 shows a completed check before the scan starts. Page 4 shows a
   completed check even when nothing was imported.
2. The running and done scan states repeat the same sentence twice. The done
   state repeats the added count twice.
3. Selecting Dark or OLED applies the app theme immediately. The page stays
   cream with black text, but the progress ring and cards repaint in dark
   colors, and the status bar icons turn white. Ring contrast drops to about
   1.5:1 and status icons to about 1.1:1.
4. "Open settings" in the permission denied hint is a no-op.
5. Content sits in the top half, then 150-250 dp of empty cream, then a flat
   green slab occupying one third of the screen for a single button.
6. Headlines use heavy Inter and wrap badly ("books" alone on line two).
7. Pages hard cut, while the ring glides. The morphing stage container never
   renders because every step passes a progress value.
8. Dark and OLED previews are nearly identical and selection relies on a tiny
   check.
9. The success page offers no reward for imported books.
10. "found 1 books" is ungrammatical.

## Goals

- Keep the cream and forest green brand surface fixed through onboarding,
  independent of the app theme selected inside the flow.
- Make every progress signal honest.
- Remove dead controls and duplicate copy.
- Rebalance the vertical composition and reduce the green footer to a
  content-sized panel.
- Add expressive but purposeful motion and one clear press behaviour.
- Add a small success payoff using imported covers.
- Keep the page order, controller logic, analytics, and scan behaviour.

## Non-goals

- No new packages.
- No redesign of the welcome wordmark or the artwork.
- No changes to `OnboardingFlowController` navigation, scan, or import logic.
- No custom font files or new brand colors.
- No change to the permission system dialogs.

## Decisions

1. Onboarding is a fixed light brand theme: surface `#F4F6F1`, ink black,
   muted ink `#B3000000`, green `#2E6E4E`. Shared widgets inside onboarding
   must not read app theme color roles. System bar icons are pinned to dark
   for the whole route with a nested `AnnotatedRegion<SystemUiOverlayStyle>`.
   The chosen app theme still saves to settings and applies after the flow.
2. Progress means permission (1/3), preferences and scan ready (2/3),
   completed scan (3/3). The check appears only when a scan completed. A
   running scan uses an indeterminate arc.
3. One status source per state. The scan status bar remains the live progress
   source. The duplicate icon row under the scan headline is deleted.
4. The CTA panel sizes to its content with a 168 dp floor, 24 dp side gutters,
   and full-width buttons. The lone 75 percent width is retired.
5. Page body content centers vertically in the space above the panel and
   scrolls when it does not fit.
6. Headlines use Fraunces at 32 sp, weight 600. The permission headline is a
   deliberate two-line break: "let burrow find" / "your books".
7. Page changes use a 220 ms fade with an 8 dp upward settle. Reduced motion
   collapses the duration to zero through `motionDuration`.
8. Onboarding CTAs keep the squish press and drop the simultaneous stadium to
   8 dp shape morph. One press motion only.
9. Theme cards show a miniature page preview with a serif "Aa", use explicit
   sublabels (warm paper, soft dark, true black), a 2 dp brand border for the
   selected card, and a small pressed scale.
10. Success shows a fan of up to three imported covers with a semantic count.
11. Copy uses singular forms when the count is one.
12. Disabled CTA text is raised to 0.85 white on a 0.14 white fill so it stays
    legible while clearly inactive.

## Accessibility contract

- 48 dp minimum touch targets.
- Normal text contrast at least 4.5:1; large text at least 3:1.
- Ring, cards, and status bars keep brand contrast in both app theme modes.
- Selection is exposed through `Semantics(selected: true)`.
- Reduced motion removes all custom durations.
- Text scale 1.3 must not clip the headline, cards, or CTAs.

## Deferred

- Welcome illustration entrance motion. The static artwork is not a defect and
  the page scores highest in the review; only the footer rebalance applies.
- Rich tonal surfaces beyond the brand green and cream. That is a product
  brand decision, not a defect in this flow.
- Scan performance on very large document sets. Separate from presentation.
- Reviving the morphing stage container. The plan removes the never-rendered
  branch instead of finding a new use for it.

## Success check

- Every 1-star review finding above is either fixed or explicitly deferred.
- `flutter analyze` is clean.
- Onboarding and welcome test suites pass, including the new theme safety,
  CTA, theme picker, and cover fan tests.
- On-device walkthrough in light, dark, and OLED selections shows no white
  status icons on cream and no false checkmark.
