import 'package:path/path.dart' as p;

import '../models/book.dart';

/// Finds the missing book a newly seen file belongs to.
///
/// The exact pass compares size, mtime and format: an untouched file still
/// matches even if it was renamed. Only when that finds *nothing* — typically
/// because the file was copied between devices and its mtime changed — does a
/// fallback pass compare the file name, which survives copying, plus format
/// and size when the book recorded one.
///
/// An exact fingerprint shared by more than one book is ambiguity and returns
/// null without consulting the name, as before. Every pass returns an id only
/// when exactly one candidate matches: a plausible guess is worse than asking
/// the user to locate the file.
String? findRelinkCandidate({
  required int size,
  required int mtimeMs,
  required BookFormat format,
  required String fileName,
  required List<Book> missing,
}) {
  final exact = _matches(
    missing,
    (b) =>
        b.fileSize != null &&
        b.mtimeMs != null &&
        b.fileSize == size &&
        b.mtimeMs == mtimeMs &&
        b.format == format,
  );
  if (exact.length > 1) return null;
  if (exact.length == 1) return exact.single.id;

  final name = p.basename(fileName).toLowerCase();
  final named = _matches(
    missing,
    (b) =>
        b.format == format &&
        (b.fileSize == null || b.fileSize == size) &&
        p.basename(b.path).toLowerCase() == name,
  );
  return named.length == 1 ? named.single.id : null;
}

List<Book> _matches(List<Book> missing, bool Function(Book) test) => [
  for (final b in missing)
    if (test(b)) b,
];
