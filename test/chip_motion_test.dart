import 'package:burrow/theme/burrow_theme.dart';
import 'package:burrow/widgets/chip_motion_group.dart';
import 'package:burrow/widgets/pill_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _harness({required bool reduceMotion}) => MaterialApp(
  theme: burrowTheme(ColorScheme.fromSeed(seedColor: const Color(0xFF2E6E4E))),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduceMotion),
    child: Scaffold(
      body: ChipMotionGroup(
        children: [
          for (var i = 0; i < 4; i++)
            PillChip(label: 'Chip $i', selected: i == 0, onTap: () {}),
        ],
      ),
    ),
  ),
);

ChipPulse _pulseAt(WidgetTester tester, int index) => tester.widget<ChipPulse>(
  find.descendant(
    of: find.byKey(Key('chip-motion-$index')),
    matching: find.byType(ChipPulse),
  ),
);

Future<void> _tapWithFrame(WidgetTester tester, String label) async {
  // A real device renders a frame between down and up. The rebuild from the
  // down event must not dispose the pressed chip.
  final gesture = await tester.startGesture(tester.getCenter(find.text(label)));
  await tester.pump();
  await gesture.up();
  await tester.pump();
}

void main() {
  testWidgets('a tap sends a staggered bounce through nearby chips', (
    tester,
  ) async {
    await tester.pumpWidget(_harness(reduceMotion: false));

    expect(_pulseAt(tester, 0).tick, 0);
    await _tapWithFrame(tester, 'Chip 1');

    expect(tester.takeException(), isNull);
    expect(_pulseAt(tester, 1).delay, Duration.zero);
    expect(_pulseAt(tester, 2).delay, const Duration(milliseconds: 35));
    expect(_pulseAt(tester, 3).delay, const Duration(milliseconds: 70));
    expect(_pulseAt(tester, 0).delay, const Duration(milliseconds: 35));

    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion makes every chip settle instantly', (
    tester,
  ) async {
    await tester.pumpWidget(_harness(reduceMotion: true));
    await _tapWithFrame(tester, 'Chip 1');

    for (var i = 0; i < 4; i++) {
      final builder = tester.widget<AnimatedBuilder>(
        find
            .descendant(
              of: find.byKey(Key('chip-motion-$i')),
              matching: find.byType(AnimatedBuilder),
            )
            .first,
      );
      expect(
        (builder.animation as AnimationController).duration,
        Duration.zero,
      );
    }
  });
}
