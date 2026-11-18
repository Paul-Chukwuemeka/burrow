import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/widgets/page_scrubber.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget pumpScrubber(int max, ValueChanged<int> onChanged,
    {List<int> starts = const [], String Function(int)? previewLabel}) {
  return MaterialApp(
    home: Scaffold(
      body: Center(
        child: PageScrubber(
          value: 0,
          max: max,
          theme: ReaderTheme.sepia,
          onChanged: onChanged,
          chapterStarts: starts,
          previewLabel: previewLabel,
          semanticLabel: 'Page 1 of ${max + 1}',
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('onChanged fires only on pointer-up with the final value',
      (tester) async {
    final values = <int>[];
    await tester.pumpWidget(pumpScrubber(100, values.add));
    final rect = tester.getRect(find.byType(PageScrubber));
    final gesture = await tester.startGesture(rect.center);
    await gesture.moveBy(Offset(rect.width * 0.25, 0));
    await tester.pump();
    expect(values, isEmpty);
    await gesture.up();
    await tester.pump();
    expect(values, [75]);
  });

  testWidgets('a tap does not seek', (tester) async {
    final values = <int>[];
    await tester.pumpWidget(pumpScrubber(100, values.add));
    await tester.tap(find.byType(PageScrubber));
    await tester.pump();
    expect(values, isEmpty);
  });

  testWidgets('drag shows the supplied preview label and clears it on release',
      (tester) async {
    await tester.pumpWidget(pumpScrubber(100, (_) {},
        previewLabel: (v) => 'Ch 2 · p. $v'));
    final rect = tester.getRect(find.byType(PageScrubber));
    final gesture = await tester.startGesture(rect.center);
    await gesture.moveBy(Offset(rect.width * 0.25, 0));
    await tester.pump();
    expect(find.textContaining('Ch 2 · p.'), findsOneWidget);
    await gesture.up();
    await tester.pump();
    expect(find.textContaining('Ch 2 · p.'), findsNothing);
  });

  testWidgets('exposes a slider semantics node', (tester) async {
    await tester.pumpWidget(pumpScrubber(100, (_) {}));
    expect(find.bySemanticsLabel('Page 1 of 101'), findsOneWidget);
  });
}
