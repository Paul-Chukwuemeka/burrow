import 'package:burrow/theme/burrow_theme.dart';
import 'package:burrow/theme/motion.dart';
import 'package:burrow/theme/component_tokens.dart';
import 'package:burrow/widgets/book_card.dart';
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
      const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    );
    expect(
      filterChip.padding,
      const EdgeInsets.symmetric(horizontal: 12),
      reason: 'chip needs breathing room at its edges',
    );

    final check = tester.widget<Icon>(
      find.descendant(
        of: find.byType(FilterChip),
        matching: find.byWidgetPredicate(
          (w) => w is Icon && w.icon == Icons.check,
        ),
      ),
    );
    expect(check.size, 14);

    // M3E motion: fast spatial press, bounded fast effects for the state
    // change. Reduced motion collapses both to zero below.
    expect(find.byType(PressableScale), findsOneWidget);
    final animation = filterChip.chipAnimationStyle!;
    expect(animation.selectAnimation!.duration, MotionTokens.effectsFast);
    expect(animation.selectAnimation!.curve, MotionTokens.effectsCurve);
    expect(animation.avatarDrawerAnimation!.duration, MotionTokens.effectsFast);
    expect(
      filterChip.avatarBoxConstraints,
      const BoxConstraints.tightFor(width: 18, height: 18),
    );

    // The visible gap from the check to the label stays tight; the chip's
    // default avatar box would centre the 14dp check in a ~32dp slot.
    final checkRect = tester.getRect(
      find.descendant(
        of: find.byType(FilterChip),
        matching: find.byWidgetPredicate(
          (w) => w is Icon && w.icon == Icons.check,
        ),
      ),
    );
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

  testWidgets('reduced motion makes chip press and selection instant', (
    tester,
  ) async {
    await tester.pumpWidget(chip(selected: true, reduceMotion: true));

    final scale = tester.widget<AnimatedScale>(find.byType(AnimatedScale));
    expect(scale.duration, Duration.zero);
    final filterChip = tester.widget<FilterChip>(find.byType(FilterChip));
    expect(
      filterChip.chipAnimationStyle!.selectAnimation!.duration,
      Duration.zero,
    );
  });
}
