import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/widgets/page_scrubber.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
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

  testWidgets('missing callbacks never throw during a drag', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: PageScrubber(
            value: 0,
            max: 100,
            theme: ReaderTheme.sepia,
            onChanged: null,
          ),
        ),
      ),
    ));
    final rect = tester.getRect(find.byType(PageScrubber));
    final gesture = await tester.startGesture(rect.center);
    await gesture.moveBy(Offset(rect.width * 0.25, 0));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping the track seeks to that position', (tester) async {
    final values = <int>[];
    await tester.pumpWidget(pumpScrubber(100, values.add));
    final rect = tester.getRect(find.byType(PageScrubber));
    await tester.tapAt(Offset(rect.left + rect.width * 0.75, rect.center.dy));
    await tester.pump();
    expect(values, [75]);
  });

  testWidgets('tapping clamps to the caller domain minimum', (tester) async {
    final values = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: PageScrubber(
            value: 5,
            max: 20,
            min: 1,
            theme: ReaderTheme.sepia,
            onChanged: values.add,
          ),
        ),
      ),
    ));
    final rect = tester.getRect(find.byType(PageScrubber));
    await tester.tapAt(Offset(rect.left, rect.center.dy));
    await tester.pump();
    expect(values, [1]);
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

  testWidgets('tooltip follows the pill during drag', (tester) async {
    await tester.pumpWidget(pumpScrubber(100, (_) {},
        previewLabel: (v) => 'Ch 2 · p. $v'));
    final rect = tester.getRect(find.byType(PageScrubber));
    final gesture = await tester.startGesture(rect.center);
    await gesture.moveBy(Offset(rect.width * 0.25, 0));
    await tester.pump();
    final tooltip = tester.getRect(find.textContaining('Ch 2 · p.'));
    expect(tooltip.center.dx, closeTo(rect.left + rect.width * 0.75, 16));
    await gesture.up();
    await tester.pump();
  });

  testWidgets('semantics uses the caller value format and range actions',
      (tester) async {
    final values = <int>[];
    final semanticsHandle = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: PageScrubber(
            value: 5,
            max: 20,
            min: 1,
            theme: ReaderTheme.sepia,
            onChanged: values.add,
            semanticLabel: 'Page scrubber',
            semanticValueLabel: (v) => 'Page $v of 20',
          ),
        ),
      ),
    ));
    final node = tester.getSemantics(find.byType(PageScrubber));
    expect(node.value, 'Page 5 of 20');
    expect(node.label, 'Page scrubber');
    expect(node.increasedValue, 'Page 6 of 20');

    tester.binding.pipelineOwner!.semanticsOwner!
        .performAction(node.id, SemanticsAction.increase, null);
    await tester.pump();
    expect(values, [6]);
    values.clear();

    final updated = tester.getSemantics(find.byType(PageScrubber));
    tester.binding.pipelineOwner!.semanticsOwner!
        .performAction(updated.id, SemanticsAction.decrease, null);
    await tester.pump();
    expect(values, [4]);
    semanticsHandle.dispose();
  });
}
