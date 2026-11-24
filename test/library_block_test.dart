import 'package:burrow/screens/library_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('library access can be blocked for onboarding testing', (
    tester,
  ) async {
    final original = blockLibraryForOnboardingTest;
    addTearDown(() => blockLibraryForOnboardingTest = original);
    blockLibraryForOnboardingTest = true;

    final library = LibraryService()..debugAddAll(const []);
    addTearDown(library.dispose);

    var returned = false;
    await tester.pumpWidget(
      MaterialApp(
        home: LibraryScreen(
          library: library,
          onReturnToOnboarding: (_) => returned = true,
        ),
      ),
    );

    expect(
      find.text('Library blocked while testing onboarding'),
      findsOneWidget,
    );
    expect(find.byTooltip('Add book'), findsNothing);

    await tester.tap(find.text('Back to onboarding'));
    await tester.pumpAndSettle();
    expect(returned, isTrue);
  });
}
