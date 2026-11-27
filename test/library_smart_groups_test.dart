import 'package:burrow/models/book.dart';
import 'package:burrow/screens/library_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Book _book(String id, {int lastReadAt = 0, double progress = 0}) => Book(
  id: id,
  title: 'Book $id',
  author: 'Author',
  path: '/tmp/smart-group-$id.epub',
  format: BookFormat.epub,
  addedAt: 1,
  lastReadAt: lastReadAt,
  progress: progress,
);

Future<void> _pumpCollections(WidgetTester t, LibraryService lib) async {
  t.view.devicePixelRatio = 1.0;
  t.view.physicalSize = const Size(412, 915);
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: LibraryScreen(library: lib)));
  await t.pumpAndSettle();
  await t.tap(find.text('Collections'));
  await t.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('empty smart groups are hidden', (t) async {
    final lib = LibraryService()..debugAddAll([_book('new')]);
    addTearDown(lib.dispose);
    await _pumpCollections(t, lib);

    expect(find.text('Reading'), findsNothing);
    expect(find.text('Finished'), findsNothing);
    expect(find.text('New'), findsOneWidget);
  });

  testWidgets('only smart groups with books are shown', (t) async {
    final lib = LibraryService()
      ..debugAddAll([
        _book('reading', lastReadAt: 2, progress: 0.5),
        _book('finished', lastReadAt: 1, progress: 1),
      ]);
    addTearDown(lib.dispose);
    await _pumpCollections(t, lib);

    expect(find.text('Reading'), findsOneWidget);
    expect(find.text('Finished'), findsOneWidget);
    expect(find.text('New'), findsNothing);
  });
}
