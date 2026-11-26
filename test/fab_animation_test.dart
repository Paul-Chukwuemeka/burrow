import 'package:burrow/models/book.dart';
import 'package:burrow/screens/library_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/widgets/library_header.dart';
import 'package:burrow/widgets/progressive_blur.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Book _fakeBook(String id) => Book(
  id: id,
  title: 'Book $id',
  author: 'Author $id',
  path: '/tmp/fab-$id.epub',
  format: BookFormat.epub,
  addedAt: 1,
);

Future<void> _pumpLibrary(WidgetTester t, LibraryService lib) async {
  t.view.devicePixelRatio = 1.0;
  t.view.physicalSize = const Size(412, 915);
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: LibraryScreen(library: lib)));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('FAB icon rotates when the menu opens', (t) async {
    final lib = LibraryService()..debugAddAll([_fakeBook('a')]);
    addTearDown(lib.dispose);
    await _pumpLibrary(t, lib);

    expect(find.byType(AnimatedRotation), findsOneWidget);
    expect(t.widget<AnimatedRotation>(find.byType(AnimatedRotation)).turns, 0);

    await t.tap(find.byTooltip('Add book'));
    await t.pump(const Duration(milliseconds: 50));

    expect(
      t.widget<AnimatedRotation>(find.byType(AnimatedRotation)).turns,
      0.125,
    );
  });

  testWidgets('FAB background animates with the rotation', (t) async {
    final lib = LibraryService()..debugAddAll([_fakeBook('a')]);
    addTearDown(lib.dispose);
    await _pumpLibrary(t, lib);

    final fab = find.ancestor(
      of: find.byType(AnimatedRotation),
      matching: find.byType(FloatingActionButton),
    );
    Color background() => t.widget<FloatingActionButton>(fab).backgroundColor!;

    final start = background();
    await t.tap(find.byTooltip('Add book'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    final mid = background();
    await t.pumpAndSettle();
    final end = background();

    expect(mid, isNot(start));
    expect(mid, isNot(end));
  });

  testWidgets('opening the menu blurs the backdrop instead of dimming it', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final lib = LibraryService()..debugAddAll([_fakeBook('a')]);
    addTearDown(lib.dispose);
    await _pumpLibrary(t, lib);

    expect(find.byType(ProgressiveBlur), findsNothing);

    await t.tap(find.byTooltip('Add book'));
    await t.pumpAndSettle();

    expect(find.byType(ProgressiveBlur), findsOneWidget);
  });

  testWidgets('menu item rises out of the FAB and settles in place', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => FabMenuItem(
                icon: Icons.upload_file_outlined,
                label: 'Import file',
                scheme: Theme.of(context).colorScheme,
                delay: 0,
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    );

    Transform translateOf(WidgetTester tester) => tester
        .widgetList<Transform>(
          find.descendant(
            of: find.byType(FabMenuItem),
            matching: find.byType(Transform),
          ),
        )
        .first;

    expect(translateOf(t).transform.getTranslation().y, greaterThan(0));
    await t.pumpAndSettle();
    expect(translateOf(t).transform.getTranslation().y, 0);
  });
}
