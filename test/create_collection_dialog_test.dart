import 'package:burrow/db/database.dart';
import 'package:burrow/models/book.dart';
import 'package:burrow/screens/library_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('new collection opens as a centered dialog', (t) async {
    final lib = LibraryService();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    lib.debugAttachDatabase(db);
    lib..debugAddAll([
      Book(
        id: 'a',
        title: 'Book a',
        author: 'Author',
        path: '/tmp/dialog-a.epub',
        format: BookFormat.epub,
        addedAt: 1,
      ),
    ]);
    addTearDown(() async {
      await db.close();
      lib.dispose();
    });
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(412, 915);
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: LibraryScreen(library: lib)));
    await t.pumpAndSettle();
    await t.tap(find.text('Collections'));
    await t.pumpAndSettle();
    expect(
      find.ancestor(
        of: find.byTooltip('Create collection'),
        matching: find.byType(FloatingActionButton),
      ),
      findsOneWidget,
    );
    await t.tap(find.byTooltip('Create collection'));
    await t.pumpAndSettle();

    expect(find.text('New collection'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    final dialog = find.byType(Dialog);
    expect(dialog, findsOneWidget);
    expect(
      find.descendant(of: dialog, matching: find.byType(OutlinedButton)),
      findsNothing,
    );
    final center = t.getRect(dialog).center;
    final screenCenter = t.getRect(find.byType(MaterialApp)).center;
    expect((center - screenCenter).distance, lessThan(1));

    await t.enterText(find.byType(TextField), 'Favourites');
    await t.tap(find.text('Create'));
    await t.pumpAndSettle();
    expect(lib.collections.single.name, 'Favourites');
  });
}
