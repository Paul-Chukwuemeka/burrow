import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:burrow/theme/ui_text_scale.dart';

void main() {
  group('composeTextScaler', () {
    test('keeps the system scaler untouched at 100% app scale', () {
      const system = TextScaler.linear(2.0);

      final composed = composeTextScaler(system, 1.0);

      expect(identical(composed, system), isTrue);
      expect(composed.scale(16), 32);
    });

    test('multiplies the app preference with the system scaler', () {
      const system = TextScaler.linear(2.0);

      final composed = composeTextScaler(system, 1.2);

      expect(composed.scale(10), closeTo(24, 0.001));
    });

    test('applies a non-linear system scaler after the app preference', () {
      final system = TextScaler.linear(3.0).clamp(maxScaleFactor: 2.0);

      final composed = composeTextScaler(system, 1.2);

      // 10 * 1.2 = 12 before the system clamp, 12 * 3 = 36 clamped to 24.
      expect(composed.scale(10), closeTo(24, 0.001));
    });

    testWidgets('MediaQuery hands both preferences to rendered text', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
            child: Builder(
              builder: (context) => Text(
                'Scaled',
                textScaler: composeTextScaler(
                  MediaQuery.textScalerOf(context),
                  1.2,
                ),
                style: const TextStyle(fontSize: 10),
              ),
            ),
          ),
        ),
      );

      final text = tester.widget<Text>(find.text('Scaled'));
      expect(text.textScaler!.scale(10), closeTo(24, 0.001));
    });

  });
}
