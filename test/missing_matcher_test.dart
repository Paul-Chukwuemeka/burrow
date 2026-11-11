import 'package:burrow/models/book.dart';
import 'package:burrow/services/missing_matcher.dart';
import 'package:flutter_test/flutter_test.dart';

Book _m(
  String id, {
  int? size,
  int? mtime,
  BookFormat f = BookFormat.epub,
  String name = 'book.epub',
}) => Book(
  id: id,
  title: id,
  author: '',
  path: '/gone/$name',
  format: f,
  addedAt: 1,
  fileSize: size,
  mtimeMs: mtime,
);

void main() {
  test('exact single match returns id', () {
    final missing = [_m('a', size: 10, mtime: 100)];
    expect(
      findRelinkCandidate(
        size: 10,
        mtimeMs: 100,
        format: BookFormat.epub,
        fileName: 'book.epub',
        missing: missing,
      ),
      'a',
    );
  });
  test('duplicate fingerprint returns null', () {
    final missing = [
      _m('a', size: 10, mtime: 100, name: 'a.epub'),
      _m('b', size: 10, mtime: 100, name: 'b.epub'),
    ];
    expect(
      findRelinkCandidate(
        size: 10,
        mtimeMs: 100,
        format: BookFormat.epub,
        fileName: 'a.epub',
        missing: missing,
      ),
      isNull,
    );
  });
  test('format mismatch returns null', () {
    final missing = [_m('a', size: 10, mtime: 100, f: BookFormat.pdf)];
    expect(
      findRelinkCandidate(
        size: 10,
        mtimeMs: 100,
        format: BookFormat.epub,
        fileName: 'book.epub',
        missing: missing,
      ),
      isNull,
    );
  });
  test('null fingerprint never matches', () {
    final missing = [_m('a', name: 'other.epub')];
    expect(
      findRelinkCandidate(
        size: 10,
        mtimeMs: 100,
        format: BookFormat.epub,
        fileName: 'book.epub',
        missing: missing,
      ),
      isNull,
    );
  });

  test('filename fallback matches when mtime changed', () {
    final missing = [_m('a', size: 10, mtime: 100, name: 'dune.epub')];
    expect(
      findRelinkCandidate(
        size: 10,
        mtimeMs: 999,
        format: BookFormat.epub,
        fileName: 'dune.epub',
        missing: missing,
      ),
      'a',
    );
  });

  test('filename fallback is ambiguous with two identical names', () {
    final missing = [
      _m('a', size: 10, mtime: 1, name: 'book.epub'),
      _m('b', size: 10, mtime: 2, name: 'book.epub'),
    ];
    expect(
      findRelinkCandidate(
        size: 10,
        mtimeMs: 3,
        format: BookFormat.epub,
        fileName: 'book.epub',
        missing: missing,
      ),
      isNull,
    );
  });

  test('filename fallback respects format', () {
    final missing = [_m('a', size: 10, mtime: 1, name: 'x.epub')];
    expect(
      findRelinkCandidate(
        size: 10,
        mtimeMs: 2,
        format: BookFormat.pdf,
        fileName: 'x.epub',
        missing: missing,
      ),
      isNull,
    );
  });

  test('filename fallback still matches a book with no recorded size', () {
    final missing = [_m('a', name: 'fresh.epub')];
    expect(
      findRelinkCandidate(
        size: 42,
        mtimeMs: 2,
        format: BookFormat.epub,
        fileName: 'fresh.epub',
        missing: missing,
      ),
      'a',
    );
  });

  test('exact fingerprint wins before filename fallback', () {
    final missing = [
      _m('exact', size: 10, mtime: 100, name: 'one.epub'),
      _m('named', size: 10, mtime: 1, name: 'two.epub'),
    ];
    expect(
      findRelinkCandidate(
        size: 10,
        mtimeMs: 100,
        format: BookFormat.epub,
        fileName: 'two.epub',
        missing: missing,
      ),
      'exact',
    );
  });
}
