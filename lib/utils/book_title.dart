import '../models/book.dart';

/// Cache for displayTitle to avoid re-running 7 regexes per access.
final Map<String, String> _displayTitleCache = <String, String>{};
const int _cacheMaxSize = 500;

/// Filename cruft stripped from imported titles before display.
///
/// Sideloading sites commonly name files like
/// `_OceanofPDF.com_The_Forever_Hero_by_John_Doe.pdf`; this removes the site
/// tokens, bracketed format tags, underscore separators and dangling glue so
/// titles read as book names.
const _siteNoise = [
  'oceanofpdf.com',
  'oceanofpdf',
  'z-lib.org',
  'z-library',
  'libgen.li',
  'libgen.is',
  'libgen.rs',
  'pdfroom.com',
  'annas-archive.org',
  'annas-archive',
  'ebookhunter.net',
  'vk.com',
];

final RegExp _siteNoiseRe = RegExp(
  _siteNoise.map(RegExp.escape).join('|'),
  caseSensitive: false,
);

/// Bracketed tags such as `[PDF]`, `(EPUB+MOBI)`, `{_r.v}`.
final RegExp _formatTagRe = RegExp(
  r'[\[\(\{]\s*[^\]\)\}]*(pdf|epub|mobi|azw|rtf|lit)[^\]\)\}]*[\]\)\}]',
  caseSensitive: false,
);

final RegExp _underscoreRe = RegExp(r'[_\uFF3F]+');
final RegExp _glueRe = RegExp(r'\s*[-–—:|]+\s*$');
final RegExp _leadGlueRe = RegExp(r'^\s*[-–—:|]+\s*');
final RegExp _spaceRunRe = RegExp(r'\s{2,}');
final RegExp _bySuffixRe = RegExp(
  r"\s+by\s+(?:[A-Z][\w.'-]*\s+){0,4}[A-Z][\w.'-]*\.?\s*$",
  caseSensitive: false,
);

/// Document extensions recognized when a full filename is passed in.
const _knownExtensions = {
  'epub',
  'pdf',
  'txt',
  'mobi',
  'azw',
  'azw3',
  'rtf',
  'doc',
  'docx',
};

/// Puts a `Last, First` author into natural `First Last` order for display.
///
/// A comma list whose first part has a space is treated as several authors,
/// because the metadata API joins multiple authors with `, `.
String displayAuthorName(String value) {
  final collapsed = value.trim().replaceAll(RegExp(r'\s+'), ' ');
  final parts = collapsed
      .split(',')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.length < 2 || parts.first.contains(' ')) return collapsed;

  final surname = parts.first;
  final given = parts.skip(1).toList();
  if (given.length > 1) {
    final suffix = given.removeLast();
    return '${given.join(' ')} $surname $suffix';
  }
  return '${given.first} $surname';
}

/// Cleans a raw filename-derived title into something presentable.
String cleanBookTitle(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return s;

  // Strip the extension when someone passed a full filename.
  final dot = s.lastIndexOf('.');
  if (dot > 0 &&
      _knownExtensions.contains(s.substring(dot + 1).toLowerCase())) {
    s = s.substring(0, dot);
  }

  // Underscores are word separators in scraped filenames; spaces first so the
  // site tokens written either way both match.
  s = s.replaceAll(_siteNoiseRe, ' ');
  s = s.replaceAll(_formatTagRe, ' ');
  s = s.replaceAll(_underscoreRe, ' ');

  // Drop "by John A. Doe" author tails only when enough title remains, and
  // only when the tail looks like a real author credit: either ≥2 name tokens
  // ("by John Doe") or filename-cruft signals that this came from a scraped
  // filename ("The_Hero_by_John"). A bare "Stand by Me" keeps its tail.
  final byMatch = _bySuffixRe.firstMatch(s);
  if (byMatch != null && byMatch.start >= 6) {
    final tail = s
        .substring(byMatch.start)
        .replaceFirst(RegExp(r'^\s+by\s+', caseSensitive: false), '')
        .trim();
    final tokenCount = tail.isEmpty ? 0 : tail.split(RegExp(r'\s+')).length;
    final hadCruft =
        _underscoreRe.hasMatch(raw) ||
        _siteNoiseRe.hasMatch(raw) ||
        _formatTagRe.hasMatch(raw);
    if (tokenCount >= 2 || hadCruft) {
      s = s.substring(0, byMatch.start);
    }
  }

  s = s
      .replaceAll(_leadGlueRe, '')
      .replaceAll(_glueRe, '')
      .replaceAll(_spaceRunRe, ' ')
      .trim()
      .replaceAll(RegExp(r'^[\W_]+|[\W_]+$'), '');

  // All-caps scraped titles are unreadable; sentence-case them.
  if (s.length > 3 && s == s.toUpperCase() && RegExp(r'[A-Z]{4}').hasMatch(s)) {
    s = s[0] + s.substring(1).toLowerCase();
  }
  return s;
}

extension BookDisplayTitle on Book {
  /// Cleaned display title; memoized to avoid re-running regex on every access.
  String get displayTitle {
    final cached = _displayTitleCache[title];
    if (cached != null) return cached;
    if (_displayTitleCache.length >= _cacheMaxSize) {
      _displayTitleCache.clear();
    }
    return _displayTitleCache[title] = cleanBookTitle(title);
  }
}
