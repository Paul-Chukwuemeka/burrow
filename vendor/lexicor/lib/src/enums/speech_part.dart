// lib/src/enums/speech_part.dart
// Forked for Burrow: POS enum extended to the kaikki.org Wiktionary POS set.

/// Part of speech stored in the dictionary database.
///
/// Each value maps to the raw `pos` id used by kaikki.org/wiktextract data
/// (the id stored in the `words.pos` column) plus a human-friendly label.
enum SpeechPart {
  /// Words that name things (e.g. "car", "city", "happiness").
  noun('noun', 'noun'),

  /// Action or state words (e.g. "run", "be", "think").
  verb('verb', 'verb'),

  /// Words that describe qualities or attributes (e.g. "big", "happy").
  adjective('adj', 'adjective'),

  /// Words that modify verbs, adjectives, or other adverbs (e.g. "quickly").
  adverb('adv', 'adverb'),

  /// Proper names — people, places, organisations ("Tokyo", "Kubernetes").
  properName('name', 'proper noun'),

  phrase('phrase', 'phrase'),

  prepositionalPhrase('prep_phrase', 'prepositional phrase'),

  adverbialPhrase('adv_phrase', 'adverbial phrase'),

  pronoun('pron', 'pronoun'),

  preposition('prep', 'preposition'),

  determiner('det', 'determiner'),

  conjunction('conj', 'conjunction'),

  interjection('intj', 'interjection'),

  numeral('num', 'numeral'),

  particle('particle', 'particle'),

  contraction('contraction', 'contraction'),

  proverb('proverb', 'proverb'),

  prefix('prefix', 'prefix'),

  suffix('suffix', 'suffix'),

  postposition('postp', 'postposition'),

  /// Fallback for ids this build does not special-case.
  other('other', 'other'),
  ;

  /// The raw POS id stored in the database (kaikki.org `pos` column).
  final String id;

  /// A human-readable label.
  final String label;

  const SpeechPart(this.id, this.label);

  static final Map<String, SpeechPart> _byId = {
    for (var part in SpeechPart.values) part.id: part,
  };

  /// Look up the enum by its database id.
  ///
  /// Unknown ids map to [SpeechPart.other] instead of throwing.
  static SpeechPart fromId(String id) => _byId[id] ?? other;

  /// Convenience: accept dynamic DB values and convert.
  static SpeechPart fromDbValue(dynamic dbValue) {
    if (dbValue == null) return other;
    return fromId(dbValue.toString());
  }

  @override
  String toString() => 'PartOfSpeech(label: $label)';
}
