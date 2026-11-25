import 'package:burrow/screens/onboarding_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/theme/burrow_theme.dart';
import 'package:burrow/theme/burrow_tokens.dart';
import 'package:burrow/widgets/onboarding/scan_status_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('onboarding keeps brand colors under a dark app theme', (
    tester,
  ) async {
    final library = LibraryService()..debugAddAll(const []);
    await tester.pumpWidget(
      MaterialApp(
        theme: burrowTheme(
          ColorScheme.fromSeed(
            seedColor: const Color(0xFF2E6E4E),
            brightness: Brightness.dark,
          ),
        ),
        home: OnboardingScreen(
          library: library,
          onDone: (_, {openBook}) {},
          requestPermission: () async => true,
          scanDevice: () async => const <String>[],
          scanFolder: () async => const <String>[],
          pickFile: () async => const <String>[],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tuck in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find my books'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan documents'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    final arc = tester.widget<CircularProgressIndicator>(
      find.byKey(const Key('onboarding-progress-arc')),
    );
    expect(arc.color, Burrow.brandGreen);
    expect(arc.backgroundColor, Burrow.brandGreen.withValues(alpha: 0.2));

    final card = tester.widget<AnimatedContainer>(
      find.byKey(const Key('theme-card-dark')),
    );
    expect(
      (card.decoration! as BoxDecoration).color,
      const Color(0xFFEDF1EA),
    );

    final overlay = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
    );
    expect(overlay.value.statusBarIconBrightness, Brightness.dark);
    expect(overlay.value.statusBarBrightness, Brightness.light);
    expect(overlay.value.systemNavigationBarIconBrightness, Brightness.dark);
  });

  testWidgets('scan status bar stays light under a dark app theme', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: burrowTheme(
          ColorScheme.fromSeed(
            seedColor: const Color(0xFF2E6E4E),
            brightness: Brightness.dark,
          ),
        ),
        home: const Scaffold(
          body: ScanStatusBar(completed: 2, total: 3),
        ),
      ),
    );

    final bar = tester.widget<Container>(
      find.byKey(const Key('scan-status-bar')),
    );
    expect(
      (bar.decoration! as BoxDecoration).color,
      Burrow.onboardingCard,
    );
    final label = tester.widget<Text>(
      find.text('Importing books… 2 / 3'),
    );
    expect(label.style!.color, Burrow.onboardingInk);
  });
}
