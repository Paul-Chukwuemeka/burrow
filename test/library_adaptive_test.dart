import 'package:burrow/models/book.dart';
import 'package:burrow/screens/book_info_screen.dart';
import 'package:burrow/screens/library_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/theme/burrow_theme.dart';
import 'package:burrow/widgets/book_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

LibraryService _library() {
  final service = LibraryService();
  service.debugAddAll([
    for (var i = 0; i < 4; i++)
      Book(
        id: 'adaptive-$i',
        title: 'Adaptive book $i',
        author: 'Author $i',
        path: '/tmp/adaptive-$i.epub',
        format: BookFormat.epub,
        addedAt: i + 1,
        lastReadAt: i + 1,
      ),
  ]);
  return service;
}

Future<void> _pump(
  WidgetTester tester,
  LibraryService library, {
  Size size = const Size(412, 915),
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: burrowTheme(
        ColorScheme.fromSeed(seedColor: const Color(0xFF2E6E4E)),
      ),
      home: LibraryScreen(library: library),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('compact width keeps app bar tabs and no rail', (tester) async {
    await _pump(tester, _library(), size: const Size(412, 915));

    expect(find.byType(TabBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });

  testWidgets('medium width shows a labelled rail instead of tabs', (
    tester,
  ) async {
    await _pump(tester, _library(), size: const Size(700, 900));

    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.extended, isFalse);
    expect(find.byType(TabBar), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Authors'),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      1,
    );
    expect(find.text('Author 0'), findsWidgets);
  });

  testWidgets('expanded width uses the extended rail', (tester) async {
    await _pump(tester, _library(), size: const Size(1200, 900));

    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.extended, isTrue);
    expect(find.byType(TabBar), findsNothing);
  });

  testWidgets('tap on a card opens the supporting pane, not a route', (
    tester,
  ) async {
    await _pump(tester, _library(), size: const Size(1200, 900));

    await tester.tap(find.byType(BookCard).first);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('supporting-book-pane')), findsOneWidget);
    expect(find.byType(BookInfoScreen), findsNothing);
    expect(find.text('Adaptive book 0'), findsWidgets);
  });

  testWidgets('details action still pushes the full book info route', (
    tester,
  ) async {
    await _pump(tester, _library(), size: const Size(1200, 900));

    await tester.tap(find.byType(BookCard).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();

    expect(find.byType(BookInfoScreen), findsOneWidget);
  });

  testWidgets('workspace stays centred and capped on wide windows', (
    tester,
  ) async {
    await _pump(tester, _library(), size: const Size(1600, 1000));

    final width = tester.getSize(find.byType(CustomScrollView).first).width;
    expect(width, lessThanOrEqualTo(1040));
  });

  testWidgets('width-class change keeps the selected tab', (tester) async {
    await _pump(tester, _library(), size: const Size(412, 915));

    await tester.tap(find.text('Authors'));
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(900, 900);
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      1,
    );
    expect(find.text('Author 0'), findsWidgets);
  });

  testWidgets('modal sheets stay at a reading width on expanded windows', (
    tester,
  ) async {
    await _pump(tester, _library(), size: const Size(1200, 900));

    await tester.tap(find.byIcon(Icons.tune_rounded));
    await tester.pumpAndSettle();

    final sheetMaterial = find
        .descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Material),
        )
        .first;
    expect(tester.getSize(sheetMaterial).width, lessThanOrEqualTo(640));
  });
}
