import 'dart:io';

import 'package:burrow/services/import_helper.dart';
import 'package:burrow/services/library_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('importPaths copies cache-resident files into permanent storage', () async {
    final temp = await Directory.systemTemp.createTemp('burrow-ephemeral');
    addTearDown(() => temp.delete(recursive: true));
    // Mirrors file_picker on Android: picked files are copied into the app
    // cache dir and that ephemeral path is what the caller receives.
    final cache = Directory('${temp.path}/cache/file_picker/123')
      ..createSync(recursive: true);
    final docs = Directory('${temp.path}/docs')..createSync();
    final src = File('${cache.path}/novel.epub')..writeAsBytesSync([1, 2, 3]);

    final lib = LibraryService();
    final (added, failed) = await BookImporter.importPaths(
      lib,
      [src.path],
      ephemeralRoots: [Directory('${temp.path}/cache').path],
      destinationDir: docs.path,
    );

    expect(failed, 0);
    expect(added, hasLength(1));
    final bookPath = added.single.path;
    // The library must reference the permanent copy, not the cache path.
    expect(bookPath, startsWith(docs.path));
    expect(File(bookPath).readAsBytesSync(), [1, 2, 3]);
    // The ephemeral source stays put (not our job to clean it up).
    expect(src.existsSync(), isTrue);
  });

  test('importPaths leaves files outside ephemeral roots untouched', () async {
    final temp = await Directory.systemTemp.createTemp('burrow-ephemeral');
    addTearDown(() => temp.delete(recursive: true));
    final stable = Directory('${temp.path}/Download')..createSync();
    final docs = Directory('${temp.path}/docs')..createSync();
    final src = File('${stable.path}/novel.epub')..writeAsBytesSync([4, 5, 6]);

    final lib = LibraryService();
    final (added, failed) = await BookImporter.importPaths(
      lib,
      [src.path],
      ephemeralRoots: ['${temp.path}/cache'],
      destinationDir: docs.path,
    );

    expect(failed, 0);
    expect(added.single.path, src.path);
  });
}
