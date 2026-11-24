import 'package:burrow/services/system_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('screens fill the display without safe area insets', (
    tester,
  ) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(padding: EdgeInsets.all(24)),
        child: Builder(
          builder: (context) =>
              fullBleedBuilder(context, const SafeArea(child: SizedBox.expand())),
        ),
      ),
    );

    expect(
      tester.getRect(find.byType(SizedBox)),
      const Rect.fromLTWH(0, 0, 800, 600),
    );
  });
}
