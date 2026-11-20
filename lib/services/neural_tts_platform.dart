import 'package:flutter/services.dart';

import 'package:burrow/models/neural_voice.dart';

/// The Android `burrow/neural_tts` channel. Downloads and playback live in the
/// foreground service; Dart only lists voices and asks the service to fetch
/// or remove a model.
class NeuralTtsPlatform {
  NeuralTtsPlatform({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('burrow/neural_tts');

  final MethodChannel _channel;

  Future<List<NeuralVoice>> listVoices() async {
    final voices = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'listVoices',
    );
    return voices?.map(NeuralVoice.fromJson).toList() ?? const [];
  }

  Future<bool> downloadVoice(String id) async =>
      await _channel.invokeMethod<bool>('downloadVoice', {'id': id}) ?? false;

  Future<bool> deleteVoice(String id) async =>
      await _channel.invokeMethod<bool>('deleteVoice', {'id': id}) ?? false;

  Future<ReadAloudEngineKind> activeEngine() async {
    final engine = await _channel.invokeMethod<String>('activeEngine');
    return switch (engine) {
      'paradee' || 'piper' => ReadAloudEngineKind.neural,
      _ => ReadAloudEngineKind.system,
    };
  }
}
