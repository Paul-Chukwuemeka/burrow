import 'package:burrow/models/book.dart';
import 'package:burrow/screens/library_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Book _book(String id) => Book(
  id: id,
  title: 'Book $id',
  author: 'Author',
  path: '/tmp/sort-popup-$id.epub',
  format: BookFormat.epub,
  addedAt: 1,
);

Future<LibraryService> _pump(WidgetTester t) async {
  final lib = LibraryService()..debugAddAll([_book('a'), _book('b')]);
  addTearDown(lib.dispose);
  t.view.devicePixelRatio = 1.0;
  t.view.physicalSize = const Size(412, 915);
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: LibraryScreen(library: lib)));
  await t.pumpAndSettle();
  await t.tap(find.text('Recent'));
  await t.pumpAndSettle();
  return lib;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('sort popup drops below the chip and stays on screen', (t) async {
    await _pump(t);

    final chip = t.getRect(
      find
          .ancestor(of: find.text('Recent'), matching: find.byType(InkWell))
          .first,
    );
    final popup = t.getRect(find.byKey(const Key('sort-popup')));
    final screen = t.getRect(find.byType(MaterialApp));

    expect(popup.top, greaterThanOrEqualTo(chip.bottom));
    expect(popup.left, greaterThanOrEqualTo(0));
    expect(popup.right, lessThanOrEqualTo(screen.right));
    expect(popup.width, closeTo(240, 1));
  });

  testWidgets('order toggle keeps the popup open and flips direction', (
    t,
  ) async {
    final lib = await _pump(t);

    expect(find.text('Descending'), findsOneWidget);
    await t.tap(find.byKey(const Key('sort-order-toggle')));
    await t.pumpAndSettle();

    expect(find.text('Ascending'), findsOneWidget);
    expect(find.text('Descending'), findsNothing);
    // The option rows are still there, so the popup did not close.
    expect(find.byKey(const Key('sort-option-added')), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);

    await t.pump(const Duration(milliseconds: 50));
    expect((await lib.loadFilters())?['descending'], isFalse);
  });

  testWidgets('option cards are tappable, selected and at least 48dp', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    await _pump(t);

    final added = find.byKey(const Key('sort-option-added'));
    expect(t.getSize(added).height, greaterThanOrEqualTo(48));

    final node = t.getSemantics(find.bySemanticsLabel('Added'));
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.flagsCollection.isSelected.toBoolOrNull(), isFalse);

    await t.tap(added);
    await t.pumpAndSettle();

    expect(find.byKey(const Key('sort-popup')), findsNothing);
    expect(find.text('Added'), findsOneWidget);
    handle.dispose();
  });
}
