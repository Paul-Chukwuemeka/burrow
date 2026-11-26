import 'package:burrow/controllers/selection_toolbar.dart';
import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/widgets/selection_toolbar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final theme = ReaderTheme.byMode(ReaderThemeMode.sepia);

  Widget toolbar({
    required bool singleWord,
    VoidCallback? onHighlight,
    VoidCallback? onNote,
    VoidCallback? onReadFromHere,
    VoidCallback? onReadSelection,
  }) => SelectionToolbar(
    singleWord: singleWord,
    theme: theme,
    onDefine: () {},
    onCopy: () {},
    onShare: () {},
    onHighlight: onHighlight ?? () {},
    onNote: onNote ?? () {},
    onReadFromHere: onReadFromHere,
    onReadSelection: onReadSelection,
  );

  testWidgets('single word shows icon actions with labels', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: toolbar(singleWord: true))),
    );
    for (final label in ['Define', 'Copy', 'Share', 'Highlight', 'Note']) {
      expect(find.byTooltip(label), findsOneWidget);
    }
  });

  testWidgets('multi word hides Define', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: toolbar(singleWord: false))),
    );
    expect(find.byTooltip('Define'), findsNothing);
    for (final label in ['Copy', 'Share', 'Highlight', 'Note']) {
      expect(find.byTooltip(label), findsOneWidget);
    }
  });

  testWidgets('read actions invoke their callbacks when available', (
    tester,
  ) async {
    var fromHere = 0;
    var selection = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: toolbar(
            singleWord: false,
            onReadFromHere: () => fromHere++,
            onReadSelection: () => selection++,
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Read from here'));
    await tester.tap(find.byTooltip('Read selection'));
    expect(fromHere, 1);
    expect(selection, 1);
  });

  testWidgets('tapping Highlight calls its callback', (tester) async {
    var tapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: toolbar(singleWord: true, onHighlight: () => tapped++),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Highlight'));

    expect(tapped, 1);
  });

  testWidgets('all icon actions fit and tap at 320 dp', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var noted = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: toolbar(singleWord: true, onNote: () => noted++),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    for (final label in ['Define', 'Copy', 'Share', 'Highlight', 'Note']) {
      final rect = tester.getRect(find.byTooltip(label));
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(
        rect.right,
        lessThanOrEqualTo(320),
        reason: '$label is off screen',
      );
    }

    await tester.tap(find.byTooltip('Note'));
    expect(noted, 1);
  });

  testWidgets('every action keeps a 48dp target when the row must wrap', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: toolbar(
              singleWord: true,
              onReadFromHere: () {},
              onReadSelection: () {},
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    for (final label in [
      'Define',
      'Copy',
      'Share',
      'Read from here',
      'Read selection',
      'Highlight',
      'Note',
    ]) {
      final size = tester.getSize(find.byTooltip(label));
      expect(
        size.width,
        greaterThanOrEqualTo(48),
        reason: '$label target is too narrow',
      );
      expect(
        size.height,
        greaterThanOrEqualTo(48),
        reason: '$label target is too short',
      );
    }
  });

  testWidgets('Copy shows the plain confirmation, not the selected text', (
    tester,
  ) async {
    late BuildContext overlayContext;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              overlayContext = context;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );

    final overlay = SelectionToolbarOverlay(
      context: overlayContext,
      theme: theme,
      library: LibraryService(),
    );
    overlay.show(
      const Offset(24, 120),
      singleWord: false,
      word: '',
      text: 'a long passage the reader selected',
      onHighlight: () {},
      onNote: () {},
    );
    await tester.pump();

    await tester.tap(find.byTooltip('Copy'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Copied'), findsOneWidget);
    expect(
      find.text('Copied "a long passage the reader selected"'),
      findsNothing,
    );

    // Let the one-second toast expire so no timer outlives the test.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Copied'), findsNothing);
  });
}
