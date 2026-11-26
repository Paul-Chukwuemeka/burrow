import 'package:burrow/theme/burrow_theme.dart';
import 'package:burrow/theme/motion.dart';
import 'package:burrow/theme/component_tokens.dart';
import 'package:burrow/widgets/pill_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget chip({required bool selected, bool reduceMotion = false}) =>
      MaterialApp(
        theme: burrowTheme(
          ColorScheme.fromSeed(
            seedColor: const Color(0xFF2E6E4E),
            brightness: Brightness.dark,
          ),
        ),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: Scaffold(
            body: Center(
              child: PillChip(
                label: selected ? 'All formats' : 'EPUB',
                selected: selected,
                onTap: () {},
              ),
            ),
          ),
        ),
      );

  testWidgets('chips keep a 48dp target with a compact rounded face', (
    tester,
  ) async {
    await tester.pumpWidget(chip(selected: true));

    final filterChip = tester.widget<FilterChip>(find.byType(FilterChip));
    expect(filterChip.showCheckmark, isFalse);
    expect(filterChip.side, BorderSide.none);
    expect(
      filterChip.backgroundColor,
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF2E6E4E),
        brightness: Brightness.dark,
      ).surfaceContainerHighest,
    );
    expect(
      filterChip.labelPadding,
      const EdgeInsets.only(left: 4, right: 22, top: 2, bottom: 2),
    );
    expect(filterChip.avatar, isNotNull);
    expect(
      filterChip.avatarBoxConstraints,
      const BoxConstraints.tightFor(width: 18, height: 18),
    );
    expect(
      filterChip.padding,
      const EdgeInsets.symmetric(horizontal: 12),
      reason: 'chip needs breathing room at its edges',
    );

    final check = tester.widget<Icon>(find.byIcon(Icons.check));
    expect(check.size, 14);

    // M3E motion: fast spatial press, bounded fast effects for the state
    // change. Reduced motion collapses both to zero below.
    final animation = filterChip.chipAnimationStyle!;
    expect(animation.selectAnimation!.duration, MotionTokens.effectsFast);
    expect(animation.selectAnimation!.curve, MotionTokens.effectsCurve);
    expect(animation.avatarDrawerAnimation!.duration, MotionTokens.effectsFast);

    // The check is painted over the reserved inset, leaving a tight gap.
    final checkRect = tester.getRect(find.byIcon(Icons.check));
    final labelRect = tester.getRect(find.text('All formats'));
    expect(labelRect.left - checkRect.right, lessThanOrEqualTo(8));

    final hit = tester.getSize(find.byType(FilterChip));
    expect(hit.height, greaterThanOrEqualTo(48));
    expect(hit.width, greaterThanOrEqualTo(48));

    final material = tester.widget<Material>(
      find.descendant(
        of: find.byType(FilterChip),
        matching: find.byType(Material),
      ),
    );
    expect(
      material.shape,
      isA<StadiumBorder>(),
      reason: 'chips use the full pill component shape',
    );
    expect(BurrowComponents.chipShape, isA<StadiumBorder>());
    expect(
      tester
          .getSize(
            find.descendant(
              of: find.byType(FilterChip),
              matching: find.byType(Material),
            ),
          )
          .height,
      lessThan(42),
    );
  });

  testWidgets('an unselected chip uses the same compact geometry', (
    tester,
  ) async {
    await tester.pumpWidget(chip(selected: false));

    final hit = tester.getSize(find.byType(FilterChip));
    expect(hit.height, greaterThanOrEqualTo(48));
    expect(
      tester
          .getSize(
            find.descendant(
              of: find.byType(FilterChip),
              matching: find.byType(Material),
            ),
          )
          .height,
      lessThan(42),
    );
  });

  testWidgets('reduced motion makes the selection effect instant', (
    tester,
  ) async {
    await tester.pumpWidget(chip(selected: true, reduceMotion: true));

    final filterChip = tester.widget<FilterChip>(find.byType(FilterChip));
    expect(
      filterChip.chipAnimationStyle!.selectAnimation!.duration,
      Duration.zero,
    );
  });

  testWidgets('selecting a chip does not change its width', (tester) async {
    for (final label in ['All', 'All formats']) {
      await tester.pumpWidget(
        MaterialApp(
          theme: burrowTheme(
            ColorScheme.fromSeed(
              seedColor: const Color(0xFF2E6E4E),
              brightness: Brightness.dark,
            ),
          ),
          home: Scaffold(
            body: Center(
              child: PillChip(label: label, onTap: () {}),
            ),
          ),
        ),
      );
      final plain = tester.getSize(find.byType(FilterChip)).width;

      await tester.pumpWidget(
        MaterialApp(
          theme: burrowTheme(
            ColorScheme.fromSeed(
              seedColor: const Color(0xFF2E6E4E),
              brightness: Brightness.dark,
            ),
          ),
          home: Scaffold(
            body: Center(
              child: PillChip(label: label, selected: true, onTap: () {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final selected = tester.getSize(find.byType(FilterChip)).width;

      expect(
        selected,
        closeTo(plain, 0.01),
        reason: '$label must not reflow when selected',
      );
    }
  });

  testWidgets('the check only shows when selected and text stays centred', (
    tester,
  ) async {
    Future<void> pump({required bool selected}) => tester.pumpWidget(
      MaterialApp(
        theme: burrowTheme(
          ColorScheme.fromSeed(
            seedColor: const Color(0xFF2E6E4E),
            brightness: Brightness.dark,
          ),
        ),
        home: Scaffold(
          body: Center(
            child: PillChip(
              label: 'All formats',
              selected: selected,
              onTap: () {},
            ),
          ),
        ),
      ),
    );

    await pump(selected: false);
    expect(find.byIcon(Icons.check), findsNothing);
    final plainChip = tester.getRect(find.byType(FilterChip));
    final plainLabel = tester.getRect(find.text('All formats'));
    expect(
      (plainLabel.left - plainChip.left) - (plainChip.right - plainLabel.right),
      closeTo(0, 1),
      reason: 'unselected text should be centred',
    );

    await pump(selected: true);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsOneWidget);
    final selectedChip = tester.getRect(find.byType(FilterChip));
    final selectedLabel = tester.getRect(find.text('All formats'));
    expect(
      (selectedLabel.left - selectedChip.left) -
          (selectedChip.right - selectedLabel.right),
      closeTo(0, 1),
      reason: 'selected text should stay centred',
    );
  });
}
