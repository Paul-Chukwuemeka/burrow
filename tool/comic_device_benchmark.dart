// Isolated profile-mode harness. See docs/comic-io-benchmark.md.
// ignore_for_file: avoid_print, invalid_use_of_visible_for_testing_member
import 'dart:async';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:burrow/db/database.dart' as db;
import 'package:burrow/models/book.dart';
import 'package:burrow/screens/reader_screen.dart';
import 'package:burrow/services/library_service.dart';
import 'package:burrow/services/comic_decode_ahead.dart';
import 'package:burrow/src/rust/frb_generated.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

/// Frame timings reported by the engine since the last [frames.clear].
final frames = <FrameTiming>[];
final started = Stopwatch();
final initWatch = Stopwatch();

int frameCounter = 0;
int firstFrameMs = 0;
int peakRss = 0;
Timer? rssSampler;

const bool touchBenchmark = bool.fromEnvironment('BURROW_BENCH_TOUCH');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  initWatch.start();
  await RustLib.init();
  print('BURROW_BENCH rust_init_ms=${initWatch.elapsedMilliseconds}');

  final external = await getExternalStorageDirectory();
  final staged = '${external!.path}/benchmark.cbz';
  print('BURROW_BENCH waiting for $staged');
  while (!await File(staged).exists()) {
    await Future<void>.delayed(const Duration(seconds: 1));
  }
  final fixtureBytes = await File(staged).length();
  print('BURROW_BENCH fixture_bytes=$fixtureBytes');

  // Imported books live in app documents storage, not the FUSE-backed
  // external dir, so measure against an internal copy.
  final docs = await getApplicationDocumentsDirectory();
  final path = '${docs.path}/benchmark.cbz';
  if (!await File(path).exists() || await File(path).length() != fixtureBytes) {
    final copyWatch = Stopwatch()..start();
    await File(staged).copy(path);
    print('BURROW_BENCH staging_copy_ms=${copyWatch.elapsedMilliseconds}');
  }

  final database = db.AppDatabase.forTesting(NativeDatabase.memory());
  final book = Book(
    id: 'bench',
    title: 'Benchmark',
    author: '',
    path: path,
    format: BookFormat.cbz,
    addedAt: 1,
  );
  final library = LibraryService()
    ..debugAttachDatabase(database)
    ..debugAddAll([book]);
  await database.insertBook(db.bookToCompanion(book));

  if (touchBenchmark) {
    print('BURROW_BENCH touch_mode=1');
    runApp(
      MaterialApp(
        home: _BenchmarkLauncher(book: book, library: library),
      ),
    );
    return;
  }

  WidgetsBinding.instance.addTimingsCallback(frames.addAll);
  rssSampler = Timer.periodic(const Duration(milliseconds: 50), (_) {
    final rss = ProcessInfo.currentRss;
    if (rss > peakRss) peakRss = rss;
  });
  started.start();
  WidgetsBinding.instance.addPostFrameCallback(tickFrame);
  runApp(
    MaterialApp(
      home: ReaderScreen(book: book, library: library),
    ),
  );
  unawaited(runBenchmark());
}

/// Touch-driven mode used for a fair head-to-head comparison with another
/// reader. It renders a single library entry; tapping anywhere opens the
/// benchmark book with the same [ReaderScreen] and route as the real app.
class _BenchmarkLauncher extends StatelessWidget {
  const _BenchmarkLauncher({required this.book, required this.library});

  final Book book;
  final LibraryService library;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: InkWell(
        key: const ValueKey('benchmark-open'),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ReaderScreen(book: book, library: library),
            ),
          );
        },
        child: const SizedBox.expand(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.menu_book_rounded, size: 72),
                SizedBox(height: 16),
                Text(
                  'Benchmark',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
                ),
                SizedBox(height: 8),
                Text('Tap to open · 100 pages · 227 MiB'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void tickFrame(Duration _) {
  frameCounter++;
  if (firstFrameMs == 0) firstFrameMs = started.elapsedMilliseconds;
  WidgetsBinding.instance.addPostFrameCallback(tickFrame);
}

Element? findElement(bool Function(Element) test, [Element? root]) {
  Element? result;
  void visit(Element e) {
    if (result != null) return;
    if (test(e)) {
      result = e;
      return;
    }
    e.visitChildren(visit);
  }

  final start = root ?? WidgetsBinding.instance.rootElement;
  if (start != null) visit(start);
  return result;
}

Element? pageElement(int index) => findElement((e) {
  if (!e.widget.runtimeType.toString().endsWith('_LazyComicPageWidget')) {
    return false;
  }
  final dynamic widget = e.widget;
  return widget.pageIndex == index;
});

RawImage? pageImage(int index) {
  final page = pageElement(index);
  if (page == null) return null;
  final e = findElement(
    (e) => e.widget is RawImage && (e.widget as RawImage).image != null,
    page,
  );
  return e?.widget as RawImage?;
}

/// True when the page widget exists and has a resolved image, even if the
/// PageView built it off screen as a neighbor.
bool pageHasImage(int index) => pageImage(index) != null;

/// True when the page with a resolved image is inside the screen bounds.
bool pageVisibleWithImage(int index) {
  final image = pageImage(index);
  if (image == null) return false;
  final page = pageElement(index)!;
  final renderObject = page.renderObject;
  if (renderObject is! RenderBox || !renderObject.hasSize) return false;
  final center = renderObject.localToGlobal(
    renderObject.size.center(Offset.zero),
  );
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final size = MediaQueryData.fromView(view).size;
  return center.dx > 0 &&
      center.dx < size.width &&
      center.dy > 0 &&
      center.dy < size.height;
}

String decodedSize(int index) {
  final image = pageImage(index)?.image;
  return image == null ? 'unknown' : '${image.width}x${image.height}';
}

/// Polls without forcing frames, so [frames] and [frameCounter] only reflect
/// frames the app actually scheduled.
Future<void> waitFor(bool Function() ready, String label) async {
  final watch = Stopwatch()..start();
  while (!ready()) {
    if (watch.elapsed > const Duration(seconds: 30)) {
      throw StateError('Timeout: $label');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

double _percentile(List<double> sorted, double fraction) =>
    sorted[((sorted.length - 1) * fraction).round()];

void reportFrames(String phase) {
  final list = List<FrameTiming>.of(frames);
  frames.clear();
  if (list.isEmpty) {
    print('BURROW_BENCH frames_$phase n=0');
    return;
  }
  final build = list.map((f) => f.buildDuration.inMicroseconds / 1000).toList()
    ..sort();
  final raster =
      list.map((f) => f.rasterDuration.inMicroseconds / 1000).toList()..sort();
  String ms(double v) => v.toStringAsFixed(1);
  print(
    'BURROW_BENCH frames_$phase n=${list.length} '
    'build_p50=${ms(_percentile(build, .50))} '
    'build_p95=${ms(_percentile(build, .95))} '
    'build_max=${ms(build.last)} '
    'raster_p50=${ms(_percentile(raster, .50))} '
    'raster_p95=${ms(_percentile(raster, .95))} '
    'raster_max=${ms(raster.last)} '
    'build_gt16=${build.where((v) => v > 16.67).length} '
    'raster_gt16=${raster.where((v) => v > 16.67).length}',
  );
}

void reportMemory(String phase) {
  final rss = ProcessInfo.currentRss;
  if (rss > peakRss) peakRss = rss;
  print(
    'BURROW_BENCH memory_$phase '
    'rss_mb=${(rss / (1024 * 1024)).toStringAsFixed(1)} '
    'peak_rss_mb=${(peakRss / (1024 * 1024)).toStringAsFixed(1)}',
  );
}

Future<void> jumpAndMeasure(
  PageController controller,
  int index, {
  bool requireNewFrame = true,
}) async {
  final prebuilt = pageHasImage(index);
  final startFrame = frameCounter;
  final watch = Stopwatch()..start();
  controller.jumpToPage(index);
  await waitFor(
    () =>
        (!requireNewFrame || frameCounter > startFrame) &&
        pageVisibleWithImage(index),
    'page $index',
  );
  print(
    'BURROW_BENCH page=$index ready_ms=${watch.elapsedMilliseconds} '
    'prebuilt=$prebuilt decoded=${decodedSize(index)}',
  );
}

Future<void> runBenchmark() async {
  try {
    print(
      'BURROW_BENCH queue window=$comicDecodeAheadDefaultWindow '
      'reads=$comicDecodeAheadDefaultMaxReads '
      'warmups=$comicDecodeAheadDefaultMaxWarmups',
    );
    await waitFor(
      () => frameCounter > 0 && pageVisibleWithImage(0),
      'first page',
    );
    print(
      'BURROW_BENCH first_frame_ms=$firstFrameMs '
      'first_page_ms=${started.elapsedMilliseconds} '
      'decoded=${decodedSize(0)}',
    );
    reportMemory('first_page');

    final pager = findElement((e) => e.widget is PageView)!.widget as PageView;
    final controller = pager.controller!;
    await Future<void>.delayed(const Duration(seconds: 2));
    reportFrames('first_page_settle');

    // Sequential flips: the ordinary reading path.
    for (final index in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]) {
      await jumpAndMeasure(controller, index);
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    reportFrames('sequential');
    reportMemory('sequential');

    // Long forward jump: the case the scheduling change targets.
    await jumpAndMeasure(controller, 90);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    reportFrames('jump_forward');
    reportMemory('jump_forward');

    // Long backward jump: cached vs evicted page.
    await jumpAndMeasure(controller, 11);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    reportFrames('jump_backward');
    reportMemory('jump_backward');

    // Rapid double jump: stale work from the first target should not warm or
    // compete with the second target's window.
    frames.clear();
    controller.jumpToPage(20);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await jumpAndMeasure(controller, 60);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    reportFrames('rapid_jump');
    reportMemory('rapid_jump');

    await Future<void>.delayed(const Duration(seconds: 2));
    reportFrames('tail');
    reportMemory('tail');
    print('BURROW_BENCH done');
  } catch (e, st) {
    print('BURROW_BENCH error=$e $st');
  } finally {
    rssSampler?.cancel();
  }
}
