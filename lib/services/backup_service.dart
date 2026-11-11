/// Backup container constants and the manifest model.
///
/// A backup is a zip holding `burrow-backup.json` (this model) plus cover
/// images. It is index-only: book files are never included. The hidden archive
/// and its PIN are never written.
library;

const String burrowBackupFormat = 'burrow-backup';
const int burrowBackupFormatVersion = 1;

/// Thrown when a file is not a backup this build can read.
class BackupFormatException implements Exception {
  const BackupFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// How many rows a backup holds, for the manifest and the import preview.
class BackupCounts {
  const BackupCounts({
    required this.books,
    required this.bookmarks,
    required this.highlights,
    required this.readingSessions,
    required this.collections,
    required this.collectionBooks,
  });

  final int books;
  final int bookmarks;
  final int highlights;
  final int readingSessions;
  final int collections;
  final int collectionBooks;

  Map<String, dynamic> toJson() => {
    'books': books,
    'bookmarks': bookmarks,
    'highlights': highlights,
    'readingSessions': readingSessions,
    'collections': collections,
    'collectionBooks': collectionBooks,
  };
}

/// Everything a backup carries, minus cover bytes.
class BackupManifest {
  BackupManifest({
    required this.schemaVersion,
    required this.appVersion,
    required this.exportedAt,
    required this.prefs,
    required this.books,
    required this.bookmarks,
    required this.highlights,
    required this.readingSessions,
    required this.collections,
    required this.collectionBooks,
  });

  /// Drift schema version at export time.
  final int schemaVersion;

  /// Informational; never branched on.
  final String appVersion;

  /// Milliseconds since the epoch.
  final int exportedAt;

  final Map<String, String> prefs;
  final List<Map<String, dynamic>> books;
  final List<Map<String, dynamic>> bookmarks;
  final List<Map<String, dynamic>> highlights;
  final List<Map<String, dynamic>> readingSessions;
  final List<Map<String, dynamic>> collections;
  final List<Map<String, dynamic>> collectionBooks;

  BackupCounts get counts => BackupCounts(
    books: books.length,
    bookmarks: bookmarks.length,
    highlights: highlights.length,
    readingSessions: readingSessions.length,
    collections: collections.length,
    collectionBooks: collectionBooks.length,
  );

  Map<String, dynamic> toJson() => {
    'format': burrowBackupFormat,
    'formatVersion': burrowBackupFormatVersion,
    'schemaVersion': schemaVersion,
    'appVersion': appVersion,
    'exportedAt': exportedAt,
    'counts': counts.toJson(),
    'prefs': prefs,
    'books': books,
    'bookmarks': bookmarks,
    'highlights': highlights,
    'readingSessions': readingSessions,
    'collections': collections,
    'collectionBooks': collectionBooks,
  };

  factory BackupManifest.fromJson(
    Map<String, dynamic> json, {
    required int supportedSchemaVersion,
  }) {
    if (json['format'] != burrowBackupFormat) {
      throw const BackupFormatException('This file is not a Burrow backup.');
    }

    final formatVersion = json['formatVersion'];
    if (formatVersion != burrowBackupFormatVersion) {
      throw BackupFormatException(
        'This backup uses format $formatVersion, which this version of '
        'Burrow cannot read.',
      );
    }

    final schemaVersion = json['schemaVersion'];
    if (schemaVersion is! int) {
      throw const BackupFormatException('This backup has no schema version.');
    }
    if (schemaVersion > supportedSchemaVersion) {
      throw const BackupFormatException(
        'This backup was made by a newer version of Burrow. Update the app '
        'before restoring it.',
      );
    }

    return BackupManifest(
      schemaVersion: schemaVersion,
      appVersion: json['appVersion'] as String? ?? '',
      exportedAt: json['exportedAt'] as int? ?? 0,
      prefs: _prefs(json['prefs']),
      books: _rows(json['books'], 'books'),
      bookmarks: _rows(json['bookmarks'], 'bookmarks'),
      highlights: _rows(json['highlights'], 'highlights'),
      readingSessions: _rows(json['readingSessions'], 'readingSessions'),
      collections: _rows(json['collections'], 'collections'),
      collectionBooks: _rows(json['collectionBooks'], 'collectionBooks'),
    );
  }
}

Map<String, String> _prefs(Object? value) {
  if (value == null) return const {};
  if (value is! Map) {
    throw const BackupFormatException('This backup has a broken "prefs".');
  }
  return {
    for (final entry in value.entries)
      if (entry.value is String) entry.key as String: entry.value as String,
  };
}

List<Map<String, dynamic>> _rows(Object? value, String name) {
  if (value == null) return const [];
  if (value is! List) {
    throw BackupFormatException('This backup has a broken "$name" list.');
  }
  return [
    for (final row in value)
      if (row is Map)
        Map<String, dynamic>.from(row)
      else
        throw BackupFormatException('This backup has a broken "$name" row.'),
  ];
}
