import 'package:burrow/db/database.dart';
import 'package:burrow/models/book.dart';
import 'package:burrow/screens/collection_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('series folder card has no count badge', (t) async {
    final lib = LibraryService();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    lib.debugAttachDatabase(db);
    final comic = Book(
      id: 'comic-1',
      title: 'Saga 1',
      author: '',
      path: '/tmp/folder-comic.cbz',
      format: BookFormat.cbz,
      addedAt: 1,
      seriesName: 'Saga',
      seriesIndex: 1,
    );
    final loose = Book(
      id: 'loose-1',
      title: 'Loose book',
      author: '',
      path: '/tmp/folder-loose.epub',
      format: BookFormat.epub,
      addedAt: 2,
    );
    for (final book in [comic, loose]) {
      await db.insertBook(bookToCompanion(book));
    }
    lib.debugAddAll([comic, loose]);
    final collectionId = await lib.createCollection('Mixed');
    await lib.addBooksToCollection(collectionId, ['comic-1', 'loose-1']);
    final collection = lib.collections.single;
    addTearDown(() async {
      await db.close();
      lib.dispose();
    });

    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(412, 915);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: CollectionScreen(collection: collection, library: lib),
      ),
    );
    await t.pumpAndSettle();

    expect(t.takeException(), isNull);
    expect(find.text('Saga'), findsWidgets);
    expect(find.byIcon(Icons.folder_rounded), findsNothing);
  });
}
