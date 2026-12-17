import 'dart:io';

import 'package:path/path.dart' as p;

/// Moves archived book files into the app's archive directory and back again.
///
/// Configured once at startup alongside import storage. When unconfigured
/// (unit tests that do not touch disk), the move calls are no-ops and the
/// library only flips its archive flags, matching the legacy behavior.
abstract final class ArchiveStorage {
  static String? _archiveDir;

  static String? get archiveDir => _archiveDir;

  static void configure({required String archiveDir}) {
    _archiveDir = p.normalize(archiveDir);
  }

  static void reset() {
    _archiveDir = null;
  }

  /// Moves [path] into the archive directory. Returns the new path, or null
  /// when storage is unconfigured, the file is missing, or it is already in
  /// the archive directory.
  static String? moveToArchive(String path) {
    final dir = _archiveDir;
    if (dir == null) return null;
    final source = p.normalize(path);
    if (!File(source).existsSync()) return null;
    if (p.isWithin(dir, source)) return null;
    try {
      Directory(dir).createSync(recursive: true);
      final target = _uniqueTarget(dir, p.basename(source));
      _moveFile(source, target);
      return target;
    } on FileSystemException {
      return null;
    }
  }

  /// Moves an archived file back to [originalPath]. Returns the restored path,
  /// or null when the archived file is missing or cannot be moved.
  ///
  /// If [originalPath] is occupied, a numbered sibling name is used instead of
  /// overwriting the existing file.
  static String? moveBack(String archivedPath, String originalPath) {
    final source = p.normalize(archivedPath);
    if (!File(source).existsSync()) return null;
    final original = p.normalize(originalPath);
    final dir = p.dirname(original);
    try {
      Directory(dir).createSync(recursive: true);
      final target = _uniqueTarget(dir, p.basename(original));
      _moveFile(source, target);
      return target;
    } on FileSystemException {
      return null;
    }
  }

  static String _uniqueTarget(String dir, String name) {
    var target = p.join(dir, name);
    if (FileSystemEntity.typeSync(target) == FileSystemEntityType.notFound) {
      return target;
    }
    final stem = p.basenameWithoutExtension(name);
    final ext = p.extension(name);
    var n = 1;
    while (FileSystemEntity.typeSync(target) != FileSystemEntityType.notFound) {
      target = p.join(dir, '$stem ($n)$ext');
      n++;
    }
    return target;
  }

  static void _moveFile(String source, String target) {
    try {
      File(source).renameSync(target);
    } on FileSystemException {
      File(source).copySync(target);
      File(source).deleteSync();
    }
  }
}
