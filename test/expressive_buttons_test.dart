import 'package:burrow/theme/burrow_theme.dart';
import 'package:burrow/theme/expressive_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ExpressiveButtons', () {
    test('round at rest and square when pressed', () {
      expect(
        ExpressiveButtons.shape.resolve(<WidgetState>{}),
        isA<StadiumBorder>(),
      );

      final pressed = ExpressiveButtons.shape.resolve(<WidgetState>{
        WidgetState.pressed,
      });
      expect(pressed, isA<RoundedRectangleBorder>());
      expect(
        (pressed as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(ExpressiveButtons.pressedRadius),
      );
    });

    test('small buttons use the 40dp scale', () {
      final style = ExpressiveButtons.common();

      expect(
        style.minimumSize!.resolve(<WidgetState>{}),
        const Size(64, ExpressiveButtons.smallHeight),
      );
      expect(
        style.padding!.resolve(<WidgetState>{}),
        const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      );
      expect(style.iconSize!.resolve(<WidgetState>{}), 20);
      expect(
        style.shape!.resolve(<WidgetState>{}),
        isA<StadiumBorder>(),
      );
    });

    test('reduced motion collapses the press animation to zero', () {
      final style = ExpressiveButtons.common(reduceMotion: true);

      expect(style.animationDuration, Duration.zero);
      expect(ExpressiveButtons.morphDuration, isNot(Duration.zero));
    });

    test('medium buttons use the 56dp scale', () {
      final style = ExpressiveButtons.common(
        minHeight: ExpressiveButtons.mediumHeight,
      );

      expect(
        style.minimumSize!.resolve(<WidgetState>{}),
        const Size(64, ExpressiveButtons.mediumHeight),
      );
    });
  });

  group('burrow theme buttons', () {
    final theme = burrowTheme(
      ColorScheme.fromSeed(seedColor: const Color(0xFF2E6E4E)),
    );

    test('every common button style follows the expressive shape', () {
      for (final style in <ButtonStyle>[
        theme.filledButtonTheme.style!,
        theme.outlinedButtonTheme.style!,
        theme.textButtonTheme.style!,
        theme.elevatedButtonTheme.style!,
      ]) {
        expect(style.shape!.resolve(<WidgetState>{}), isA<StadiumBorder>());
        expect(
          style.shape!.resolve(<WidgetState>{WidgetState.pressed}),
          isA<RoundedRectangleBorder>(),
        );
        expect(style.iconSize!.resolve(<WidgetState>{}), 20);
      }
    });

    test('reduced motion removes every button animation duration', () {
      final reduced = burrowTheme(
        ColorScheme.fromSeed(seedColor: const Color(0xFF2E6E4E)),
        reduceMotion: true,
      );

      for (final style in <ButtonStyle?>[
        reduced.filledButtonTheme.style,
        reduced.outlinedButtonTheme.style,
        reduced.textButtonTheme.style,
        reduced.elevatedButtonTheme.style,
        reduced.iconButtonTheme.style,
      ]) {
        expect(style!.animationDuration, Duration.zero);
      }
    });

    test('icon buttons follow the expressive shape', () {
      final style = theme.iconButtonTheme.style!;

      expect(style.shape!.resolve(<WidgetState>{}), isA<StadiumBorder>());
      expect(
        style.shape!.resolve(<WidgetState>{WidgetState.pressed}),
        isA<RoundedRectangleBorder>(),
      );
    });

    testWidgets('a filled button morphs square while pressed', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () {},
                child: const Text('Save'),
              ),
            ),
          ),
        ),
      );

      Material buttonMaterial() => tester.widget<Material>(
        find
            .descendant(
              of: find.byType(FilledButton),
              matching: find.byType(Material),
            )
            .first,
      );

      expect(buttonMaterial().shape, isA<StadiumBorder>());

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(FilledButton)),
      );
      await tester.pump();
      expect(buttonMaterial().shape, isA<RoundedRectangleBorder>());

      await gesture.up();
      await tester.pumpAndSettle();
      expect(buttonMaterial().shape, isA<StadiumBorder>());
    });
  });
}
