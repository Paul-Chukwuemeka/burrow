# Reader landscape support

Date: 2026-12-17
Status: incremental implementation

## Goal

Let Android follow the device's orientation while a book is open. Retain the
current reading position as the viewport changes, and keep the existing single
page layout as the initial behavior for all formats.

## First increment

Remove the reader's portrait-only orientation request. Leave orientation to
Android and its system rotation setting, as elsewhere in the app. Reflowable
text already repaginates on viewport changes using its position-preserving
path; PDF and comic viewers retain their own page controllers. Verify those
paths on a device before claiming rotation recovery is complete. No new setting
or persisted preference is needed for this increment.

## Follow-up increments

The reader's bottom pill includes a Rotation control with Auto, Portrait and
Landscape choices. Auto follows system rotation. Portrait and Landscape lock
the reader only; closing the reader restores system orientation. The choice is
session-scoped and is not persisted, so it cannot affect other screens.

The same pill exposes the reading-layout controls: paginated reading (comics),
landscape spreads, reading direction and fit. Display settings keeps appearance,
brightness and behavior controls so those layout choices stay one tap away.

Add optional two-page landscape spreads for PDF and comics, accounting for RTL,
cover pages, odd page counts, and navigation back to the same page. Reflowable
two-column layout requires a separate design because pagination and text
locators must remain stable.

## Verification

Exercise EPUB/TXT, PDF and comics at nonzero positions while rotating in both
directions, including active selection and zoom where supported. Verify resume
after closing the reader, and check Android's rotation-lock behavior. Automated
viewport-resize tests supplement but cannot replace a device rotation check.
