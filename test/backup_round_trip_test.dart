import 'dart:io';

import 'package:burrow/db/database.dart' as db;
import 'package:burrow/models/book.dart';
import 'package:burrow/models/library_enums.dart';
import 'package:burrow/services/backup_service.dart';
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<db.AppDatabase> _populated() async {
  final database = db.AppDatabase.forTesting(NativeDatabase.memory());

  await database.insertBook(
    db.BooksCompanion.insert(
      id: 'b1',
      title: 'Dune',
      author: const Value('Frank Herbert'),
      path: '/books/dune.epub',
      format: BookFormat.epub,
      addedAt: 1,
      lastReadAt: const Value(500),
      progress: const Value(0.4),
      lastChapter: const Value(2),
      lastOffset: const Value(7),
    ),
  );
  await database.insertBook(
    db.BooksCompanion.insert(
      id: 'b2',
      title: 'Neuromancer',
      path: '/books/neuromancer.epub',
      format: BookFormat.epub,
      addedAt: 2,
    ),
  );
  await database.insertBook(
    db.BooksCompanion.insert(
      id: 'b3',
      title: 'Archived Tale',
      path: '/books/archived-tale.epub',
      format: BookFormat.epub,
      addedAt: 3,
      archiveTier: const Value(ArchiveTier.archive),
      archivedAt: const Value(42),
    ),
  );

  await database.insertBookmark(
    db.BookmarksCompanion.insert(
      id: 'bm1',
      bookId: 'b1',
      chapter: 1,
      offset: 12,
      createdAt: 10,
    ),
  );
  await database.insertHighlight(
    db.HighlightsCompanion.insert(
      id: 'h1',
      bookId: 'b1',
      quote: 'Fear is the mind-killer.',
      createdAt: 11,
    ),
  );
  await database.insertBookmark(
    db.BookmarksCompanion.insert(
      id: 'bm3',
      bookId: 'b3',
      chapter: 0,
      offset: 0,
      createdAt: 12,
    ),
  );
  await database.insertSession(
    db.ReadingSessionsCompanion.insert(
      bookId: 'b1',
      startedAt: 1000,
      endedAt: const Value(1100),
      pages: const Value(5),
    ),
  );
  await database.insertCollection(
    db.CollectionsCompanion.insert(id: 'c1', name: 'Favourites', createdAt: 1),
  );
  await database.addBookToCollection('c1', 'b1');

  return database;
}

void main() {
  setUp(() {
    // Two independent in-memory databases are intentional here.
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'export, wipe and import restores the library, including archived books',
    () async {
      final source = await _populated();
      addTearDown(source.close);
      final target = db.AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(target.close);
      final coversDir = await Directory.systemTemp.createTemp('burrow_rt');
      addTearDown(() {
        if (coversDir.existsSync()) coversDir.deleteSync(recursive: true);
      });

      final prefs = await SharedPreferences.getInstance();
      final captured = await captureBackup(
        db: source,
        prefs: prefs,
        appVersion: 'test',
      );
      final bytes = encodeBackupArchive(captured);

      final decoded = decodeBackupArchive(
        bytes,
        supportedSchemaVersion: target.schemaVersion,
      );
      final plan = planBackupMerge(
        local: await readLocalBackupState(db: target, prefs: prefs),
        manifest: decoded.manifest,
      );
      await applyBackupMerge(
        db: target,
        prefs: prefs,
        plan: plan,
        covers: decoded.covers,
        coversDirectory: coversDir,
      );

      final books = await target.select(target.books).get();
      expect(books.map((b) => b.id), unorderedEquals(['b1', 'b2', 'b3']));
      final dune = books.firstWhere((b) => b.id == 'b1');
      expect(dune.progress, 0.4);
      expect(dune.lastChapter, 2);
      expect(dune.lastOffset, 7);
      expect(dune.author, 'Frank Herbert');

      expect((await target.select(target.bookmarks).get()).length, 2);
      expect(
        (await target.select(target.highlights).get()).single.quote,
        'Fear is the mind-killer.',
      );
      expect(await target.select(target.readingSessions).get(), hasLength(1));
      expect((await target.select(target.collections).get()).single.id, 'c1');
      expect(
        (await target.select(target.collectionBooks).get()).single.bookId,
        'b1',
      );
    },
  );

  test('importing the same archive twice changes nothing', () async {
    final source = await _populated();
    addTearDown(source.close);
    final target = db.AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(target.close);

    final prefs = await SharedPreferences.getInstance();
    final captured = await captureBackup(
      db: source,
      prefs: prefs,
      appVersion: 'test',
    );
    final decoded = decodeBackupArchive(
      encodeBackupArchive(captured),
      supportedSchemaVersion: target.schemaVersion,
    );

    Future<BackupImportResult> run() async {
      final plan = planBackupMerge(
        local: await readLocalBackupState(db: target, prefs: prefs),
        manifest: decoded.manifest,
      );
      return applyBackupMerge(db: target, prefs: prefs, plan: plan);
    }

    final first = await run();
    final second = await run();

    expect(first.booksAdded, 3);
    expect(second.booksAdded, 0);
    expect(await target.select(target.books).get(), hasLength(3));
    expect(await target.select(target.bookmarks).get(), hasLength(2));
    expect(await target.select(target.highlights).get(), hasLength(1));
    expect(await target.select(target.readingSessions).get(), hasLength(1));
    expect(await target.select(target.collectionBooks).get(), hasLength(1));
  });

  test('legacy hidden-tier rows in a manifest import as active books', () async {
    final source = db.AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(source.close);
    final target = db.AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(target.close);

    // A backup written by an older build: row 2 was the hidden archive tier.
    final legacyRow = db.BookRow(
      id: 'legacy',
      title: 'Legacy Book',
      author: '',
      path: '/books/legacy.epub',
      format: BookFormat.epub,
      addedAt: 1,
      lastReadAt: 0,
      progress: 0,
      lastChapter: 0,
      lastOffset: 0,
      metadataComplete: false,
      archiveTier: ArchiveTier.none,
      archivedAt: 9,
    ).toJson()
      ..['archiveTier'] = 2;
    final manifest = BackupManifest(
      schemaVersion: 10,
      appVersion: 'test',
      exportedAt: 123,
      prefs: const {},
      books: [legacyRow],
      bookmarks: const [],
      highlights: const [],
      readingSessions: const [],
      collections: const [],
      collectionBooks: const [],
    );

    final prefs = await SharedPreferences.getInstance();
    final plan = planBackupMerge(
      local: await readLocalBackupState(db: target, prefs: prefs),
      manifest: manifest,
    );

    expect(plan.booksToInsert.single.id, 'legacy');
    expect(plan.booksToInsert.single.archiveTier, ArchiveTier.none);
  });
}
