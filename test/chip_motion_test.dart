import 'package:burrow/theme/burrow_theme.dart';
import 'package:burrow/widgets/chip_motion_group.dart';
import 'package:burrow/widgets/pill_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _harness({required bool reduceMotion}) => MaterialApp(
  theme: burrowTheme(
    ColorScheme.fromSeed(seedColor: const Color(0xFF2E6E4E)),
  ),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduceMotion),
    child: Scaffold(
      body: ChipMotionGroup(
        children: [
          for (var i = 0; i < 4; i++)
            PillChip(
              label: 'Chip $i',
              selected: i == 0,
              onTap: () {},
            ),
        ],
      ),
    ),
  ),
);

TweenAnimationBuilder<double> _pulseAt(WidgetTester tester, int index) =>
    tester.widget<TweenAnimationBuilder<double>>(
      find.descendant(
        of: find.byKey(Key('chip-motion-$index')),
        matching: find.byType(TweenAnimationBuilder<double>),
      ),
    );

void main() {
  testWidgets('a tap sends a staggered bounce through nearby chips', (
    tester,
  ) async {
    await tester.pumpWidget(_harness(reduceMotion: false));
    expect(find.byType(TweenAnimationBuilder<double>), findsNothing);

    await tester.tap(find.text('Chip 1'));
    await tester.pump();

    final tapped = _pulseAt(tester, 1);
    final neighbour = _pulseAt(tester, 2);
    final distant = _pulseAt(tester, 3);

    expect(tapped.duration, lessThan(neighbour.duration));
    expect(neighbour.duration, lessThan(distant.duration));
    expect(tapped.curve, isA<Interval>());
  });

  testWidgets('reduced motion makes every chip settle instantly', (
    tester,
  ) async {
    await tester.pumpWidget(_harness(reduceMotion: true));

    await tester.tap(find.text('Chip 1'));
    await tester.pump();

    for (var i = 0; i < 4; i++) {
      expect(_pulseAt(tester, i).duration, Duration.zero);
    }
  });
}
