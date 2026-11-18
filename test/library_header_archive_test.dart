import 'package:burrow/models/library_enums.dart';
import 'package:burrow/widgets/library_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('header exposes archive entries and invokes them', (
    tester,
  ) async {
    var archiveTapped = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: DefaultTabController(
          length: 3,
          child: Scaffold(
            body: CustomScrollView(
              slivers: [
                BurrowHeader(
                  tab: LibraryTab.books,
                  onTabChanged: (_) {},
                  archiveCount: 2,
                  onArchive: () => archiveTapped++,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Archive (2)'), findsOneWidget);
    expect(find.text('Hidden archive'), findsNothing);

    await tester.tap(find.text('Archive (2)'));
    await tester.pumpAndSettle();
    expect(archiveTapped, 1);
  });

  testWidgets('filter button only appears on the Books tab', (tester) async {
    Future<void> pumpTab(LibraryTab tab) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DefaultTabController(
            length: 3,
            child: Scaffold(
              body: CustomScrollView(
                slivers: [
                  BurrowHeader(
                    tab: tab,
                    onTabChanged: (_) {},
                    onFilterTap: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpTab(LibraryTab.books);
    expect(find.byIcon(Icons.tune_rounded), findsOneWidget);

    await pumpTab(LibraryTab.authors);
    expect(find.byIcon(Icons.tune_rounded), findsNothing);

    await pumpTab(LibraryTab.collections);
    expect(find.byIcon(Icons.tune_rounded), findsNothing);
  });

  testWidgets('header omits counts when the archive is empty', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DefaultTabController(
          length: 3,
          child: Scaffold(
            body: CustomScrollView(
              slivers: [
                BurrowHeader(
                  tab: LibraryTab.books,
                  onTabChanged: (_) {},
                  archiveCount: 0,
                  onArchive: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Archive'), findsOneWidget);
  });
}
