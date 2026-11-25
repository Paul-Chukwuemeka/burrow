import 'package:burrow/widgets/onboarding/squishy_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('cta keeps its stadium shape while pressed', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) =>
              Scaffold(body: buildCta(context, 'Tuck in', () {})),
        ),
      ),
    );
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    final shape = button.style!.shape!;
    expect(shape.resolve({}), isA<StadiumBorder>());
    expect(shape.resolve({WidgetState.pressed}), isA<StadiumBorder>());
  });

  testWidgets('disabled cta stays legible', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: buildCta(
              context,
              'Scanning…',
              null,
              variant: CtaVariant.disabled,
            ),
          ),
        ),
      ),
    );
    final style = tester.widget<FilledButton>(find.byType(FilledButton)).style!;
    expect(
      style.foregroundColor!.resolve({WidgetState.disabled}),
      Colors.white.withValues(alpha: 0.85),
    );
    expect(
      style.backgroundColor!.resolve({WidgetState.disabled}),
      Colors.white.withValues(alpha: 0.14),
    );
  });
}
