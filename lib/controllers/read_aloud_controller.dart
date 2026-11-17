import 'package:flutter/foundation.dart';

/// A sentence range within a chapter body. Offsets are UTF-16 offsets, matching
/// Dart strings and the reader's paginator/highlight locators.
@immutable
class SpokenSentence {
  const SpokenSentence({
    required this.start,
    required this.end,
    required this.text,
  });

  final int start;
  final int end;
  final String text;
}

/// Splits reader text into speakable, non-empty sentences while preserving the
/// source offsets required to paint the spoken range.
List<SpokenSentence> spokenSentences(String text, {int startOffset = 0}) {
  // Android TTS imposes a per-utterance input limit. Keep below its documented
  // maximum so prose without terminal punctuation (poetry, OCR, headings) is
  // still readable. This is UTF-16 length, matching both Dart offsets and TTS.
  const maxUtteranceLength = 3500;
  final start = startOffset.clamp(0, text.length);
  final result = <SpokenSentence>[];
  var cursor = start;
  final boundary = RegExp(r'[.!?]+(?:[\"”’)]*)?(?=\s|$)');

  void add(int end) {
    var trimmedStart = cursor;
    var trimmedEnd = end;
    while (trimmedStart < trimmedEnd && text[trimmedStart].trim().isEmpty) {
      trimmedStart++;
    }
    while (trimmedEnd > trimmedStart && text[trimmedEnd - 1].trim().isEmpty) {
      trimmedEnd--;
    }
    while (trimmedStart < trimmedEnd) {
      var chunkEnd = (trimmedStart + maxUtteranceLength).clamp(
        trimmedStart,
        trimmedEnd,
      );
      if (chunkEnd < trimmedEnd) {
        // Prefer a word boundary, but do not strand a very long word.
        var wordEnd = chunkEnd;
        while (wordEnd > trimmedStart && text[wordEnd - 1].trim().isNotEmpty) {
          wordEnd--;
        }
        if (wordEnd > trimmedStart) chunkEnd = wordEnd;
        // Never split a UTF-16 surrogate pair when a single word is long.
        if (chunkEnd < trimmedEnd &&
            chunkEnd > trimmedStart &&
            _splitsSurrogatePair(text, chunkEnd)) {
          chunkEnd--;
        }
      }
      result.add(
        SpokenSentence(
          start: trimmedStart,
          end: chunkEnd,
          text: text.substring(trimmedStart, chunkEnd),
        ),
      );
      trimmedStart = chunkEnd;
      while (trimmedStart < trimmedEnd && text[trimmedStart].trim().isEmpty) {
        trimmedStart++;
      }
    }
  }

  for (final match in boundary.allMatches(text, start)) {
    add(match.end);
    cursor = match.end;
  }
  add(text.length);
  return result;
}

bool _splitsSurrogatePair(String text, int offset) {
  if (offset <= 0 || offset >= text.length) return false;
  final before = text.codeUnitAt(offset - 1);
  final after = text.codeUnitAt(offset);
  return before >= 0xD800 &&
      before <= 0xDBFF &&
      after >= 0xDC00 &&
      after <= 0xDFFF;
}

enum ReadAloudStatus { idle, playing, stopped, completed }

/// Platform-neutral queue state. The Android bridge will drive [advance] when
/// each queued utterance completes, and the reader listens to repaint ranges.
class ReadAloudController extends ChangeNotifier {
  List<SpokenSentence> _queue = const [];
  int _index = -1;
  ReadAloudStatus _status = ReadAloudStatus.idle;

  ReadAloudStatus get status => _status;
  SpokenSentence? get current =>
      _index >= 0 && _index < _queue.length ? _queue[_index] : null;
  bool get isPlaying => _status == ReadAloudStatus.playing;
  bool get isStopped => _status == ReadAloudStatus.stopped;

  void start(String chapterText, {int startOffset = 0}) {
    _queue = spokenSentences(chapterText, startOffset: startOffset);
    _index = _queue.isEmpty ? -1 : 0;
    _status = _queue.isEmpty
        ? ReadAloudStatus.completed
        : ReadAloudStatus.playing;
    notifyListeners();
  }

  void stop() {
    if (!isPlaying) return;
    _status = ReadAloudStatus.stopped;
    notifyListeners();
  }

  void resume() {
    if (!isStopped) return;
    _status = ReadAloudStatus.playing;
    notifyListeners();
  }

  void advance() {
    if (!isPlaying) return;
    if (_index + 1 >= _queue.length) {
      _index = -1;
      _status = ReadAloudStatus.completed;
    } else {
      _index++;
    }
    notifyListeners();
  }

  bool moveBy(int sentences) {
    if (_queue.isEmpty || sentences == 0) return false;
    final target = (_index + sentences).clamp(0, _queue.length - 1);
    if (target == _index) return false;
    _index = target;
    _status = ReadAloudStatus.playing;
    notifyListeners();
    return true;
  }

  void clear() {
    if (_status == ReadAloudStatus.idle) return;
    _queue = const [];
    _index = -1;
    _status = ReadAloudStatus.idle;
    notifyListeners();
  }
}
