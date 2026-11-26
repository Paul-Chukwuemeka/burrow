import 'dart:async';

import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/screens/library_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/widgets/library_state_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a failed scan keeps a retry banner and stops its loader', (
    tester,
  ) async {
    final library = LibraryService();
    library.settings.scanMode = ScanMode.device;
    var scans = 0;

    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: LibraryScreen(
          library: library,
          requestPermission: () async => true,
          scanDevice: ({Set<String> knownPaths = const {}}) async {
            scans++;
            if (scans == 1) throw TimeoutException('scan');
            return <String>[];
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Scan device'));
    await tester.pumpAndSettle();

    expect(find.text('Scan timed out — try a specific folder'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(
      tester.widget<StatusBanner>(find.byType(StatusBanner)).status,
      StatusType.failed,
    );
    expect(
      find.descendant(
        of: find.byType(StatusBanner),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(scans, 2);
    expect(find.byType(StatusBanner), findsNothing);
  });
}
