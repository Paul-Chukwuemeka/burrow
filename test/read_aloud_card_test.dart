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

  testWidgets('pill shows play/pause and chevron options only', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: buildCard(playing: true, calls: []))),
    );

    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(find.byTooltip('Read aloud options'), findsOneWidget);
    expect(find.byTooltip('Previous sentence'), findsNothing);
    expect(find.byTooltip('Next sentence'), findsNothing);
    expect(find.byTooltip('Dismiss player'), findsNothing);
    expect(find.byTooltip('Now reading'), findsNothing);
  });

  testWidgets('options icon is a pair of chevrons', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: buildCard(playing: true, calls: []))),
    );

    final button = tester.widget<PopupMenuButton<void>>(
      find.byTooltip('Read aloud options').evaluate().isNotEmpty
          ? find.byType(PopupMenuButton<void>)
          : find.byType(PopupMenuButton<void>),
    );
    final icon = button.icon as Row;
    final icons = icon.children.whereType<Icon>().toList();
    expect(icons.length, 2);
    expect(icons[0].icon, Icons.chevron_left);
    expect(icons[1].icon, Icons.chevron_right);
  });

  testWidgets('pill is short', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: buildCard(playing: true, calls: []))),
    );

    final surface = find.byKey(const Key('read-aloud-card-surface'));
    expect(tester.getSize(surface).width, lessThan(140));
  });

  testWidgets('options menu holds all other actions', (tester) async {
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

    await tester.tap(find.byTooltip('Read aloud options'));
    await tester.pumpAndSettle();
    expect(find.text('Previous sentence'), findsOneWidget);
    expect(find.text('Next sentence'), findsOneWidget);
    expect(find.text('Now reading'), findsOneWidget);
    expect(find.text('Speed 1.0×'), findsOneWidget);
    expect(find.text('Pitch 1.0×'), findsOneWidget);
    expect(find.text('Voice'), findsOneWidget);
    expect(find.text('Sleep timer'), findsOneWidget);
    expect(find.text('Dismiss player'), findsOneWidget);
  });

  testWidgets('menu actions call their callbacks', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: buildCard(playing: true, calls: calls)),
      ),
    );

    await tester.tap(find.byTooltip('Read aloud options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Previous sentence'));
    await tester.pumpAndSettle();
    expect(calls, ['previous']);

    await tester.tap(find.byTooltip('Read aloud options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next sentence'));
    await tester.pumpAndSettle();
    expect(calls.last, 'next');

    await tester.tap(find.byTooltip('Read aloud options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Now reading'));
    await tester.pumpAndSettle();
    expect(calls.last, 'sheet');

    await tester.tap(find.byTooltip('Read aloud options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dismiss player'));
    expect(calls.last, 'dismiss');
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

  testWidgets('menu selections report new values', (tester) async {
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

    await tester.tap(find.byTooltip('Read aloud options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speed 1.0×'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<double>, '1.5×'));
    await tester.pumpAndSettle();
    expect(calls, ['rate:1.5']);
    if (find.text('Voice').evaluate().isNotEmpty) {
      await tester.tapAt(const Offset(10, 400));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byTooltip('Read aloud options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Voice'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English US').last);
    await tester.pumpAndSettle();
    expect(calls.last, 'voice:en-us-1');
    if (find.text('Sleep timer').evaluate().isNotEmpty) {
      await tester.tapAt(const Offset(10, 400));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byTooltip('Read aloud options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sleep timer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop in 10 minutes'));
    expect(calls.last, startsWith('sleep:0:10:00'));
  });
}
