import 'package:burrow/theme/burrow_theme.dart';
import 'package:burrow/widgets/chip_motion_group.dart';
import 'package:burrow/widgets/pill_chip.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _harness({required bool reduceMotion}) => MaterialApp(
  theme: burrowTheme(
    ColorScheme.fromSeed(seedColor: const Color(0xFF2E6E4E)),
  ),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduceMotion),
    child: Scaffold(
      body: Center(
        child: ChipMotionGroup(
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
  ),
);

double _scaleAt(WidgetTester tester, int index) {
  final transform = tester.widget<Transform>(
    find
        .descendant(
          of: find.byKey(Key('chip-motion-$index')),
          matching: find.byType(Transform),
        )
        .first,
  );
  return transform.transform.storage[0];
}

Future<TestGesture> _down(WidgetTester tester, int index) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.text('Chip $index')),
  );
  await _pumpFor(tester, 64);
  return gesture;
}

Future<void> _pumpFor(WidgetTester tester, int milliseconds) async {
  for (var elapsed = 0; elapsed < milliseconds; elapsed += 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  testWidgets('a press contracts the chip and springs back with overshoot', (
    tester,
  ) async {
    await tester.pumpWidget(_harness(reduceMotion: false));
    expect(_scaleAt(tester, 1), closeTo(1, 0.001));

    final gesture = await _down(tester, 1);
    await _pumpFor(tester, 300);

    expect(_scaleAt(tester, 1), lessThan(0.96));
    expect(_scaleAt(tester, 2), lessThan(1));
    expect(_scaleAt(tester, 2), greaterThan(0.96));

    await gesture.up();
    var peak = 0.0;
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final scale = _scaleAt(tester, 1);
      if (scale > peak) peak = scale;
    }

    expect(peak, greaterThan(1.001), reason: 'release should overshoot');
    expect(_scaleAt(tester, 1), closeTo(1, 0.01));
    expect(_scaleAt(tester, 2), closeTo(1, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('scrolling cancels the press without animating', (tester) async {
    await tester.pumpWidget(_harness(reduceMotion: false));

    final gesture = await _down(tester, 1);
    await gesture.moveBy(const Offset(-80, 0));
    await _pumpFor(tester, 500);

    expect(_scaleAt(tester, 1), closeTo(1, 0.01));
    expect(_scaleAt(tester, 2), closeTo(1, 0.01));
    await gesture.up();
  });

  testWidgets('secondary mouse buttons do not trigger the press', (
    tester,
  ) async {
    await tester.pumpWidget(_harness(reduceMotion: false));

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Chip 1')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await _pumpFor(tester, 100);

    expect(_scaleAt(tester, 1), closeTo(1, 0.01));
    await gesture.up();
  });

  testWidgets('reduced motion sets the press scale instantly', (tester) async {
    await tester.pumpWidget(_harness(reduceMotion: true));

    final gesture = await _down(tester, 1);
    expect(_scaleAt(tester, 1), closeTo(0.94, 0.001));

    await gesture.up();
    await tester.pump();
    expect(_scaleAt(tester, 1), closeTo(1, 0.001));
  });
}
