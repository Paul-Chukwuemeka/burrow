/// Backup container constants and the manifest model.
///
/// A backup is a zip holding `burrow-backup.json` (this model) plus cover
/// images. It is index-only: book files are never included. The hidden archive
/// and its PIN are never written.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../db/database.dart' as db;
import '../models/library_enums.dart';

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

/// Preference keys copied into a backup.
///
/// The hidden-archive PIN (`burrow.archive.pin.v1`) is deliberately absent, as
/// are the retired engine flag and the legacy library snapshot.
const List<String> backupPreferenceKeys = [
  'burrow.settings.v1',
  'burrow.library.layout.v1',
  'burrow.library.filters.v1',
  'burrow.library.groupSorts.v1',
  'burrow.comics.organized.v1',
  'burrow.comics.seriesCleanup.v1',
  'burrow.onboarding.complete.v1',
];

/// A captured backup: the manifest plus cover bytes keyed `<bookId>.<ext>`.
class BackupArchive {
  const BackupArchive({required this.manifest, required this.covers});

  final BackupManifest manifest;

  /// Cover bytes keyed `<bookId>.<ext>`; the zip stores them under `covers/`.
  final Map<String, Uint8List> covers;
}

/// Reads the current library into a backup.
///
/// Books in the hidden archive are skipped, and so are their bookmarks,
/// highlights, sessions, collection links and covers.
Future<BackupArchive> captureBackup({
  required db.AppDatabase db,
  required SharedPreferences prefs,
  required String appVersion,
  DateTime? now,
}) async {
  final allBooks = await db.select(db.books).get();
  final books = [
    for (final b in allBooks)
      if (b.archiveTier != ArchiveTier.hidden) b,
  ];
  final ids = {for (final b in books) b.id};

  final bookmarks = [
    for (final r in await db.select(db.bookmarks).get())
      if (ids.contains(r.bookId)) r,
  ];
  final highlights = [
    for (final r in await db.select(db.highlights).get())
      if (ids.contains(r.bookId)) r,
  ];
  final sessions = [
    for (final r in await db.select(db.readingSessions).get())
      if (ids.contains(r.bookId)) r,
  ];
  final collectionBooks = [
    for (final r in await db.select(db.collectionBooks).get())
      if (ids.contains(r.bookId)) r,
  ];
  final collections = await db.select(db.collections).get();

  final covers = <String, Uint8List>{};
  for (final book in books) {
    final coverPath = book.coverPath;
    if (coverPath == null) continue;
    final file = File(coverPath);
    if (!await file.exists()) continue;
    covers['${book.id}${p.extension(coverPath)}'] = await file.readAsBytes();
  }

  final capturedPrefs = <String, String>{};
  for (final key in backupPreferenceKeys) {
    final value = prefs.getString(key);
    if (value != null) capturedPrefs[key] = value;
  }

  return BackupArchive(
    manifest: BackupManifest(
      schemaVersion: db.schemaVersion,
      appVersion: appVersion,
      exportedAt: (now ?? DateTime.now()).millisecondsSinceEpoch,
      prefs: capturedPrefs,
      books: [for (final b in books) b.toJson()],
      bookmarks: [for (final r in bookmarks) r.toJson()],
      highlights: [for (final r in highlights) r.toJson()],
      readingSessions: [for (final r in sessions) r.toJson()],
      collections: [for (final r in collections) r.toJson()],
      collectionBooks: [for (final r in collectionBooks) r.toJson()],
    ),
    covers: covers,
  );
}

/// Writes the archive to bytes. The manifest is always `burrow-backup.json`.
Uint8List encodeBackupArchive(BackupArchive archive) {
  final out = Archive();
  final manifest = utf8.encode(jsonEncode(archive.manifest.toJson()));
  out.addFile(ArchiveFile('burrow-backup.json', manifest.length, manifest));
  archive.covers.forEach((name, bytes) {
    out.addFile(ArchiveFile('covers/$name', bytes.length, bytes));
  });
  return Uint8List.fromList(ZipEncoder().encode(out));
}

/// Reads an archive, validating the envelope before anything touches the DB.
BackupArchive decodeBackupArchive(
  Uint8List bytes, {
  required int supportedSchemaVersion,
}) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw const BackupFormatException(
      'This file is not a readable zip. Pick a Burrow backup.',
    );
  }

  final entry = archive.findFile('burrow-backup.json');
  if (entry == null) {
    throw const BackupFormatException(
      'This zip is not a Burrow backup: no burrow-backup.json inside.',
    );
  }

  final decoded = jsonDecode(utf8.decode(entry.readBytes()!));
  if (decoded is! Map) {
    throw const BackupFormatException(
      'This backup manifest is not valid JSON.',
    );
  }

  final covers = <String, Uint8List>{};
  for (final file in archive.files) {
    if (!file.isFile || !file.name.startsWith('covers/')) continue;
    final data = file.readBytes();
    if (data == null) continue;
    covers[file.name.substring('covers/'.length)] = data;
  }

  return BackupArchive(
    manifest: BackupManifest.fromJson(
      Map<String, dynamic>.from(decoded),
      supportedSchemaVersion: supportedSchemaVersion,
    ),
    covers: covers,
  );
}
