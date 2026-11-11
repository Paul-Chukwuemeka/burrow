import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:burrow/db/database.dart';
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
  books: books ?? const [
    {'id': 'b1', 'title': 'Dune'},
  ],
  bookmarks: bookmarks ?? const [],
  highlights: const [],
  readingSessions: const [],
  collections: const [],
  collectionBooks: const [],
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
    late AppDatabase db;
    late Directory dir;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      dir = await Directory.systemTemp.createTemp('burrow_backup_test');
      SharedPreferences.setMockInitialValues({
        'burrow.settings.v1': 'settings-value',
        'burrow.archive.pin.v1': 'salt:hash',
      });
    });

    tearDown(() async {
      await db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('excludes hidden books, their children and their covers', () async {
      final visibleCover = File('${dir.path}/visible-cover.jpg')
        ..writeAsBytesSync([1, 2, 3]);
      final hiddenCover = File('${dir.path}/hidden-cover.jpg')
        ..writeAsBytesSync([4, 5, 6]);

      await db.insertBook(
        BooksCompanion.insert(
          id: 'visible',
          title: 'Visible',
          path: '/books/visible.epub',
          format: BookFormat.epub,
          addedAt: 1,
          coverPath: Value(visibleCover.path),
        ),
      );
      await db.insertBook(
        BooksCompanion.insert(
          id: 'hidden',
          title: 'Hidden',
          path: '/books/hidden.epub',
          format: BookFormat.epub,
          addedAt: 2,
          coverPath: Value(hiddenCover.path),
          archiveTier: const Value(ArchiveTier.hidden),
        ),
      );
      await db.insertBookmark(
        BookmarksCompanion.insert(
          id: 'bm-visible',
          bookId: 'visible',
          chapter: 0,
          offset: 0,
          createdAt: 1,
        ),
      );
      await db.insertBookmark(
        BookmarksCompanion.insert(
          id: 'bm-hidden',
          bookId: 'hidden',
          chapter: 0,
          offset: 0,
          createdAt: 1,
        ),
      );

      final prefs = await SharedPreferences.getInstance();
      final archive = await captureBackup(
        db: db,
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
        db: db,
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
        covers: {'b1.jpg': Uint8List.fromList([7, 8, 9])},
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
}
