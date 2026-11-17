import 'package:burrow/services/read_aloud_platform.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('burrow/read_aloud');

  tearDown(() => channel.setMockMethodCallHandler(null));

  test('forwards speech configuration and utterances to Android', () async {
    final calls = <MethodCall>[];
    channel.setMockMethodCallHandler((call) async {
      calls.add(call);
      return switch (call.method) {
        'listVoices' => [
          {'name': 'en-us-1', 'label': 'English (United States) — Voice 1'},
        ],
        'speak' || 'setRate' || 'setPitch' || 'setVoice' => true,
        _ => null,
      };
    });
    final platform = ReadAloudPlatform();

    expect(await platform.setRate(1.25), isTrue);
    expect(await platform.setPitch(0.9), isTrue);
    expect(await platform.setVoice('en-us-1'), isTrue);
    expect(await platform.listVoices(), hasLength(1));
    expect(
      await platform.speak(text: 'Hello.', utteranceId: 'chapter-2'),
      isTrue,
    );
    expect(calls.map((call) => call.method), [
      'setRate',
      'setPitch',
      'setVoice',
      'listVoices',
      'speak',
    ]);
    expect(calls.last.arguments, {
      'text': 'Hello.',
      'utteranceId': 'chapter-2',
    });
    platform.dispose();
  });

  test('receives Android utterance completion events', () async {
    final platform = ReadAloudPlatform();
    String? completed;
    platform.onUtteranceCompleted = (id) => completed = id;

    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          'burrow/read_aloud',
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('utteranceCompleted', 'chapter-4'),
          ),
          (_) {},
        );

    expect(completed, 'chapter-4');
    platform.dispose();
  });

  test('receives Android media pause and resume events', () async {
    final platform = ReadAloudPlatform();
    var stopped = false;
    var resumed = false;
    platform.onPlaybackStopped = () => stopped = true;
    platform.onPlaybackResumed = () => resumed = true;

    for (final method in ['playbackStopped', 'playbackResumed']) {
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            'burrow/read_aloud',
            const StandardMethodCodec().encodeMethodCall(MethodCall(method)),
            (_) {},
          );
    }

    expect(stopped, isTrue);
    expect(resumed, isTrue);
    platform.dispose();
  });

  test('receives the TTS-unavailable event', () async {
    final platform = ReadAloudPlatform();
    var unavailable = false;
    platform.onTtsUnavailable = () => unavailable = true;

    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          'burrow/read_aloud',
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('ttsUnavailable'),
          ),
          (_) {},
        );

    expect(unavailable, isTrue);
    platform.dispose();
  });
}
