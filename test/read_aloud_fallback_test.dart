import 'package:burrow/controllers/read_aloud_player.dart';
import 'package:burrow/models/neural_voice.dart';
import 'package:burrow/services/read_aloud_platform.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeEngine implements ReadAloudEngine {
  final spoken = <String>[];
  final fail = false;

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
  Future<bool> speak({required String text, required String utteranceId}) async {
    spoken.add(text);
    if (fail) onUtteranceError?.call(utteranceId);
    return true;
  }

  @override
  Future<void> stop() async {}

  @override
  Future<bool> setRate(double rate) async => true;

  @override
  Future<bool> setPitch(double pitch) async => true;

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

class _FailingEngine extends _FakeEngine {
  @override
  final fail = true;
}

void main() {
  test('neural failure switches to the system voice and reports it', () async {
    final neural = _FailingEngine();
    final system = _FakeEngine();
    final player = ReadAloudPlayer(engine: neural, fallback: system);
    addTearDown(player.dispose);

    await player.start('One.', startOffset: 0);
    await Future<void>.delayed(Duration.zero);

    expect(player.activeEngine, ReadAloudEngineKind.system);
    expect(player.fallbackMessage, isNotNull);
    expect(system.spoken, isNotEmpty);
  });

  test('without a fallback a neural error still clears the queue', () async {
    final neural = _FailingEngine();
    final player = ReadAloudPlayer(engine: neural);
    addTearDown(player.dispose);

    await player.start('One.', startOffset: 0);

    expect(player.activeEngine, ReadAloudEngineKind.system);
    expect(player.current, isNull);
  });
}
