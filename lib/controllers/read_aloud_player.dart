import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/read_aloud_platform.dart';
import 'read_aloud_controller.dart';

/// Coordinates the reader-owned sentence queue with one Android utterance at a
/// time. A generation-stamped ID makes late callbacks after stop harmless.
class ReadAloudPlayer extends ChangeNotifier {
  ReadAloudPlayer({required ReadAloudEngine engine})
    : _primary = engine,
      _active = engine {
    _bind(_active);
    _controller.addListener(notifyListeners);
  }

  final ReadAloudEngine _primary;
  final ReadAloudEngine _active;
  final ReadAloudController _controller = ReadAloudController();
  int _generation = 0;
  bool _starting = false;
  bool _ttsUnavailable = false;

  ReadAloudStatus get status => _controller.status;
  SpokenSentence? get current => _controller.current;
  bool get isPlaying => _controller.isPlaying;
  bool get isStopped => _controller.isStopped;

  /// Set when the native side reports no usable TTS engine. UI shows the
  /// message once, then calls [acknowledgeUnavailable].
  bool get ttsUnavailable => _ttsUnavailable;

  /// Clears [ttsUnavailable] after the UI has reported it.
  void acknowledgeUnavailable() {
    if (!_ttsUnavailable) return;
    _ttsUnavailable = false;
    notifyListeners();
  }

  Future<List<ReadAloudVoice>> listVoices() => _primary.listVoices();

  Future<bool> setVoice(String? voiceName) => _primary.setVoice(voiceName);

  Future<void> setMediaMetadata({
    required String title,
    required String author,
    required String chapter,
    String? coverPath,
  }) => _primary.setMediaMetadata(
    title: title,
    author: author,
    chapter: chapter,
    coverPath: coverPath,
  );

  Future<void> start(
    String chapterText, {
    required int startOffset,
    double rate = 1.0,
    double pitch = 1.0,
  }) async {
    final generation = ++_generation;
    _starting = true;
    _ttsUnavailable = false;
    try {
      // Only interrupt the engine when speech may actually be running. A
      // blind stop would cold-start the foreground service just to tear it
      // down again, flashing a notification on first use.
      if (isPlaying) await _active.stop();
      if (generation != _generation) return;
      await _active.setRate(rate);
      if (generation != _generation) return;
      await _active.setPitch(pitch);
      if (generation != _generation) return;
      _controller.start(chapterText, startOffset: startOffset);
      await _speakCurrent(generation);
    } finally {
      if (generation == _generation) _starting = false;
    }
  }

  /// Stops native speech but retains the current sentence for [resume].
  Future<void> stop() async {
    if (!isPlaying && !_starting) return;
    final generation = ++_generation;
    _starting = false;
    if (isPlaying) _controller.stop();
    await _active.stop();
    if (generation != _generation) return;
  }

  Future<void> resume() async {
    if (!isStopped) return;
    _controller.resume();
    await _speakCurrent(_generation);
  }

  Future<void> clear() async {
    _generation++;
    _controller.clear();
    await _active.stop();
  }

  /// Applies reader-settings changes to the engine for the next utterance.
  ///
  /// The Android side stores rate/pitch/voice per utterance, so a live tweak
  /// lands when the current sentence finishes — the queue is untouched.
  /// Safe on a cleared player: the engine just records the values.
  Future<void> applySettings({double? rate, double? pitch}) async {
    if (rate != null) await _active.setRate(rate);
    if (pitch != null) await _active.setPitch(pitch);
  }

  Future<void> skipBySentence(int sentences) async {
    if (!isPlaying || sentences == 0) return;
    final generation = ++_generation;
    await _active.stop();
    if (generation != _generation || !_controller.moveBy(sentences)) return;
    await _speakCurrent(generation);
  }

  Future<void> _speakCurrent(int generation) async {
    if (generation != _generation) return;
    final sentence = current;
    if (sentence == null || !isPlaying) return;
    final id = 'burrow-$generation-${sentence.start}';
    final accepted = await _active.speak(text: sentence.text, utteranceId: id);
    if (!accepted && generation == _generation && isPlaying) {
      _controller.clear();
    }
  }

  void _onUtteranceCompleted(String utteranceId) {
    if (!utteranceId.startsWith('burrow-$_generation-') || !isPlaying) return;
    _controller.advance();
    if (current == null) {
      // Android keeps a foreground notification until explicitly stopped.
      // End it as soon as the chapter's final sentence has completed.
      unawaited(_active.stop());
    } else {
      unawaited(_speakCurrent(_generation));
    }
  }

  void _onUtteranceError(String utteranceId) {
    if (!utteranceId.startsWith('burrow-$_generation-') || !isPlaying) return;
    _generation++;
    _controller.clear();
    unawaited(_active.stop());
  }

  void _onTtsUnavailable() {
    _generation++;
    _starting = false;
    _ttsUnavailable = true;
    _controller.clear();
    unawaited(_active.stop());
    notifyListeners();
  }

  void _onPlaybackStopped() {
    // A media-session pause retains its native utterance and Dart sentence.
    // This lets the notification Resume action stay in sync with highlighting.
    if (isPlaying) _controller.stop();
  }

  void _onPlaybackResumed() {
    if (isStopped) _controller.resume();
  }

  void _bind(ReadAloudEngine engine) {
    engine.onUtteranceCompleted = _onUtteranceCompleted;
    engine.onUtteranceError = _onUtteranceError;
    engine.onPlaybackStopped = _onPlaybackStopped;
    engine.onPlaybackResumed = _onPlaybackResumed;
    engine.onSkipRequested = skipBySentence;
    engine.onTtsUnavailable = _onTtsUnavailable;
  }

  void _unbind(ReadAloudEngine engine) {
    engine.onUtteranceCompleted = null;
    engine.onUtteranceError = null;
    engine.onPlaybackStopped = null;
    engine.onPlaybackResumed = null;
    engine.onSkipRequested = null;
    engine.onTtsUnavailable = null;
  }

  @override
  void dispose() {
    _generation++;
    _controller.removeListener(notifyListeners);
    _controller.dispose();
    _unbind(_active);
    _primary.dispose();
    super.dispose();
  }
}
