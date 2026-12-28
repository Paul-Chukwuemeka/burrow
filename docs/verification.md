# Verification commands

Run these commands from the repository root before a UI change is reviewed.

## Fast feedback

```bash
flutter analyze
flutter test test/widget_test.dart
```

## Focused Material 3 Expressive checks

```bash
flutter test test/reduced_motion_test.dart test/expressive_buttons_test.dart
flutter test test/press_morph_test.dart test/expressive_fab_test.dart
flutter test test/onboarding_test.dart test/onboarding_welcome_test.dart
flutter test test/widget_test.dart --plain-name 'filter chips meet the 48dp minimum target'
flutter test test/chip_style_test.dart test/theme_tokens_contrast_test.dart
flutter test test/library_adaptive_test.dart test/release_matrix_test.dart
flutter test test/metadata_fetch_state_test.dart test/library_scan_state_test.dart
flutter test test/library_text_scale_test.dart test/book_card_text_scale_test.dart
```

## Visual goldens

```bash
# Compare against the committed images.
flutter test test/release_matrix_test.dart

# Regenerate after an intentional visual change, then review the diff.
flutter test test/release_matrix_test.dart --update-goldens
```

The matrix in `test/release_matrix_test.dart` renders the library at nine
widths. Sizes are logical pixels at DPR 1.0, so foldable physical pixels are
halved: 1768x2208 becomes 884x1104 inner, and 832x2268 becomes 412x948 cover.
The split-screen case is 206dp, half of a 412dp phone pane. Each case asserts
the window size class and that the right navigation widget is present.

Goldens cover the compact library (light and dark), the medium library at
800x1280, the expanded library with its supporting pane open at 1200x900, and
the compact library at 200 percent text. Goldens are captured on Linux, so
they must be compared on Linux.

## Full regression

```bash
flutter test
```

`vendor/` is excluded from the root analyzer because it is a path dependency
with its own dependency and analysis configuration. Burrow application code
and tests remain included in the root analysis.
