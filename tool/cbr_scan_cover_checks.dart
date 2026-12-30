// Tracked CBR scan-cover checks. Kept outside `test/` so the narrow
// test-commit policy is respected; run explicitly and in CI after building
// the host Rust release library:
//
//   cargo build --manifest-path rust/Cargo.toml --release
//   flutter test tool/cbr_scan_cover_checks.dart
import 'dart:async';
import 'dart:io';

import 'package:burrow/controllers/comic_controller.dart';
import 'package:burrow/db/database.dart';
import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/screens/library_screen.dart';
import 'package:burrow/services/epub/rust_epub_engine.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/src/rust/api/epub.dart' as rust;
import 'package:burrow/src/rust/frb_generated.dart';
import 'package:burrow/utils/cover_prep.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

int lastPngOffset(List<int> bytes) {
  const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  var last = -1;
  for (var i = 0; i + signature.length <= bytes.length; i++) {
    var matches = true;
    for (var j = 0; j < signature.length; j++) {
      if (bytes[i + j] != signature[j]) {
        matches = false;
        break;
      }
    }
    if (matches) last = i;
  }
  if (last < 0) throw StateError('mini.cbr has stored PNG payloads');
  return last;
}

List<int> corruptMiniCbrBytes() {
  final bytes = File('test/fixtures/epub/mini.cbr').readAsBytesSync();
  final lastPng = lastPngOffset(bytes);
  bytes[lastPng + 32] ^= 0xFF;
  return bytes;
}

Future<LibraryService> createService(Directory tmp) async {
  PathProviderPlatform.instance = _FakePathProvider(tmp.path);
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final service = LibraryService();
  // ignore: invalid_use_of_visible_for_testing_member
  service.debugAttachDatabase(db);
  addTearDown(service.dispose);
  return service;
}

Future<MetadataStatus> waitForNextMetadataCompleted(LibraryService service) =>
    service.metadataStatus
        .firstWhere((status) => status.type == MetadataStatusType.completed)
        .timeout(const Duration(seconds: 30));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    blockLibraryForOnboardingTest = false;
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    await RustLib.init();
  });

  test('normal CBR metadata carries the natural-first page as cover', () async {
    const path = 'test/fixtures/epub/mini.cbr';
    final actual = await const RustEpubEngine().extractMetadata(path);
    expect(actual.title, 'mini');
    expect(actual.coverBytes, isNotNull);

    final raw = await rust.extractMetadataCbr(path: path);
    final parsed = await rust.parseCbr(path: path);
    expect(raw.coverBytes, orderedEquals(parsed.pages.first.imageBytes));
    final downscaled = prepareCover(raw.coverBytes);
    expect(actual.coverBytes, orderedEquals(downscaled!));
  });

  test('corrupt CBR page payload becomes permanent metadata failure', () async {
    final tmp = Directory.systemTemp.createTempSync('burrow_cbr_checks_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final corrupt = File('${tmp.path}/corrupt-page.cbr')
      ..writeAsBytesSync(corruptMiniCbrBytes());

    await expectLater(
      const RustEpubEngine().extractMetadata(corrupt.path),
      throwsA(isA<FormatException>()),
    );
  });

  test('CBR metadata classifier uses actual prefixes, not filenames', () {
    const readFailure =
        'INVALID_ARCHIVE: reading page page1.png: checksum mismatch';
    expect(isRustCorruptCbrFailure(readFailure), isFalse);
    expect(isRustCorruptCbrMetadataFailure(readFailure), isTrue);
    expect(
      isRustCorruptCbrMetadataFailure(
        'COMIC_ERROR: Cannot open CBR: Permission denied',
      ),
      isFalse,
    );
    expect(
      isRustCorruptCbrMetadataFailure('LIMIT_STORAGE: reading page: disk full'),
      isFalse,
    );
    expect(
      isRustCorruptCbrMetadataFailure(
        'AnyhowException(INVALID_ARCHIVE: reading page page1.png: checksum mismatch)',
      ),
      isTrue,
    );
    expect(
      isRustCorruptCbrMetadataFailure(
        'LIMIT_STORAGE: reading page INVALID_ARCHIVE.png: disk full',
      ),
      isFalse,
    );
    expect(
      isRustCorruptCbrMetadataFailure(
        'AnyhowException(LIMIT_STORAGE: reading page INVALID_ARCHIVE.png: disk full)',
      ),
      isFalse,
    );
    expect(
      isRustCorruptCbrMetadataFailure(
        'LIMIT_STORAGE: reading page Not a valid CBR.png: disk full',
      ),
      isFalse,
    );
    expect(
      isRustCorruptCbrMetadataFailure(
        'AnyhowException(COMIC_ERROR: reading page INVALID_ARCHIVE.png: permission denied)',
      ),
      isFalse,
    );
    expect(
      isRustCorruptCbrMetadataFailure(
        'AnyhowException(INVALID_ARCHIVE: reading page COMIC_ERROR.png: corrupt)',
      ),
      isTrue,
    );
    expect(
      isRustCorruptCbrMetadataFailure(
        'Cannot open CBR: /books/Not a valid CBR.png: permission denied',
      ),
      isFalse,
    );
    expect(
      isRustCorruptCbrMetadataFailure(
        'AnyhowException(Cannot open CBR: /books/Not a valid CBR.png: permission denied)',
      ),
      isFalse,
    );
    expect(
      isRustCorruptCbrMetadataFailure('Not a valid CBR/RAR archive'),
      isTrue,
    );
    expect(
      isRustCorruptCbrMetadataFailure('prefix Not a valid CBR message'),
      isFalse,
    );
  });

  test('metadata worker marks corrupt CBR complete without a cover', () async {
    final tmp = Directory.systemTemp.createTempSync('burrow_cbr_worker_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final service = await createService(tmp);
    final corrupt = File('${tmp.path}/corrupt-page.cbr')
      ..writeAsBytesSync(corruptMiniCbrBytes());

    final completed = waitForNextMetadataCompleted(service);
    final book = await service.importFileFast(corrupt.path);
    await completed;

    expect(book, isNotNull);
    expect(book!.metadataComplete, isTrue);
    expect(book.coverPath, isNull);
  });

  test('metadata worker retries transient CBR permission failure', () async {
    if (Platform.isWindows) return;
    final tmp = Directory.systemTemp.createTempSync('burrow_cbr_retry_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final locked = File('${tmp.path}/locked.cbr')
      ..writeAsBytesSync(File('test/fixtures/epub/mini.cbr').readAsBytesSync());
    await Process.run('chmod', ['000', locked.path]);
    var readable = false;
    try {
      final handle = locked.openSync();
      handle.closeSync();
      readable = true;
    } catch (_) {}
    if (readable) {
      await Process.run('chmod', ['644', locked.path]);
      return;
    }

    final service = await createService(tmp);
    final firstCompleted = waitForNextMetadataCompleted(service);
    final book = await service.importFileFast(locked.path);
    await firstCompleted;

    expect(book, isNotNull);
    expect(book!.metadataComplete, isFalse);
    expect(book.coverPath, isNull);

    await Process.run('chmod', ['644', locked.path]);
    final retried = waitForNextMetadataCompleted(service);
    service.resumeMetadataExtraction();
    await retried;

    expect(book.metadataComplete, isTrue);
    expect(book.coverPath, isNotNull);
    expect(File(book.coverPath!).existsSync(), isTrue);
  });

  test('over-bound solid CBR defers scan cover and backfills on open', () async {
    final tmp = Directory.systemTemp.createTempSync('burrow_cbr_solid_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final cbr = File('${tmp.path}/Saga #054.cbr')
      ..writeAsBytesSync(
        File('rust/tests/fixtures/cbr_over_bound_solid.cbr').readAsBytesSync(),
      );

    final service = await createService(tmp);
    final firstCompleted = waitForNextMetadataCompleted(service);
    final book = await service.importFileFast(cbr.path);
    await firstCompleted;

    expect(book, isNotNull);
    expect(book!.metadataComplete, isTrue);
    expect(book.coverPath, isNull);

    final ctrl = ComicReaderController(
      book: book,
      settings: ReaderSettings(),
      library: service,
    );
    final coverReady = Completer<void>();
    void onChange() {
      if ((service.bookById(book.id) ?? book).coverPath != null &&
          !coverReady.isCompleted) {
        coverReady.complete();
      }
    }
    service.addListener(onChange);
    addTearDown(() => service.removeListener(onChange));

    await ctrl.loadComicPages();
    expect(ctrl.comicError, isNull);
    onChange();
    await coverReady.future.timeout(const Duration(seconds: 30));

    final savedCover = (service.bookById(book.id) ?? book).coverPath;
    expect(savedCover, isNotNull);
    expect(File(savedCover!).existsSync(), isTrue);
    ctrl.dispose();
  });
}
