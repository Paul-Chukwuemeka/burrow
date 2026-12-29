// lib/src/models/concept.dart
// Forked for Burrow: Wiktionary-sense model (tagged glosses, no domain category).

import '../enums/speech_part.dart';
import 'package:meta/meta.dart';

/// A dictionary sense: one headword entry's meaning under one part of speech.
///
/// Obtain instances via [Lexicor.lookup] — do not instantiate directly.
abstract class Concept {
  /// The part of speech for this sense (e.g. noun, verb).
  SpeechPart get part;

  /// The gloss (definition text), or `null` when the package was initialised
  /// without definitions (the default).
  String? get definition;

  /// Usage/register tags for this sense, e.g. `["archaic", "dated"]`.
  /// Empty when the sense has no tags.
  List<String> get tags;

  /// An example sentence for this sense, when the database provides one.
  /// `null` in v1 (the core build ships no examples).
  String? get example;
}

/// Internal implementation of [Concept] that carries the database word id.
///
/// Not exported from `lexicor.dart`. Only the lookup service creates instances.
@internal
@immutable
class ConceptImpl implements Concept {
  /// Owning `words.word_id` — used to retrieve related synonyms/antonyms.
  final int wordId;

  @override
  final SpeechPart part;

  @override
  final String? definition;

  @override
  final List<String> tags;

  @override
  final String? example;

  const ConceptImpl({
    required this.wordId,
    required this.part,
    this.definition,
    this.tags = const <String>[],
    this.example,
  });

  @override
  String toString() {
    final defPreview = definition != null
        ? ', def: "${definition!.substring(0, definition!.length.clamp(0, 40))}…"'
        : '';
    return 'Concept(wordId: $wordId, pos: ${part.label}, tags: $tags$defPreview)';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConceptImpl &&
          runtimeType == other.runtimeType &&
          wordId == other.wordId &&
          part == other.part &&
          definition == other.definition &&
          example == other.example &&
          tags.length == other.tags.length &&
          _listEquals(tags, other.tags);

  static bool _listEquals(List<String> a, List<String> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(wordId, part, definition, example, Object.hashAll(tags));
}
