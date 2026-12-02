import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/book.dart';
import '../utils/file_fingerprint.dart';
import 'library_service.dart';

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
    if (pathList.isNotEmpty && roots.isNotEmpty && dest != null) {
      try {
        pathList = await persistEphemeralFiles(
          pathList,
          ephemeralRoots: roots,
          destinationDir: dest,
        );
      } catch (_) {
        // Fall back to importing the source paths as-is.
      }
    }
    final total = pathList.length;

    // Bulk insert: one transaction and one notification for the whole batch.
    final (added, errors) = await library.importFilesFast(
      pathList,
      onProgress: onProgress,
    );

    for (final error in errors) {
      if (error is FormatException) {
        onFormatError?.call(error);
      } else {
        onError?.call(error);
      }
    }

    onProgress?.call(total, total);
    return (added, errors.length);
  }

  /// Copies every file that lives under one of [ephemeralRoots] into
  /// [destinationDir] and returns the resulting import paths. Files outside
  /// the ephemeral roots are returned unchanged; files whose copy fails keep
  /// their original path so the importer reports them normally.
  static Future<List<String>> persistEphemeralFiles(
    Iterable<String> paths, {
    required List<String> ephemeralRoots,
    required String destinationDir,
  }) async {
    final roots = [
      for (final root in ephemeralRoots)
        if (root.isNotEmpty) p.normalize(root),
    ];
    final out = <String>[];
    for (final path in paths) {
      final inside = roots.any((root) => p.isWithin(root, path));
      if (!inside) {
        out.add(path);
        continue;
      }
      try {
        out.add(await _copyToDestination(path, destinationDir));
      } catch (_) {
        out.add(path);
      }
    }
    return out;
  }

  static Future<String> _copyToDestination(String path, String dir) async {
    final source = File(path);
    final stat = source.statSync();
    if (stat.type == FileSystemEntityType.notFound ||
        stat.type == FileSystemEntityType.directory) {
      return path;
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
    await source.copy(target);
    return target;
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
