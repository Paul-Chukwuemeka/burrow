// lib/lexicor.dart
//
/// Lexicor
///
/// Forked for Burrow: rewritten storage layer against the Wiktionary
/// (kaikki.org) schema. Public re-exports for the package.
library;

// Export the main engine
export 'src/core/lexicor.dart';

// Export the schema constants
export 'src/schema.dart';

// Export the part-of-speech enum
export 'src/enums/speech_part.dart';

// Export models
export 'src/models/concept.dart';

// Export results
export 'src/results/lookup_result.dart';
