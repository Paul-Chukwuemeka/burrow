import 'dart:async';

import 'package:burrow/db/database.dart';
import 'package:burrow/main.dart';
import 'package:burrow/models/book.dart';
import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/screens/library_screen.dart';
import 'package:burrow/screens/onboarding_screen.dart';
import 'package:burrow/services/onboarding_flow_controller.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/widgets/book_cover.dart';
import 'package:burrow/widgets/onboarding/onboarding_stage.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpOnboarding(
  WidgetTester tester,
  LibraryService library, {
  PermissionFn? permission,
  Future<String?> Function()? pickFolder,
  ScanFn? scanDevice,
  ScanFn? scanFolder,
  PickFilesFn? pickFile,
  Future<(List<Book> added, int failed)> Function(
    LibraryService library,
    List<String> paths,
  )?
  importPaths,
  void Function(BuildContext context, {Book? openBook})? onDone,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: OnboardingScreen(
        library: library,
        onDone: onDone ?? (_, {openBook}) {},
        requestPermission: permission ?? () async => true,
        pickFolder: pickFolder,
        importPaths: importPaths,
        scanDevice: scanDevice ?? () async => <String>[],
        scanFolder: scanFolder ?? () async => <String>[],
        pickFile: pickFile ?? () async => <String>[],
      ),
    ),
  );
  await tester.pumpAndSettle();
}

LibraryService _library() => LibraryService()..debugAddAll(const []);

/// Library whose [importFile] never touches the disk/isolates, so scans in
/// widget tests complete under the fake-async test zone.
class _StubLibrary extends LibraryService {
  @override
  Future<Book?> importFile(String path) async => Book(
    id: 'stub-${path.hashCode}',
    title: 'Stub',
    author: 'Author',
    path: path,
    format: BookFormat.epub,
    addedAt: 0,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('OnboardingScreen', () {
    testWidgets('welcome page shows wordmark and primary CTA', (tester) async {
      await _pumpOnboarding(tester, _library());

      expect(find.text('Tuck in'), findsOneWidget);
      expect(find.text('a cozy den for all your books.'), findsOneWidget);
      // No Skip and no back arrow on the first page.
      expect(find.text('Skip'), findsNothing);
      expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
    });

    testWidgets('Tuck in advances to the permission page', (tester) async {
      await _pumpOnboarding(tester, _library());

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();

      expect(find.text('let burrow find\nyour books'), findsOneWidget);
      expect(find.text('Find my books'), findsOneWidget);
    });

    testWidgets('the ring eases between step values', (tester) async {
      await _pumpOnboarding(tester, _library());

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator),
        ).value,
        closeTo(1 / 4, 0.001),
      );

      await tester.tap(find.text('Find my books'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      final mid = tester
          .widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          )
          .value!;
      expect(mid, greaterThan(1 / 4));
      expect(mid, lessThan(2 / 4));

      await tester.pumpAndSettle();
      expect(
        tester.widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator),
        ).value,
        closeTo(2 / 4, 0.001),
      );
    });

    testWidgets('the ring advances in small even steps', (tester) async {
      await _pumpOnboarding(tester, _library());

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Find my books'));
      await tester.pump();

      var previous = 1 / 4;
      final deltas = <double>[];
      for (var frame = 0; frame < 30; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        final value = tester
            .widget<CircularProgressIndicator>(
              find.byType(CircularProgressIndicator),
            )
            .value!;
        deltas.add(value - previous);
        previous = value;
      }

      expect(deltas.every((delta) => delta >= 0), isTrue);
      expect(deltas.every((delta) => delta < 0.02), isTrue);
    });

    testWidgets('the ring sits with the step content', (tester) async {
      await _pumpOnboarding(tester, _library());

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();

      final body = tester.getRect(
        find.byKey(const Key('onboarding-step-body')),
      );
      final group = tester.getRect(
        find.byKey(const Key('onboarding-step-group')),
      );
      final ring = tester.getRect(find.byKey(const Key('onboarding-progress')));
      final headline = tester.getRect(
        find.text('let burrow find\nyour books'),
      );

      expect(group.center.dy, closeTo(body.center.dy, 24));
      expect(ring.bottom, lessThan(headline.top));

      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();

      final secondGroup = tester.getRect(
        find.byKey(const Key('onboarding-step-group')),
      );
      final secondRing = tester.getRect(
        find.byKey(const Key('onboarding-progress')),
      );
      final secondHeadline = tester.getRect(find.text('find your documents'));
      expect(secondGroup.center.dy, closeTo(body.center.dy, 24));
      expect(secondRing.bottom, lessThan(secondHeadline.top));
    });

    testWidgets('steps cross-fade instead of hard cutting', (tester) async {
      await _pumpOnboarding(tester, _library());
      await tester.tap(find.text('Tuck in'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      expect(find.text('a cozy den for all your books.'), findsOneWidget);
      expect(find.text('let burrow find\nyour books'), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text('a cozy den for all your books.'), findsNothing);
    });

    testWidgets('reduced motion keeps the page change instant', (
      tester,
    ) async {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData.fromView(
            tester.view,
          ).copyWith(disableAnimations: true),
          child: MaterialApp(
            home: OnboardingScreen(
              library: _library(),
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
      await tester.tap(find.text('Tuck in'));
      await tester.pump();
      await tester.pump();

      expect(find.text('a cozy den for all your books.'), findsNothing);
      expect(find.text('let burrow find\nyour books'), findsOneWidget);
    });

    testWidgets('the progress ring animates as it fills', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => buildStage(context, progress: 1 / 3),
            ),
          ),
        ),
      );

      await tester.pump();
      final early = tester.widget<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator),
      ).value;
      expect(early, lessThan(1 / 3));

      await tester.pumpAndSettle();
      final settled = tester.widget<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator),
      ).value;
      expect(settled, closeTo(1 / 3, 0.001));
    });

    testWidgets('pages only advance through their buttons, not swipes', (
      tester,
    ) async {
      await _pumpOnboarding(tester, _library());

      await tester.fling(
        find.byKey(const Key('onboarding-step-body')),
        const Offset(-320, 0),
        1200,
      );
      await tester.pumpAndSettle();
      expect(find.text('a cozy den for all your books.'), findsOneWidget);

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      expect(find.text('let burrow find\nyour books'), findsOneWidget);

      await tester.fling(
        find.byKey(const Key('onboarding-step-body')),
        const Offset(-320, 0),
        1200,
      );
      await tester.pumpAndSettle();
      expect(find.text('let burrow find\nyour books'), findsOneWidget);
      expect(find.text('find your documents'), findsNothing);

      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      expect(find.text('find your documents'), findsOneWidget);

      await tester.tap(find.text('Scan documents'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('make it yours'), findsOneWidget);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('your burrow is ready'), findsOneWidget);
    });

    testWidgets('later steps show a progress circle instead of artwork', (
      tester,
    ) async {
      await _pumpOnboarding(tester, _library());

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('onboarding-stage-art')), findsNothing);
      final indicator = tester.widget<CircularProgressIndicator>(
        find.byKey(const Key('onboarding-progress-arc')),
      );
      expect(indicator.value, closeTo(1 / 4, 0.001));
      expect(indicator.strokeWidth, greaterThanOrEqualTo(10));
      final ring = tester.getSize(find.byType(CircularProgressIndicator));
      expect(ring.width, greaterThanOrEqualTo(96));
      expect(ring.height, greaterThanOrEqualTo(96));
      // The ring carries the progress; no percentage label inside it.
      expect(find.textContaining('%'), findsNothing);

      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('onboarding-stage-art')), findsNothing);
      expect(
        tester.widget<CircularProgressIndicator>(
          find.byKey(const Key('onboarding-progress-arc')),
        ).value,
        closeTo(2 / 4, 0.001),
      );
      expect(find.byKey(const Key('onboarding-complete-check')), findsNothing);

      await tester.tap(find.text('Scan documents'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<CircularProgressIndicator>(
          find.byKey(const Key('onboarding-progress-arc')),
        ).value,
        closeTo(3 / 4, 0.001),
      );
      expect(find.byKey(const Key('onboarding-complete-check')), findsNothing);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('onboarding-stage-art')), findsNothing);
      expect(
        tester.widget<CircularProgressIndicator>(
          find.byKey(const Key('onboarding-progress-arc')),
        ).value,
        closeTo(1.0, 0.001),
      );
      expect(find.byKey(const Key('onboarding-complete-check')), findsOneWidget);
    });

    testWidgets('a full ring fills in and shows a centred check', (tester) async {
      await _pumpOnboarding(tester, _library());

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('onboarding-complete-check')), findsNothing);

      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('onboarding-complete-check')), findsNothing);

      await tester.tap(find.text('Scan documents'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('onboarding-complete-check')), findsNothing);

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      final ring = tester.getRect(
        find.byKey(const Key('onboarding-progress')),
      );
      final check = tester.getRect(
        find.byKey(const Key('onboarding-complete-check')),
      );
      expect(check.center, ring.center);
      // The fill overlaps the stroke's inner edge, so there is no seam.
      expect(check.width, closeTo(ring.width - 12, 0.001));
      expect(check.height, closeTo(ring.height - 12, 0.001));
    });

    testWidgets('the scan step offers only the scan action', (tester) async {
      await _pumpOnboarding(tester, _library());
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();

      expect(find.text('Scan documents'), findsOneWidget);
      expect(find.text('set up later'), findsNothing);
    });

    testWidgets('scan page shows half and no check before scanning', (
      tester,
    ) async {
      await _pumpOnboarding(tester, _library());
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();

      final arc = tester.widget<CircularProgressIndicator>(
        find.byKey(const Key('onboarding-progress-arc')),
      );
      expect(arc.value, closeTo(2 / 4, 0.001));
      expect(find.byKey(const Key('onboarding-complete-check')), findsNothing);
    });

    testWidgets('a running scan uses an indeterminate arc', (tester) async {
      final pending = Completer<List<String>>();
      await _pumpOnboarding(
        tester,
        _StubLibrary(),
        scanDevice: () => pending.future,
      );
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan documents'));
      await tester.pump();

      final arc = tester.widget<CircularProgressIndicator>(
        find.byKey(const Key('onboarding-progress-arc')),
      );
      expect(arc.value, isNull);
      expect(find.byKey(const Key('onboarding-complete-check')), findsNothing);

      pending.complete(const <String>[]);
      await tester.pumpAndSettle();
    });

    testWidgets('scan status bar grows without collapsing the body', (
      tester,
    ) async {
      final pending = Completer<List<String>>();
      await _pumpOnboarding(
        tester,
        _StubLibrary(),
        scanDevice: () => pending.future,
      );
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      final body = find.byKey(const Key('onboarding-step-body'));
      final before = tester.getRect(body).height;

      await tester.tap(find.text('Scan documents'));
      await tester.pump();
      final atStart = tester.getRect(body).height;
      await tester.pump(const Duration(milliseconds: 80));
      final during = tester.getRect(body).height;
      await tester.pump(const Duration(milliseconds: 200));
      final after = tester.getRect(body).height;

      expect(atStart, closeTo(before, 1));
      expect(after, lessThan(before));
      expect(during, greaterThan(after + 4));

      pending.complete(const <String>[]);
      await tester.pumpAndSettle();
    });

    testWidgets('the ready page shows the completed check', (tester) async {
      await _pumpOnboarding(
        tester,
        _StubLibrary(),
        scanDevice: () async => ['/books/a.epub'],
      );
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('onboarding-complete-check')), findsNothing);
      await tester.tap(find.text('Scan documents'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('onboarding-complete-check')), findsNothing);

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('onboarding-complete-check')), findsOneWidget);
      expect(
        tester
            .widget<CircularProgressIndicator>(
              find.byKey(const Key('onboarding-progress-arc')),
            )
            .value,
        closeTo(1, 0.001),
      );
    });

    testWidgets('scan states never repeat their status sentence', (
      tester,
    ) async {
      final pending = Completer<List<String>>();
      await _pumpOnboarding(
        tester,
        _StubLibrary(),
        scanDevice: () => pending.future,
      );
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan documents'));
      await tester.pump();

      expect(
        find.text('stay right here until the scan finishes.'),
        findsOneWidget,
      );

      pending.complete(const <String>[]);
      await tester.pumpAndSettle();
      expect(find.textContaining('0 added'), findsOneWidget);
    });

    testWidgets('the short step group sits in the middle of the body area', (
      tester,
    ) async {
      await _pumpOnboarding(tester, _library());
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();

      final body = tester.getRect(find.byKey(const Key('onboarding-step-body')));
      final group = tester.getRect(
        find.byKey(const Key('onboarding-step-group')),
      );
      final content = tester.getRect(
        find.byKey(const Key('onboarding-step-content')),
      );
      final ring = tester.getRect(find.byKey(const Key('onboarding-progress')));
      expect(group.center.dy, closeTo(body.center.dy, 24));
      expect(content.top, greaterThan(ring.bottom));
    });

    testWidgets('step pages survive text scale 1.3', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData.fromView(
              tester.view,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: OnboardingScreen(
              library: _library(),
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
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('step headlines use the wordmark serif', (tester) async {
      await _pumpOnboarding(tester, _library());
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();

      final headline = tester.widget<Text>(
        find.text('let burrow find\nyour books'),
      );
      expect(headline.style!.fontFamily, 'Fraunces');
      expect(headline.style!.fontSize, 32);
      expect(headline.style!.fontWeight, FontWeight.w600);
    });

    testWidgets('one found document uses singular copy', (tester) async {
      await _pumpOnboarding(
        tester,
        _StubLibrary(),
        scanDevice: () async => ['/books/a.epub'],
      );
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan documents'));
      await tester.pumpAndSettle();
      expect(find.text('found 1 document'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('your burrow is ready'), findsOneWidget);
      expect(find.text('1 book is waiting for you.'), findsOneWidget);
    });

    testWidgets('finished scan shows a fan of imported covers', (
      tester,
    ) async {
      await _pumpOnboarding(
        tester,
        _StubLibrary(),
        scanDevice: () async => ['/books/a.epub', '/books/b.epub'],
      );
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan documents'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('imported-book-fan')), findsNothing);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('imported-book-fan')), findsOneWidget);
      expect(find.byType(BookCover), findsNWidgets(2));
    });

    testWidgets('one imported book shows one cover', (tester) async {
      await _pumpOnboarding(
        tester,
        _StubLibrary(),
        scanDevice: () async => ['/books/a.epub'],
      );
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan documents'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.byType(BookCover), findsOneWidget);
    });

    testWidgets('the step body resizes gradually when the ring appears', (
      tester,
    ) async {
      await _pumpOnboarding(tester, _library());
      final body = find.byKey(const Key('onboarding-step-body'));
      final before = tester.getRect(body).height;

      await tester.tap(find.text('Tuck in'));
      await tester.pump();
      final atStart = tester.getRect(body).height;
      await tester.pump(const Duration(milliseconds: 80));
      final during = tester.getRect(body).height;
      await tester.pumpAndSettle();
      final after = tester.getRect(body).height;

      expect(after, lessThan(before));
      expect(atStart, closeTo(before, 1));
      expect(during, greaterThan(after + 8));
    });

    testWidgets('onboarding fits a short landscape viewport', (tester) async {
      tester.view.physicalSize = const Size(800, 360);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _pumpOnboarding(tester, _library());

      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Tuck in'));
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('let burrow find\nyour books'), findsOneWidget);
    });

    testWidgets('onboarding fits a small portrait with large text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData.fromView(
              tester.view,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: OnboardingScreen(
              library: _library(),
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
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Tuck in'));
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('cover fan announces the full imported count', (tester) async {
      await _pumpOnboarding(
        tester,
        _StubLibrary(),
        scanDevice: () async => [
          '/books/a.epub',
          '/books/b.epub',
          '/books/c.epub',
          '/books/d.epub',
          '/books/e.epub',
        ],
      );
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan documents'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.byType(BookCover), findsNWidgets(3));
      final semantics = tester.widget<Semantics>(
        find
            .descendant(
              of: find.byKey(const Key('imported-book-fan')),
              matching: find.byType(Semantics),
            )
            .first,
      );
      expect(semantics.properties.label, '5 books added to your library');
    });

    testWidgets('permission page offers file and folder side by side', (
      tester,
    ) async {
      await _pumpOnboarding(tester, _library());

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();

      expect(find.text('Open file'), findsOneWidget);
      expect(find.text('Choose a folder'), findsOneWidget);
      expect(find.text('Skip for now'), findsNothing);

      final open = tester.getRect(find.text('Open file'));
      final folder = tester.getRect(find.text('Choose a folder'));
      expect(open.center.dy, closeTo(folder.center.dy, 1));
      expect(open.center.dx, lessThan(folder.center.dx));
    });

    testWidgets('file and folder group fills the cta panel gutters', (
      tester,
    ) async {
      await _pumpOnboarding(tester, _library());

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();

      final panel = tester.getRect(
        find.byKey(const Key('onboarding-cta-panel')),
      );
      final open = tester.getRect(
        find.widgetWithText(FilledButton, 'Open file'),
      );
      final folder = tester.getRect(
        find.widgetWithText(FilledButton, 'Choose a folder'),
      );

      expect(open.left, closeTo(panel.left + 24, 1));
      expect(folder.right, closeTo(panel.right - 24, 1));
      expect(folder.left - open.right, closeTo(2, 1));
    });

    testWidgets('file and folder form a connected group with icons', (
      tester,
    ) async {
      await _pumpOnboarding(tester, _library());

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.widgetWithText(FilledButton, 'Open file'),
          matching: find.byIcon(Icons.file_open_outlined),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.widgetWithText(FilledButton, 'Choose a folder'),
          matching: find.byIcon(Icons.folder_open_rounded),
        ),
        findsOneWidget,
      );

      final open = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Open file'),
      );
      final folder = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Choose a folder'),
      );

      expect(open.style!.backgroundColor!.resolve({}), Colors.white);
      expect(
        open.style!.foregroundColor!.resolve({}),
        const Color(0xFF2E6E4E),
      );
      expect(folder.style!.backgroundColor!.resolve({})!.a, lessThan(1));

      final openShape =
          (open.style!.shape!.resolve({})! as RoundedSuperellipseBorder)
              .borderRadius
              .resolve(TextDirection.ltr);
      expect(openShape.topLeft.x, 28);
      expect(openShape.topRight.x, 8);
      final folderShape =
          (folder.style!.shape!.resolve({})! as RoundedSuperellipseBorder)
              .borderRadius
              .resolve(TextDirection.ltr);
      expect(folderShape.topLeft.x, 8);
      expect(folderShape.topRight.x, 28);
    });

    testWidgets('open file imports and opens the book from the permission page', (
      tester,
    ) async {
      Book? openedBook;
      var done = false;
      await _pumpOnboarding(
        tester,
        _StubLibrary(),
        pickFile: () async => ['/books/direct.ib'],
        importPaths: (lib, paths) async => (
          <Book>[
            Book(
              id: 'direct',
              title: 'Direct',
              author: '',
              path: '/books/direct.ib',
              format: BookFormat.epub,
              addedAt: 0,
            ),
          ],
          0,
        ),
        onDone: (_, {openBook}) {
          done = true;
          openedBook = openBook;
        },
      );

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open file'));
      await tester.pumpAndSettle();

      expect(done, isTrue);
      expect(openedBook?.id, 'direct');
    });

    testWidgets('permission page flows through to the import empty state', (
      tester,
    ) async {
      await _pumpOnboarding(tester, _library());

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan documents'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.text('your burrow is ready'), findsOneWidget);
      expect(find.text('Open your burrow'), findsOneWidget);
    });

    testWidgets('scan step scans documents and waits on its screen', (
      tester,
    ) async {
      var scanned = false;
      await _pumpOnboarding(
        tester,
        _StubLibrary(),
        scanDevice: () async {
          scanned = true;
          return ['/books/a.epub'];
        },
      );

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      expect(find.text('find your documents'), findsOneWidget);

      expect(find.text('Scan documents'), findsOneWidget);
      expect(find.text('make it yours'), findsNothing);

      await tester.tap(find.text('Scan documents'));
      await tester.pumpAndSettle();

      expect(scanned, isTrue);
      expect(find.text('make it yours'), findsNothing);
      expect(find.text('Continue'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('make it yours'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('your burrow is ready'), findsOneWidget);
    });

    testWidgets('theme and typeface selections seed reader settings', (
      tester,
    ) async {
      final library = _library();
      await _pumpOnboarding(tester, library);

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      // Scan first, then personalization.
      await tester.tap(find.text('Scan documents'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('make it yours'), findsOneWidget);

      // App theme cards are on the preferences page.
      await tester.ensureVisible(find.text('OLED'));
      await tester.tap(find.text('OLED'));
      await tester.pumpAndSettle();
      expect(library.settings.appThemeMode, AppThemeMode.oled);
    });

    testWidgets(
      'granted permission runs the scan on the scan step',
      (tester) async {
        var scanned = false;
        final library = _library();
        await _pumpOnboarding(
          tester,
          library,
          scanDevice: () async {
            scanned = true;
            return <String>[];
          },
        );

        await tester.tap(find.text('Tuck in'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Find my books'));
        await tester.pumpAndSettle();
        expect(find.text('find your documents'), findsOneWidget);

        // Scan step — nothing runs until the button is tapped.
        expect(find.text('find your documents'), findsOneWidget);
        expect(scanned, isFalse);

        await tester.tap(find.text('Scan documents'));
        await tester.pumpAndSettle();
        expect(scanned, isTrue);

        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(find.text('your burrow is ready'), findsOneWidget);
        expect(find.byKey(const Key('imported-book-fan')), findsNothing);
      },
    );

    testWidgets('full happy path runs the scan and reaches the ready screen', (
      tester,
    ) async {
      var done = false;
      final library = _StubLibrary();
      await _pumpOnboarding(
        tester,
        library,
        scanDevice: () async => ['/books/a.epub'],
        onDone: (_, {openBook}) => done = true,
      );

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan documents'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('make it yours'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      // Ready page with the finished scan.

      expect(find.text('your burrow is ready'), findsOneWidget);
      await tester.tap(find.text('Open your burrow'));
      await tester.pumpAndSettle();
      expect(done, isTrue);
    });

    testWidgets('denied permission stays on the page with a working exit', (
      tester,
    ) async {
      var done = false;
      await _pumpOnboarding(
        tester,
        _library(),
        permission: () async => false,
        onDone: (_, {openBook}) => done = true,
      );

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();

      expect(find.text('storage access denied'), findsOneWidget);
      expect(find.text('Open settings'), findsOneWidget);
      expect(find.text('let burrow find\nyour books'), findsOneWidget);

      await tester.ensureVisible(find.text('set up later'));
      await tester.tap(find.text('set up later'));
      await tester.pumpAndSettle();
      expect(done, isTrue);
    });

    testWidgets('the personalize step offers only Next', (tester) async {
      await _pumpOnboarding(tester, _library());
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan documents'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('make it yours'), findsOneWidget);
      expect(find.text('Next'), findsOneWidget);
      expect(find.text('set up later'), findsNothing);
    });

    testWidgets('the finished scan offers only Continue', (tester) async {
      await _pumpOnboarding(
        tester,
        _StubLibrary(),
        scanDevice: () async => ['/books/a.epub'],
      );
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find my books'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan documents'));
      await tester.pumpAndSettle();

      expect(find.text('Continue'), findsOneWidget);
      expect(find.text('Browse library'), findsNothing);
    });

    testWidgets('back arrow returns to the previous page', (tester) async {
      await _pumpOnboarding(tester, _library());

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();

      expect(find.text('a cozy den for all your books.'), findsOneWidget);
    });

    testWidgets('system back steps back instead of leaving onboarding', (
      tester,
    ) async {
      await _pumpOnboarding(tester, _library());

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      expect(find.text('let burrow find\nyour books'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(find.text('a cozy den for all your books.'), findsOneWidget);

      // On the first page there is no earlier step, so the flow stays put.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(find.text('a cozy den for all your books.'), findsOneWidget);
    });

    testWidgets('choosing a folder scans on the scan step then personalizes', (
      tester,
    ) async {
      final library = _StubLibrary();
      await _pumpOnboarding(
        tester,
        library,
        pickFolder: () async => '/storage/books',
        scanFolder: () async => ['/folder/b.epub'],
      );

      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose a folder'));
      await tester.pumpAndSettle();

      expect(find.text('found 1 document'), findsOneWidget);
      // Onboarding's choice carries into the library settings.
      expect(library.settings.scanMode, ScanMode.folder);
      expect(library.settings.scanFolder, '/storage/books');

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('make it yours'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('your burrow is ready'), findsOneWidget);
    });

    testWidgets('picked file imports, opens the book and finishes onboarding', (
      tester,
    ) async {
      Book? openedBook;
      var done = false;
      final library = _StubLibrary();
      await _pumpOnboarding(
        tester,
        library,
        pickFile: () async => ['/books/dir.ib'],
        importPaths: (lib, paths) async => (
          <Book>[
            Book(
              id: 'dir',
              title: 'Direct',
              author: '',
              path: '/books/dir.ib',
              format: BookFormat.epub,
              addedAt: 0,
            ),
          ],
          0,
        ),
        onDone: (_, {openBook}) {
          done = true;
          openedBook = openBook;
        },
      );

      // Open file imports and leaves onboarding without running a scan.
      await tester.tap(find.text('Tuck in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open file'));
      await tester.pumpAndSettle();

      expect(done, isTrue, reason: 'picked file finishes onboarding right away');
      expect(openedBook?.id, 'dir');
      // No import summary page appears.
      expect(find.text('found 1 book'), findsNothing);

      // No scan of any kind started for the pick-file flow.
      expect(find.text('Scanning…'), findsNothing);
    });
  });

  group('First-launch gate', () {
    testWidgets('BurrowApp shows onboarding when the flow is not complete', (
      tester,
    ) async {
      final library = _library();
      await tester.pumpWidget(BurrowApp(library: library, autoScanOnOpen: false));
      await tester.pumpAndSettle();

      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(find.byType(LibraryScreen).evaluate(), isEmpty);
    });

    testWidgets('BurrowApp shows the library once onboarding is complete', (
      tester,
    ) async {
      final library = _library()..onboardingComplete = true;
      await tester
          .pumpWidget(BurrowApp(library: library, autoScanOnOpen: false));
      await tester.pumpAndSettle();

      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.byType(LibraryScreen), findsOneWidget);
    });

    test('markOnboardingComplete persists the flag across reloads', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final library = LibraryService()..debugAttachDatabase(db);
      await library.load();
      expect(library.onboardingComplete, isFalse);

      await library.markOnboardingComplete();

      final reloaded = LibraryService()..debugAttachDatabase(db);
      await reloaded.load();
      expect(reloaded.onboardingComplete, isTrue);
    });
  });

  group('OnboardingFlowController scan choices', () {
    test('choosing folder scan remembers the folder and scan type', () async {
      final library = LibraryService();
      final flow = OnboardingFlowController(
        library: library,
        pickFolder: () async => '/storage/books',
        scanFolder: () async => const <String>[],
      );

      await flow.startFolderScan();

      expect(library.settings.scanMode, ScanMode.folder);
      expect(library.settings.scanFolder, '/storage/books');
    });

    Book pickImportBook() => Book(
      id: 'a',
      title: 'A',
      author: '',
      path: '/storage/books/a.epub',
      format: BookFormat.epub,
      addedAt: 0,
    );

    test('importing files opens the first book and never scans', () async {
      final library = LibraryService();
      final scanned = <String>[];
      final flow = OnboardingFlowController(
        library: library,
        pickFile: () async => ['/storage/books/a.epub'],
        importPaths: (lib, paths) async => ([pickImportBook()], 0),
        scanDevice: () async {
          scanned.add('device');
          return const <String>[];
        },
        scanFolder: () async {
          scanned.add('folder');
          return const <String>[];
        },
      );

      final opened = await flow.pickAndImport();

      expect(opened?.id, 'a');
      // Pick-file changes no scan settings and runs no scan.
      expect(library.settings.scanMode, ScanMode.device);
      expect(library.settings.scanFolder, isEmpty);
      expect(scanned, isEmpty);
    });

    test('failed import opens nothing and keeps the scan defaults', () async {
      final library = LibraryService();
      final flow = OnboardingFlowController(
        library: library,
        pickFile: () async => ['/storage/books/a.epub'],
        importPaths: (lib, paths) async => (<Book>[], 1),
      );

      final opened = await flow.pickAndImport();

      expect(opened, isNull);
      expect(library.settings.scanMode, ScanMode.device);
    });

    test('cancelling the folder picker keeps the default scan type', () async {
      final library = LibraryService();
      final flow = OnboardingFlowController(
        library: library,
        pickFolder: () async => null,
        scanFolder: () async => const <String>[],
      );

      await flow.startFolderScan();

      expect(library.settings.scanMode, ScanMode.device);
      expect(library.settings.scanFolder, isEmpty);
    });
  });
}
