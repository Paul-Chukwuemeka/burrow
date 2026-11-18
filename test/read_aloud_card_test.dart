import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/services/read_aloud_platform.dart';
import 'package:burrow/widgets/read_aloud_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ReadAloudCard buildCard({
    required bool playing,
    required List<String> calls,
    double rate = 1.0,
    double pitch = 1.0,
    String? voice,
    List<ReadAloudVoice> voices = const [],
  }) {
    return ReadAloudCard(
      theme: ReaderTheme.byMode(ReaderThemeMode.sepia),
      playing: playing,
      rate: rate,
      pitch: pitch,
      voice: voice,
      voices: voices,
      onTogglePlay: () => calls.add('toggle'),
      onPrevious: () => calls.add('previous'),
      onNext: () => calls.add('next'),
      onDismiss: () => calls.add('dismiss'),
      onNowReading: () => calls.add('sheet'),
      onRateChanged: (v) => calls.add('rate:$v'),
      onPitchChanged: (v) => calls.add('pitch:$v'),
      onVoiceChanged: (v) => calls.add('voice:$v'),
      onSleepTimerChanged: (d) => calls.add('sleep:$d'),
    );
  }

  testWidgets('card exposes playback controls', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: buildCard(playing: true, calls: []))),
    );

    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(find.byTooltip('Previous sentence'), findsOneWidget);
    expect(find.byTooltip('Next sentence'), findsOneWidget);
    expect(find.byTooltip('Now reading'), findsOneWidget);
    expect(find.byTooltip('Dismiss player'), findsOneWidget);
  });

  testWidgets('card surface fills the available width', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: buildCard(playing: true, calls: []))),
    );

    final surface = find.byKey(const Key('read-aloud-card-surface'));
    expect(surface, findsOneWidget);
    expect(tester.getSize(surface).width, 412);
  });

  testWidgets('card splits playback and settings into two rows', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: buildCard(playing: true, calls: []))),
    );

    expect(find.byKey(const Key('read-aloud-playback-row')), findsOneWidget);
    expect(find.byKey(const Key('read-aloud-settings-row')), findsOneWidget);

    final playback = tester.widget<Row>(
      find.byKey(const Key('read-aloud-playback-row')),
    );
    final settings = tester.widget<Row>(
      find.byKey(const Key('read-aloud-settings-row')),
    );
    expect(playback.children.length, 5);
    expect(settings.children.length, 4);
  });

  testWidgets('dismiss stops narration', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: buildCard(playing: true, calls: calls)),
      ),
    );

    await tester.tap(find.byTooltip('Dismiss player'));
    expect(calls, ['dismiss']);
  });

  testWidgets('play button toggles between play and pause', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: buildCard(playing: true, calls: calls)),
      ),
    );

    await tester.tap(find.byTooltip('Pause'));
    expect(calls, ['toggle']);
  });

  testWidgets('skip buttons step sentences', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: buildCard(playing: true, calls: calls)),
      ),
    );

    await tester.tap(find.byTooltip('Previous sentence'));
    await tester.tap(find.byTooltip('Next sentence'));
    expect(calls, ['previous', 'next']);
  });

  testWidgets('speed, pitch, voice and sleep timer are dropdowns',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: buildCard(
            playing: true,
            calls: [],
            voices: const [
              ReadAloudVoice(name: 'en-us-1', label: 'English US'),
            ],
          ),
        ),
      ),
    );

    expect(find.byTooltip('Speed 1.0×'), findsOneWidget);
    expect(find.byTooltip('Pitch 1.0×'), findsOneWidget);
    expect(find.byTooltip('Voice'), findsOneWidget);
    expect(find.byTooltip('Sleep timer'), findsOneWidget);
  });

  testWidgets('dropdown selections report new values', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final calls = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: buildCard(
            playing: true,
            calls: calls,
            voices: const [
              ReadAloudVoice(name: 'en-us-1', label: 'English US'),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Speed 1.0×'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<double>, '1.5×').first);
    await tester.pumpAndSettle();
    expect(calls, ['rate:1.5']);

    await tester.tap(find.byTooltip('Voice'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English US'));
    await tester.pumpAndSettle();
    expect(calls.last, 'voice:en-us-1');

    await tester.tap(find.byTooltip('Sleep timer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop in 10 minutes'));
    expect(calls.last, startsWith('sleep:0:10:00'));
  });
}
