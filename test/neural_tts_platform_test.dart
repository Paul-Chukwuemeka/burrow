import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:burrow/models/neural_voice.dart';
import 'package:burrow/services/neural_tts_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('burrow/neural_tts');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'listVoices':
          return [
            {'id': 'neural:af_heart', 'label': 'Heart (US)', 'downloaded': true},
            {'id': 'neural:am_puck', 'label': 'Puck (US)', 'downloaded': false},
          ];
        case 'downloadVoice':
          return call.arguments['id'] == 'neural:am_puck';
        case 'deleteVoice':
          return true;
        case 'activeEngine':
          return 'paradee';
        default:
          return null;
      }
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('parses the neural voice catalogue', () async {
    final platform = NeuralTtsPlatform();
    final voices = await platform.listVoices();
    expect(voices.map((voice) => voice.id), contains('neural:af_heart'));
    expect(voices.first.downloaded, isTrue);
    expect(voices.last.downloaded, isFalse);
  });

  test('reports downloads, deletes and the active engine', () async {
    final platform = NeuralTtsPlatform();
    expect(await platform.downloadVoice('neural:am_puck'), isTrue);
    expect(await platform.downloadVoice('neural:af_heart'), isFalse);
    expect(await platform.deleteVoice('neural:am_puck'), isTrue);
    expect(await platform.activeEngine(), ReadAloudEngineKind.neural);
  });
}
