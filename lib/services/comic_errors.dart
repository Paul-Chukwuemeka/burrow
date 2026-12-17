/// Typed comic-open/read failures shared by the Rust bridge adapter and the UI.
///
/// The Rust FFI stringifies errors for compatibility, so the adapter parses
/// stable prefixes into a [ComicException]. It implements [FormatException] so
/// existing callers that treat unreadable archives as format failures keep
/// working, while the reader can name the exact engine limit that failed and
/// decide whether re-linking the file could possibly help.
enum ComicErrorKind {
  notFound,
  invalidArchive,
  passwordRequired,
  limitArchive,
  limitPage,
  limitMetadata,
  limitWorkspace,
  limitStorage,
  cancelled,
  io,
  other,
}

class ComicException implements FormatException {
  const ComicException({
    required this.kind,
    required this.message,
    this.engineDetail,
  });

  final ComicErrorKind kind;

  @override
  final String message;

  /// The original engine text, when different from [message].
  final String? engineDetail;

  @override
  String? get source => null;

  @override
  int? get offset => null;

  bool get canRelink => kind == ComicErrorKind.notFound;

  bool get isLimit =>
      kind == ComicErrorKind.limitArchive ||
      kind == ComicErrorKind.limitPage ||
      kind == ComicErrorKind.limitMetadata ||
      kind == ComicErrorKind.limitWorkspace ||
      kind == ComicErrorKind.limitStorage;

  /// Parses a raw FFI error string (or an existing exception) into a typed
  /// failure. Legacy eager-path messages are recognised too.
  factory ComicException.parse(Object error) {
    if (error is ComicException) return error;
    final raw = error is FormatException ? error.message : error.toString();
    final text = raw.trim();
    String detail() {
      final colon = text.indexOf(':');
      if (colon < 0) return text;
      return text.substring(colon + 1).trim();
    }

    if (text.startsWith('NOT_FOUND:')) {
      return ComicException(
        kind: ComicErrorKind.notFound,
        message: 'File not found',
        engineDetail: text,
      );
    }
    if (text.startsWith('INVALID_ARCHIVE:')) {
      final d = detail();
      return ComicException(
        kind: ComicErrorKind.invalidArchive,
        message: d.isEmpty ? 'Not a valid comic archive' : d,
        engineDetail: text,
      );
    }
    if (text.startsWith('PASSWORD_REQUIRED:')) {
      final d = detail();
      return ComicException(
        kind: ComicErrorKind.passwordRequired,
        message: d.isEmpty
            ? 'This comic is password-protected or encrypted.'
            : d,
        engineDetail: text,
      );
    }
    if (text.startsWith('LIMIT_PAGE:')) {
      return ComicException(
        kind: ComicErrorKind.limitPage,
        message: detail(),
        engineDetail: text,
      );
    }
    if (text.startsWith('LIMIT_ARCHIVE:')) {
      return ComicException(
        kind: ComicErrorKind.limitArchive,
        message: detail(),
        engineDetail: text,
      );
    }
    if (text.startsWith('LIMIT_METADATA:')) {
      return ComicException(
        kind: ComicErrorKind.limitMetadata,
        message: detail(),
        engineDetail: text,
      );
    }
    if (text.startsWith('LIMIT_WORKSPACE:')) {
      return ComicException(
        kind: ComicErrorKind.limitWorkspace,
        message: detail(),
        engineDetail: text,
      );
    }
    if (text.startsWith('LIMIT_STORAGE:')) {
      return ComicException(
        kind: ComicErrorKind.limitStorage,
        message: detail(),
        engineDetail: text,
      );
    }
    if (text.startsWith('CANCELLED:')) {
      return ComicException(
        kind: ComicErrorKind.cancelled,
        message: detail().isEmpty ? 'Cancelled' : detail(),
        engineDetail: text,
      );
    }
    if (text.startsWith('COMIC_ERROR:')) {
      return ComicException(
        kind: ComicErrorKind.io,
        message: detail(),
        engineDetail: text,
      );
    }

    final lower = text.toLowerCase();
    if (lower.contains('no such file') ||
        lower.contains('not found') ||
        lower.contains('os error 2') ||
        lower.contains('cannot open')) {
      return ComicException(
        kind: ComicErrorKind.notFound,
        message: text,
        engineDetail: text,
      );
    }
    if (lower.contains('password') ||
        lower.contains('encrypted') ||
        lower.contains('encrypted header')) {
      return ComicException(
        kind: ComicErrorKind.passwordRequired,
        message: text,
        engineDetail: text,
      );
    }
    if (lower.contains('file too large') ||
        lower.contains('decompressed size exceeds') ||
        lower.contains('too many entries') ||
        lower.contains('too many pages')) {
      return ComicException(
        kind: ComicErrorKind.limitArchive,
        message: text,
        engineDetail: text,
      );
    }
    if (lower.contains('no images found') ||
        lower.contains('not a valid') ||
        lower.contains('failed to extract') ||
        lower.contains('unsupported')) {
      return ComicException(
        kind: ComicErrorKind.invalidArchive,
        message: text,
        engineDetail: text,
      );
    }
    return ComicException(
      kind: ComicErrorKind.other,
      message: text.isEmpty ? 'Could not open this comic.' : text,
      engineDetail: text,
    );
  }

  @override
  String toString() => message;
}
