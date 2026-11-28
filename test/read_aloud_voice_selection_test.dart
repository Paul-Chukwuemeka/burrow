import 'package:burrow/services/read_aloud_platform.dart';
import 'package:burrow/utils/read_aloud_voices.dart';
import 'package:flutter_test/flutter_test.dart';

ReadAloudVoice voice(String name) => ReadAloudVoice(name: name, label: name);

void main() {
  test('picks a spread of common locales before filling from one locale', () {
    final voices = [
      for (var i = 1; i <= 5; i++) voice('en-us-$i'),
      voice('en-gb-1'),
      voice('es-es-1'),
      voice('fr-fr-1'),
      voice('de-de-1'),
      voice('ja-jp-1'),
      voice('it-it-1'),
      voice('pt-br-1'),
    ];

    final picked = selectCommonVoices(voices, limit: 10);
    final names = picked.map((voice) => voice.name).toList();

    expect(picked.length, 10);
    expect(names, contains('en-gb-1'));
    expect(names, contains('es-es-1'));
    expect(names, contains('fr-fr-1'));
    expect(names, contains('de-de-1'));
    expect(names, contains('ja-jp-1'));
    expect(names, contains('it-it-1'));
    expect(names, contains('pt-br-1'));
    expect(names.where((name) => name.startsWith('en-us-')).length, 3);
  });

  test('picks six distinct locales when the limit is six', () {
    final voices = [
      for (var i = 1; i <= 5; i++) voice('en-us-$i'),
      voice('en-gb-1'),
      voice('es-es-1'),
      voice('fr-fr-1'),
      voice('de-de-1'),
      voice('ja-jp-1'),
      voice('it-it-1'),
    ];

    final picked = selectCommonVoices(voices, limit: 6);
    final names = picked.map((voice) => voice.name).toList();

    expect(picked.length, 6);
    expect(names, contains('en-us-1'));
    expect(names, contains('en-gb-1'));
    expect(names, contains('es-es-1'));
    expect(names, contains('fr-fr-1'));
    expect(names, contains('de-de-1'));
    expect(names, contains('it-it-1'));
  });

  test('fills from the remaining voices when locales repeat', () {
    final voices = [for (var i = 1; i <= 12; i++) voice('en-us-$i')];

    final picked = selectCommonVoices(voices, limit: 10);
    final names = picked.map((voice) => voice.name).toList();

    expect(names.first, 'en-us-1');
    expect(names.last, 'en-us-10');
    expect(names, isNot(contains('en-us-11')));
  });

  test('keeps every voice when the list is already short', () {
    final voices = [voice('en-us-1'), voice('fr-fr-1'), voice('ja-jp-1')];

    expect(selectCommonVoices(voices, limit: 10), voices);
  });
}
