# Onboarding Polish Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix every UX and visual defect found in the on-device onboarding review while keeping the casual premium brand surface and the existing flow logic.

**Architecture:** Presentation-only changes across the onboarding shell and its child widgets. A fixed set of brand tokens isolates onboarding from the app theme, the progress ring gains honest active and complete states, the CTA panel becomes content-sized, and the page body gains centered layout and a fade-through transition. No controller, scan, import, analytics, or navigation logic changes.

**Tech Stack:** Flutter 3.47, Dart SDK `^3.11.1`, `flutter_test`, no new packages.

**Spec:** `docs/superpowers/specs/2026-11-25-onboarding-polish-spec.md`

## Global Constraints

- Flutter 3.47, Dart SDK `^3.11.1`, Material 3. No new dependencies.
- Brand palette is fixed: surface `#F4F6F1`, green `#2E6E4E`, ink `Colors.black`, muted ink `#B3000000`.
- Onboarding page order, `OnboardingFlowController` behaviour, analytics events, scan and import logic are untouched.
- Every custom duration goes through `motionDuration(context, ...)` so reduced motion still collapses to zero.
- Narrative copy stays lowercase; action labels stay sentence case.
- All new interactive targets are at least 48 dp.
- `docs/superpowers/` is gitignored. Use `git add -f` for the spec and this plan.
- Implementation branch: `feat/onboarding-polish` created from `main`. Commit after every task. Merge only when `flutter analyze` and all onboarding tests pass.

## Review Focus

- Dark or OLED selected while the route stays cream: no washed-out ring, no white status bar icons. Pinned in Task 1.
- Scan still running and the user navigates: no completed check, indeterminate arc only. Pinned in Task 2.
- Permission denied then "Open settings": the system settings action fires, no dead button, state survives return. Pinned in Task 3.
- Text scale 1.3 and narrow width: theme cards and headlines do not overflow. Pinned in Task 4.
- Exactly one imported book: singular copy and one cover in the success fan. Pinned in Tasks 7 and 9.

## Preflight

```bash
git switch main
git switch -c feat/onboarding-polish
flutter test test/onboarding_test.dart test/onboarding_welcome_test.dart
```

Expected: the existing suite passes before changes. The two files under `docs/superpowers/` are untracked on this branch; keep them and add them with `-f` at the end.

---

### Task 1: Fixed brand surface and pinned system bars

**Files:**
- Modify: `lib/theme/burrow_tokens.dart`
- Modify: `lib/screens/onboarding_screen.dart`
- Modify: `lib/widgets/onboarding/onboarding_stage.dart`
- Modify: `lib/widgets/onboarding/theme_picker.dart`
- Modify: `lib/widgets/onboarding/import_body.dart`
- Test: `test/onboarding_theme_safety_test.dart` (create)

**Interfaces:**
- Produces: `Burrow.onboardingSurface`, `Burrow.onboardingInk`, `Burrow.onboardingInkMuted`, `Burrow.onboardingCard`, `Burrow.onboardingCardBorder`.
- Produces: `OnboardingScreen` keeps its constructor; it now paints an `AnnotatedRegion<SystemUiOverlayStyle>` with dark icons.

- [ ] **Step 1: Write the failing theme safety test**

Create `test/onboarding_theme_safety_test.dart`. Use a dark `burrowTheme` so any leaked color role is obvious.

Test imports: `package:flutter/material.dart`, `package:flutter/services.dart`, `package:flutter_test/flutter_test.dart`, `package:burrow/screens/onboarding_screen.dart`, `package:burrow/services/library_service.dart`, `package:burrow/theme/burrow_theme.dart`, `package:burrow/theme/burrow_tokens.dart`, `package:shared_preferences/shared_preferences.dart`, and call `SharedPreferences.setMockInitialValues({})` in `setUp`.

```dart
testWidgets('onboarding keeps brand colors under a dark app theme', (tester) async {
  final library = LibraryService()..debugAddAll(const []);
  await tester.pumpWidget(MaterialApp(
    theme: burrowTheme(ColorScheme.fromSeed(
      seedColor: const Color(0xFF2E6E4E),
      brightness: Brightness.dark,
    )),
    home: OnboardingScreen(
      library: library,
      onDone: (_, {openBook}) {},
      requestPermission: () async => true,
      scanDevice: () async => const <String>[],
      scanFolder: () async => const <String>[],
      pickFile: () async => const <String>[],
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Tuck in'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Find my books'));
  await tester.pumpAndSettle();

  final arc = tester.widget<CircularProgressIndicator>(
    find.byKey(const Key('onboarding-progress-arc')),
  );
  expect(arc.color, Burrow.brandGreen);
  expect(arc.backgroundColor, Burrow.brandGreen.withValues(alpha: 0.2));

  final card = tester.widget<AnimatedContainer>(
    find.byKey(const Key('theme-card-dark')),
  );
  expect((card.decoration! as BoxDecoration).color, Burrow.onboardingCard);

  final overlay = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
    find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
  );
  expect(overlay.value.statusBarIconBrightness, Brightness.dark);
  expect(overlay.value.statusBarBrightness, Brightness.light);
  expect(overlay.value.systemNavigationBarIconBrightness, Brightness.dark);
});
```

- [ ] **Step 2: Run it and confirm it fails**

Run: `flutter test test/onboarding_theme_safety_test.dart`
Expected: FAIL. Either the overlay is missing, the card key is missing, or the arc color is not the brand green.

- [ ] **Step 3: Add the brand tokens**

In `Burrow` add:

```dart
static const Color onboardingSurface = Color(0xFFF4F6F1);
static const Color onboardingInk = Colors.black;
static const Color onboardingInkMuted = Color(0xB3000000);
static const Color onboardingCard = Color(0xFFEDF1EA);
static const Color onboardingCardBorder = Color(0x242E6E4E);
```

- [ ] **Step 4: Pin the progress ring, cards, and status bar to the brand**

In `onboarding_stage.dart`:
- Give the `CircularProgressIndicator` `key: const Key('onboarding-progress-arc')`.
- Replace `scheme.primary` with `Burrow.brandGreen`, and `scheme.primary.withValues(alpha: 0.2)` with `Burrow.brandGreen.withValues(alpha: 0.2)`.
- Replace `scheme.onPrimary` with `Colors.white` for the check.
- Delete the unused `scheme` reads that remain only for the ring. Keep `motionDuration`.

In `theme_picker.dart`:
- Replace `scheme.surfaceContainerLow` with `Burrow.onboardingCard` on every card. The stronger selected fill arrives in Task 4.
- Add `key: Key('theme-card-${mode.name}')` to each `AnimatedContainer`.
- Use `Burrow.brandGreen` for the selected check and label when a color is needed.

In `import_body.dart`:
- Replace `Colors.black`, `Color(0xB3000000)`, and `Burrow.brandGreen` literals with the new tokens.
- Replace `scheme.errorContainer` with `const Color(0xFFFFDAD6)` and `scheme.onErrorContainer` with `const Color(0xFF410002)` so the hint stays in the light role set under any app theme.

In `onboarding_screen.dart`:
- Delete the private `_onboardingSurface` and use `Burrow.onboardingSurface`.
- Wrap the returned `Scaffold` in:

```dart
AnnotatedRegion<SystemUiOverlayStyle>(
  value: const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.dark,
  ),
  child: Scaffold(/* unchanged */),
)
```

Add the `flutter/services.dart` import.

- [ ] **Step 5: Run the test and the existing onboarding suites**

Run: `flutter test test/onboarding_theme_safety_test.dart test/onboarding_test.dart test/onboarding_welcome_test.dart`
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git add lib/theme/burrow_tokens.dart lib/screens/onboarding_screen.dart lib/widgets/onboarding/onboarding_stage.dart lib/widgets/onboarding/theme_picker.dart lib/widgets/onboarding/import_body.dart test/onboarding_theme_safety_test.dart
git commit -m "fix(onboarding): keep brand colors and system bars stable"
```

---

### Task 2: Honest progress and a single scan status line

**Files:**
- Modify: `lib/widgets/onboarding/onboarding_stage.dart`
- Modify: `lib/screens/onboarding_screen.dart`
- Test: `test/onboarding_test.dart`

**Interfaces:**
- Produces: `Widget buildStage(BuildContext context, {double? progress, bool active = false, bool showCompletion = false})`.
- Consumes: `Burrow.brandGreen`, `Key('onboarding-progress-arc')` from Task 1.

- [ ] **Step 1: Write the failing tests**

In `test/onboarding_test.dart`, replace the old progress expectations with these cases.

```dart
testWidgets('scan page shows two thirds and no check before scanning', (tester) async {
  await _pumpOnboarding(tester, _library());
  await tester.tap(find.text('Tuck in'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Find my books'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Next'));
  await tester.pumpAndSettle();

  final arc = tester.widget<CircularProgressIndicator>(
    find.byKey(const Key('onboarding-progress-arc')),
  );
  expect(arc.value, closeTo(2 / 3, 0.001));
  expect(find.byKey(const Key('onboarding-complete-check')), findsNothing);
});

testWidgets('a running scan uses an indeterminate arc', (tester) async {
  final pending = Completer<List<String>>();
  await _pumpOnboarding(
    tester,
    _StubLibrary(),
    scanDevice: () => pending.future,
  );
  await tester.tap(find.text('Tuck in'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Find my books'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Next'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Scan documents'));
  await tester.pump();

  final arc = tester.widget<CircularProgressIndicator>(
    find.byKey(const Key('onboarding-progress-arc')),
  );
  expect(arc.value, isNull);
  expect(find.byKey(const Key('onboarding-complete-check')), findsNothing);

  pending.complete(const <String>[]);
  await tester.pumpAndSettle();
});

testWidgets('only a completed scan shows the centred check', (tester) async {
  await _pumpOnboarding(
    tester,
    _StubLibrary(),
    scanDevice: () async => ['/books/a.epub'],
  );
  await tester.tap(find.text('Tuck in'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Find my books'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Next'));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('onboarding-complete-check')), findsNothing);
  await tester.tap(find.text('Scan documents'));
  await tester.pumpAndSettle();

  expect(find.byKey(const Key('onboarding-complete-check')), findsOneWidget);
  expect(
    tester.widget<CircularProgressIndicator>(
      find.byKey(const Key('onboarding-progress-arc')),
    ).value,
    closeTo(1, 0.001),
  );
});

testWidgets('scan states never repeat their status sentence', (tester) async {
  final pending = Completer<List<String>>();
  await _pumpOnboarding(tester, _StubLibrary(), scanDevice: () => pending.future);
  await tester.tap(find.text('Tuck in'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Find my books'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Next'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Scan documents'));
  await tester.pump();

  expect(find.text('stay right here until the scan finishes.'), findsOneWidget);

  pending.complete(const <String>[]);
  await tester.pumpAndSettle();
  expect(find.textContaining('0 added'), findsOneWidget);
});
```

Update the existing `later steps show a progress circle` and `a full ring fills in and shows a centred check` tests to match the new values: ready scan is 2/3, done scan is 1.0, and the check only appears after `Scan documents` completes. Delete the assertions that expect 1.0 before scanning.

- [ ] **Step 2: Run to confirm failure**

Run: `flutter test test/onboarding_test.dart`
Expected: FAIL on the new progress and duplicate-copy expectations.

- [ ] **Step 3: Make the ring honest and delete the dead stage branch**

Change `buildStage` to:

```dart
Widget buildStage(
  BuildContext context, {
  double? progress,
  bool active = false,
  bool showCompletion = false,
})
```

Delete `StageSpec`, `specFor`, `stageTint`, and the `AnimatedContainer` artwork branch. Every caller passes a progress value, so the artwork branch never renders. Keep the welcome artwork in `BookStackIllustration` untouched. Update the one direct test caller `buildStage(context, 1, progress: 1 / 3)` to `buildStage(context, progress: 1 / 3)`.

When `active` is true, render the same `SizedBox(key: Key('onboarding-progress'), width: 144, height: 144)` with a `CircularProgressIndicator` whose key stays `onboarding-progress-arc`, `value: null`, same stroke and colors, and no check. When `progress != null`, keep the tween and render the check only when `showCompletion && animated >= 0.999`.

- [ ] **Step 4: Map page state to progress in the shell**

Add:

```dart
double _stepProgress(int i) => switch (i) {
  0 => 0,
  1 => 1 / 3,
  2 => 2 / 3,
  3 || 4 => _ctrl.scanStatus == ScanStatus.done ? 1 : 2 / 3,
  _ => 0,
};
```

In `_progressHeader`, call:

```dart
buildStage(
  context,
  progress: _stepProgress(i),
  active: _ctrl.isScanRunning && (i == 3 || i == 4),
  showCompletion: _ctrl.scanStatus == ScanStatus.done,
)
```

- [ ] **Step 5: Delete the duplicate status row**

Remove `if (i == 3) _scanStatusBody(context)` from `_pageBody`, then delete the now-unused `_scanStatusBody` method. The scan status bar and the subtitle remain the single source of progress and result copy.

- [ ] **Step 6: Run tests**

Run: `flutter test test/onboarding_test.dart`
Expected: PASS.

- [ ] **Step 7: Commit**

```bash
git add lib/widgets/onboarding/onboarding_stage.dart lib/screens/onboarding_screen.dart test/onboarding_test.dart
git commit -m "fix(onboarding): honest progress and single scan status"
```

---

### Task 3: Make "Open settings" real

**Files:**
- Modify: `lib/screens/onboarding_screen.dart`
- Modify: `lib/widgets/onboarding/import_body.dart`
- Test: `test/onboarding_welcome_test.dart`

**Interfaces:**
- Produces: `OnboardingScreen({..., Future<bool> Function()? openSettings})`.
- Produces: `ImportBody({required scanStatus, required permissionDenied, VoidCallback? onOpenSettings})`.

- [ ] **Step 1: Write the failing test**

In `test/onboarding_welcome_test.dart`, add an injected callback and assert it fires.

```dart
testWidgets('permission denied hint opens system settings', (tester) async {
  var opened = false;
  await tester.pumpWidget(MaterialApp(
    home: OnboardingScreen(
      library: LibraryService()..debugAddAll(const []),
      onDone: (_, {openBook}) {},
      requestPermission: () async => false,
      openSettings: () async {
        opened = true;
        return true;
      },
      scanDevice: () async => const <String>[],
      scanFolder: () async => const <String>[],
      pickFile: () async => const <String>[],
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Tuck in'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Find my books'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Next'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Skip'));
  await tester.pumpAndSettle();

  await tester.tap(find.text('Open settings'));
  await tester.pump();

  expect(opened, isTrue);
});
```

- [ ] **Step 2: Run to confirm failure**

Run: `flutter test test/onboarding_welcome_test.dart`
Expected: FAIL because `openSettings` does not exist.

- [ ] **Step 3: Wire the callback**

Add the optional `openSettings` field and default to `openAppSettings` from `package:permission_handler/permission_handler.dart`.

In `_importBody` pass:

```dart
onOpenSettings: () async {
  final opened = await (widget.openSettings ?? openAppSettings)();
  if (!opened && mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('could not open settings')),
    );
  }
},
```

In `ImportBody`, show the `TextButton.icon` only when `onOpenSettings != null`, and use it as `onPressed`.

- [ ] **Step 4: Run tests**

Run: `flutter test test/onboarding_welcome_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/screens/onboarding_screen.dart lib/widgets/onboarding/import_body.dart test/onboarding_welcome_test.dart
git commit -m "fix(onboarding): wire open settings action"
```

---

### Task 4: Theme cards that show the difference

**Files:**
- Modify: `lib/widgets/onboarding/theme_picker.dart`
- Modify: `lib/theme/burrow_tokens.dart`
- Test: `test/theme_picker_test.dart` (create)

**Interfaces:**
- Consumes: `Burrow.onboardingCard`, `Burrow.onboardingCardBorder`, `Burrow.brandGreen`.
- Produces: `Burrow.onboardingCardSelected`.
- Produces: keys `theme-card-light`, `theme-card-dark`, `theme-card-oled`; preview keys `theme-preview-light`, `theme-preview-dark`, `theme-preview-oled`.
- Produces: sublabels `warm paper`, `soft dark`, `true black`.

- [ ] **Step 1: Write the failing tests**

Create `test/theme_picker_test.dart`:

Test imports: `package:flutter/material.dart`, `package:flutter_test/flutter_test.dart`, `package:burrow/models/reader_settings.dart`, `package:burrow/services/library_service.dart`, `package:burrow/widgets/onboarding/theme_picker.dart`, `package:burrow/theme/burrow_tokens.dart`, plus `SharedPreferences.setMockInitialValues({})` in `setUp`.

```dart
testWidgets('cards expose distinct previews and sublabels', (tester) async {
  final library = LibraryService()..debugAddAll(const []);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: ThemePicker(library: library, onChanged: () {})),
  ));

  expect(find.text('warm paper'), findsOneWidget);
  expect(find.text('soft dark'), findsOneWidget);
  expect(find.text('true black'), findsOneWidget);
  expect(
    tester.widget<Container>(find.byKey(const Key('theme-preview-dark')))
        .decoration! as BoxDecoration,
    isA<BoxDecoration>().having((d) => d.color, 'color', const Color(0xFF121212)),
  );
  expect(
    tester.widget<Container>(find.byKey(const Key('theme-preview-oled')))
        .decoration! as BoxDecoration,
    isA<BoxDecoration>().having((d) => d.color, 'color', Colors.black),
  );
});

testWidgets('selected card gets a brand border and tap saves the mode', (tester) async {
  final library = LibraryService()..debugAddAll(const []);
  var changed = 0;
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: ThemePicker(library: library, onChanged: () => changed++)),
  ));

  AnimatedContainer card() => tester.widget<AnimatedContainer>(
    find.byKey(const Key('theme-card-light')),
  );
  final border = (card().decoration! as BoxDecoration).border! as Border;
  expect(border.top.color, Burrow.brandGreen);
  expect(border.top.width, 2);

  await tester.tap(find.byKey(const Key('theme-card-dark')));
  await tester.pumpAndSettle();
  expect(library.settings.appThemeMode, AppThemeMode.dark);
  expect(changed, 1);
});

testWidgets('cards survive text scale 1.3 without overflow', (tester) async {
  final library = LibraryService()..debugAddAll(const []);
  await tester.pumpWidget(MaterialApp(
    home: MediaQuery(
      data: MediaQueryData.fromView(tester.view)
          .copyWith(textScaler: const TextScaler.linear(1.3)),
      child: Scaffold(
        body: ThemePicker(library: library, onChanged: () {}),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
});
```

- [ ] **Step 2: Run to confirm failure**

Run: `flutter test test/theme_picker_test.dart`
Expected: FAIL on missing keys, sublabels, and border.

- [ ] **Step 3: Rebuild the card**

Add the selected fill token to `Burrow`:

```dart
static const Color onboardingCardSelected = Color(0xFFE3EBE4);
```

Convert `_appThemeCard` into a private `_ThemeCard` stateful widget with `_pressed`. Render:

```dart
Semantics(
  button: true,
  selected: selected,
  label: label,
  child: Material(
    color: Colors.transparent,
    child: InkWell(
      borderRadius: Burrow.r(Burrow.shapeMd),
      splashFactory: NoSplash.splashFactory,
      onHighlightChanged: (v) => setState(() => _pressed = v),
      onTap: onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.97 : (selected ? 1.04 : 1),
        duration: motionDuration(context, const Duration(milliseconds: 180)),
        curve: Curves.easeOut,
        child: AnimatedContainer(
          key: Key('theme-card-$id'),
          duration: motionDuration(context, const Duration(milliseconds: 220)),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: selected ? Burrow.onboardingCardSelected : Burrow.onboardingCard,
            borderRadius: Burrow.r(Burrow.shapeMd),
            border: Border.all(
              color: selected ? Burrow.brandGreen : Burrow.onboardingCardBorder,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(/* preview + label + sublabel */),
        ),
      ),
    ),
  ),
)
```

The preview is a 92 dp container keyed `theme-preview-<id>`. Inside, show `Text('Aa', style: TextStyle(fontFamily: 'Fraunces', fontSize: 20, color: onPreview))` and two rounded bars at 60 percent and 40 percent width. Add a 1 dp preview border using `Border.all(color: onPreview.withValues(alpha: 0.18))` so pure black reads on the card. Remove the sun, moon, and blur icons.

Sublabels: `warm paper`, `soft dark`, `true black`, 11 sp, muted ink or 70 percent light for dark previews. Selected label uses `Burrow.brandGreen`.

- [ ] **Step 4: Run tests**

Run: `flutter test test/theme_picker_test.dart test/onboarding_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/widgets/onboarding/theme_picker.dart lib/theme/burrow_tokens.dart test/theme_picker_test.dart
git commit -m "feat(onboarding): make theme cards honest and tactile"
```

---

### Task 5: One press motion, full-width CTAs, content-sized panel

**Files:**
- Modify: `lib/widgets/onboarding/squishy_button.dart`
- Modify: `lib/screens/onboarding_screen.dart`
- Test: `test/onboarding_cta_test.dart` (create)
- Test: `test/onboarding_welcome_test.dart`

**Interfaces:**
- Produces: `Key('onboarding-cta-panel')`.
- Changes: `buildCta` filled, outlined, and text buttons use `const StadiumBorder()` in both rest and pressed states.

- [ ] **Step 1: Write the failing tests**

Create `test/onboarding_cta_test.dart`:

Test imports: `package:flutter/material.dart`, `package:flutter_test/flutter_test.dart`, `package:burrow/widgets/onboarding/squishy_button.dart`.

```dart
testWidgets('cta keeps its stadium shape while pressed', (tester) async {
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(body: buildCta(context, 'Tuck in', () {})),
    ),
  ));
  final button = tester.widget<FilledButton>(find.byType(FilledButton));
  final shape = button.style!.shape!;
  expect(shape.resolve({}), isA<StadiumBorder>());
  expect(shape.resolve({WidgetState.pressed}), isA<StadiumBorder>());
});
```

In `test/onboarding_welcome_test.dart`, delete `puts the primary button in a green bottom third` and `sizes the primary action to three quarters of the width`. Add:

```dart
testWidgets('the green panel fits its content', (tester) async {
  await _pumpWelcome(tester);
  await tester.pumpAndSettle();

  final screen = tester.getRect(find.byType(Scaffold));
  final panel = tester.getRect(find.byKey(const Key('onboarding-cta-panel')));
  expect(panel.height, lessThan(screen.height * 0.3));
  expect(panel.height, greaterThanOrEqualTo(160));
  expect(panel.bottom, closeTo(screen.bottom, 8));
});

testWidgets('the primary action fills the panel gutters', (tester) async {
  await _pumpWelcome(tester);
  await tester.pumpAndSettle();

  final panel = tester.getRect(find.byKey(const Key('onboarding-cta-panel')));
  final button = tester.getRect(find.byType(FilledButton));
  expect(button.left, closeTo(panel.left + 24, 1));
  expect(button.right, closeTo(panel.right - 24, 1));
});
```

Update the existing `extends the green section over the bottom safe area` test to use the panel key instead of the one-third color predicate.

- [ ] **Step 2: Run to confirm failure**

Run: `flutter test test/onboarding_cta_test.dart test/onboarding_welcome_test.dart`
Expected: FAIL on shape, panel size, and gutters.

- [ ] **Step 3: Remove the second morph**

In `buildCta`, pass `shape: const StadiumBorder()` to each `styleFrom` call and delete every `.copyWith(shape: ExpressiveButtons.shape)`. Keep the `Squishy` wrapper for filled and disabled CTAs.

- [ ] **Step 4: Shrink the panel and go full width**

In `_controls`:

```dart
final bottomInset = MediaQuery.paddingOf(context).bottom;
return ClipRRect(
  borderRadius: const BorderRadius.vertical(top: Radius.circular(Burrow.shapeXl)),
  child: ColoredBox(
    color: Burrow.brandGreen,
    child: ConstrainedBox(
      key: const Key('onboarding-cta-panel'),
      constraints: const BoxConstraints(minHeight: 168),
      child: Padding(
        padding: EdgeInsets.fromLTRB(24, 20, 24, 20 + bottomInset),
        child: Center(
          child: KeyedSubtree(
            key: ValueKey<int>(_ctrl.currentPageIndex),
            child: Column(mainAxisSize: MainAxisSize.min, children: _ctas(context)),
          ),
        ),
      ),
    ),
  ),
);
```

Delete `_single` and `_group` wrappers and their `FractionallySizedBox`, or make both return the child unchanged. Remove the now-unused `_controls` height calculation.

- [ ] **Step 5: Raise disabled CTA legibility**

In `buildCta`, set the disabled variant to `disabledBackgroundColor: Colors.white.withValues(alpha: 0.14)` and `disabledForegroundColor: Colors.white.withValues(alpha: 0.85)`. Add to `test/onboarding_cta_test.dart`:

```dart
testWidgets('disabled cta stays legible', (tester) async {
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: buildCta(context, 'Scanning…', null, variant: CtaVariant.disabled),
      ),
    ),
  ));
  final style = tester.widget<FilledButton>(find.byType(FilledButton)).style!;
  expect(style.disabledForegroundColor!.resolve({}), Colors.white.withValues(alpha: 0.85));
  expect(style.disabledBackgroundColor!.resolve({}), Colors.white.withValues(alpha: 0.14));
});
```

- [ ] **Step 6: Run tests**

Run: `flutter test test/onboarding_cta_test.dart test/onboarding_welcome_test.dart test/onboarding_test.dart`
Expected: PASS after updating the `file and folder group shares the three-quarter width` test to assert 24 dp gutters and the 2 dp gap instead of 12.5 percent insets.

- [ ] **Step 7: Commit**

```bash
git add lib/widgets/onboarding/squishy_button.dart lib/screens/onboarding_screen.dart test/onboarding_cta_test.dart test/onboarding_welcome_test.dart
git commit -m "feat(onboarding): content-sized cta panel and single press motion"
```

---

### Task 6: Center the step body

**Files:**
- Modify: `lib/screens/onboarding_screen.dart`
- Test: `test/onboarding_test.dart`

**Interfaces:**
- Produces: `Key('onboarding-step-content')` on the body column.

- [ ] **Step 1: Write the failing test**

```dart
testWidgets('short step content sits in the middle of the body area', (tester) async {
  await _pumpOnboarding(tester, _library());
  await tester.tap(find.text('Tuck in'));
  await tester.pumpAndSettle();

  final body = tester.getRect(find.byKey(const Key('onboarding-step-body')));
  final content = tester.getRect(find.byKey(const Key('onboarding-step-content')));
  expect(content.center.dy, closeTo(body.center.dy, 24));
});

testWidgets('step pages survive text scale 1.3', (tester) async {
  await tester.pumpWidget(MaterialApp(
    home: MediaQuery(
      data: MediaQueryData.fromView(tester.view)
          .copyWith(textScaler: const TextScaler.linear(1.3)),
      child: OnboardingScreen(
        library: _library(),
        onDone: (_, {openBook}) {},
        requestPermission: () async => true,
        scanDevice: () async => const <String>[],
        scanFolder: () async => const <String>[],
        pickFile: () async => const <String>[],
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Tuck in'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Find my books'));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
});
```

- [ ] **Step 2: Run to confirm failure**

Run: `flutter test test/onboarding_test.dart --plain-name "short step content"`
Expected: FAIL because the content sits at the top.

- [ ] **Step 3: Center the content**

Wrap `_pageBody`'s scroll child:

```dart
return LayoutBuilder(
  builder: (context, constraints) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: constraints.maxHeight),
      child: Column(
        key: const Key('onboarding-step-content'),
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _headline(context, i),
          const SizedBox(height: 12),
          _body(context, i),
          const SizedBox(height: 28),
          if (i == 2) _preferences(context),
          if (i == 4) _importBody(context),
        ],
      ),
    ),
  ),
);
```

Do not wrap the welcome page in this layout; it keeps its own Stack.

- [ ] **Step 4: Run tests**

Run: `flutter test test/onboarding_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/screens/onboarding_screen.dart test/onboarding_test.dart
git commit -m "feat(onboarding): center step content in the body area"
```

---

### Task 7: Fraunces headlines, controlled wrap, singular copy

**Files:**
- Modify: `lib/screens/onboarding_screen.dart`
- Test: `test/onboarding_test.dart`
- Test: `test/onboarding_welcome_test.dart`

**Interfaces:**
- Produces: `_title(1) == 'let burrow find\nyour books'`.
- Produces: singular result copy `found 1 document` and `found 1 book`.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('step headlines use the wordmark serif', (tester) async {
  await _pumpOnboarding(tester, _library());
  await tester.tap(find.text('Tuck in'));
  await tester.pumpAndSettle();

  final headline = tester.widget<Text>(find.text('let burrow find\nyour books'));
  expect(headline.style!.fontFamily, 'Fraunces');
  expect(headline.style!.fontSize, 32);
  expect(headline.style!.fontWeight, FontWeight.w600);
});

testWidgets('one found document uses singular copy', (tester) async {
  await _pumpOnboarding(
    tester,
    _StubLibrary(),
    scanDevice: () async => ['/books/a.epub'],
  );
  await tester.tap(find.text('Tuck in'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Find my books'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Next'));
  await tester.pumpAndSettle();
  expect(find.text('found 1 document'), findsOneWidget);
  await tester.tap(find.text('Scan documents'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();
  expect(find.text('found 1 book'), findsOneWidget);
});
```

Replace every `find.text('let burrow find your books')` in the test files with `find.text('let burrow find\nyour books')`, and every `'found 1 books'` with `'found 1 book'`.

- [ ] **Step 2: Run to confirm failure**

Run: `flutter test test/onboarding_test.dart test/onboarding_welcome_test.dart`
Expected: FAIL on font family, line break, and singular copy.

- [ ] **Step 3: Apply the typography and copy**

In `_headline`:

```dart
style: const TextStyle(
  fontFamily: 'Fraunces',
  fontSize: 32,
  height: 1.15,
  fontWeight: FontWeight.w600,
  letterSpacing: -0.2,
  color: Burrow.onboardingInk,
),
```

Change `_title(1)` to `'let burrow find\nyour books'`.

Add a private plural helper:

```dart
String _count(int n, String singular, String plural) =>
    n == 1 ? 'found 1 $singular' : 'found $n $plural';
```

Use `_count(_ctrl.scanPaths.length, 'document', 'documents')` only in the non-empty branch for page 3 and `_count(_ctrl.scanPaths.length, 'book', 'books')` only in the non-empty branch for page 4. Keep `no new documents found` and `no new books found` unchanged.

- [ ] **Step 4: Run tests**

Run: `flutter test test/onboarding_test.dart test/onboarding_welcome_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/screens/onboarding_screen.dart test/onboarding_test.dart test/onboarding_welcome_test.dart
git commit -m "feat(onboarding): serif headlines and correct count copy"
```

---

### Task 8: Fade-through page transition

**Files:**
- Modify: `lib/screens/onboarding_screen.dart`
- Test: `test/onboarding_test.dart`

**Interfaces:**
- Produces: `Key('onboarding-step-content')` stays the stable content key; the switcher child is keyed by page index.
- Consumes: `motionDuration` from Task 1.

- [ ] **Step 1: Replace the hard-cut tests with transition tests**

Delete the tests `the ring does not slide during a step transition` and `uses one page with content that swaps without a fade`. Add:

```dart
testWidgets('steps cross-fade instead of hard cutting', (tester) async {
  await _pumpOnboarding(tester, _library());
  await tester.tap(find.text('Tuck in'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 80));

  expect(find.text('a cozy den for all your books.'), findsOneWidget);
  expect(find.text('let burrow find\nyour books'), findsOneWidget);

  await tester.pumpAndSettle();
  expect(find.text('a cozy den for all your books.'), findsNothing);
});

testWidgets('reduced motion keeps the page change instant', (tester) async {
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData.fromView(tester.view).copyWith(disableAnimations: true),
    child: MaterialApp(
      home: OnboardingScreen(
        library: _library(),
        onDone: (_, {openBook}) {},
        requestPermission: () async => true,
        scanDevice: () async => const <String>[],
        scanFolder: () async => const <String>[],
        pickFile: () async => const <String>[],
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Tuck in'));
  await tester.pump();
  await tester.pump();

  expect(find.text('a cozy den for all your books.'), findsNothing);
  expect(find.text('let burrow find\nyour books'), findsOneWidget);
});
```

- [ ] **Step 2: Run to confirm failure**

Run: `flutter test test/onboarding_test.dart --plain-name "cross-fade"`
Expected: FAIL because the old page is gone immediately.

- [ ] **Step 3: Add the switcher**

Inside the existing `KeyedSubtree(key: Key('onboarding-step-body'))`, wrap the inner page:

```dart
AnimatedSwitcher(
  duration: motionDuration(context, const Duration(milliseconds: 220)),
  switchInCurve: Curves.easeOutCubic,
  switchOutCurve: Curves.easeInCubic,
  transitionBuilder: (child, animation) => FadeTransition(
    opacity: animation,
    child: SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 0.02),
        end: Offset.zero,
      ).animate(animation),
      child: child,
    ),
  ),
  child: KeyedSubtree(
    key: ValueKey<int>(_ctrl.currentPageIndex),
    child: _pageBody(context, _ctrl.currentPageIndex),
  ),
)
```

Do not wrap the progress ring or the CTA panel; only the body changes.

- [ ] **Step 4: Run tests**

Run: `flutter test test/onboarding_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/screens/onboarding_screen.dart test/onboarding_test.dart
git commit -m "feat(onboarding): fade-through step transition"
```

---

### Task 9: Success payoff from imported covers

**Files:**
- Create: `lib/widgets/onboarding/imported_book_fan.dart`
- Modify: `lib/widgets/onboarding/import_body.dart`
- Modify: `lib/screens/onboarding_screen.dart`
- Test: `test/onboarding_test.dart`

**Interfaces:**
- Produces: `class ImportedBookFan extends StatelessWidget { const ImportedBookFan({super.key, required this.books, this.coverWidth = 56}); final List<Book> books; final double coverWidth; }`
- Produces: `Key('imported-book-fan')`.
- Consumes: `ImportBody` from Task 3; extend it with `List<Book> recentBooks = const []`.

- [ ] **Step 1: Write the failing test**

```dart
testWidgets('finished scan shows a fan of imported covers', (tester) async {
  await _pumpOnboarding(
    tester,
    _StubLibrary(),
    scanDevice: () async => ['/books/a.epub', '/books/b.epub'],
  );
  await tester.tap(find.text('Tuck in'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Find my books'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Next'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Scan documents'));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('imported-book-fan')), findsNothing);
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();

  expect(find.byKey(const Key('imported-book-fan')), findsOneWidget);
  expect(find.byType(BookCover), findsNWidgets(2));
});

testWidgets('one imported book shows one cover', (tester) async {
  await _pumpOnboarding(
    tester,
    _StubLibrary(),
    scanDevice: () async => ['/books/a.epub'],
  );
  await tester.tap(find.text('Tuck in'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Find my books'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Next'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Scan documents'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();

  expect(find.byType(BookCover), findsOneWidget);
});
```

Add `import 'package:burrow/widgets/book_cover.dart';` to the test imports.

Also assert that the empty result shows no fan in the existing `no new books found` test.

- [ ] **Step 2: Run to confirm failure**

Run: `flutter test test/onboarding_test.dart --plain-name "fan of imported covers"`
Expected: FAIL because the key does not exist.

- [ ] **Step 3: Build the fan**

Create `imported_book_fan.dart`. It imports `../book_cover.dart` and `../../models/book.dart`. Render up to three covers in a `SizedBox(height: coverWidth * 1.5 + 20, width: 220)` with a `Stack(alignment: Alignment.center, clipBehavior: Clip.none)`. Place each cover with `Transform.translate` and `Transform.rotate` at angles `-0.06, 0, 0.06` and x offsets `-0.55, 0, 0.55` times `coverWidth`. Center the newest book last so it paints on top. Wrap in `Semantics(label: '${books.length} books added to your library', child: ...)`. Use `BookCover(book: book, borderRadius: 8, spine: false)`.

- [ ] **Step 4: Show it in the done state**

In `ImportBody.build`, when `scanStatus == ScanStatus.done && recentBooks.isNotEmpty`, return:

```dart
Column(
  mainAxisSize: MainAxisSize.min,
  children: [
    ImportedBookFan(books: recentBooks, key: const Key('imported-book-fan')),
  ],
)
```

Keep the existing permission denied hint for none/error. In `_importBody` in the shell, pass the newest three books:

```dart
recentBooks: _lib.books.length <= 3
    ? _lib.books
    : _lib.books.sublist(_lib.books.length - 3),
```

- [ ] **Step 5: Run tests**

Run: `flutter test test/onboarding_test.dart`
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git add lib/widgets/onboarding/imported_book_fan.dart lib/widgets/onboarding/import_body.dart lib/screens/onboarding_screen.dart test/onboarding_test.dart
git commit -m "feat(onboarding): show imported covers on success"
```

---

### Task 10: Full verification and on-device pass

**Files:**
- No source changes expected.
- Update: `docs/superpowers/specs/2026-11-25-onboarding-polish-spec.md` only if a decision changed.

- [ ] **Step 1: Run static analysis**

Run: `flutter analyze`
Expected: no issues.

- [ ] **Step 2: Run the full onboarding test set**

Run: `flutter test test/onboarding_test.dart test/onboarding_welcome_test.dart test/onboarding_theme_safety_test.dart test/onboarding_cta_test.dart test/theme_picker_test.dart test/onboarding_artwork_test.dart`
Expected: all pass.

- [ ] **Step 3: Build and walk the flow on the emulator**

```bash
flutter build apk --debug
adb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-debug.apk
adb -s emulator-5554 shell pm clear com.paulchukwuemeka.burrow
adb -s emulator-5554 shell monkey -p com.paulchukwuemeka.burrow -c android.intent.category.LAUNCHER 1
```

Capture and inspect screenshots for: welcome, permission, theme with Light selected, theme with Dark selected, theme with OLED selected, scan ready, scan running, scan done, import done, permission denied. Confirm:
- no white status bar icons on cream in any selected theme;
- no check before a scan completes;
- no duplicated sentence;
- the panel does not exceed about 200 dp;
- content is vertically centered, not clustered at the top.

- [ ] **Step 4: Commit any documentation updates, then merge**

```bash
git add -f docs/superpowers/specs/2026-11-25-onboarding-polish-spec.md docs/superpowers/plans/2026-11-25-onboarding-polish.md
git commit -m "docs: onboarding polish spec and plan" || true
git switch main
git merge --no-ff feat/onboarding-polish
```
