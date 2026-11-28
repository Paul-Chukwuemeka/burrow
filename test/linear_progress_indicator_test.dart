import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:burrow/widgets/linear_progress_indicator.dart';

Semantics _semantics(WidgetTester tester) => tester.widget<Semantics>(
  find.descendant(
    of: find.byType(BurrowLinearProgressIndicator),
    matching: find.byType(Semantics),
  ),
);

void main() {
  testWidgets('determinate indicator exposes a progress bar with a value', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: BurrowLinearProgressIndicator(value: 0.42)),
    );

    final semantics = _semantics(tester);
    expect(semantics.properties.role, SemanticsRole.progressBar);
    expect(semantics.properties.value, '42');
    expect(semantics.properties.minValue, '0');
    expect(semantics.properties.maxValue, '100');
  });

  testWidgets('indeterminate indicator exposes a loading spinner', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: BurrowLinearProgressIndicator()),
    );

    final semantics = _semantics(tester);
    expect(semantics.properties.role, SemanticsRole.loadingSpinner);
    expect(semantics.properties.value, isNull);
    expect(semantics.properties.minValue, isNull);
  });

  testWidgets('callers can override the accessible name and value', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: BurrowLinearProgressIndicator(
          value: 0.42,
          semanticsLabel: 'Dictionary download',
          semanticsValue: 'Almost done',
        ),
      ),
    );

    final semantics = _semantics(tester);
    expect(semantics.properties.label, 'Dictionary download. Almost done');
    expect(semantics.properties.value, '42');
  });
}
