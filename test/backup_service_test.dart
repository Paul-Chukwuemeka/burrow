import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:burrow/db/database.dart' as db;
import 'package:burrow/models/book.dart';
import 'package:burrow/models/library_enums.dart';
import 'package:burrow/services/backup_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

BackupManifest _manifest({
  int schemaVersion = 10,
  List<Map<String, dynamic>>? books,
  List<Map<String, dynamic>>? bookmarks,
}) => BackupManifest(
  schemaVersion: schemaVersion,
  appVersion: 'test',
  exportedAt: 123,
  prefs: const {'burrow.settings.v1': 'x'},
  books:
      books ??
      const [
        {'id': 'b1', 'title': 'Dune'},
      ],
  bookmarks: bookmarks ?? const [],
  highlights: const [],
  readingSessions: const [],
  collections: const [],
  collectionBooks: const [],
);

db.BookRow _row({
  String id = 'b1',
  String title = 'Dune',
  String author = 'Frank',
  String path = '/books/dune.epub',
  int lastReadAt = 0,
  double progress = 0,
  int lastChapter = 0,
  int lastOffset = 0,
  String? genre,
  ArchiveTier archiveTier = ArchiveTier.none,
}) => db.BookRow(
  id: id,
  title: title,
  author: author,
  path: path,
  format: BookFormat.epub,
  addedAt: 1,
  lastReadAt: lastReadAt,
  progress: progress,
  lastChapter: lastChapter,
  lastOffset: lastOffset,
  metadataComplete: true,
  archiveTier: archiveTier,
  archivedAt: 0,
  genre: genre,
);

LocalBackupState _local({
  List<db.BookRow> books = const [],
  List<db.Bookmark> bookmarks = const [],
  List<db.HighlightRow> highlights = const [],
  List<db.ReadingSession> sessions = const [],
  List<db.Collection> collections = const [],
  List<db.CollectionBook> links = const [],
  Map<String, String> prefs = const {},
}) => LocalBackupState(
  books: books,
  bookmarks: bookmarks,
  highlights: highlights,
  readingSessions: sessions,
  collections: collections,
  collectionBooks: links,
  prefs: prefs,
);

BackupManifest _with({
  List<db.BookRow>? books,
  List<db.Bookmark>? bookmarks,
  List<db.HighlightRow>? highlights,
  List<db.ReadingSession>? sessions,
  List<db.Collection>? collections,
  List<db.CollectionBook>? links,
  Map<String, String> prefs = const {},
}) => BackupManifest(
  schemaVersion: 10,
  appVersion: 'test',
  exportedAt: 0,
  prefs: prefs,
  books: [for (final b in books ?? <db.BookRow>[]) b.toJson()],
  bookmarks: [for (final b in bookmarks ?? <db.Bookmark>[]) b.toJson()],
  highlights: [for (final h in highlights ?? <db.HighlightRow>[]) h.toJson()],
  readingSessions: [
    for (final s in sessions ?? <db.ReadingSession>[]) s.toJson(),
  ],
  collections: [for (final c in collections ?? <db.Collection>[]) c.toJson()],
  collectionBooks: [for (final l in links ?? <db.CollectionBook>[]) l.toJson()],
);

void main() {
  group('manifest', () {
    test('round-trips through JSON', () {
      final back = BackupManifest.fromJson(
        _manifest().toJson(),
        supportedSchemaVersion: 10,
      );

      expect(back.books.single['id'], 'b1');
      expect(back.prefs['burrow.settings.v1'], 'x');
      expect(back.counts.books, 1);
      expect(back.counts.bookmarks, 0);
      expect(back.schemaVersion, 10);
      expect(back.exportedAt, 123);
    });

    test('wrong format is refused', () {
      final json = _manifest().toJson()..['format'] = 'something-else';

      expect(
        () => BackupManifest.fromJson(json, supportedSchemaVersion: 10),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('newer formatVersion is refused', () {
      final json = _manifest().toJson()..['formatVersion'] = 2;

      expect(
        () => BackupManifest.fromJson(json, supportedSchemaVersion: 10),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('newer schemaVersion is refused', () {
      final json = _manifest(schemaVersion: 99).toJson();

      expect(
        () => BackupManifest.fromJson(json, supportedSchemaVersion: 10),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('an empty backup is valid and counts zero', () {
      final empty = BackupManifest(
        schemaVersion: 10,
        appVersion: 'test',
        exportedAt: 0,
        prefs: const {},
        books: const [],
        bookmarks: const [],
        highlights: const [],
        readingSessions: const [],
        collections: const [],
        collectionBooks: const [],
      );

      final back = BackupManifest.fromJson(
        empty.toJson(),
        supportedSchemaVersion: 10,
      );

      expect(back.counts.books, 0);
      expect(back.counts.highlights, 0);
      expect(back.books, isEmpty);
    });
  });

  group('capture', () {
    late db.AppDatabase database;
    late Directory dir;

    setUp(() async {
      database = db.AppDatabase.forTesting(NativeDatabase.memory());
      dir = await Directory.systemTemp.createTemp('burrow_backup_test');
      SharedPreferences.setMockInitialValues({
        'burrow.settings.v1': 'settings-value',
        'burrow.archive.pin.v1': 'salt:hash',
      });
    });

    tearDown(() async {
      await database.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('excludes hidden books, their children and their covers', () async {
      final visibleCover = File('${dir.path}/visible-cover.jpg')
        ..writeAsBytesSync([1, 2, 3]);
      final hiddenCover = File('${dir.path}/hidden-cover.jpg')
        ..writeAsBytesSync([4, 5, 6]);

      await database.insertBook(
        db.BooksCompanion.insert(
          id: 'visible',
          title: 'Visible',
          path: '/books/visible.epub',
          format: BookFormat.epub,
          addedAt: 1,
          coverPath: Value(visibleCover.path),
        ),
      );
      await database.insertBook(
        db.BooksCompanion.insert(
          id: 'hidden',
          title: 'Hidden',
          path: '/books/hidden.epub',
          format: BookFormat.epub,
          addedAt: 2,
          coverPath: Value(hiddenCover.path),
          archiveTier: const Value(ArchiveTier.hidden),
        ),
      );
      await database.insertBookmark(
        db.BookmarksCompanion.insert(
          id: 'bm-visible',
          bookId: 'visible',
          chapter: 0,
          offset: 0,
          createdAt: 1,
        ),
      );
      await database.insertBookmark(
        db.BookmarksCompanion.insert(
          id: 'bm-hidden',
          bookId: 'hidden',
          chapter: 0,
          offset: 0,
          createdAt: 1,
        ),
      );

      final prefs = await SharedPreferences.getInstance();
      final archive = await captureBackup(
        db: database,
        prefs: prefs,
        appVersion: 'test',
      );

      expect(archive.manifest.books.map((b) => b['id']), ['visible']);
      expect(archive.manifest.bookmarks.map((b) => b['id']), ['bm-visible']);
      expect(archive.covers.keys, ['visible.jpg']);
      expect(archive.covers['visible.jpg'], [1, 2, 3]);
    });

    test('never includes the archive PIN preference', () async {
      final prefs = await SharedPreferences.getInstance();
      final archive = await captureBackup(
        db: database,
        prefs: prefs,
        appVersion: 'test',
      );

      expect(archive.manifest.prefs['burrow.settings.v1'], 'settings-value');
      expect(
        archive.manifest.prefs.containsKey('burrow.archive.pin.v1'),
        isFalse,
      );
    });
  });

  group('zip', () {
    test('round-trips manifest and covers', () {
      final archive = BackupArchive(
        manifest: _manifest(),
        covers: {
          'b1.jpg': Uint8List.fromList([7, 8, 9]),
        },
      );

      final decoded = decodeBackupArchive(
        encodeBackupArchive(archive),
        supportedSchemaVersion: 10,
      );

      expect(decoded.manifest.counts.books, 1);
      expect(decoded.manifest.books.single['id'], 'b1');
      expect(decoded.covers['b1.jpg'], [7, 8, 9]);
    });

    test('rejects a zip without burrow-backup.json', () {
      final archive = Archive()
        ..addFile(ArchiveFile('other.txt', 5, utf8.encode('hello')));
      final bytes = Uint8List.fromList(ZipEncoder().encode(archive));

      expect(
        () => decodeBackupArchive(bytes, supportedSchemaVersion: 10),
        throwsA(isA<BackupFormatException>()),
      );
    });
  });

  group('merge plan', () {
    test('a new book is inserted with its children', () {
      final plan = planBackupMerge(
        local: _local(),
        manifest: _with(
          books: [_row(id: 'b1')],
          bookmarks: [
            db.Bookmark(
              id: 'bm1',
              bookId: 'b1',
              chapter: 0,
              offset: 5,
              snippet: '',
              createdAt: 1,
            ),
          ],
        ),
      );

      expect(plan.booksToInsert.map((b) => b.id), ['b1']);
      expect(plan.booksToUpdate, isEmpty);
      expect(plan.bookmarksToInsert.map((b) => b.id), ['bm1']);
    });

    test('same id merges and never rewinds progress', () {
      final local = _row(
        id: 'b1',
        lastReadAt: 200,
        progress: 0.8,
        lastChapter: 5,
        lastOffset: 10,
      );
      final backup = _row(
        id: 'b1',
        lastReadAt: 100,
        progress: 0.2,
        lastChapter: 1,
        lastOffset: 3,
      );

      final plan = planBackupMerge(
        local: _local(books: [local]),
        manifest: _with(books: [backup]),
      );

      expect(plan.booksToInsert, isEmpty);
      expect(plan.booksToUpdate.single.progress, 0.8);
      expect(plan.booksToUpdate.single.lastChapter, 5);
      expect(plan.booksToUpdate.single.lastOffset, 10);
    });

    test('a newer backup does move progress forward', () {
      final local = _row(id: 'b1', lastReadAt: 100, progress: 0.2);
      final backup = _row(id: 'b1', lastReadAt: 200, progress: 0.9);

      final plan = planBackupMerge(
        local: _local(books: [local]),
        manifest: _with(books: [backup]),
      );

      expect(plan.booksToUpdate.single.progress, 0.9);
    });

    test('same path with a different id remaps the children', () {
      final local = _row(id: 'local-id', path: '/books/dune.epub');
      final backup = _row(id: 'backup-id', path: '/other/dune.epub');

      final plan = planBackupMerge(
        local: _local(books: [local]),
        manifest: _with(
          books: [backup],
          bookmarks: [
            db.Bookmark(
              id: 'bm1',
              bookId: 'backup-id',
              chapter: 0,
              offset: 0,
              snippet: '',
              createdAt: 1,
            ),
          ],
        ),
      );

      expect(plan.booksToInsert, isEmpty);
      expect(plan.booksToUpdate.single.id, 'local-id');
      expect(plan.bookmarksToInsert.single.bookId, 'local-id');
    });

    test('two local books sharing a normalised path never merge', () {
      final local = [
        _row(id: 'a', path: '/x/dune.epub'),
        _row(id: 'b', path: '/y/dune.epub'),
      ];
      final backup = _row(id: 'c', path: '/z/dune.epub');

      final plan = planBackupMerge(
        local: _local(books: local),
        manifest: _with(books: [backup]),
      );

      expect(plan.booksToUpdate, isEmpty);
      expect(plan.booksToInsert.single.id, 'c');
    });

    test('metadata fills blanks but never overwrites', () {
      final local = _row(id: 'b1', title: 'My Title');
      final backup = _row(id: 'b1', title: 'Backup Title', genre: 'Sci-Fi');

      final plan = planBackupMerge(
        local: _local(books: [local]),
        manifest: _with(books: [backup]),
      );

      expect(plan.booksToUpdate.single.title, 'My Title');
      expect(plan.booksToUpdate.single.genre, 'Sci-Fi');
    });

    test('archive state always stays local', () {
      final local = _row(id: 'b1', archiveTier: ArchiveTier.archive);
      final backup = _row(id: 'b1', archiveTier: ArchiveTier.none);

      final plan = planBackupMerge(
        local: _local(books: [local]),
        manifest: _with(books: [backup]),
      );

      expect(plan.booksToUpdate.single.archiveTier, ArchiveTier.archive);
    });

    test('a hand-edited hidden book in the manifest is skipped', () {
      final plan = planBackupMerge(
        local: _local(),
        manifest: _with(
          books: [_row(id: 'secret', archiveTier: ArchiveTier.hidden)],
          bookmarks: [
            db.Bookmark(
              id: 'bm-secret',
              bookId: 'secret',
              chapter: 0,
              offset: 0,
              snippet: '',
              createdAt: 1,
            ),
          ],
        ),
      );

      expect(plan.booksToInsert, isEmpty);
      expect(plan.bookmarksToInsert, isEmpty);
    });

    test('child rows for unresolved books are dropped', () {
      final plan = planBackupMerge(
        local: _local(),
        manifest: _with(
          bookmarks: [
            db.Bookmark(
              id: 'bm-ghost',
              bookId: 'ghost',
              chapter: 0,
              offset: 0,
              snippet: '',
              createdAt: 1,
            ),
          ],
        ),
      );

      expect(plan.bookmarksToInsert, isEmpty);
    });

    test('session dedupe uses bookId and startedAt', () {
      final localSession = db.ReadingSession(
        id: 1,
        bookId: 'b1',
        startedAt: 100,
        endedAt: 110,
        pages: 2,
      );

      final plan = planBackupMerge(
        local: _local(sessions: [localSession]),
        manifest: _with(
          books: [_row(id: 'b1')],
          sessions: [
            db.ReadingSession(
              id: 9,
              bookId: 'b1',
              startedAt: 100,
              endedAt: 110,
              pages: 2,
            ),
            db.ReadingSession(
              id: 10,
              bookId: 'b1',
              startedAt: 200,
              endedAt: 210,
              pages: 3,
            ),
          ],
        ),
      );

      expect(plan.sessionsToInsert.map((s) => s.startedAt), [200]);
    });

    test('prefs only apply when locally absent', () {
      final plan = planBackupMerge(
        local: _local(prefs: {'burrow.settings.v1': 'local'}),
        manifest: _with(
          prefs: {
            'burrow.settings.v1': 'backup',
            'burrow.library.layout.v1': 'grid',
          },
        ),
      );

      expect(plan.prefsToApply, {'burrow.library.layout.v1': 'grid'});
    });
  });

  group('apply', () {
    test('applies books, children and prefs', () async {
      final database = db.AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final plan = BackupMergePlan(
        booksToInsert: [_row(id: 'b1')],
        booksToUpdate: const [],
        bookmarksToInsert: [
          db.Bookmark(
            id: 'bm1',
            bookId: 'b1',
            chapter: 0,
            offset: 5,
            snippet: '',
            createdAt: 1,
          ),
        ],
        highlightsToInsert: const [],
        sessionsToInsert: const [],
        collectionsToInsert: const [],
        collectionBooksToInsert: const [],
        prefsToApply: {'burrow.settings.v1': 'x'},
      );

      final result = await applyBackupMerge(
        db: database,
        prefs: prefs,
        plan: plan,
      );

      expect(result.booksAdded, 1);
      expect((await database.select(database.books).get()).single.id, 'b1');
      expect(
        (await database.select(database.bookmarks).get()).single.id,
        'bm1',
      );
      expect(prefs.getString('burrow.settings.v1'), 'x');
    });

    test('rolls back everything when an insert fails', () async {
      final database = db.AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final plan = BackupMergePlan(
        booksToInsert: [
          _row(id: 'dup'),
          _row(id: 'dup'),
        ],
        booksToUpdate: const [],
        bookmarksToInsert: const [],
        highlightsToInsert: const [],
        sessionsToInsert: const [],
        collectionsToInsert: const [],
        collectionBooksToInsert: const [],
        prefsToApply: const {},
      );

      await expectLater(
        applyBackupMerge(db: database, prefs: prefs, plan: plan),
        throwsA(anything),
      );
      expect(await database.select(database.books).get(), isEmpty);
    });

    test('summary omits zero parts', () {
      const result = BackupImportResult(
        booksAdded: 2,
        booksMerged: 0,
        bookmarks: 0,
        highlights: 0,
        readingSessions: 0,
        collections: 0,
      );

      expect(result.summary, 'Restored 2 books');
      expect(
        const BackupImportResult(
          booksAdded: 0,
          booksMerged: 0,
          bookmarks: 0,
          highlights: 0,
          readingSessions: 0,
          collections: 0,
        ).summary,
        'Nothing to restore',
      );
    });

    test('a cover for an unknown book is ignored', () async {
      final database = db.AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final coversDir = await Directory.systemTemp.createTemp(
        'burrow_covers_test',
      );
      addTearDown(() {
        if (coversDir.existsSync()) coversDir.deleteSync(recursive: true);
      });

      const empty = BackupMergePlan(
        booksToInsert: [],
        booksToUpdate: [],
        bookmarksToInsert: [],
        highlightsToInsert: [],
        sessionsToInsert: [],
        collectionsToInsert: [],
        collectionBooksToInsert: [],
        prefsToApply: {},
      );

      await applyBackupMerge(
        db: database,
        prefs: prefs,
        plan: empty,
        covers: {
          'ghost.jpg': Uint8List.fromList([1]),
        },
        coversDirectory: coversDir,
      );

      expect(coversDir.listSync(), isEmpty);
    });
  });
}
