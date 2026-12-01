import 'package:burrow/models/book.dart';
import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/screens/library_screen.dart';
import 'package:burrow/screens/settings_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/theme/breakpoints.dart';
import 'package:burrow/theme/burrow_theme.dart';
import 'package:burrow/widgets/book_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

LibraryService _library({bool populated = true}) {
  final service = LibraryService();
  if (populated) {
    service.debugAddAll([
      for (var i = 0; i < 6; i++)
        Book(
          id: 'release-$i',
          title: 'Release matrix book $i',
          author: 'Author $i',
          path: '/tmp/release-$i.epub',
          format: BookFormat.values[i % BookFormat.values.length],
          addedAt: i + 1,
          lastReadAt: i + 1,
          progress: i / 10,
        ),
    ]);
  }
  return service;
}

ThemeData _theme({Brightness brightness = Brightness.light}) => burrowTheme(
  ColorScheme.fromSeed(
    seedColor: const Color(0xFF2E6E4E),
    brightness: brightness,
  ),
);

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  required Size size,
  TextScaler scaler = TextScaler.noScaling,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: _theme(brightness: brightness),
      home: MediaQuery(
        data: MediaQueryData.fromView(tester.view).copyWith(textScaler: scaler),
        child: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('responsive library matrix', () {
    // Widths are logical pixels at DPR 1.0. Foldable physical pixels are
    // halved: 1768x2208 becomes 884x1104 inner, 832x2268 becomes 412x948
    // cover. The split-screen case is half of a 412dp phone pane.
    for (final (name, size, sizeClass) in [
      ('compact phone', const Size(360, 800), WindowSizeClass.compact),
      ('tablet portrait', const Size(800, 1280), WindowSizeClass.medium),
      ('foldable cover', const Size(412, 948), WindowSizeClass.compact),
      ('medium tablet', const Size(700, 900), WindowSizeClass.medium),
      ('short landscape', const Size(800, 400), WindowSizeClass.medium),
      ('tablet landscape', const Size(1280, 800), WindowSizeClass.expanded),
      ('foldable inner', const Size(884, 1104), WindowSizeClass.expanded),
      ('expanded desktop', const Size(1200, 900), WindowSizeClass.expanded),
      ('phone split screen', const Size(206, 915), WindowSizeClass.compact),
    ]) {
      testWidgets('$name renders without overflow', (tester) async {
        await _pump(tester, LibraryScreen(library: _library()), size: size);

        expect(tester.takeException(), isNull);
        expect(find.byType(BookCard), findsWidgets);
        expect(windowSizeClassOf(size.width), sizeClass);
        switch (sizeClass) {
          case WindowSizeClass.compact:
            expect(find.byType(TabBar), findsOneWidget);
            expect(find.byType(NavigationRail), findsNothing);
          case WindowSizeClass.medium:
          case WindowSizeClass.expanded:
            expect(find.byType(NavigationRail), findsOneWidget);
            expect(find.byType(TabBar), findsNothing);
        }
      });
    }
  });

  testWidgets('empty library renders its import actions', (tester) async {
    await _pump(
      tester,
      LibraryScreen(library: _library(populated: false)),
      size: const Size(412, 915),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Import file'), findsOneWidget);
    expect(find.text('Scan device'), findsOneWidget);
  });

  for (final (name, size) in [
    ('phone', const Size(412, 915)),
    ('desktop', const Size(1200, 900)),
  ]) {
    testWidgets('filter sheet opens on $name', (tester) async {
      await _pump(tester, LibraryScreen(library: _library()), size: size);
      await tester.tap(find.byIcon(Icons.filter_list));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('All formats'), findsOneWidget);
    });
  }

  testWidgets('settings renders every section at 200% text', (tester) async {
    final library = _library(populated: false);
    await _pump(
      tester,
      SettingsScreen(library: library),
      size: const Size(412, 915),
      scaler: const TextScaler.linear(2.0),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Keep screen on'), findsOneWidget);
  });

  testWidgets('a failed scan keeps its recovery banner on screen', (
    tester,
  ) async {
    final library = _library(populated: false)
      ..settings.scanMode = ScanMode.device;
    await _pump(
      tester,
      LibraryScreen(
        library: library,
        requestPermission: () async => true,
        scanDevice: ({Set<String> knownPaths = const {}}) async =>
            throw StateError('boom'),
      ),
      size: const Size(412, 915),
    );

    await tester.tap(find.text('Scan device'));
    await tester.pumpAndSettle();

    expect(find.text('Scan failed. Please try again.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('error-free golden: populated compact library', (tester) async {
    await _pump(
      tester,
      LibraryScreen(library: _library()),
      size: const Size(412, 915),
    );

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/library_populated_compact.png'),
    );
  });

  testWidgets('golden: empty compact library', (tester) async {
    await _pump(
      tester,
      LibraryScreen(library: _library(populated: false)),
      size: const Size(412, 915),
    );

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/library_empty_compact.png'),
    );
  });

  testWidgets('golden: populated medium library on tablet portrait', (
    tester,
  ) async {
    await _pump(
      tester,
      LibraryScreen(library: _library()),
      size: const Size(800, 1280),
    );

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/library_populated_medium.png'),
    );
  });

  testWidgets('golden: expanded library with supporting pane', (tester) async {
    await _pump(
      tester,
      LibraryScreen(library: _library()),
      size: const Size(1200, 900),
    );
    await tester.tap(find.byType(BookCard).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('supporting-book-pane')), findsOneWidget);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/library_expanded_pane.png'),
    );
  });

  testWidgets('golden: populated compact library in dark theme', (
    tester,
  ) async {
    await _pump(
      tester,
      LibraryScreen(library: _library()),
      size: const Size(412, 915),
      brightness: Brightness.dark,
    );

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/library_dark_compact.png'),
    );
  });

  testWidgets('golden: populated compact library at 200% text', (
    tester,
  ) async {
    await _pump(
      tester,
      LibraryScreen(library: _library()),
      size: const Size(412, 915),
      scaler: const TextScaler.linear(2.0),
    );

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/library_text_200_compact.png'),
    );
  });
}
