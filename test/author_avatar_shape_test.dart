import 'package:burrow/models/book.dart';
import 'package:burrow/screens/library_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('author avatars use a six-sided cookie, not a circle', (t) async {
    final lib = LibraryService()
      ..debugAddAll([
        Book(
          id: 'a',
          title: 'Book a',
          author: 'Alice',
          path: '/tmp/avatar-a.epub',
          format: BookFormat.epub,
          addedAt: 1,
        ),
        Book(
          id: 'b',
          title: 'Book b',
          author: 'Bob',
          path: '/tmp/avatar-b.epub',
          format: BookFormat.epub,
          addedAt: 2,
        ),
      ]);
    addTearDown(lib.dispose);
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(412, 915);
    addTearDown(t.view.reset);

    await t.pumpWidget(MaterialApp(home: LibraryScreen(library: lib)));
    await t.pumpAndSettle();
    await t.tap(find.text('Authors'));
    await t.pumpAndSettle();

    expect(find.byType(CircleAvatar), findsNothing);
    final cookies = find.byWidgetPredicate((w) {
      final decoration = w is Container ? w.decoration : null;
      if (decoration is! ShapeDecoration) return false;
      final shape = decoration.shape;
      return shape is StarBorder && shape.points == 6;
    });
    expect(cookies, findsNWidgets(2));
    expect(
      find.descendant(of: cookies.first, matching: find.text('A')),
      findsOneWidget,
    );
  });
}
