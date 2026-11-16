import 'dart:io';

import 'package:burrow/db/database.dart' as db;
import 'package:burrow/models/book.dart';
import 'package:burrow/screens/archive_screen.dart';
import 'package:burrow/screens/reader_screen.dart';
import 'package:burrow/services/brightness_controller.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/src/rust/frb_generated.dart';
import 'package:burrow/widgets/book_card.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';

/// Keeps the wakelock plugin out of widget tests.
class _FakeWakelock extends WakelockPlusPlatformInterface {
  bool _on = false;

  @override
  Future<void> toggle({required bool enable}) async => _on = enable;

  @override
  Future<bool> get enabled async => _on;
}

Book _book(String id, String title, {String? path}) => Book(
  id: id,
  title: title,
  author: 'Author',
  path: path ?? '/tmp/$id.epub',
  format: BookFormat.txt,
  addedAt: 1000,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await RustLib.init();
  });

  // Real file I/O only completes outside the test body's fake-async zone, so
  // the on-disk book fixture lives here (same shape as the reader tests).
  late Directory tmp;
  late db.AppDatabase database;
  late Book archivedBook;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    WakelockPlusPlatformInterface.instance = _FakeWakelock();
    BrightnessController.instance = BrightnessController(
      getCurrent: () async => 0.5,
      setBrightness: (_) async {},
      resetBrightness: () async {},
    );

    tmp = await Directory.systemTemp.createTemp('burrow_archive_open');
    final bookFile = File('${tmp.path}/Archived Book.txt');
    await bookFile.writeAsString(
      'Chapter one\n'
      '${List.filled(10, 'A paragraph of ordinary prose.').join('\n')}\n',
    );

    database = db.AppDatabase.forTesting(NativeDatabase.memory());
    archivedBook = _book('archived', 'Archived Book', path: bookFile.path);
  });

  tearDown(() async {
    BrightnessController.instance = BrightnessController();
    await database.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  testWidgets('archive screen restores books through selection', (tester) async {
    final active = _book('active', 'Active Book');
    final library = LibraryService()..debugAddAll([active, archivedBook]);
    addTearDown(library.dispose);
    await library.archiveBooks(['archived']);

    await tester.pumpWidget(
      MaterialApp(home: ArchiveScreen(library: library)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Archive'), findsOneWidget);
    expect(find.text('Archived Book'), findsWidgets);
    expect(find.text('Active Book'), findsNothing);

    await tester.longPress(find.byType(BookListCard));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.restore_rounded));
    await tester.pumpAndSettle();

    expect(find.text('No archived books'), findsOneWidget);
    expect(library.activeBooks.map((b) => b.id), contains('archived'));
  });

  testWidgets('tapping an archived book opens it in the reader', (tester) async {
    final library = LibraryService()
      ..debugAttachDatabase(database)
      ..debugAddAll([archivedBook]);
    // Deliberately not disposed: the reader's fire-and-forget saveSettings
    // can land after dispose. Reader tests follow the same pattern.
    await library.archiveBooks(['archived']);

    await tester.pumpWidget(
      MaterialApp(home: ArchiveScreen(library: library)),
    );
    await tester.pumpAndSettle();

    // Reader tests unmount the reader before the DB closes; teardown awaits
    // drift work the mounted reader keeps scheduling otherwise.
    addTearDown(() => tester.pumpWidget(const SizedBox()));

    await tester.tap(find.byType(BookListCard));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(ReaderScreen), findsOneWidget);
  });

  testWidgets(
    'tapping an archived book whose file is gone stays in the archive',
    (tester) async {
      final gone = _book('gone', 'Archived Book', path: '/tmp/nonexistent-burrow.epub');
      final library = LibraryService()..debugAddAll([gone]);
      addTearDown(library.dispose);
      await library.archiveBooks(['gone']);

      await tester.pumpWidget(
        MaterialApp(home: ArchiveScreen(library: library)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BookListCard));
      // Explicit pumps: the toast is inserted synchronously in the tap
      // handler, and pumpAndSettle here can race the overlay entry.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(ReaderScreen), findsNothing);
      expect(
        find.text('"Archived Book" is no longer on this device'),
        findsOneWidget,
      );
      expect(find.text('Archive'), findsOneWidget);
    },
  );

  testWidgets('long-press selection restores multiple books', (tester) async {
    final one = _book('one', 'One');
    final two = _book('two', 'Two');
    final library = LibraryService()..debugAddAll([one, two]);
    addTearDown(library.dispose);
    await library.archiveBooks(['one', 'two']);

    await tester.pumpWidget(
      MaterialApp(home: ArchiveScreen(library: library)),
    );
    await tester.pumpAndSettle();

    await tester.longPress(find.byType(BookListCard).first);
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.restore_rounded));
    await tester.pumpAndSettle();

    expect(library.activeBooks.map((b) => b.id), contains('one'));
    expect(library.archivedBooks.map((b) => b.id), ['two']);
  });
}
