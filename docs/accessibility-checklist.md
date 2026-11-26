# Manual accessibility checklist

Run this before a release candidate. Automated tests cover the parts that
can be pumped in a widget test; a person must check the rest on a device.

Record the date, device, Android version, and app commit for each pass.

## TalkBack

- [ ] Turn TalkBack on from Android accessibility settings.
- [ ] Library: swipe through the app bar actions. Each announces a name and a
      role. Filters announce the active count.
- [ ] Book cards announce title, author, progress, and the hint. Double tap
      opens the book; the long-press action is reachable.
- [ ] Selection mode announces which books are selected.
- [ ] Filter sheet: each chip announces its label and selected state.
- [ ] Settings: every toggle announces its label, subtitle, and on/off state.
      Theme cards announce the theme name and selected state.
- [ ] Reader: the top bar controls announce names. Page flips do not trap
      focus. Selection handles can be dragged.
- [ ] Toasts are announced once, as a live region, including the action.
- [ ] A failed scan or metadata search is announced and the Retry action is
      reachable.
- [ ] No control is announced without a visible label or tooltip.

## Keyboard and switch access

- [ ] Tab order follows reading order on the library, filter sheet, settings,
      and reader chrome.
- [ ] Enter or Space activates the focused control. Focus is visible.
- [ ] Escape or Back closes the filter sheet, selection mode, and the
      expanded supporting pane before leaving the library.
- [ ] Focus returns to the trigger after a dialog or sheet closes.

## Enlarged text

- [ ] Android font size at 200 percent: library grid, list, filter sheet,
      settings, and book info show every title, author, and action with no
      clipping or overlap.
- [ ] Burrow's own UI text-size stepper composes with the system setting
      (200 percent system plus 120 percent app does not shrink text).
- [ ] The placeholder book cover stays inside its frame; its title is still
      available from the card text and screen reader.

## Reduced motion

- [ ] Android "Remove animations" on: button presses change shape without a
      delayed animation; cards, theme cards, toasts, and the FAB menu settle
      instantly.
- [ ] Progress indicators still update and never freeze mid-animation.
- [ ] No action becomes slower or unresponsive because motion is reduced.

## RTL and localization

- [ ] With a right-to-left locale, the library, sheets, and reader chrome
      mirror correctly; no icon or label is clipped.
- [ ] Long translated labels do not overflow in the filter chips, selection
      toolbar, or settings rows.

## High contrast and colour

- [ ] With high-contrast text enabled, book metadata and reader muted text
      stay readable on every theme.
- [ ] Light, dark, and OLED: controls remain distinguishable from their
      surfaces; focus rings and outlines are visible.
- [ ] Colour is never the only signal for selected, error, or progress state.

## Window sizes

- [ ] Compact phone portrait and short landscape.
- [ ] Split-screen width around 600dp: rail replaces tabs without losing the
      selected tab or filters.
- [ ] Tablet or desktop width above 1100dp: the supporting book pane opens
      and Back closes it before leaving the library.

## Performance spot check

- [ ] Scroll a populated library for 30 seconds and watch for visible jank.
- [ ] Open and close a book several times; the reader transition does not
      stall.
- [ ] Leave a progress indicator running through a scan; the app stays
      responsive.

Do not record a frame-rate target without device measurements. Note the
device and the observed behaviour instead.
