// lib/src/schema.dart
// Forked for Burrow: rewritten storage layer against the Wiktionary (kaikki.org) schema.

import 'enums/speech_part.dart';

/// DDL + lookup constants for the Wiktionary-derived dictionary database.
abstract final class Schema {
  /// Creates the full storage layout. Every table is WITHOUT ROWID; the two
  /// indexes cover the lookup paths (exact word matches and sense reads).
  static const String createSql = '''
CREATE TABLE IF NOT EXISTS words (
  word_id INTEGER PRIMARY KEY,
  word TEXT NOT NULL,
  pos TEXT NOT NULL,
  rank INTEGER NOT NULL DEFAULT 0
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS ix_words_word ON words(word COLLATE NOCASE, rank);
CREATE TABLE IF NOT EXISTS senses (
  word_id INTEGER NOT NULL,
  sense_ordinal INTEGER NOT NULL,
  tags TEXT NOT NULL DEFAULT '',
  gloss TEXT NOT NULL,
  PRIMARY KEY (word_id, sense_ordinal)
) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS forms (
  form TEXT NOT NULL,
  word_id INTEGER NOT NULL,
  rank INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (form COLLATE NOCASE, word_id)
) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS related (
  word_id INTEGER NOT NULL,
  kind TEXT NOT NULL,
  word TEXT NOT NULL,
  PRIMARY KEY (word_id, kind, word COLLATE NOCASE)
) WITHOUT ROWID;
''';

  /// Max senses shown per part-of-speech group in one lookup result.
  static const int maxSensesPerGroup = 8;

  /// Max senses shown across all groups in one lookup result.
  static const int maxSensesTotal = 25;

  /// Max synonyms/antonyms attached to one entry.
  static const int maxSynonyms = 8;

  /// Display-order weight per part of speech: common senses first, names last.
  static const Map<String, int> posOrder = {
    'noun': 0,
    'verb': 1,
    'adj': 2,
    'adv': 3,
    'name': 4,
    'other': 4,
    'phrase': 4,
    'prep_phrase': 4,
    'adv_phrase': 4,
    'pron': 4,
    'prep': 4,
    'det': 4,
    'conj': 4,
    'intj': 4,
    'num': 4,
    'particle': 4,
    'contraction': 4,
    'proverb': 4,
    'prefix': 4,
    'suffix': 4,
    'postp': 4,
  };

  static const Map<String, SpeechPart> _posById = {
    'noun': SpeechPart.noun,
    'verb': SpeechPart.verb,
    'adj': SpeechPart.adjective,
    'adjective': SpeechPart.adjective,
    'adv': SpeechPart.adverb,
    'adverb': SpeechPart.adverb,
    'name': SpeechPart.properName,
    'phrase': SpeechPart.phrase,
    'prep_phrase': SpeechPart.prepositionalPhrase,
    'prepositional_phrase': SpeechPart.prepositionalPhrase,
    'adv_phrase': SpeechPart.adverbialPhrase,
    'pron': SpeechPart.pronoun,
    'prep': SpeechPart.preposition,
    'det': SpeechPart.determiner,
    'conj': SpeechPart.conjunction,
    'intj': SpeechPart.interjection,
    'num': SpeechPart.numeral,
    'particle': SpeechPart.particle,
    'contraction': SpeechPart.contraction,
    'proverb': SpeechPart.proverb,
    'prefix': SpeechPart.prefix,
    'suffix': SpeechPart.suffix,
    'postp': SpeechPart.postposition,
  };

  /// Maps a kaikki.org `pos` string to its [SpeechPart].
  ///
  /// Never throws: unknown or empty ids map to [SpeechPart.other].
  static SpeechPart posFromWiki(String wikiPos) =>
      _posById[wikiPos] ?? SpeechPart.other;
}
