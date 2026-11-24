import 'package:burrow/services/system_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  testWidgets('the root builder paints the system bars transparent', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.light),
        builder: fullBleedBuilder,
        home: const SizedBox.expand(),
      ),
    );

    final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byWidgetPredicate(
        (w) =>
            w is AnnotatedRegion<SystemUiOverlayStyle> &&
            w.value.statusBarColor == Colors.transparent,
      ),
    );

    expect(region.value.statusBarColor, Colors.transparent);
    expect(region.value.systemNavigationBarColor, Colors.transparent);
    expect(region.value.statusBarIconBrightness, Brightness.dark);
  });
}
