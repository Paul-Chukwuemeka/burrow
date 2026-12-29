// lib/src/core/wiktionary_lookup.dart
// Forked for Burrow: the actual Wiktionary-schema queries behind Lexicor.
//
// Candidate ordering (the sheet's UX contract):
//   1. Form-resolved base words go FIRST (query is an inflected copy whose
//      base word differs from the query string), then direct headword
//      matches; both blocks sorted by (posOrder, word_id).
//   2. Senses gathered in candidate order, deduped by lowercase gloss,
//      capped at 8 per POS group and 25 across the result.

import 'package:lexicor/src/enums/speech_part.dart';
import 'package:lexicor/src/models/concept.dart';
import 'package:lexicor/src/results/lookup_result.dart';
import 'package:lexicor/src/schema.dart';
import 'package:sqlite3/sqlite3.dart';

class WiktionaryLookup {
  final Database _db;
  final bool _withDefinitions;

  /// Insertion-ordered LRU cache: lookup → result, newest inserted last.
  final Map<String, LookupResult> _cache = {};

  static const int maxCacheEntries = 128;

  WiktionaryLookup(this._db, {required bool withDefinitions})
      : _withDefinitions = withDefinitions;

  LookupResult lookup(String query) {
    if (query.trim().isEmpty) {
      return LookupResult(
        query: query,
        resolvedForms: [query],
        concepts: const [],
      );
    }
    // Cache is keyed case-insensitively so "Word" and "word" share slot;
    // the result still carries the query exactly as typed.
    final cacheKey = query.toLowerCase();
    final cached = _cache.remove(cacheKey);
    if (cached != null) {
      // true LRU: a hit moves the entry to the most-recent slot
      _cache[cacheKey] = cached;
      return cached;
    }
    final result = _compute(query);
    _cache[cacheKey] = result;
    while (_cache.length > maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    return result;
  }

  LookupResult _compute(String query) {
    final queryLower = query.toLowerCase();
    final baseWords = <String>[];
    final basePos = <String>{};
    final candidates = <({int wordId, String pos})>[];

    // Form-resolved block (base words of an inflected query).
    final baseRows = _db.select(
      'SELECT f.word_id AS f_id, w.word AS base, w.pos AS pos '
      'FROM forms f JOIN words w ON w.word_id = f.word_id '
      'WHERE f.form = ? COLLATE NOCASE',
      [query],
    );
    for (final row in baseRows) {
      final posId = Schema.posFromWiki(row['pos'] as String).id;
      candidates.add((wordId: row['f_id'] as int, pos: posId));
      basePos.add(posId);
      final base = (row['base'] as String).toLowerCase();
      if (base != queryLower) baseWords.add(base);
    }
    candidates.addAll(_directRows(query));

    if (candidates.isEmpty) {
      return LookupResult(
        query: query,
        resolvedForms: [query],
        concepts: const [],
      );
    }

    final resultSenseList = _gatherSenses(
      queryLower,
      _orderByPosThenId(candidates, basePos),
    );
    return LookupResult(
      query: query,
      resolvedForms: [query, ...baseWords.toSet()],
      concepts: resultSenseList,
    );
  }

  /// Direct headword matches for [query].
  List<({int wordId, String pos})> _directRows(String query) {
    final rows = _db.select(
      'SELECT word_id, pos FROM words WHERE word = ? COLLATE NOCASE',
      [query],
    );
    return [
      for (final row in rows)
        (
          wordId: row['word_id'] as int,
          pos: Schema.posFromWiki(row['pos'] as String).id,
        ),
    ];
  }

  /// Entries whose FIRST sense gloss is a form-of/abbreviation pointer
  /// ("Alternative form of …", "simple past …", "abbreviation of …") rank
  /// after entries with real glosses inside their pos group: an obsolete
  /// base word must not hijack a common headword.
  static final RegExp _pointerPrefix = RegExp(
    r'^(alternative form|alternative spelling|alternative typography|'
    r'letter-case form|simple past|past participle|past tense|past indicative|'
    r'present participle|present tense|plural of|singular of|'
    r'comparative (of|degree)|superlative|inflection of|'
    r'abbreviation of|initialism of|contraction of|misconstruction of)',
    caseSensitive: false,
  );

  bool _isPointerEntry(int wordId) {
    final first = _db.select(
      'SELECT gloss FROM senses WHERE word_id = ? '
      'ORDER BY sense_ordinal LIMIT 1',
      [wordId],
    );
    if (first.isEmpty) return false;
    return _pointerPrefix.hasMatch((first.first['gloss'] as String).trim());
  }

  int _senseCount(int wordId) {
    final rows = _db.select(
      'SELECT COUNT(*) AS n FROM senses WHERE word_id = ?',
      [wordId],
    );
    return rows.first['n'] as int;
  }

  List<({int wordId, String pos})> _orderByPosThenId(
    List<({int wordId, String pos})> rows,
    Set<String> basePos,
  ) {
    // Precompute once: the comparator runs O(n log n) times and up to ~15
    // candidates are re-ranked on every lookup.
    final rank = <int, ({bool pointer, int senses})>{
      for (final r in rows)
        r.wordId: (
          pointer: _isPointerEntry(r.wordId),
          senses: _senseCount(r.wordId),
        ),
    };
    final sorted = [...rows];
    sorted.sort((a, b) {
      final ra = rank[a.wordId]!;
      final rb = rank[b.wordId]!;
      // Groups (pos ids) that the base word resolves into rank first: the
      // query is primarily an inflection of that base.
      final aBase = basePos.contains(a.pos) ? 0 : 1;
      final bBase = basePos.contains(b.pos) ? 0 : 1;
      if (aBase != bBase) return aBase.compareTo(bBase);
      final aOrd = Schema.posOrder[a.pos] ?? Schema.posOrder['other']!;
      final bOrd = Schema.posOrder[b.pos] ?? Schema.posOrder['other']!;
      if (aOrd != bOrd) return aOrd.compareTo(bOrd);
      if (ra.pointer != rb.pointer) {
        return (ra.pointer ? 1 : 0).compareTo(rb.pointer ? 1 : 0);
      }
      // Among same-pos real entries, the word with more senses (the common
      // word) outranks a 1-sense obsolete cousin regardless of id order.
      final nCompare = rb.senses.compareTo(ra.senses);
      if (nCompare != 0) return nCompare;
      return a.wordId.compareTo(b.wordId);
    });
    return sorted;
  }

  List<Concept> _gatherSenses(
    String queryLower,
    List<({int wordId, String pos})> candidates,
  ) {
    final concepts = <Concept>[];
    final seenGlosses = <String>{};
    final perGroupCount = <String, int>{};
    var total = 0;

    for (final candidate in candidates) {
      if (total >= Schema.maxSensesTotal) break;
      final senseRows = _db.select(
        'SELECT tags, gloss FROM senses WHERE word_id = ? '
        'ORDER BY sense_ordinal',
        [candidate.wordId],
      );
      final part = SpeechPart.fromId(candidate.pos);
      for (final row in senseRows) {
        if (total >= Schema.maxSensesTotal) break;
        final gloss = (row['gloss'] as String).trim();
        if (gloss.isEmpty || gloss.toLowerCase() == queryLower) continue;
        if (!seenGlosses.add(gloss.toLowerCase())) continue;
        final groupCount = perGroupCount[candidate.pos] ?? 0;
        if (groupCount >= Schema.maxSensesPerGroup) continue;
        perGroupCount[candidate.pos] = groupCount + 1;
        concepts.add(
          ConceptImpl(
            wordId: candidate.wordId,
            part: part,
            definition: _withDefinitions ? gloss : null,
            tags: (row['tags'] as String)
                .split(',')
                .map((t) => t.trim())
                .where((t) => t.isNotEmpty)
                .toList(),
          ),
        );
        total++;
      }
    }
    return concepts;
  }

  /// Related rows for [concept]'s word entry: synonyms first, antonyms after,
  /// capped at [Schema.maxSynonyms] combined.
  List<String> synonyms(Concept concept) {
    if (concept is! ConceptImpl) return const [];
    final rows = _db.select(
      'SELECT kind, word FROM related WHERE word_id = ?',
      [concept.wordId],
    );
    final synonyms = <String>[];
    final antonyms = <String>[];
    for (final row in rows) {
      final word = row['word'] as String;
      (row['kind'] as String) == 'synonym'
          ? synonyms.add(word)
          : antonyms.add(word);
    }
    final combined = <String>[];
    combined.addAll(synonyms.take(Schema.maxSynonyms));
    combined.addAll(
      antonyms.take(Schema.maxSynonyms - combined.length),
    );
    return combined;
  }

  /// Example sentences for [concept]; v1 core builds ship no examples.
  List<String> examples(Concept concept) =>
      concept.example == null ? const <String>[] : [concept.example!];

  /// Closes the engine: clears the cache and releases the database handle.
  void close() {
    _cache.clear();
    _db.close();
  }
}
