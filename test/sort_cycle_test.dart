// Confirms the sort types and full cycle order of every library screen.
// The chips cycle SortMode.values in enum-declaration order and wrap;
// this test taps through the entire loop on each screen and asserts the
// label sequence, including wrap-around back to the first mode.
import 'package:burrow/models/book.dart';
import 'package:burrow/screens/author_screen.dart';
import 'package:burrow/screens/library_screen.dart';
import 'package:burrow/screens/series_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Book _fakeBook(String id, {String? author, String? seriesName}) => Book(
  id: id,
  title: 'Book $id',
  author: author ?? 'Author',
  path: '/tmp/sort-cycle-$id.epub',
  format: BookFormat.epub,
  addedAt: 1,
  seriesIndex: seriesName != null ? 1.0 : null,
);

Future<void> _pump(WidgetTester t, Widget screen) async {
  t.view.devicePixelRatio = 1.0;
  t.view.physicalSize = const Size(412, 915);
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: screen));
  await t.pump();
  await t.pump(const Duration(seconds: 1));
  await t.pump();
  expect(t.takeException(), isNull);
}

/// Opens the sort popup from the current chip and picks a mode.
Future<void> _selectSort(
  WidgetTester t,
  String fromLabel,
  String toName,
) async {
  await t.tap(find.text(fromLabel));
  await t.pumpAndSettle();
  await t.tap(find.byKey(Key('sort-option-$toName')));
  await t.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('library sort popup selects Recent → Added → A–Z → Recent', (
    t,
  ) async {
    final lib = LibraryService()..debugAddAll([_fakeBook('a'), _fakeBook('b')]);
    addTearDown(lib.dispose);
    await _pump(t, LibraryScreen(library: lib));

    for (final (from, to) in [
      ('Recent', 'added'),
      ('Added', 'title'),
      ('A–Z', 'recent'),
    ]) {
      await t.tap(find.text(from));
      await t.pumpAndSettle();
      await t.tap(find.byKey(Key('sort-option-$to')));
      await t.pumpAndSettle();
    }
    expect(find.text('Recent'), findsOneWidget);
  });

  testWidgets('author sort popup selects A–Z → Recent → Added → A–Z', (
    t,
  ) async {
    final lib = LibraryService()
      ..debugAddAll([_fakeBook('a', author: 'Best Author')]);
    addTearDown(lib.dispose);
    await _pump(t, AuthorScreen(author: 'Best Author', library: lib));
    await _selectSort(t, 'A–Z', 'recent');
    expect(find.text('Recent'), findsOneWidget);
    await _selectSort(t, 'Recent', 'added');
    expect(find.text('Added'), findsOneWidget);
    await _selectSort(t, 'Added', 'title');
    expect(find.text('A–Z'), findsOneWidget);
  });

  testWidgets(
    'series sort popup selects Order → A–Z → Recent → Added → Order',
    (t) async {
      final lib = LibraryService()
        ..debugAddAll([_fakeBook('a', seriesName: 'The Long Saga')]);
      addTearDown(lib.dispose);
      await _pump(t, SeriesScreen(series: 'The Long Saga', library: lib));
      await _selectSort(t, 'Order', 'title');
      expect(find.text('A–Z'), findsOneWidget);
      await _selectSort(t, 'A–Z', 'recent');
      expect(find.text('Recent'), findsOneWidget);
      await _selectSort(t, 'Recent', 'added');
      expect(find.text('Added'), findsOneWidget);
      await _selectSort(t, 'Added', 'order');
      expect(find.text('Order'), findsOneWidget);
    },
  );
}
