import 'package:burrow/theme/burrow_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('type tokens mirror the Material 3 role scale', () {
    expect(BurrowType.displayLarge, 57);
    expect(BurrowType.displayMedium, 45);
    expect(BurrowType.displaySmall, 36);
    expect(BurrowType.headlineLarge, 32);
    expect(BurrowType.headlineMedium, 28);
    expect(BurrowType.headlineSmall, 24);
    expect(BurrowType.titleLarge, 22);
    expect(BurrowType.titleMedium, 16);
    expect(BurrowType.titleSmall, 14);
    expect(BurrowType.bodyLarge, 16);
    expect(BurrowType.bodyMedium, 14);
    expect(BurrowType.bodySmall, 12);
    expect(BurrowType.labelLarge, 14);
    expect(BurrowType.labelMedium, 12);
    expect(BurrowType.labelSmall, 11);
  });

  test('brand emphasis weight is defined once', () {
    expect(BurrowType.emphasis, FontWeight.w800);
  });
}
