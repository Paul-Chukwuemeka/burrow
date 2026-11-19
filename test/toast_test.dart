import 'package:burrow/theme/burrow_tokens.dart';
import 'package:burrow/widgets/toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Toasts are shown from widgets inside the tree — the same way screens do
  // it — so every test drives a button that calls BurrowToast.show.
  Future<void> pumpButtonHarness(
    WidgetTester tester, {
    bool centered = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () =>
                    BurrowToast.show(context, 'Saved', centered: centered),
                child: const Text('show'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('toast pill appears after show', (tester) async {
    await pumpButtonHarness(tester);

    expect(find.text('Saved'), findsNothing);
    await tester.tap(find.text('show'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Saved'), findsOneWidget);
  });

  testWidgets('toast message is announced as a live region', (tester) async {
    await pumpButtonHarness(tester);

    await tester.tap(find.text('show'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('toast-live-region')), findsOneWidget);
  });

  testWidgets('pill is anchored just above the FAB spot', (tester) async {
    await pumpButtonHarness(tester);

    await tester.tap(find.text('show'));
    await tester.pump();
    await tester.pump();

    final positioned = tester.widget<Positioned>(
      find
          .ancestor(of: find.text('Saved'), matching: find.byType(Positioned))
          .first,
    );
    expect(positioned.right, Burrow.fabMargin);
    // Stacked directly on top of the FAB: FAB margin + FAB height + a gap.
    expect(
      positioned.bottom,
      Burrow.fabMargin + Burrow.fabHeight + Burrow.toastGap,
    );
  });

  testWidgets('centered toast sits in the middle of the screen', (
    tester,
  ) async {
    await pumpButtonHarness(tester, centered: true);

    await tester.tap(find.text('show'));
    await tester.pump();
    await tester.pump();

    final positioned = tester.widget<Positioned>(
      find
          .ancestor(of: find.text('Saved'), matching: find.byType(Positioned))
          .first,
    );
    expect(positioned.left, Burrow.fabMargin);
    expect(positioned.right, Burrow.fabMargin);
    expect(
      positioned.bottom,
      Burrow.fabMargin + Burrow.fabHeight + Burrow.toastGap,
    );

    final screenWidth = tester.getSize(find.byType(Scaffold)).width;
    final pillRect = tester.getRect(
      find
          .ancestor(of: find.text('Saved'), matching: find.byType(Material))
          .first,
    );
    expect(pillRect.center.dx, closeTo(screenWidth / 2, 0.5));
  });

  testWidgets('toast auto-dismisses after its duration', (tester) async {
    await pumpButtonHarness(tester);

    await tester.tap(find.text('show'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Saved'), findsOneWidget);

    await tester.pump(BurrowToast.defaultDuration);
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Saved'), findsNothing);
  });

  testWidgets('a new toast replaces the one on screen', (tester) async {
    await pumpButtonHarness(tester);

    await tester.tap(find.text('show'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Saved'), findsOneWidget);

    await tester.tap(find.text('show'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Saved'), findsOneWidget);
  });

  testWidgets('custom duration is honored', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => BurrowToast.show(
                  context,
                  'Copied',
                  duration: const Duration(seconds: 1),
                ),
                child: const Text('show'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('show'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Copied'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Copied'), findsNothing);
  });

  testWidgets('an action label renders a button that dismisses the pill', (
    tester,
  ) async {
    var undone = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => BurrowToast.show(
                  context,
                  'Archived 2 books',
                  actionLabel: 'Undo',
                  onAction: () => undone++,
                ),
                child: const Text('show'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('show'));
    await tester.pump();
    await tester.pump();
    // Let the enter animation finish so the button is on-screen and hittable.
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Archived 2 books'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    final action = find.ancestor(
      of: find.text('Undo'),
      matching: find.byType(TextButton),
    ).first;
    expect(
      tester.getSize(action).height,
      greaterThanOrEqualTo(48),
      reason: 'toast action must have a 48dp touch target',
    );

    await tester.tap(find.text('Undo'));
    await tester.pump();

    expect(undone, 1);
    // The action hides the pill on its way out.
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Archived 2 books'), findsNothing);
  });

  testWidgets('no action button appears without a label', (tester) async {
    await pumpButtonHarness(tester);

    await tester.tap(find.text('show'));
    await tester.pump();
    await tester.pump();

    expect(find.byType(TextButton), findsNothing);

    await tester.pump(BurrowToast.defaultDuration);
    await tester.pump(const Duration(milliseconds: 600));
  });
}
