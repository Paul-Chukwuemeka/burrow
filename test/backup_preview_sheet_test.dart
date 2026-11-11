import 'package:burrow/services/backup_service.dart';
import 'package:burrow/widgets/backup_preview_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const counts = BackupCounts(
    books: 3,
    bookmarks: 2,
    highlights: 5,
    readingSessions: 4,
    collections: 1,
    collectionBooks: 2,
  );

  Future<void> openSheet(
    WidgetTester tester,
    void Function(bool?) onResult,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () async {
                  onResult(
                    await showBackupPreviewSheet(
                      context,
                      counts: counts,
                      exportedAt: DateTime(2026, 11, 11),
                      appVersion: '1.0.0+1',
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the counts and returns true on Restore', (tester) async {
    bool? result;
    await openSheet(tester, (value) => result = value);

    expect(find.textContaining('3 books'), findsOneWidget);
    expect(find.textContaining('5 highlights'), findsOneWidget);

    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();

    expect(result, isTrue);
  });

  testWidgets('returns false on Cancel', (tester) async {
    bool? result;
    await openSheet(tester, (value) => result = value);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(result, isFalse);
  });
}
