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
flutter test test/onboarding_test.dart test/onboarding_welcome_test.dart
flutter test test/widget_test.dart --plain-name 'filter chips meet the 48dp minimum target'
```

## Full regression

```bash
flutter test
```

`vendor/` is excluded from the root analyzer because it is a path dependency
with its own dependency and analysis configuration. Burrow application code
and tests remain included in the root analysis.
