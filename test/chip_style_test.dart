import 'package:burrow/theme/burrow_theme.dart';
import 'package:burrow/theme/component_tokens.dart';
import 'package:burrow/theme/motion.dart';
import 'package:burrow/widgets/pill_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

ThemeData _theme() => burrowTheme(
  ColorScheme.fromSeed(
    seedColor: const Color(0xFF2E6E4E),
    brightness: Brightness.dark,
  ),
);

Widget _chip({required bool selected, bool reduceMotion = false}) =>
    MaterialApp(
      theme: _theme(),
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

void main() {
  testWidgets('chip keeps a 48dp target and a pill face', (tester) async {
    await tester.pumpWidget(_chip(selected: true));

    final hit = tester.getRect(
      find.ancestor(
        of: find.text('All formats'),
        matching: find.byType(InkWell),
      ),
    );
    expect(hit.height, greaterThanOrEqualTo(48));
    expect(hit.width, greaterThanOrEqualTo(48));

    final material = tester.widget<Material>(
      find
          .ancestor(
            of: find.text('All formats'),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(material.shape, isA<StadiumBorder>());
    expect(BurrowComponents.chipShape, isA<StadiumBorder>());
  });

  testWidgets('selected chip shows a small check and tonal fill', (
    tester,
  ) async {
    await tester.pumpWidget(_chip(selected: true));

    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(tester.widget<Icon>(find.byIcon(Icons.check)).size, 14);

    final container = tester.widget<AnimatedContainer>(
      find.byType(AnimatedContainer),
    );
    final decoration = container.decoration as BoxDecoration;
    expect(decoration.color, _theme().colorScheme.secondaryContainer);
    expect(container.duration, MotionTokens.effectsFast);
    expect(container.curve, MotionTokens.effectsCurve);
  });

  testWidgets('unselected chip has no check and uses the surface tone', (
    tester,
  ) async {
    await tester.pumpWidget(_chip(selected: false));

    expect(find.byIcon(Icons.check), findsNothing);
    final container = tester.widget<AnimatedContainer>(
      find.byType(AnimatedContainer),
    );
    expect(
      (container.decoration as BoxDecoration).color,
      _theme().colorScheme.surfaceContainerHighest,
    );
  });

  testWidgets('chip exposes button role, name and selected state', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_chip(selected: true));

    final node = tester.getSemantics(find.bySemanticsLabel('All formats'));
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.flagsCollection.isSelected.toBoolOrNull(), isTrue);
    handle.dispose();
  });

  testWidgets('selection keeps chip width while changing its internal layout', (
    tester,
  ) async {
    Future<void> pump({required bool selected}) => tester.pumpWidget(
      MaterialApp(
        theme: _theme(),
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
    final plainChip = tester.getRect(
      find.ancestor(
        of: find.text('All formats'),
        matching: find.byType(InkWell),
      ),
    );
    final plainLabel = tester.getRect(find.text('All formats'));

    await pump(selected: true);
    final selectedChip = tester.getRect(
      find.ancestor(
        of: find.text('All formats'),
        matching: find.byType(InkWell),
      ),
    );
    final selectedLabel = tester.getRect(find.text('All formats'));

    expect(selectedChip.width, closeTo(plainChip.width, 0.01));
    // No leading placeholder remains in the unselected state: the label is
    // centred in the chip. Selection then distributes the check and label.
    expect(plainLabel.center.dx, closeTo(plainChip.center.dx, 0.01));
    expect(selectedLabel.center.dx, greaterThan(selectedChip.center.dx));
    expect(find.byIcon(Icons.check), findsOneWidget);
  });

  testWidgets('reduced motion makes the selection colour instant', (
    tester,
  ) async {
    await tester.pumpWidget(_chip(selected: true, reduceMotion: true));

    expect(
      tester.widget<AnimatedContainer>(find.byType(AnimatedContainer)).duration,
      Duration.zero,
    );
  });
}
