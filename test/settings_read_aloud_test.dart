// Read-aloud voice settings live in the app Settings screen, behind one row
// that opens a sort-style popup.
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

  /// The settings body is a lazy ListView, so a row below the fold is not in
  /// the tree until it has been scrolled toward.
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
          return true;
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

  Future<void> openVoicePopup(WidgetTester tester) async {
    await scrollUntilVisible(tester, find.text('Voice'));
    await tester.tap(find.text('Voice'));
    await tester.pumpAndSettle();
  }

  testWidgets('Settings shows one Voice row with engine and voice', (
    tester,
  ) async {
    final library = LibraryService()..settings.readAloudVoice = 'en-us-1';
    await pumpSettings(
      tester,
      library: library,
      speech: _FakeSpeechEngine(const [
        ReadAloudVoice(name: 'en-us-1', label: 'Device voice'),
      ]),
    );
    await scrollUntilVisible(tester, find.text('Voice'));

    expect(find.text('Voice'), findsOneWidget);
    expect(find.text('System · Device voice'), findsOneWidget);
  });

  testWidgets('tapping the row opens engine, voice and pitch sections', (
    tester,
  ) async {
    final library = LibraryService();
    await pumpSettings(
      tester,
      library: library,
      speech: _FakeSpeechEngine(const [
        ReadAloudVoice(name: 'en-us-1', label: 'Device voice'),
      ]),
    );
    await openVoicePopup(tester);

    expect(find.text('Engine'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(find.text('Device voice'), findsOneWidget);
    expect(find.text('VOICE'), findsNothing);
    expect(find.text('PITCH'), findsNothing);
  });

  testWidgets('engine uses a highlighted toggle card like sort order', (
    tester,
  ) async {
    final library = LibraryService();
    await pumpSettings(
      tester,
      library: library,
      speech: _FakeSpeechEngine(const [
        ReadAloudVoice(name: 'en-us-1', label: 'Device voice'),
      ]),
    );
    await openVoicePopup(tester);

    expect(find.text('Engine'), findsOneWidget);
    expect(find.text('System'), findsOneWidget);
    expect(find.byKey(const Key('read-aloud-engine-system')), findsNothing);

    await tester.tap(find.text('System'));
    await tester.pumpAndSettle();

    expect(library.settings.readAloudEngine, ReadAloudEngineKind.neural);
    expect(find.text('Engine'), findsOneWidget);
    expect(find.text('Neural'), findsOneWidget);
  });

  testWidgets('engine badge swaps icon and reshapes when toggled', (
    tester,
  ) async {
    final library = LibraryService();
    await pumpSettings(
      tester,
      library: library,
      speech: _FakeSpeechEngine(const [
        ReadAloudVoice(name: 'en-us-1', label: 'Device voice'),
      ]),
    );
    await openVoicePopup(tester);

    expect(find.byIcon(Icons.equalizer_rounded), findsOneWidget);
    final before = tester.widget<ClipPath>(
      find.descendant(
        of: find.byKey(const Key('read-aloud-badge')),
        matching: find.byType(ClipPath),
      ),
    );

    await tester.tap(find.text('System'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.graphic_eq_rounded), findsOneWidget);
    final after = tester.widget<ClipPath>(
      find.descendant(
        of: find.byKey(const Key('read-aloud-badge')),
        matching: find.byType(ClipPath),
      ),
    );
    expect(
      (after.clipper as dynamic).innerFactor,
      isNot((before.clipper as dynamic).innerFactor),
    );
  });

  testWidgets('popup sits in the centre of the screen', (tester) async {
    final library = LibraryService();
    await pumpSettings(
      tester,
      library: library,
      speech: _FakeSpeechEngine(const [
        ReadAloudVoice(name: 'en-us-1', label: 'Device voice'),
      ]),
    );
    await openVoicePopup(tester);

    final centre = tester.getCenter(find.byKey(const Key('read-aloud-popup')));
    expect(centre.dx, closeTo(206, 2));
    expect(centre.dy, closeTo(457.5, 2));
  });

  testWidgets('popup fills the phone width minus margins', (tester) async {
    final library = LibraryService();
    await pumpSettings(
      tester,
      library: library,
      speech: _FakeSpeechEngine(const [
        ReadAloudVoice(name: 'en-us-1', label: 'Device voice'),
      ]),
    );
    await openVoicePopup(tester);

    final rect = tester.getRect(find.byKey(const Key('read-aloud-popup')));
    expect(rect.width, closeTo(332, 1));
  });

  testWidgets('popup stops growing at the max width', (tester) async {
    final library = LibraryService();
    await pumpSettings(
      tester,
      library: library,
      speech: _FakeSpeechEngine(const [
        ReadAloudVoice(name: 'en-us-1', label: 'Device voice'),
      ]),
    );
    tester.view.physicalSize = const Size(900, 900);
    await tester.pumpAndSettle();
    await openVoicePopup(tester);

    final rect = tester.getRect(find.byKey(const Key('read-aloud-popup')));
    expect(rect.width, 480);
  });

  testWidgets('popup shows at most six system voices', (tester) async {
    final library = LibraryService();
    final voices = [
      for (var i = 1; i <= 12; i++)
        ReadAloudVoice(name: 'en-us-$i', label: 'Device voice $i'),
    ];
    await pumpSettings(
      tester,
      library: library,
      speech: _FakeSpeechEngine(voices),
    );
    await openVoicePopup(tester);

    expect(find.byKey(const Key('read-aloud-voice-en-us-1')), findsOneWidget);
    expect(find.byKey(const Key('read-aloud-voice-en-us-6')), findsOneWidget);
    expect(find.byKey(const Key('read-aloud-voice-en-us-7')), findsNothing);
  });

  testWidgets('choosing a voice in the popup applies it and closes', (
    tester,
  ) async {
    final library = LibraryService();
    final speech = _FakeSpeechEngine(const [
      ReadAloudVoice(name: 'en-us-1', label: 'Device voice'),
    ]);
    await pumpSettings(tester, library: library, speech: speech);
    await openVoicePopup(tester);

    await tester.tap(find.text('Device voice'));
    await tester.pumpAndSettle();

    expect(speech.appliedVoices, ['en-us-1']);
    expect(library.settings.readAloudVoice, 'en-us-1');
    expect(find.text('PITCH'), findsNothing);
  });

  testWidgets(
    'switching engine picks a downloaded voice and keeps popup open',
    (tester) async {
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
      await openVoicePopup(tester);

      await tester.tap(find.text('System'));
      await tester.pumpAndSettle();

      expect(library.settings.readAloudEngine, ReadAloudEngineKind.neural);
      expect(library.settings.readAloudVoice, 'neural:af_heart');
      expect(speech.appliedVoices, ['neural:af_heart']);
      expect(find.text('Heart (US)'), findsOneWidget);
      expect(find.text('Puck (US)'), findsOneWidget);
      expect(find.text('PITCH'), findsNothing);
    },
  );

  testWidgets('pitch slider in the popup updates the saved pitch', (
    tester,
  ) async {
    final library = LibraryService();
    await pumpSettings(
      tester,
      library: library,
      speech: _FakeSpeechEngine(const [
        ReadAloudVoice(name: 'en-us-1', label: 'Device voice'),
      ]),
    );
    await openVoicePopup(tester);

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

  testWidgets('downloading a neural voice refreshes the popup rows', (
    tester,
  ) async {
    final library = LibraryService()
      ..settings.readAloudEngine = ReadAloudEngineKind.neural;
    await pumpSettings(
      tester,
      library: library,
      speech: _FakeSpeechEngine(const []),
      neuralVoices: const [
        NeuralVoice(
          id: 'neural:am_puck',
          label: 'Puck (US)',
          downloaded: false,
        ),
      ],
    );
    await openVoicePopup(tester);

    expect(find.text('Download'), findsOneWidget);
    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();

    expect(find.text('Download'), findsNothing);
  });
}
