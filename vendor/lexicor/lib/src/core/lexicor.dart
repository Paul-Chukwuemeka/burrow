// lib/src/core/lexicor.dart
// Forked for Burrow: Wiktionary engine front-end. The heavy lifting lives in
// `wiktionary_lookup.dart`; this facade keeps the public API stable.

import 'package:lexicor/src/core/wiktionary_lookup.dart';
import 'package:lexicor/src/models/concept.dart';
import 'package:lexicor/src/results/lookup_result.dart';
import 'package:sqlite3/sqlite3.dart';

/// Entry point of the dictionary engine.
///
/// Open a database built by the kaikki.org→SQLite importer, then call
/// [lookup] for reader-facing word definitions.
class Lexicor {
  final WiktionaryLookup _lookup;

  Lexicor._(this._lookup);

  /// Initialises the engine against [customPath], the on-disk SQLite file.
  ///
  /// [withDefinitions] enables gloss text on returned [Concept]s; with it off
  /// the engine runs in lightweight (no definitions) mode.
  ///
  /// Core builds ship no bundled asset, so [customPath] is required.
  static Future<Lexicor> init({
    String? customPath,
    bool withDefinitions = false,
  }) async {
    if (customPath == null) {
      throw ArgumentError(
        'Lexicor.init needs customPath: the Wiktionary database has no '
        'bundled asset in core builds (it is downloaded by the app).',
      );
    }
    final db = sqlite3.open(customPath);
    final engine = WiktionaryLookup(db, withDefinitions: withDefinitions);
    return Lexicor._(engine);
  }

  /// Looks up [word], resolving inflected forms via the `forms` table.
  /// Synchronous; results are served from a bounded LRU cache.
  LookupResult lookup(String word) => _lookup.lookup(word);

  /// Related synonyms/antonyms for [concept]'s word entry.
  List<String> synonyms(Concept concept) => _lookup.synonyms(concept);

  /// Example sentences for [concept] (empty in v1 — core builds ship none).
  List<String> examples(Concept concept) => _lookup.examples(concept);

  /// Closes the engine and releases resources.
  void close() {
    _lookup.close();
  }
}
