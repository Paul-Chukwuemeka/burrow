import 'package:burrow/models/book.dart';
import 'package:burrow/screens/library_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/widgets/progressive_blur.dart';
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

  testWidgets('modal barrier uses the FAB progressive blur', (t) async {
    await _pump(t);

    final blur = t.widget<ProgressiveBlur>(find.byType(ProgressiveBlur));
    expect(blur.maxSigma, 22);
    expect(blur.direction, ProgressiveBlurDirection.topToBottom);

    final barriers = t.widgetList<ModalBarrier>(find.byType(ModalBarrier));
    expect(
      barriers.every((b) => b.color == null || b.color!.a == 0),
      isTrue,
      reason: 'the flat scrim should be replaced by the blur',
    );
  });

  testWidgets('tapping outside still dismisses the blurred popup', (t) async {
    await _pump(t);

    await t.tapAt(const Offset(400, 800));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('sort-popup')), findsNothing);
  });

  testWidgets('styling matches the reference measurements', (t) async {
    final handle = t.ensureSemantics();
    await _pump(t);

    final popup = find.byKey(const Key('sort-popup'));
    final material = t.widget<Material>(popup);
    expect(material.borderRadius, BorderRadius.circular(28));

    final containerPadding = t.widget<Padding>(
      find.descendant(of: popup, matching: find.byType(Padding)).first,
    );
    expect(containerPadding.padding, const EdgeInsets.all(8));

    final order = find.byKey(const Key('sort-order-toggle'));
    final orderRect = t.getRect(order);
    expect(orderRect.height, 64);

    final ink = t.widget<Ink>(
      find.descendant(of: order, matching: find.byType(Ink)).first,
    );
    expect(
      (ink.decoration! as BoxDecoration).borderRadius,
      BorderRadius.circular(22),
    );

    final orderLabel = t.widget<Text>(find.text('Order'));
    expect(orderLabel.style?.fontWeight, FontWeight.w400);
    final orderValue = t.widget<Text>(find.text('Descending'));
    expect(orderValue.style?.fontWeight, FontWeight.w600);

    final arrow = t.widget<Icon>(
      find.descendant(
        of: order,
        matching: find.byIcon(Icons.arrow_downward_rounded),
      ),
    );
    expect(arrow.size, 20);
    expect(
      find.descendant(of: order, matching: find.byType(ClipPath)),
      findsOneWidget,
    );

    final recent = find.byKey(const Key('sort-option-recent'));
    expect(t.getRect(recent).top - orderRect.bottom, 5);

    final added = find.byKey(const Key('sort-option-added'));
    final addedRect = t.getRect(added);
    expect(addedRect.height, 48);

    final optionContainer = t.widget<AnimatedContainer>(
      find.descendant(of: added, matching: find.byType(AnimatedContainer)),
    );
    final optionDecoration = optionContainer.decoration! as BoxDecoration;
    expect(optionDecoration.borderRadius, BorderRadius.circular(12));
    final scheme = Theme.of(t.element(popup)).colorScheme;
    expect(optionDecoration.color, scheme.surfaceContainerLowest);
    expect(optionContainer.duration, const Duration(milliseconds: 150));

    final optionText = t.widget<Text>(find.text('Added'));
    expect(optionText.style?.fontWeight, FontWeight.w500);
    final optionIcon = t.widget<Icon>(find.byIcon(Icons.history_rounded));
    expect(optionIcon.size, 18);

    final title = find.byKey(const Key('sort-option-title'));
    expect(t.getRect(title).top - addedRect.bottom, 5);

    expect(find.bySemanticsLabel('Order, Descending'), findsOneWidget);
    expect(
      t
          .getSemantics(find.bySemanticsLabel('Order, Descending'))
          .flagsCollection
          .isButton,
      isTrue,
    );
    handle.dispose();
  });
}
