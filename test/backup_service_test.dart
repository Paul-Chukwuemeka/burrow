import 'package:burrow/services/backup_service.dart';
import 'package:flutter_test/flutter_test.dart';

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

void main() {
  test('manifest round-trips through JSON', () {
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
}
