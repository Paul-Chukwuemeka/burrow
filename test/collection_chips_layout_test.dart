// Regression: the collection screen used to put its sort and layout chips in
// the app bar actions. Those actions squeezed the title, so a long collection
// name ellipsised early. The chips now sit in the body, below the name.
import 'package:burrow/db/database.dart' as db;
import 'package:burrow/screens/collection_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/widgets/pill_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('sort and layout chips sit below the collection name', (t) async {
    const name = 'A Very Long Collection Name That Used To Be Truncated';
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(360, 780);
    addTearDown(t.view.reset);

    final lib = LibraryService()
      ..debugAddCollection(
        db.Collection(id: 'c1', name: name, sortType: 0, createdAt: 1),
      );
    addTearDown(lib.dispose);

    await t.pumpWidget(
      MaterialApp(
        home: CollectionScreen(collection: lib.collections.first, library: lib),
      ),
    );
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pump();

    final title = find.text(name);
    final sortChip = find.byWidgetPredicate(
      (w) => w is PillChip && w.label == 'A–Z',
    );
    final layoutChip = find.byWidgetPredicate(
      (w) => w is PillChip && w.label == 'Grid',
    );
    final titleRect = t.getRect(title);

    expect(titleRect.bottom, lessThan(t.getRect(sortChip).top));
    expect(titleRect.bottom, lessThan(t.getRect(layoutChip).top));
    expect(t.getRect(layoutChip).right, closeTo(344, 1));
    expect(
      find.descendant(of: find.byType(AppBar), matching: sortChip),
      findsNothing,
    );
    expect(
      find.descendant(of: find.byType(AppBar), matching: layoutChip),
      findsNothing,
    );
  });
}
