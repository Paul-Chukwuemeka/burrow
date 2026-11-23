import 'package:burrow/screens/onboarding_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpWelcome(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: OnboardingScreen(
        library: LibraryService()..debugAddAll(const []),
        onDone: (_, {openBook}) {},
        requestPermission: () async => true,
        scanDevice: () async => const <String>[],
        scanFolder: () async => const <String>[],
        pickFile: () async => const <String>[],
      ),
    ),
  );
  await tester.pump(Duration.zero);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Onboarding welcome page', () {
    testWidgets('drops the den illustration', (tester) async {
      await _pumpWelcome(tester);

      // The bedtime lamp was part of the den graphic on the old welcome page.
      expect(find.byIcon(Icons.bedtime_rounded), findsNothing);
    });

    testWidgets('starts the wordmark centered and animates it to the upper third', (
      tester,
    ) async {
      await _pumpWelcome(tester);

      final page = tester.getRect(find.byType(PageView));
      final startY = tester.getCenter(find.text('burrow')).dy;
      expect(startY, closeTo(page.center.dy, 40));

      await tester.pumpAndSettle();

      final endY = tester.getCenter(find.text('burrow')).dy;
      expect(endY, lessThan(startY - page.height / 10));
      expect(endY, lessThan(page.center.dy - 40));
      expect(endY, lessThan(page.top + page.height / 3 + 80));
    });

    testWidgets('keeps the subtext below the wordmark', (tester) async {
      await _pumpWelcome(tester);

      final wordmarkY = tester.getCenter(find.text('burrow')).dy;
      final subtextY = tester
          .getCenter(find.text('a cozy den for all your books.'))
          .dy;
      expect(subtextY, greaterThan(wordmarkY));
    });

    testWidgets('uses the splash green background and white Fraunces wordmark', (
      tester,
    ) async {
      await _pumpWelcome(tester);

      expect(
        find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == const Color(0xFF2E6E4E),
        ),
        findsOneWidget,
      );

      final text = tester.widget<Text>(find.text('burrow'));
      expect(text.style?.fontFamily, 'Fraunces');
      expect(text.style?.color, Colors.white);
    });
  });
}
