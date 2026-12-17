import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/book.dart';
import '../utils/file_fingerprint.dart';
import 'import_path_map.dart';
import 'library_service.dart';

/// A picked file could not be written into durable app storage (for example,
/// the device is out of space). Callers surface [message] without adding a
/// library entry that points at the temporary picker cache.
class BookImportException implements IOException {
  const BookImportException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => message;
}

/// Shared book-import pipeline used by the library screen and the onboarding
/// flow so "import what we found" stays in one place.
///
/// Books already in the library are skipped silently; unreadable files are
/// counted as failures and reported via the optional error callbacks so each
/// caller can surface them in its own UI.
abstract final class BookImporter {
  /// Where ephemeral files live and where they must be persisted. Set once at
  /// app startup via [configureEphemeralStorage]. Left unset in tests, which
  /// keeps the pipeline free of path_provider calls — those never complete
  /// inside a testWidgets FakeAsync zone and would hang every scan test.
  static List<String> _ephemeralRoots = const [];
  static String? _destinationDir;

  /// Registers the app cache dirs (where file_picker stages picked files on
  /// Android) and the permanent directory imports must be copied into. When
  /// unset, imports reference their source paths directly, which is the
  /// historical behavior and causes the "storage unavailable" banner once the
  /// OS clears the cache.
  static void configureEphemeralStorage({
    required List<String> ephemeralRoots,
    required String destinationDir,
  }) {
    _ephemeralRoots = [
      for (final root in ephemeralRoots)
        if (root.isNotEmpty) p.normalize(root),
    ];
    _destinationDir = destinationDir;
  }

  static void resetEphemeralStorage() {
    _ephemeralRoots = const [];
    _destinationDir = null;
  }

  /// Imports every [paths], returning the newly added books and how many files
  /// could not be read.
  ///
  /// Files living under an ephemeral root are first copied into permanent app
  /// storage so the library never references a path the OS may wipe at any
  /// time. [ephemeralRoots] and [destinationDir] override the configured
  /// values; they exist for tests.
  static Future<(List<Book> added, int failed)> importPaths(
    LibraryService library,
    Iterable<String> paths, {
    void Function(FormatException error)? onFormatError,
    void Function(Object error)? onError,
    void Function(int completed, int total)? onProgress,
    List<String>? ephemeralRoots,
    String? destinationDir,
  }) async {
    var pathList = paths.toList();
    final roots = ephemeralRoots ?? _ephemeralRoots;
    final dest = destinationDir ?? _destinationDir;
    final failures = <Object>[];
    if (pathList.isNotEmpty && roots.isNotEmpty && dest != null) {
      final persisted = await _persistEphemeralFilesChecked(
        pathList,
        ephemeralRoots: roots,
        destinationDir: dest,
      );
      pathList = persisted.paths;
      failures.addAll(persisted.errors);
    }
    final total = pathList.length + failures.length;

    // Bulk insert: one transaction and one notification for the whole batch.
    final (added, errors) = await library.importFilesFast(
      pathList,
      onProgress: onProgress,
    );

    for (final error in failures) {
      onError?.call(error);
    }
    for (final error in errors) {
      if (error is FormatException) {
        onFormatError?.call(error);
      } else {
        onError?.call(error);
      }
    }

    onProgress?.call(total, total);
    return (added, errors.length + failures.length);
  }

  /// Copies every file that lives under one of [ephemeralRoots] into
  /// [destinationDir] and returns the resulting import paths. Files outside
  /// the ephemeral roots are returned unchanged; a failed copy throws
  /// [BookImportException] so callers never reference a temporary copy.
  static Future<List<String>> persistEphemeralFiles(
    Iterable<String> paths, {
    required List<String> ephemeralRoots,
    required String destinationDir,
  }) async {
    final result = await _persistEphemeralFilesChecked(
      paths,
      ephemeralRoots: ephemeralRoots,
      destinationDir: destinationDir,
    );
    if (result.errors.isNotEmpty) {
      final first = result.errors.first;
      if (first is BookImportException) throw first;
      throw BookImportException('Could not save the picked file', cause: first);
    }
    return result.paths;
  }

  /// Persists one picked file using the app-wide configured storage.
  ///
  /// Returns [path] unchanged when durable import storage is not configured or
  /// when the file lives outside the picker cache. Throws
  /// [BookImportException] when the durable copy fails, so callers can report
  /// the failure instead of pointing a library entry at a temporary copy.
  static Future<String> persistPickedPath(String path) async {
    final roots = _ephemeralRoots;
    final dest = _destinationDir;
    if (roots.isEmpty || dest == null) return path;
    final result = await _persistEphemeralFilesChecked(
      [path],
      ephemeralRoots: roots,
      destinationDir: dest,
    );
    if (result.errors.isNotEmpty) {
      final first = result.errors.first;
      if (first is BookImportException) throw first;
      throw BookImportException('Could not save the picked file', cause: first);
    }
    return result.paths.first;
  }

  static Future<({List<String> paths, List<Object> errors})>
  _persistEphemeralFilesChecked(
    Iterable<String> paths, {
    required List<String> ephemeralRoots,
    required String destinationDir,
  }) async {
    final roots = [
      for (final root in ephemeralRoots)
        if (root.isNotEmpty) p.normalize(root),
    ];
    final out = <String>[];
    final errors = <Object>[];
    for (final path in paths) {
      final normalized = p.normalize(path);
      final inside = roots.any((root) => p.isWithin(root, normalized));
      if (!inside) {
        out.add(path);
        continue;
      }
      try {
        final target = await _copyToDestination(path, destinationDir);
        ImportPathMap.record(path, target);
        out.add(target);
        if (_isPickerCachePath(normalized, roots)) {
          await _removePickerCopy(path);
        }
      } catch (error) {
        if (error is BookImportException) {
          errors.add(error);
        } else {
          errors.add(
            BookImportException(
              _storageMessage(path, error),
              cause: error,
            ),
          );
        }
      }
    }
    return (paths: out, errors: errors);
  }

  static bool _isPickerCachePath(String normalizedPath, List<String> roots) {
    final parts = p.split(normalizedPath);
    for (var i = 0; i + 1 < parts.length; i++) {
      if (parts[i] == 'cache' && parts[i + 1] == 'file_picker') return true;
    }
    // Tests and custom roots may use the picker root itself; only remove when
    // the file is demonstrably inside a configured ephemeral root.
    return roots.any(
      (root) =>
          p.basename(root) == 'file_picker' && p.isWithin(root, normalizedPath),
    );
  }

  static Future<void> _removePickerCopy(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
      // Prune now-empty picker subdirectories, stopping at `file_picker`.
      var dir = file.parent;
      while (dir.existsSync() && dir.listSync().isEmpty) {
        final name = p.basename(dir.path);
        try {
          await dir.delete();
        } catch (_) {
          break;
        }
        if (name == 'file_picker') break;
        dir = dir.parent;
      }
    } catch (_) {
      // Removing the temporary copy is best-effort; the durable copy exists.
    }
  }

  static String _storageMessage(String path, Object error) {
    final text = error.toString().toLowerCase();
    final outOfSpace = text.contains('no space left') ||
        text.contains('enospc') ||
        text.contains('disk full') ||
        text.contains('error 28');
    final name = p.basename(path);
    if (outOfSpace) {
      return 'Not enough storage to import "$name". Free some space and try again.';
    }
    return 'Could not save "$name" to app storage. Check free space and try again.';
  }

  static Future<String> _copyToDestination(String path, String dir) async {
    final source = File(path);
    final stat = source.statSync();
    if (stat.type == FileSystemEntityType.notFound ||
        stat.type == FileSystemEntityType.directory) {
      throw BookImportException(
        'Could not read "${p.basename(path)}" from the picker cache.',
      );
    }
    await Directory(dir).create(recursive: true);
    final stem = p.basenameWithoutExtension(path);
    final ext = p.extension(path);
    var target = p.join(dir, '$stem$ext');
    // Re-picking the same file stages another cache copy under a new path.
    // Reuse the permanent copy when its bytes match so the library can skip
    // it as a duplicate and app storage does not grow a " (1)" twin.
    if (File(target).existsSync()) {
      final existing = File(target).lengthSync();
      if (existing == stat.size &&
          fileFingerprint(target, size: existing) ==
              fileFingerprint(path, size: stat.size)) {
        return target;
      }
    }
    var n = 1;
    while (File(target).existsSync()) {
      target = p.join(dir, '$stem ($n)$ext');
      n++;
    }
    // Copy to a sibling temporary file first so an interrupted import never
    // publishes a truncated book at the durable path.
    final part = File(
      p.join(
        dir,
        '.${p.basename(target)}.importing-'
        '${DateTime.now().microsecondsSinceEpoch}',
      ),
    );
    try {
      await source.copy(part.path);
      final copied = await part.length();
      if (copied != stat.size) {
        throw BookImportException(
          'Import of "${p.basename(path)}" was interrupted before it finished.',
        );
      }
      await part.rename(target);
      return target;
    } on BookImportException {
      await _deleteQuietly(part);
      rethrow;
    } catch (error) {
      await _deleteQuietly(part);
      if (error is FileSystemException) {
        final code = error.osError?.errorCode;
        final text = error.toString().toLowerCase();
        if (code == 28 ||
            text.contains('no space left') ||
            text.contains('enospc')) {
          throw BookImportException(
            _storageMessage(path, error),
            cause: error,
          );
        }
      }
      throw BookImportException(
        _storageMessage(path, error),
        cause: error,
      );
    }
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// Runs [scan], imports every result and returns the scan paths alongside
  /// the outcome so callers can distinguish "nothing found" from failures.
  static Future<(List<String> paths, List<Book> added, int failed)> runScan(
    LibraryService library,
    Future<List<String>> scan, {
    void Function(FormatException error)? onFormatError,
    void Function(Object error)? onError,
    void Function(int completed, int total)? onProgress,
    void Function(int pathCount)? onScanComplete,
  }) async {
    final paths = await scan;
    onScanComplete?.call(paths.length);
    final (added, failed) = await importPaths(
      library,
      paths,
      onFormatError: onFormatError,
      onError: onError,
      onProgress: onProgress,
    );
    return (paths, added, failed);
  }
}
