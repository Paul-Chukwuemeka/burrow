import 'package:burrow/models/book.dart';
import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/screens/library_screen.dart';
import 'package:burrow/screens/settings_screen.dart';
import 'package:burrow/services/library_service.dart';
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

ThemeData _theme() =>
    burrowTheme(ColorScheme.fromSeed(seedColor: const Color(0xFF2E6E4E)));

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  required Size size,
  TextScaler scaler = TextScaler.noScaling,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: _theme(),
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
    for (final (name, size) in [
      ('compact phone', const Size(360, 800)),
      ('medium tablet', const Size(700, 900)),
      ('expanded desktop', const Size(1200, 900)),
      ('short landscape', const Size(800, 400)),
    ]) {
      testWidgets('$name renders without overflow', (tester) async {
        await _pump(tester, LibraryScreen(library: _library()), size: size);

        expect(tester.takeException(), isNull);
        expect(find.byType(BookCard), findsWidgets);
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
      await tester.tap(find.byIcon(Icons.tune_rounded));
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
}
