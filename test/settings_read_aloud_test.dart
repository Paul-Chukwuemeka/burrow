// Read-aloud voice settings live in the app Settings screen, not in the
// reader's Display settings sheet.
import 'package:burrow/models/neural_voice.dart';
import 'package:burrow/screens/settings_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/services/neural_tts_platform.dart';
import 'package:burrow/services/read_aloud_platform.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stands in for the Android system-TTS bridge. Only voice listing and voice
/// selection matter to Settings; the rest of the interface is inert.
class _FakeSpeechEngine implements ReadAloudEngine {
  _FakeSpeechEngine(this.voices);

  final List<ReadAloudVoice> voices;
  final List<String?> appliedVoices = [];

  @override
  Future<List<ReadAloudVoice>> listVoices() async => voices;

  @override
  Future<bool> setVoice(String? voiceName) async {
    appliedVoices.add(voiceName);
    return true;
  }

  @override
  Future<bool> speak({
    required String text,
    required String utteranceId,
  }) async => true;

  @override
  Future<void> stop() async {}

  @override
  Future<bool> setRate(double rate) async => true;

  @override
  Future<bool> setPitch(double pitch) async => true;

  @override
  Future<void> setMediaMetadata({
    required String title,
    required String author,
    required String chapter,
    String? coverPath,
  }) async {}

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
  void Function(String engine)? onEngineChanged;

  @override
  void Function()? onTtsUnavailable;

  @override
  void dispose() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// The settings body is a lazy ListView, so a control below the fold is not
  /// in the tree until it has been scrolled toward.
  Future<void> scrollUntilVisible(WidgetTester tester, Finder target) async {
    for (var i = 0; i < 20; i++) {
      if (target.evaluate().isNotEmpty) return;
      await tester.drag(find.byType(ListView).first, const Offset(0, -200));
      await tester.pumpAndSettle();
    }
    fail('Target never scrolled into view');
  }

  Future<void> pumpSettings(
    WidgetTester tester, {
    required LibraryService library,
    required _FakeSpeechEngine speech,
    List<NeuralVoice> neuralVoices = const [],
    bool downloadSucceeds = true,
  }) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var catalogue = List<NeuralVoice>.of(neuralVoices);
    const channel = MethodChannel('burrow/neural_tts');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'listVoices':
          return catalogue
              .map(
                (voice) => {
                  'id': voice.id,
                  'label': voice.label,
                  'downloaded': voice.downloaded,
                },
              )
              .toList();
        case 'downloadVoice':
          if (downloadSucceeds) {
            final id = call.arguments['id'] as String;
            catalogue = catalogue
                .map(
                  (voice) => voice.id == id
                      ? NeuralVoice(
                          id: voice.id,
                          label: voice.label,
                          downloaded: true,
                        )
                      : voice,
                )
                .toList();
          }
          return downloadSucceeds;
        default:
          return null;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          library: library,
          readAloudEngine: speech,
          neuralTts: NeuralTtsPlatform(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Settings shows the read-aloud voice section', (tester) async {
    final library = LibraryService();
    await pumpSettings(
      tester,
      library: library,
      speech: _FakeSpeechEngine(const [
        ReadAloudVoice(name: 'en-us-1', label: 'Device voice'),
      ]),
      neuralVoices: const [
        NeuralVoice(
          id: 'neural:af_heart',
          label: 'Heart (US)',
          downloaded: true,
        ),
      ],
    );
    await scrollUntilVisible(tester, find.text('Heart (US)'));

    expect(find.text('Read aloud'), findsOneWidget);
    expect(find.text('Device voice'), findsOneWidget);
    expect(find.text('Heart (US)'), findsOneWidget);
  });

  testWidgets('choosing a system voice applies it and saves it', (
    tester,
  ) async {
    final library = LibraryService();
    final speech = _FakeSpeechEngine(const [
      ReadAloudVoice(name: 'en-us-1', label: 'Device voice'),
    ]);
    await pumpSettings(tester, library: library, speech: speech);
    await scrollUntilVisible(tester, find.text('Device voice'));

    await tester.tap(find.text('Device voice'));
    await tester.pumpAndSettle();

    expect(speech.appliedVoices, ['en-us-1']);
    expect(library.settings.readAloudVoice, 'en-us-1');
  });

  testWidgets('switching to neural picks a downloaded voice', (tester) async {
    final library = LibraryService();
    final speech = _FakeSpeechEngine(const []);
    await pumpSettings(
      tester,
      library: library,
      speech: speech,
      neuralVoices: const [
        NeuralVoice(
          id: 'neural:af_heart',
          label: 'Heart (US)',
          downloaded: true,
        ),
        NeuralVoice(
          id: 'neural:am_puck',
          label: 'Puck (US)',
          downloaded: false,
        ),
      ],
    );
    await scrollUntilVisible(
      tester,
      find.byType(DropdownMenu<ReadAloudEngineKind>),
    );

    await tester.tap(find.byType(DropdownMenu<ReadAloudEngineKind>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Neural').first);
    await tester.pumpAndSettle();

    expect(library.settings.readAloudEngine, ReadAloudEngineKind.neural);
    expect(library.settings.readAloudVoice, 'neural:af_heart');
    expect(speech.appliedVoices, ['neural:af_heart']);
  });

  testWidgets('pitch slider updates the saved pitch', (tester) async {
    final library = LibraryService();
    await pumpSettings(
      tester,
      library: library,
      speech: _FakeSpeechEngine(const [
        ReadAloudVoice(name: 'en-us-1', label: 'Device voice'),
      ]),
    );
    await scrollUntilVisible(tester, find.byType(Slider));

    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged!(1.5);
    slider.onChangeEnd!(1.5);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );

    expect(library.settings.readAloudPitch, 1.5);
    final prefs = await tester.runAsync(() => SharedPreferences.getInstance());
    expect(
      prefs!.getString('burrow.settings.v1'),
      contains('"readAloudPitch":1.5'),
    );
  });

  testWidgets('downloading a neural voice refreshes its row', (tester) async {
    final library = LibraryService();
    final speech = _FakeSpeechEngine(const []);
    await pumpSettings(
      tester,
      library: library,
      speech: speech,
      neuralVoices: const [
        NeuralVoice(
          id: 'neural:am_puck',
          label: 'Puck (US)',
          downloaded: false,
        ),
      ],
    );
    await scrollUntilVisible(tester, find.text('Download'));

    expect(find.text('Download'), findsOneWidget);
    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();

    expect(find.text('Download'), findsNothing);
  });
}
