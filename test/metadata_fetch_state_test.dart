import 'dart:async';
import 'dart:io';

import 'package:burrow/models/book.dart';
import 'package:burrow/screens/metadata_fetch_screen.dart';
import 'package:burrow/services/metadata_api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Book _book() => Book(
  id: 'meta-state',
  title: 'The Hobbit',
  author: 'J.R.R. Tolkien',
  path: '/tmp/meta-state.epub',
  format: BookFormat.epub,
  addedAt: 1,
);

Future<void> _pump(
  WidgetTester tester,
  Future<List<ApiBookMetadata>> Function(String) search,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: MetadataFetchScreen(
        book: _book(),
        onSelected: (_) {},
        search: search,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('offline failure shows recovery copy and a retry', (
    tester,
  ) async {
    var calls = 0;
    await _pump(tester, (query) async {
      calls++;
      if (calls == 1) throw const SocketException('offline');
      return [const ApiBookMetadata(title: 'Found title')];
    });

    await tester.tap(find.text('Auto-fetch from book data'));
    await tester.pumpAndSettle();

    expect(
      find.text('No internet connection. Check your network and try again.'),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Found title'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(calls, 2);
  });

  testWidgets('a running search disables duplicate submits', (tester) async {
    final pending = Completer<List<ApiBookMetadata>>();
    var calls = 0;
    await _pump(tester, (query) {
      calls++;
      return pending.future;
    });

    await tester.tap(find.text('Auto-fetch from book data'));
    await tester.pump();

    // Both submit paths are disabled while the first request is in flight.
    final searchButton = tester.widget<IconButton>(
      find.byKey(const Key('metadata-search')),
    );
    expect(searchButton.onPressed, isNull);

    pending.complete([const ApiBookMetadata(title: 'Only once')]);
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(find.text('Only once'), findsOneWidget);
  });

  testWidgets('existing results stay visible while a refresh runs', (
    tester,
  ) async {
    final pending = Completer<List<ApiBookMetadata>>();
    var calls = 0;
    await _pump(tester, (query) {
      calls++;
      if (calls == 1) {
        return Future.value([const ApiBookMetadata(title: 'First result')]);
      }
      return pending.future;
    });

    await tester.tap(find.text('Auto-fetch from book data'));
    await tester.pumpAndSettle();
    expect(find.text('First result'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'another query');
    await tester.tap(find.byKey(const Key('metadata-search')));
    await tester.pump();

    expect(find.text('First result'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsWidgets);

    pending.complete([const ApiBookMetadata(title: 'Second result')]);
    await tester.pumpAndSettle();
    expect(find.text('Second result'), findsOneWidget);
    expect(find.text('First result'), findsNothing);
  });
}
