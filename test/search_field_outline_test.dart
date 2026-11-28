import 'package:burrow/models/book.dart';
import 'package:burrow/screens/library_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/theme/burrow_tokens.dart';
import 'package:burrow/widgets/library_filter_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('filter search field has no focus outline', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SearchField(
            controller: TextEditingController(),
            onChanged: (_) {},
          ),
        ),
      ),
    );

    final field = t.widget<TextField>(find.byType(TextField));
    for (final border in [
      field.decoration?.border,
      field.decoration?.enabledBorder,
      field.decoration?.focusedBorder,
    ]) {
      expect(border, isA<OutlineInputBorder>());
      final outline = border as OutlineInputBorder;
      expect(outline.borderSide, BorderSide.none);
      expect(outline.borderRadius, Burrow.r(Burrow.shapeLg));
    }
  });

  testWidgets('library search field has no focus outline', (t) async {
    final lib = LibraryService()
      ..debugAddAll([
        Book(
          id: 'a',
          title: 'Book a',
          author: 'Author',
          path: '/tmp/search-a.epub',
          format: BookFormat.epub,
          addedAt: 1,
        ),
      ]);
    addTearDown(lib.dispose);
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(412, 915);
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: LibraryScreen(library: lib)));
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('Search'));
    await t.pumpAndSettle();

    final field = t.widget<TextField>(find.byType(TextField));
    final focused = field.decoration?.focusedBorder as OutlineInputBorder;
    expect(focused.borderSide, BorderSide.none);
    expect(focused.borderRadius, Burrow.r(Burrow.shapeLg));
  });
}
