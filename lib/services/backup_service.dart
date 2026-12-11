/// Backup container constants and the manifest model.
///
/// A backup is a zip holding `burrow-backup.json` (this model) plus cover
/// images. It is index-only: book files are never included.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' show Value;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/database.dart' as db;
import '../db/database.dart'
    show CollectionBooksCompanion, ReadingSessionsCompanion;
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
/// The retired hidden-archive PIN and the retired engine flag and legacy
/// library snapshot are deliberately absent.
const List<String> backupPreferenceKeys = [
  'burrow.settings.v1',
  'burrow.library.layout.v1',
  'burrow.library.filters.v1',
  'burrow.library.groupSorts.v1',
  'burrow.comics.organized.v1',
  'burrow.comics.seriesCleanup.v1',
  'burrow.onboarding.complete.v1',
];

/// Encodes a preference with its type, because the manifest stores strings.
///
/// Plain strings stay untagged so older backups and readers keep working.
/// `getString` throws when the value is a bool or a list, which is what broke
/// every backup once onboarding had recorded its completion flag.
String? encodeBackupPreference(SharedPreferences prefs, String key) {
  final value = prefs.get(key);
  return switch (value) {
    null => null,
    bool v => 'bool:$v',
    int v => 'int:$v',
    double v => 'double:$v',
    List<String> v => 'list:${jsonEncode(v)}',
    String v => v,
    _ => null,
  };
}

/// Writes one manifest preference back with the type it was captured with.
Future<void> applyBackupPreference(
  SharedPreferences prefs,
  String key,
  String value,
) async {
  if (value.startsWith('bool:')) {
    await prefs.setBool(key, value.substring(5) == 'true');
  } else if (value.startsWith('int:')) {
    final parsed = int.tryParse(value.substring(4));
    if (parsed != null) await prefs.setInt(key, parsed);
  } else if (value.startsWith('double:')) {
    final parsed = double.tryParse(value.substring(7));
    if (parsed != null) await prefs.setDouble(key, parsed);
  } else if (value.startsWith('list:')) {
    final decoded = jsonDecode(value.substring(5));
    if (decoded is List) {
      await prefs.setStringList(key, decoded.cast<String>());
    }
  } else {
    await prefs.setString(key, value);
  }
}

/// A captured backup: the manifest plus cover bytes keyed `<bookId>.<ext>`.
class BackupArchive {
  const BackupArchive({required this.manifest, required this.covers});

  final BackupManifest manifest;

  /// Cover bytes keyed `<bookId>.<ext>`; the zip stores them under `covers/`.
  final Map<String, Uint8List> covers;
}

/// Reads the current library into a backup, including archived books.
Future<BackupArchive> captureBackup({
  required db.AppDatabase db,
  required SharedPreferences prefs,
  required String appVersion,
  DateTime? now,
}) async {
  final books = await db.select(db.books).get();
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
    final value = encodeBackupPreference(prefs, key);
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

/// The local rows a merge is planned against.
class LocalBackupState {
  const LocalBackupState({
    required this.books,
    required this.bookmarks,
    required this.highlights,
    required this.readingSessions,
    required this.collections,
    required this.collectionBooks,
    required this.prefs,
  });

  final List<db.BookRow> books;
  final List<db.Bookmark> bookmarks;
  final List<db.HighlightRow> highlights;
  final List<db.ReadingSession> readingSessions;
  final List<db.Collection> collections;
  final List<db.CollectionBook> collectionBooks;
  final Map<String, String> prefs;
}

/// What a merge would write, computed without touching the database.
class BackupMergePlan {
  const BackupMergePlan({
    required this.booksToInsert,
    required this.booksToUpdate,
    required this.bookmarksToInsert,
    required this.highlightsToInsert,
    required this.sessionsToInsert,
    required this.collectionsToInsert,
    required this.collectionBooksToInsert,
    required this.prefsToApply,
  });

  final List<db.BookRow> booksToInsert;
  final List<db.BookRow> booksToUpdate;
  final List<db.Bookmark> bookmarksToInsert;
  final List<db.HighlightRow> highlightsToInsert;
  final List<db.ReadingSession> sessionsToInsert;
  final List<db.Collection> collectionsToInsert;
  final List<db.CollectionBook> collectionBooksToInsert;
  final Map<String, String> prefsToApply;
}

/// Plans a merge that only ever adds or advances, never destroys.
///
/// Books are matched by id first, then by normalised path. A path shared by
/// more than one local book is treated as no match, so a restore can never
/// write into an arbitrary book. Legacy manifests that parked books in the
/// retired hidden tier import them like any other book.
BackupMergePlan planBackupMerge({
  required LocalBackupState local,
  required BackupManifest manifest,
}) {
  final localById = {for (final b in local.books) b.id: b};
  final localByPath = <String, List<db.BookRow>>{};
  for (final book in local.books) {
    (localByPath[_normalise(book.path)] ??= []).add(book);
  }

  final idMap = <String, String>{};
  final booksToInsert = <db.BookRow>[];
  final booksToUpdate = <db.BookRow>[];

  for (final json in manifest.books) {
    // Older builds stored the hidden tier as tier value 2, which the
    // two-value enum can no longer decode.
    final rawTier = json['archiveTier'];
    final tier = rawTier is int && rawTier >= 2 ? 1 : rawTier;
    if (tier != rawTier) json['archiveTier'] = tier;
    final backup = db.BookRow.fromJson(json);

    final match =
        localById[backup.id] ?? _only(localByPath[_normalise(backup.path)]);

    if (match == null) {
      booksToInsert.add(
        backup.copyWith(
          archiveTier: ArchiveTier.none,
          archivedAt: 0,
          coverPath: const Value(null),
        ),
      );
      idMap[backup.id] = backup.id;
    } else {
      booksToUpdate.add(_mergeBook(match, backup));
      idMap[backup.id] = match.id;
    }
  }

  final bookmarkIds = {for (final b in local.bookmarks) b.id};
  final bookmarksToInsert = <db.Bookmark>[];
  for (final json in manifest.bookmarks) {
    final row = db.Bookmark.fromJson(json);
    final target = idMap[row.bookId];
    if (target == null || !bookmarkIds.add(row.id)) continue;
    bookmarksToInsert.add(row.copyWith(bookId: target));
  }

  final highlightIds = {for (final h in local.highlights) h.id};
  final highlightsToInsert = <db.HighlightRow>[];
  for (final json in manifest.highlights) {
    final row = db.HighlightRow.fromJson(json);
    final target = idMap[row.bookId];
    if (target == null || !highlightIds.add(row.id)) continue;
    highlightsToInsert.add(row.copyWith(bookId: target));
  }

  final sessionKeys = {
    for (final s in local.readingSessions) '${s.bookId}|${s.startedAt}',
  };
  final sessionsToInsert = <db.ReadingSession>[];
  for (final json in manifest.readingSessions) {
    final row = db.ReadingSession.fromJson(json);
    final target = idMap[row.bookId];
    if (target == null || !sessionKeys.add('$target|${row.startedAt}')) {
      continue;
    }
    sessionsToInsert.add(row.copyWith(bookId: target));
  }

  final collectionIds = {for (final c in local.collections) c.id};
  final collectionsToInsert = <db.Collection>[];
  for (final json in manifest.collections) {
    final row = db.Collection.fromJson(json);
    if (!collectionIds.add(row.id)) continue;
    collectionsToInsert.add(row);
  }

  final linkKeys = {
    for (final l in local.collectionBooks) '${l.collectionId}|${l.bookId}',
  };
  final collectionBooksToInsert = <db.CollectionBook>[];
  for (final json in manifest.collectionBooks) {
    final row = db.CollectionBook.fromJson(json);
    final target = idMap[row.bookId];
    if (target == null) continue;
    if (!collectionIds.contains(row.collectionId)) continue;
    if (!linkKeys.add('${row.collectionId}|$target')) continue;
    collectionBooksToInsert.add(row.copyWith(bookId: target));
  }

  return BackupMergePlan(
    booksToInsert: booksToInsert,
    booksToUpdate: booksToUpdate,
    bookmarksToInsert: bookmarksToInsert,
    highlightsToInsert: highlightsToInsert,
    sessionsToInsert: sessionsToInsert,
    collectionsToInsert: collectionsToInsert,
    collectionBooksToInsert: collectionBooksToInsert,
    prefsToApply: {
      for (final entry in manifest.prefs.entries)
        if (!local.prefs.containsKey(entry.key)) entry.key: entry.value,
    },
  );
}

String _normalise(String path) => p.basename(path).toLowerCase();

db.BookRow? _only(List<db.BookRow>? rows) =>
    rows != null && rows.length == 1 ? rows.single : null;

/// Never rewinds progress and never overwrites a non-empty local value.
db.BookRow _mergeBook(db.BookRow local, db.BookRow backup) {
  final advance = backup.lastReadAt > local.lastReadAt;
  return local.copyWith(
    progress: advance ? backup.progress : null,
    lastChapter: advance ? backup.lastChapter : null,
    lastOffset: advance ? backup.lastOffset : null,
    lastReadAt: advance ? backup.lastReadAt : null,
    title: local.title.isEmpty ? backup.title : null,
    author: local.author.isEmpty ? backup.author : null,
    description: Value(local.description ?? backup.description),
    genre: Value(local.genre ?? backup.genre),
    seriesName: Value(local.seriesName ?? backup.seriesName),
    seriesIndex: Value(local.seriesIndex ?? backup.seriesIndex),
    publisher: Value(local.publisher ?? backup.publisher),
    isbn: Value(local.isbn ?? backup.isbn),
    language: Value(local.language ?? backup.language),
    review: Value(local.review ?? backup.review),
    annotation: Value(local.annotation ?? backup.annotation),
    publicationDate: Value(local.publicationDate ?? backup.publicationDate),
    rights: Value(local.rights ?? backup.rights),
    type: Value(local.type ?? backup.type),
    source: Value(local.source ?? backup.source),
    titleSort: Value(local.titleSort ?? backup.titleSort),
    authorSort: Value(local.authorSort ?? backup.authorSort),
    fileSize: Value(local.fileSize ?? backup.fileSize),
    mtimeMs: Value(local.mtimeMs ?? backup.mtimeMs),
    coverPath: Value(
      local.coverPath != null && File(local.coverPath!).existsSync()
          ? local.coverPath
          : null,
    ),
  );
}

/// What a completed import wrote.
class BackupImportResult {
  const BackupImportResult({
    required this.booksAdded,
    required this.booksMerged,
    required this.bookmarks,
    required this.highlights,
    required this.readingSessions,
    required this.collections,
  });

  final int booksAdded;
  final int booksMerged;
  final int bookmarks;
  final int highlights;
  final int readingSessions;
  final int collections;

  /// e.g. "Restored 3 books, 5 highlights"; zero parts are omitted.
  String get summary {
    final parts = <String>[
      if (booksAdded + booksMerged > 0)
        _count(booksAdded + booksMerged, 'book'),
      if (highlights > 0) _count(highlights, 'highlight'),
      if (bookmarks > 0) _count(bookmarks, 'bookmark'),
      if (readingSessions > 0) _count(readingSessions, 'session'),
      if (collections > 0) _count(collections, 'collection'),
    ];
    return parts.isEmpty
        ? 'Nothing to restore'
        : 'Restored ${parts.join(', ')}';
  }
}

String _count(int count, String noun) => '$count $noun${count == 1 ? '' : 's'}';

/// Writes a planned merge and its preferences.
///
/// The database work is one transaction, so a failure leaves nothing behind.
/// Covers are written first, outside the transaction, and only for books the
/// plan touches; an entry for an unknown id is ignored.
Future<BackupImportResult> applyBackupMerge({
  required db.AppDatabase db,
  required SharedPreferences prefs,
  required BackupMergePlan plan,
  Map<String, Uint8List> covers = const {},
  Directory? coversDirectory,
}) async {
  final writtenCovers = await _writeCovers(
    plan: plan,
    covers: covers,
    directory: coversDirectory,
  );

  await db.transaction(() async {
    for (final row in plan.booksToInsert) {
      await db
          .into(db.books)
          .insert(row.copyWith(coverPath: Value(writtenCovers[row.id])));
    }
    for (final row in plan.booksToUpdate) {
      await db
          .update(db.books)
          .replace(
            row.copyWith(
              coverPath: Value(writtenCovers[row.id] ?? row.coverPath),
            ),
          );
    }
    for (final row in plan.bookmarksToInsert) {
      await db.into(db.bookmarks).insert(row);
    }
    for (final row in plan.highlightsToInsert) {
      await db.into(db.highlights).insert(row);
    }
    for (final row in plan.sessionsToInsert) {
      await db
          .into(db.readingSessions)
          .insert(
            ReadingSessionsCompanion.insert(
              bookId: row.bookId,
              startedAt: row.startedAt,
              endedAt: Value(row.endedAt),
              pages: Value(row.pages),
            ),
          );
    }
    for (final row in plan.collectionsToInsert) {
      await db.into(db.collections).insert(row);
    }
    for (final row in plan.collectionBooksToInsert) {
      await db
          .into(db.collectionBooks)
          .insert(
            CollectionBooksCompanion.insert(
              collectionId: row.collectionId,
              bookId: row.bookId,
              addedAt: row.addedAt,
              sortPosition: Value(row.sortPosition),
            ),
          );
    }
  });

  for (final entry in plan.prefsToApply.entries) {
    await applyBackupPreference(prefs, entry.key, entry.value);
  }

  return BackupImportResult(
    booksAdded: plan.booksToInsert.length,
    booksMerged: plan.booksToUpdate.length,
    bookmarks: plan.bookmarksToInsert.length,
    highlights: plan.highlightsToInsert.length,
    readingSessions: plan.sessionsToInsert.length,
    collections: plan.collectionsToInsert.length,
  );
}

Future<Map<String, String>> _writeCovers({
  required BackupMergePlan plan,
  required Map<String, Uint8List> covers,
  required Directory? directory,
}) async {
  if (covers.isEmpty) return const {};

  final wanted = {
    for (final book in plan.booksToInsert) book.id,
    for (final book in plan.booksToUpdate) book.id,
  };
  final dir = directory ?? await _coversDirectory();
  await dir.create(recursive: true);

  final written = <String, String>{};
  for (final entry in covers.entries) {
    final dot = entry.key.lastIndexOf('.');
    final bookId = dot < 0 ? entry.key : entry.key.substring(0, dot);
    if (!wanted.contains(bookId)) continue;
    final extension = dot < 0 ? '' : entry.key.substring(dot);
    final file = File(p.join(dir.path, '$bookId$extension'));
    await file.writeAsBytes(entry.value);
    written[bookId] = file.path;
  }
  return written;
}

Future<Directory> _coversDirectory() async {
  final docs = await getApplicationDocumentsDirectory();
  return Directory(p.join(docs.path, 'burrow_covers'));
}

/// Reads every row a merge could touch, plus the backup-eligible preferences.
Future<LocalBackupState> readLocalBackupState({
  required db.AppDatabase db,
  required SharedPreferences prefs,
}) async {
  final localPrefs = <String, String>{};
  for (final key in backupPreferenceKeys) {
    final value = encodeBackupPreference(prefs, key);
    if (value != null) localPrefs[key] = value;
  }

  return LocalBackupState(
    books: await db.select(db.books).get(),
    bookmarks: await db.select(db.bookmarks).get(),
    highlights: await db.select(db.highlights).get(),
    readingSessions: await db.select(db.readingSessions).get(),
    collections: await db.select(db.collections).get(),
    collectionBooks: await db.select(db.collectionBooks).get(),
    prefs: localPrefs,
  );
}
