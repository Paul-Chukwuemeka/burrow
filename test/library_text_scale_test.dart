import 'package:burrow/models/book.dart';
import 'package:burrow/screens/library_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/widgets/book_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

LibraryService _library({String layout = 'grid'}) {
  final service = LibraryService()..libraryLayout = layout;
  service.debugAddAll([
    for (var i = 0; i < 6; i++)
      Book(
        id: 'scale-$i',
        title: 'A reasonably long book title number $i',
        author: 'Author $i',
        path: '/tmp/scale-$i.epub',
        format: BookFormat.epub,
        addedAt: i + 1,
        lastReadAt: i + 1,
        progress: i / 10,
      ),
  ]);
  return service;
}

Future<void> _pumpLibrary(
  WidgetTester tester,
  LibraryService library, {
  double textScale = 2.0,
  Size size = const Size(412, 915),
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: LibraryScreen(library: library),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('populated grid survives 200% text without overflow', (
    tester,
  ) async {
    await _pumpLibrary(tester, _library());

    expect(tester.takeException(), isNull);
    expect(find.byType(BookCard), findsWidgets);
    // Only a few taller tiles are built at once, so assert on any seeded
    // title rather than on the first book in the list.
    expect(
      find.textContaining('A reasonably long book title number'),
      findsWidgets,
    );
    expect(find.textContaining('Author '), findsWidgets);
  });

  testWidgets('populated list survives 200% text without overflow', (
    tester,
  ) async {
    await _pumpLibrary(tester, _library(layout: 'list'));

    expect(tester.takeException(), isNull);
    expect(find.byType(BookListCard), findsWidgets);
    // The list is sorted by recency, so assert on any seeded row rather than
    // on the first id, which may sit outside the built sliver cache.
    expect(
      find.textContaining('A reasonably long book title number'),
      findsWidgets,
    );
    expect(find.textContaining('Author '), findsWidgets);
  });

  testWidgets('library chrome survives 200% text on a narrow phone', (
    tester,
  ) async {
    await _pumpLibrary(tester, _library(), size: const Size(360, 800));

    expect(tester.takeException(), isNull);
    expect(find.text('burrow'), findsOneWidget);
    expect(find.byType(BookCard), findsWidgets);
  });
}
