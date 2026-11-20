import 'dart:async';

import 'package:burrow/controllers/read_aloud_player.dart';
import 'package:burrow/controllers/read_aloud_controller.dart';
import 'package:burrow/services/read_aloud_platform.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeEngine implements ReadAloudEngine {
  final spoken = <({String text, String id})>[];
  final rates = <double>[];
  final pitches = <double>[];
  var stops = 0;
  @override
  void Function(String utteranceId)? onUtteranceCompleted;
  @override
  void Function(String utteranceId)? onUtteranceError;
  @override
  void Function()? onPlaybackStopped;
  @override
  void Function()? onPlaybackResumed;
  @override
  void Function(int sentences)? onSkipRequested;
  @override
  void Function()? onTtsUnavailable;
  @override
  void Function(String engine)? onEngineChanged;

  @override
  Future<bool> speak({
    required String text,
    required String utteranceId,
  }) async {
    spoken.add((text: text, id: utteranceId));
    return true;
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  @override
  Future<bool> setRate(double rate) async {
    rates.add(rate);
    return true;
  }

  @override
  Future<bool> setPitch(double pitch) async {
    pitches.add(pitch);
    return true;
  }

  @override
  Future<List<ReadAloudVoice>> listVoices() async => const [];

  @override
  Future<bool> setVoice(String? voiceName) async => true;

  @override
  Future<void> setMediaMetadata({
    required String title,
    required String author,
    required String chapter,
    String? coverPath,
  }) async {}

  @override
  void dispose() {}
}

class _DelayedStopEngine extends _FakeEngine {
  final stopGate = Completer<void>();
  bool delayStops = true;

  @override
  Future<void> stop() async {
    if (delayStops) await stopGate.future;
  }
}

void main() {
  test('speaks one sentence at a time and ignores stale completions', () async {
    final engine = _FakeEngine();
    final player = ReadAloudPlayer(engine: engine);
    await player.start('One. Two.', startOffset: 0);
    final firstId = engine.spoken.single.id;

    engine.onUtteranceCompleted!(firstId);
    await Future<void>.delayed(Duration.zero);
    expect(engine.spoken.map((item) => item.text), ['One.', 'Two.']);

    await player.stop();
    engine.onUtteranceCompleted!(firstId);
    await Future<void>.delayed(Duration.zero);
    expect(engine.spoken, hasLength(2));
    player.dispose();
  });

  test('stops its state on native error or notification stop', () async {
    final engine = _FakeEngine();
    final player = ReadAloudPlayer(engine: engine);
    await player.start('One.', startOffset: 0);
    final id = engine.spoken.single.id;

    engine.onUtteranceError!(id);
    expect(player.isPlaying, isFalse);
    await player.start('One.', startOffset: 0);
    engine.onPlaybackStopped!();
    expect(player.isPlaying, isFalse);
    player.dispose();
  });

  test('notification pause and resume retain the active sentence', () async {
    final engine = _FakeEngine();
    final player = ReadAloudPlayer(engine: engine);
    await player.start('One. Two.', startOffset: 0);

    engine.onPlaybackStopped!();
    expect(player.isStopped, isTrue);
    expect(player.current!.text, 'One.');

    engine.onPlaybackResumed!();
    expect(player.isPlaying, isTrue);
    expect(player.current!.text, 'One.');
    player.dispose();
  });

  test(
    'skips between sentences without rebuilding the chapter queue',
    () async {
      final engine = _FakeEngine();
      final player = ReadAloudPlayer(engine: engine);
      await player.start('One. Two. Three.', startOffset: 0);
      await player.skipBySentence(1);
      expect(player.current!.text, 'Two.');
      await player.skipBySentence(-1);
      expect(player.current!.text, 'One.');
      player.dispose();
    },
  );

  test('a Stop during a pending Start cannot revive playback', () async {
    final engine = _DelayedStopEngine();
    final player = ReadAloudPlayer(engine: engine);

    final starting = player.start('One.', startOffset: 0);
    final stopping = player.stop();
    engine.stopGate.complete();
    await Future.wait([starting, stopping]);

    expect(player.isPlaying, isFalse);
    expect(engine.spoken, isEmpty);
    player.dispose();
  });

  test('applySettings forwards rate and pitch for the next utterance', () async {
    final engine = _FakeEngine();
    final player = ReadAloudPlayer(engine: engine);
    await player.start('One.', startOffset: 0);

    engine.rates.clear();
    engine.pitches.clear();
    await player.applySettings(rate: 1.5, pitch: 0.8);

    expect(engine.rates, [1.5]);
    expect(engine.pitches, [0.8]);
    // A live tweak must not disturb the sentence queue.
    expect(player.current!.text, 'One.');
    player.dispose();
  });

  test('applySettings on a cleared player is a harmless no-op', () async {
    final engine = _FakeEngine();
    final player = ReadAloudPlayer(engine: engine);

    await player.applySettings(rate: 2.0, pitch: 2.0);

    expect(player.status, ReadAloudStatus.idle);
    player.dispose();
  });

  test('the final utterance stop reaches the engine', () async {
    final engine = _FakeEngine();
    final player = ReadAloudPlayer(engine: engine);
    await player.start('One.', startOffset: 0);
    final id = engine.spoken.single.id;
    engine.stops = 0;

    engine.onUtteranceCompleted!(id);
    await Future<void>.delayed(Duration.zero);

    // The chapter is over: the engine must be told to tear the foreground
    // service and its notification down, not just flip Dart state.
    expect(engine.stops, 1);
    expect(player.status, ReadAloudStatus.completed);
    player.dispose();
  });

  test('a start over an idle player never touches the engine stop', () async {
    final engine = _FakeEngine();
    final player = ReadAloudPlayer(engine: engine);

    await player.start('One.', startOffset: 0);

    expect(engine.stops, 0);
    player.dispose();
  });

  test('a TTS-unavailable report clears the queue and flags the player', () async {
    final engine = _FakeEngine();
    final player = ReadAloudPlayer(engine: engine);
    await player.start('One.', startOffset: 0);

    engine.onTtsUnavailable!();
    await Future<void>.delayed(Duration.zero);

    expect(player.ttsUnavailable, isTrue);
    expect(player.status, ReadAloudStatus.idle);
    expect(engine.stops, 1);

    player.acknowledgeUnavailable();
    expect(player.ttsUnavailable, isFalse);
    player.dispose();
  });
}
