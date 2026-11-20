import 'package:flutter/services.dart';

import 'package:burrow/models/neural_voice.dart';

abstract interface class ReadAloudEngine {
  Future<bool> speak({required String text, required String utteranceId});
  Future<void> stop();
  Future<bool> setRate(double rate);
  Future<bool> setPitch(double pitch);
  Future<List<ReadAloudVoice>> listVoices();
  Future<bool> setVoice(String? voiceName);
  Future<void> setMediaMetadata({
    required String title,
    required String author,
    required String chapter,
    String? coverPath,
  });
  void Function(String utteranceId)? get onUtteranceCompleted;
  set onUtteranceCompleted(void Function(String utteranceId)? callback);
  void Function(String utteranceId)? get onUtteranceError;
  set onUtteranceError(void Function(String utteranceId)? callback);
  void Function()? get onPlaybackStopped;
  set onPlaybackStopped(void Function()? callback);
  void Function()? get onPlaybackResumed;
  set onPlaybackResumed(void Function()? callback);
  void Function(int sentences)? get onSkipRequested;
  set onSkipRequested(void Function(int sentences)? callback);

  /// Fired when the native service switches engine, for example because the
  /// neural model failed. The argument is `paradee`, `piper` or `system`.
  void Function(String engine)? get onEngineChanged;
  set onEngineChanged(void Function(String engine)? callback);

  /// Fired once when the native side finds no usable TTS engine. After this,
  /// playback attempts clear instead of failing silently.
  void Function()? get onTtsUnavailable;
  set onTtsUnavailable(void Function()? callback);
  void dispose();
}

/// An installed Android system TTS voice.
class ReadAloudVoice {
  const ReadAloudVoice({
    required this.name,
    required this.label,
    this.engine = ReadAloudEngineKind.system,
    this.downloaded = false,
  });

  final String name;
  final String label;
  final ReadAloudEngineKind engine;
  final bool downloaded;

  factory ReadAloudVoice.fromJson(Map<Object?, Object?> json) => ReadAloudVoice(
    name: json['name'] as String,
    label: json['label'] as String? ?? json['name'] as String,
    engine: switch (json['engine']) {
      'neural' => ReadAloudEngineKind.neural,
      _ => ReadAloudEngineKind.system,
    },
    downloaded: json['downloaded'] as bool? ?? false,
  );
}

/// Minimal Android system-TTS bridge. The reader owns the sentence queue, so
/// this bridge reports utterance completion rather than Android text offsets.
class ReadAloudPlatform implements ReadAloudEngine {
  ReadAloudPlatform({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('burrow/read_aloud') {
    _channel.setMethodCallHandler(_handleCall);
  }

  final MethodChannel _channel;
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
  }) async =>
      await _channel.invokeMethod<bool>('speak', {
        'text': text,
        'utteranceId': utteranceId,
      }) ??
      false;

  @override
  Future<void> stop() => _channel.invokeMethod<void>('stop');

  @override
  Future<bool> setRate(double rate) async =>
      await _channel.invokeMethod<bool>('setRate', {'rate': rate}) ?? false;

  @override
  Future<bool> setPitch(double pitch) async =>
      await _channel.invokeMethod<bool>('setPitch', {'pitch': pitch}) ?? false;

  @override
  Future<List<ReadAloudVoice>> listVoices() async {
    final voices = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'listVoices',
    );
    return voices?.map(ReadAloudVoice.fromJson).toList() ?? const [];
  }

  @override
  Future<bool> setVoice(String? voiceName) async =>
      await _channel.invokeMethod<bool>('setVoice', {'voiceName': voiceName}) ??
      false;

  @override
  Future<void> setMediaMetadata({
    required String title,
    required String author,
    required String chapter,
    String? coverPath,
  }) => _channel.invokeMethod<void>('setMediaMetadata', {
    'title': title,
    'author': author,
    'chapter': chapter,
    'coverPath': coverPath,
  });

  Future<void> _handleCall(MethodCall call) async {
    switch (call.method) {
      case 'utteranceCompleted':
        final utteranceId = call.arguments as String?;
        if (utteranceId != null) onUtteranceCompleted?.call(utteranceId);
      case 'utteranceError':
        final utteranceId = call.arguments as String?;
        if (utteranceId != null) onUtteranceError?.call(utteranceId);
      case 'playbackStopped':
        onPlaybackStopped?.call();
      case 'playbackResumed':
        onPlaybackResumed?.call();
      case 'skipRequested':
        final sentences = call.arguments as int?;
        if (sentences != null) onSkipRequested?.call(sentences);
      case 'ttsUnavailable':
        onTtsUnavailable?.call();
      case 'engineChanged':
        final engine = call.arguments as String?;
        if (engine != null) onEngineChanged?.call(engine);
    }
  }

  @override
  void dispose() => _channel.setMethodCallHandler(null);
}
