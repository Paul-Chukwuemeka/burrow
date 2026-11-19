import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/widgets/read_aloud_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('options menu opens above the pill', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomLeft,
            child: ReadAloudCard(
              theme: ReaderTheme.byMode(ReaderThemeMode.dark),
              playing: true,
              rate: 1,
              pitch: 0.5,
              onTogglePlay: () {},
              onPrevious: () {},
              onNext: () {},
              onDismiss: () {},
              onNowReading: () {},
              onRateChanged: (_) {},
              onPitchChanged: (_) {},
              onVoiceChanged: (_) {},
              onSleepTimerChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    final pill = tester.getRect(find.byKey(const Key('read-aloud-card-surface')));

    await tester.tap(find.byTooltip('Read aloud options'));
    await tester.pumpAndSettle();

    final last = tester.getRect(find.text('Sleep timer'));
    expect(last.bottom, lessThan(pill.top));
  });
}
