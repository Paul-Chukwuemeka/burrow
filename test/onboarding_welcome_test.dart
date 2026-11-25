import 'package:burrow/screens/onboarding_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpWelcome(
  WidgetTester tester, {
  Future<bool> Function()? permission,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: OnboardingScreen(
        library: LibraryService()..debugAddAll(const []),
        onDone: (_, {openBook}) {},
        requestPermission: permission ?? () async => true,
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

    testWidgets('starts the wordmark centered and animates it upward', (
      tester,
    ) async {
      await _pumpWelcome(tester);

      final page = tester.getRect(find.byKey(const Key('onboarding-step-body')));
      final startY = tester.getCenter(find.text('burrow')).dy;
      expect(startY, closeTo(page.center.dy, 40));

      await tester.pumpAndSettle();

      final endY = tester.getCenter(find.text('burrow')).dy;
      expect(endY, lessThan(startY - page.height / 10));
      expect(endY, lessThan(page.center.dy - 40));
    });

    testWidgets('keeps the subtext below the wordmark', (tester) async {
      await _pumpWelcome(tester);

      final wordmarkY = tester.getCenter(find.text('burrow')).dy;
      final subtextY = tester
          .getCenter(find.text('a cozy den for all your books.'))
          .dy;
      expect(subtextY, greaterThan(wordmarkY));
    });

    testWidgets('uses an off-white background and dark Fraunces wordmark', (
      tester,
    ) async {
      await _pumpWelcome(tester);

      expect(
        find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == const Color(0xFFF4F6F1),
        ),
        findsOneWidget,
      );

      final text = tester.widget<Text>(find.text('burrow'));
      expect(text.style?.fontFamily, 'Fraunces');
      expect(text.style?.color, Colors.black);
    });

    testWidgets('hides Skip on the welcome page', (tester) async {
      await _pumpWelcome(tester);

      expect(find.text('Skip'), findsNothing);
    });

    testWidgets('shows the book-stack artwork below the subtext', (
      tester,
    ) async {
      await _pumpWelcome(tester);
      await tester.pumpAndSettle();

      final art = find.byKey(const Key('welcome-illustration'));
      expect(art, findsOneWidget);
      expect(
        tester.widget<Image>(find.descendant(of: art, matching: find.byType(Image))).image,
        isA<AssetImage>().having(
          (image) => image.assetName,
          'asset name',
          'assets/onboarding_books.png',
        ),
      );
      expect(
        tester.getCenter(art).dy,
        greaterThan(
          tester.getCenter(find.text('a cozy den for all your books.')).dy,
        ),
      );
    });

    testWidgets('has no step indicator dots', (tester) async {
      await _pumpWelcome(tester);

      expect(find.byType(AnimatedContainer), findsNothing);
    });

    testWidgets('puts the primary button in a green bottom third', (
      tester,
    ) async {
      await _pumpWelcome(tester);
      await tester.pumpAndSettle();

      final screen = tester.getRect(find.byType(Scaffold));
      final section = tester.getRect(
        find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == const Color(0xFF2E6E4E),
        ),
      );
      expect(section.height, closeTo(screen.height / 3, 8));
      expect(section.bottom, closeTo(screen.bottom, 8));

      final button = tester.getRect(find.byType(FilledButton));
      expect(button.center.dy, greaterThan(section.top));
      expect(button.center.dy, lessThan(section.bottom));
    });

    testWidgets('extends the green section over the bottom safe area', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData.fromView(tester.view).copyWith(
              padding: const EdgeInsets.only(top: 24, bottom: 34),
            ),
            child: OnboardingScreen(
              library: LibraryService()..debugAddAll(const []),
              onDone: (_, {openBook}) {},
              requestPermission: () async => true,
              scanDevice: () async => const <String>[],
              scanFolder: () async => const <String>[],
              pickFile: () async => const <String>[],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final screen = tester.getRect(find.byType(Scaffold));
      final section = tester.getRect(
        find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == const Color(0xFF2E6E4E),
        ),
      );
      expect(section.bottom, closeTo(screen.bottom, 1));

      final button = tester.getRect(find.byType(FilledButton));
      expect(button.bottom, lessThan(screen.bottom - 34));
    });

    testWidgets('rounds only the top edges of the green section', (
      tester,
    ) async {
      await _pumpWelcome(tester);

      final section = find.byWidgetPredicate(
        (w) => w is ColoredBox && w.color == const Color(0xFF2E6E4E),
      );
      final clip = tester.widget<ClipRRect>(
        find.ancestor(of: section, matching: find.byType(ClipRRect)),
      );
      final corners = clip.borderRadius.resolve(TextDirection.ltr);
      expect(corners.topLeft.x, greaterThan(0));
      expect(corners.topRight.x, greaterThan(0));
      expect(corners.bottomLeft.x, 0);
      expect(corners.bottomRight.x, 0);
    });

    testWidgets('sizes the primary action to three quarters of the width', (
      tester,
    ) async {
      await _pumpWelcome(tester);
      await tester.pumpAndSettle();

      final section = tester.getRect(
        find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == const Color(0xFF2E6E4E),
        ),
      );
      final button = tester.getRect(find.byType(FilledButton));

      expect(button.width, closeTo(section.width * 0.75, 1));
      expect(button.center.dx, closeTo(section.center.dx, 1));
    });

    testWidgets('keeps the primary button readable on the green section', (
      tester,
    ) async {
      await _pumpWelcome(tester);

      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(button.style?.backgroundColor?.resolve({}), Colors.white);
      expect(
        button.style?.foregroundColor?.resolve({}),
        const Color(0xFF2E6E4E),
      );
    });

    testWidgets('settles the wordmark near the upper fifth at a larger size', (
      tester,
    ) async {
      await _pumpWelcome(tester);
      await tester.pumpAndSettle();

      final page = tester.getRect(find.byKey(const Key('onboarding-step-body')));
      final y = tester.getCenter(find.text('burrow')).dy;
      expect(y, closeTo(page.top + page.height / 5, 20));

      final text = tester.widget<Text>(find.text('burrow'));
      expect(text.style?.fontSize, greaterThan(48));
    });

    testWidgets('reduced motion shows the wordmark already settled', (
      tester,
    ) async {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData.fromView(
            tester.view,
          ).copyWith(disableAnimations: true),
          child: MaterialApp(
            home: OnboardingScreen(
              library: LibraryService()..debugAddAll(const []),
              onDone: (_, {openBook}) {},
              requestPermission: () async => true,
              scanDevice: () async => const <String>[],
              scanFolder: () async => const <String>[],
              pickFile: () async => const <String>[],
            ),
          ),
        ),
      );
      await tester.pump(Duration.zero);

      final page = tester.getRect(find.byKey(const Key('onboarding-step-body')));
      final settledY = tester.getCenter(find.text('burrow')).dy;
      expect(settledY, lessThan(page.center.dy - 40));

      await tester.pump(const Duration(milliseconds: 1200));
      expect(
        tester.getCenter(find.text('burrow')).dy,
        closeTo(settledY, 1),
      );
    });

    testWidgets('off-white background carries to later onboarding pages', (
      tester,
    ) async {
      await _pumpWelcome(tester);

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();

      expect(find.text('let burrow find your books'), findsOneWidget);
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, const Color(0xFFF4F6F1));
    });

    testWidgets('permission denied hint opens system settings', (tester) async {
      var opened = false;
      await tester.pumpWidget(
        MaterialApp(
          home: OnboardingScreen(
            library: LibraryService()..debugAddAll(const []),
            onDone: (_, {openBook}) {},
            requestPermission: () async => false,
            openSettings: () async {
              opened = true;
              return true;
            },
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
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Open settings'));
      await tester.tap(find.text('Open settings'));
      await tester.pump();

      expect(opened, isTrue);
    });

    testWidgets('permission denied hint stays readable on white', (tester) async {
      await _pumpWelcome(tester, permission: () async => false);

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      final title = tester.widget<Text>(find.text('storage access denied'));
      expect(title.style?.color, Colors.black);

      final hint = tester.widget<Text>(
        find.text(
          'you can still add books one at a time, or pick a folder instead.',
        ),
      );
      expect(hint.style?.color, const Color(0xB3000000));

      final settings = tester.widget<TextButton>(
        find.widgetWithText(TextButton, 'Open settings'),
      );
      expect(
        settings.style?.foregroundColor?.resolve({}),
        const Color(0xFF2E6E4E),
      );
    });
  });
}
