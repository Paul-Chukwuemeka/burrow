import 'dart:io';

import 'package:burrow/db/database.dart' as db;
import 'package:burrow/models/book.dart';
import 'package:burrow/screens/reader_screen.dart';
import 'package:burrow/services/brightness_controller.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/services/read_aloud_platform.dart';
import 'package:burrow/src/rust/frb_generated.dart';
import 'package:burrow/widgets/read_aloud_card.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';

class _FakeWakelock extends WakelockPlusPlatformInterface {
  @override
  Future<void> toggle({required bool enable}) async {}
  @override
  Future<bool> get enabled async => false;
}

class _FakeEngine implements ReadAloudEngine {
  int stops = 0;

  @override
  void Function(String utteranceId)? onUtteranceCompleted;
  @override
  void Function(String utteranceId)? onUtteranceError;
  @override
  void Function()? onPlaybackStopped;
  @override
  void Function()? onPlaybackResumed;
  @override
  void Function(int sentences)? onSkipRequested;
  @override
  void Function()? onTtsUnavailable;

  @override
  Future<bool> speak({
    required String text,
    required String utteranceId,
  }) async => true;

  @override
  Future<void> stop() async => stops++;

  @override
  Future<bool> setRate(double rate) async => true;

  @override
  Future<bool> setPitch(double pitch) async => true;

  @override
  Future<List<ReadAloudVoice>> listVoices() async => const [];

  @override
  Future<bool> setVoice(String? voiceName) async => true;

  @override
  Future<void> setMediaMetadata({
    required String title,
    required String author,
    required String chapter,
    String? coverPath,
  }) async {}

  @override
  void dispose() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => await RustLib.init());

  late Directory tmp;
  late db.AppDatabase database;
  late LibraryService library;
  late Book book;
  final engine = _FakeEngine();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    WakelockPlusPlatformInterface.instance = _FakeWakelock();
    BrightnessController.instance = BrightnessController(
      getCurrent: () async => 0.5,
      setBrightness: (_) async {},
      resetBrightness: () async {},
    );
    tmp = await Directory.systemTemp.createTemp('burrow_card');
    final file = File('${tmp.path}/Book.txt');
    await file.writeAsString(
      'Chapter One\n\n${List.generate(40, (i) => 'Line $i with words.').join('\n')}',
    );
    database = db.AppDatabase.forTesting(NativeDatabase.memory());
    book = Book(
      id: 'b1',
      title: 'Book',
      author: 'Author',
      path: file.path,
      format: BookFormat.txt,
      addedAt: 1,
    );
    library = LibraryService()
      ..debugAttachDatabase(database)
      ..debugAddAll([book]);
    await database.insertBook(db.bookToCompanion(book));
  });

  tearDown(() async {
    BrightnessController.instance = BrightnessController();
    await database.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  testWidgets('card appears at bottom left and moves above bottom chrome',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);
    addTearDown(() => tester.pumpWidget(const SizedBox()));

    await tester.pumpWidget(
      MaterialApp(
        home: ReaderScreen(
          book: book,
          library: library,
          readAloudEngine: engine,
        ),
      ),
    );
    for (var i = 0; i < 100; i++) {
      if (tester
          .state<ReaderScreenState>(find.byType(ReaderScreen))
          .debugHasDocument) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    expect(find.byType(ReadAloudCard), findsNothing);

    await tester
        .state<ReaderScreenState>(find.byType(ReaderScreen))
        .debugStartReadAloud();
    await tester.pump();

    expect(find.byType(ReadAloudCard), findsOneWidget);
    final closedBottom = tester.getBottomLeft(find.byType(ReadAloudCard)).dy;
    expect(tester.getTopLeft(find.byType(ReadAloudCard)).dx, lessThan(20));

    await tester.tapAt(const Offset(206, 450));
    await tester.pump();
    await tester.tapAt(const Offset(206, 450));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    final openBottom = tester.getBottomLeft(find.byType(ReadAloudCard)).dy;
    expect(openBottom, lessThan(closedBottom));
  });

  testWidgets('chrome play button starts read aloud when card is hidden',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);
    addTearDown(() => tester.pumpWidget(const SizedBox()));

    await tester.pumpWidget(
      MaterialApp(
        home: ReaderScreen(
          book: book,
          library: library,
          readAloudEngine: engine,
        ),
      ),
    );
    for (var i = 0; i < 100; i++) {
      if (tester
          .state<ReaderScreenState>(find.byType(ReaderScreen))
          .debugHasDocument) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    final state = tester.state<ReaderScreenState>(find.byType(ReaderScreen));
    for (var i = 0; i < 200; i++) {
      if (state.debugAllReady && state.debugHasController) break;
      await tester.pump();
    }
    await tester.tapAt(const Offset(206, 450));
    await tester.pump();
    await tester.tapAt(const Offset(206, 450));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byType(ReadAloudCard), findsNothing);
    expect(find.byTooltip('Read aloud'), findsOneWidget);

    await tester.tap(find.byTooltip('Read aloud'));
    await tester.pumpAndSettle();

    expect(find.byType(ReadAloudCard), findsOneWidget);
    expect(find.byTooltip('Read aloud'), findsNothing);
  });

  testWidgets('card stays visible when narration is paused', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);
    addTearDown(() => tester.pumpWidget(const SizedBox()));

    await tester.pumpWidget(
      MaterialApp(
        home: ReaderScreen(
          book: book,
          library: library,
          readAloudEngine: engine,
        ),
      ),
    );
    for (var i = 0; i < 100; i++) {
      if (tester
          .state<ReaderScreenState>(find.byType(ReaderScreen))
          .debugHasDocument) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester
        .state<ReaderScreenState>(find.byType(ReaderScreen))
        .debugStartReadAloud();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Pause'));
    await tester.pumpAndSettle();

    expect(find.byType(ReadAloudCard), findsOneWidget);
    expect(find.byTooltip('Play'), findsOneWidget);
  });

  testWidgets('dismiss stops narration and hides the card', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    final localEngine = _FakeEngine();

    await tester.pumpWidget(
      MaterialApp(
        home: ReaderScreen(
          book: book,
          library: library,
          readAloudEngine: localEngine,
        ),
      ),
    );
    for (var i = 0; i < 100; i++) {
      if (tester
          .state<ReaderScreenState>(find.byType(ReaderScreen))
          .debugHasDocument) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester
        .state<ReaderScreenState>(find.byType(ReaderScreen))
        .debugStartReadAloud();
    await tester.pumpAndSettle();

    final before = localEngine.stops;
    await tester.tap(find.byTooltip('Read aloud options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dismiss player'));
    await tester.pumpAndSettle();

    expect(localEngine.stops, greaterThan(before));
    expect(find.byType(ReadAloudCard), findsNothing);
  });
}
