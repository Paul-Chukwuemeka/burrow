import '../services/read_aloud_platform.dart';

/// Locales offered ahead of the rest so the picker shows a mix of languages
/// and regions instead of ten variants of one voice.
const commonReadAloudLocales = [
  'en-US',
  'en-GB',
  'es-ES',
  'es-US',
  'fr-FR',
  'de-DE',
  'it-IT',
  'pt-BR',
  'ja-JP',
  'ko-KR',
  'zh-CN',
  'hi-IN',
  'ru-RU',
  'ar-SA',
  'nl-NL',
  'pl-PL',
  'tr-TR',
  'sv-SE',
];

/// Picks up to [limit] voices, spreading the first choices across common
/// locales and filling any remaining slots from the rest of the list.
List<ReadAloudVoice> selectCommonVoices(
  List<ReadAloudVoice> voices, {
  int limit = 10,
}) {
  if (voices.length <= limit) return List.of(voices);

  final byLocale = <String, List<ReadAloudVoice>>{};
  for (final voice in voices) {
    final locale = _localeOf(voice);
    if (locale == null) continue;
    byLocale.putIfAbsent(locale, () => []).add(voice);
  }

  final picked = <ReadAloudVoice>[];
  final seen = <String>{};
  void add(ReadAloudVoice voice) {
    if (seen.add(voice.name)) picked.add(voice);
  }

  for (final locale in commonReadAloudLocales) {
    final candidates = byLocale[locale];
    if (candidates == null || candidates.isEmpty) continue;
    add(candidates.first);
    if (picked.length == limit) return picked;
  }
  for (final candidates in byLocale.values) {
    if (picked.length == limit) break;
    add(candidates.first);
  }
  for (final voice in voices) {
    if (picked.length == limit) break;
    add(voice);
  }
  return picked;
}

String? _localeOf(ReadAloudVoice voice) {
  final match = RegExp(
    r'\b([a-zA-Z]{2,3})[-_]([a-zA-Z]{2,4})\b',
  ).firstMatch(voice.name);
  if (match == null) return null;
  return '${match.group(1)!.toLowerCase()}-${match.group(2)!.toUpperCase()}';
}
