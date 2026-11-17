import 'package:burrow/controllers/read_aloud_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('spokenSentences', () {
    test('preserves source offsets while trimming whitespace', () {
      final sentences = spokenSentences('  First sentence.  Second one!  ');

      expect(sentences.map((s) => s.text), ['First sentence.', 'Second one!']);
      expect(sentences.map((s) => (s.start, s.end)), [(2, 17), (19, 30)]);
    });

    test('starts at the requested reader offset', () {
      final sentences = spokenSentences('One. Two. Three.', startOffset: 5);

      expect(sentences.map((s) => s.text), ['Two.', 'Three.']);
      expect(sentences.first.start, 5);
    });

    test('caps a punctuation-free passage into TTS-safe chunks', () {
      final text = List.filled(900, 'word').join(' ');
      final sentences = spokenSentences(text);

      expect(sentences, hasLength(greaterThan(1)));
      expect(sentences.every((s) => s.text.length <= 3500), isTrue);
      expect(sentences.first.start, 0);
      expect(sentences.last.end, text.length);
    });
  });

  group('ReadAloudController', () {
    test('moves sentence-by-sentence and completes at chapter end', () {
      final controller = ReadAloudController();
      controller.start('One. Two.');

      expect(controller.status, ReadAloudStatus.playing);
      expect(controller.current!.text, 'One.');
      controller.advance();
      expect(controller.current!.text, 'Two.');
      controller.advance();
      expect(controller.status, ReadAloudStatus.completed);
      expect(controller.current, isNull);
    });

    test('stop and resume retain the current sentence', () {
      final controller = ReadAloudController()..start('One. Two.');
      controller.stop();
      expect(controller.status, ReadAloudStatus.stopped);
      controller.resume();
      expect(controller.status, ReadAloudStatus.playing);
      expect(controller.current!.text, 'One.');
    });

    test('sentence skip clamps at the chapter boundaries', () {
      final controller = ReadAloudController()..start('One. Two. Three.');

      expect(controller.moveBy(1), isTrue);
      expect(controller.current!.text, 'Two.');
      expect(controller.moveBy(99), isTrue);
      expect(controller.current!.text, 'Three.');
      expect(controller.moveBy(1), isFalse);
      expect(controller.moveBy(-99), isTrue);
      expect(controller.current!.text, 'One.');
    });
  });
}
