import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../src/rust/api/epub.dart' as rust;
import '../utils/comic_archive.dart';
import 'comic_errors.dart';

/// Read access to comic page bytes, decoupled from the archive format.
abstract interface class ComicPageSource {
  int get pageCount;
  List<ComicPageMeta> get pages;
  Future<Uint8List> loadPage(int index);
  Uint8List? peekPage(int index);
  bool isCached(int index);
  void evictOutside(int center, {int margin = 5});
  void dispose();
}

/// Progress snapshot for a solid CBR's background extraction pass.
class ComicProgress {
  const ComicProgress({
    required this.running,
    required this.completed,
    required this.total,
    required this.cancelled,
    this.error,
  });

  static const idle = ComicProgress(
    running: false,
    completed: 0,
    total: 0,
    cancelled: false,
  );

  final bool running;
  final int completed;
  final int total;
  final bool cancelled;
  final String? error;

  double get fraction => total == 0 ? 0 : (completed / total).clamp(0, 1);
}

/// Optional extension implemented by lazy sources that can report solid-CBR
/// extraction progress and cancel it cleanly.
abstract interface class ComicPageProgressSource {
  bool get isSolid;
  ComicProgress get progress;
  Stream<ComicProgress> get progressStream;
  Future<void> cancelSolidExtraction();
}

/// File-backed CBZ/CBR source. Only requested pages cross the Rust bridge.
class ComicPageProvider implements ComicPageSource, ComicPageProgressSource {
  ComicPageProvider._(
    this._handle,
    this.pages, {
    required this.isSolid,
    required Directory cacheRoot,
    required String solidCacheDir,
  }) : _cacheRoot = cacheRoot,
       _solidCacheDir = solidCacheDir;

  final rust.ComicHandle _handle;
  @override
  final List<ComicPageMeta> pages;
  @override
  final bool isSolid;
  @override
  int get pageCount => pages.length;

  static const _maxCacheBytes = 32 * 1024 * 1024;
  static const _maxCacheEntries = 7;
  static const _maxConcurrentReads = 2;
  static const _solidPollInterval = Duration(milliseconds: 120);
  static const _maxPageBytes = 512 * 1024 * 1024;
  static const _maxDecodedEdge = 100000;
  static const _maxDecodedPixels = 160000000;
  static Directory? _configuredCacheRoot;
  static int _nextCacheId = 0;

  /// Sets the app cache directory used for solid-extraction caches and RAR5
  /// scratch files. Tests and headless tools fall back to the system temp dir.
  static void configureCacheDirectory(Directory directory) {
    _configuredCacheRoot = directory;
  }

  final LinkedHashMap<int, Uint8List> _cache = LinkedHashMap();
  final Map<int, Future<Uint8List>> _pending = {};
  int _cacheBytes = 0;
  int _activeReads = 0;
  final Queue<Completer<void>> _readWaiters = Queue();
  bool _disposed = false;
  bool _disposedCleanupStarted = false;
  bool _solidCancelled = false;

  final Directory _cacheRoot;
  final String _solidCacheDir;
  Timer? _solidPollTimer;
  ComicProgress _progress = ComicProgress.idle;
  final StreamController<ComicProgress> _progressController =
      StreamController<ComicProgress>.broadcast();

  @override
  ComicProgress get progress => _progress;

  @override
  Stream<ComicProgress> get progressStream => _progressController.stream;

  static Future<ComicPageProvider> open(
    String path, {
    int solidCacheQuotaBytes = 2 * 1024 * 1024 * 1024,
    int maxConcurrentReads = _maxConcurrentReads,
  }) async {
    // Preserve the reader's missing-file error while Rust opens the archive.
    if (!File(path).existsSync()) {
      throw FileSystemException('File not found', path);
    }
    final isCbr =
        path.toLowerCase().endsWith('.cbr') ||
        path.toLowerCase().endsWith('.rar');
    final base = _configuredCacheRoot ?? Directory.systemTemp;
    if (!await base.exists()) await base.create(recursive: true);
    final safeId = '${DateTime.now().microsecondsSinceEpoch}_${_nextCacheId++}';
    final cacheRoot = Directory(p.join(base.path, 'burrow_comic_$safeId'));
    await cacheRoot.create(recursive: true);
    rust.ComicHandle? handle;
    try {
      if (isCbr) {
        final scratch = Directory(p.join(cacheRoot.path, 'scratch'));
        await scratch.create(recursive: true);
        handle = await rust.openCbrPages(path: path, scratchDir: scratch.path);
      } else {
        handle = await rust.openCbzPages(path: path);
      }
      final opened = handle;
      final names = await rust.cbzPageNames(handle: opened);
      final solid = isCbr && await rust.comicIsSolid(handle: opened);
      final provider = ComicPageProvider._(
        opened,
        List.generate(
          names.length,
          (i) => ComicPageMeta(
            index: i,
            entryName: names[i],
            intrinsicWidth: 0,
            intrinsicHeight: 0,
          ),
        ),
        isSolid: solid,
        cacheRoot: cacheRoot,
        solidCacheDir: isCbr ? p.join(cacheRoot.path, 'solid') : '',
      );
      provider._readConcurrencyLimit = maxConcurrentReads.clamp(1, 8);
      if (solid) {
        try {
          await rust.cbrStartSolidExtraction(
            handle: opened,
            cacheDir: provider._solidCacheDir,
            cacheQuotaBytes: BigInt.from(solidCacheQuotaBytes),
          );
        } catch (error) {
          await rust.closeComic(handle: opened);
          await _deleteQuietly(cacheRoot);
          throw ComicException.parse(error);
        }
        provider._startSolidProgressPolling();
      }
      return provider;
    } catch (error) {
      final opened = handle;
      if (opened != null) {
        try {
          await rust.closeComic(handle: opened);
        } catch (_) {}
      }
      await _deleteQuietly(cacheRoot);
      if (error is ComicException || error is FormatException) rethrow;
      final parsed = ComicException.parse(error);
      if (parsed.kind == ComicErrorKind.other) rethrow;
      throw parsed;
    }
  }

  int _readConcurrencyLimit = _maxConcurrentReads;

  void _startSolidProgressPolling() {
    unawaited(_refreshProgress());
    _solidPollTimer?.cancel();
    _solidPollTimer = Timer.periodic(_solidPollInterval, (_) {
      unawaited(_refreshProgress());
    });
  }

  Future<void> _refreshProgress() async {
    if (_disposed) return;
    try {
      final dto = await rust.cbrSolidProgress(handle: _handle);
      if (_disposed) return;
      final next = ComicProgress(
        running: dto.running,
        completed: dto.completed,
        total: dto.total,
        cancelled: dto.cancelled,
        error: dto.error,
      );
      final changed =
          next.running != _progress.running ||
          next.completed != _progress.completed ||
          next.total != _progress.total ||
          next.cancelled != _progress.cancelled ||
          next.error != _progress.error;
      _progress = next;
      if (changed && !_progressController.isClosed) {
        _progressController.add(next);
      }
      if (!next.running) {
        _solidPollTimer?.cancel();
        _solidPollTimer = null;
      }
    } catch (error) {
      if (!_disposed) {
        _progress = ComicProgress(
          running: false,
          completed: _progress.completed,
          total: _progress.total,
          cancelled: false,
          error: ComicException.parse(error).message,
        );
        if (!_progressController.isClosed) {
          _progressController.add(_progress);
        }
      }
      _solidPollTimer?.cancel();
      _solidPollTimer = null;
    }
  }

  @override
  Future<Uint8List> loadPage(int index) {
    if (_disposed) return Future.error(StateError('Comic source is closed'));
    if (index < 0 || index >= pageCount) {
      return Future.error(RangeError.index(index, pages));
    }
    final cached = _cache.remove(index);
    if (cached != null) {
      _cache[index] = cached;
      return Future.value(cached);
    }
    return _pending.putIfAbsent(index, () {
      final future = _readPageBounded(index);
      // Remove the request on either success or failure without introducing an
      // unhandled error from a detached future.
      future.then<void>(
        (_) => _pending.remove(index),
        onError: (Object _, StackTrace _) {
          _pending.remove(index);
        },
      );
      return future;
    });
  }

  Future<T> _withReadSlot<T>(Future<T> Function() action) async {
    if (_activeReads >= _readConcurrencyLimit) {
      final waiter = Completer<void>();
      _readWaiters.add(waiter);
      await waiter.future;
    }
    _activeReads++;
    try {
      return await action();
    } finally {
      _activeReads--;
      if (_readWaiters.isNotEmpty) {
        _readWaiters.removeFirst().complete();
      }
    }
  }

  Future<Uint8List> _readPageBounded(int index) {
    return _withReadSlot(() => _readPage(index));
  }

  Future<Uint8List> _readPage(int index) async {
    if (_disposed) throw StateError('Comic source is closed');
    if (isSolid && (_solidCancelled || _progress.cancelled)) {
      throw const ComicException(
        kind: ComicErrorKind.cancelled,
        message: 'Solid comic extraction was cancelled.',
      );
    }
    late final Uint8List bytes;
    try {
      if (isSolid) {
        bytes = await rust.cbrReadSolidPage(handle: _handle, index: index);
      } else {
        bytes = await rust.readCbzPage(handle: _handle, index: index);
      }
    } catch (error) {
      throw ComicException.parse(error);
    }
    if (bytes.length > _maxPageBytes) {
      throw ComicException(
        kind: ComicErrorKind.limitPage,
        message:
            'Page ${index + 1} (${pages[index].entryName}) exceeds the 512 MB page limit.',
      );
    }
    if (!_disposed) {
      final (width, height) = decodeImageDimensions(bytes);
      if (width > _maxDecodedEdge ||
          height > _maxDecodedEdge ||
          width * height > _maxDecodedPixels) {
        throw ComicException(
          kind: ComicErrorKind.limitPage,
          message:
              'Page ${index + 1} (${pages[index].entryName}) dimensions ${width}x$height exceed the decoded image limit.',
        );
      }
      pages[index] = ComicPageMeta(
        index: index,
        entryName: pages[index].entryName,
        intrinsicWidth: width,
        intrinsicHeight: height,
      );
      _cache[index] = bytes;
      _cacheBytes += bytes.length;
      while (_cache.length > _maxCacheEntries ||
          (_cacheBytes > _maxCacheBytes && _cache.length > 1)) {
        final removed = _cache.remove(_cache.keys.first)!;
        _cacheBytes -= removed.length;
      }
    }
    return bytes;
  }

  @override
  Uint8List? peekPage(int index) => _cache[index];
  @override
  bool isCached(int index) => _cache.containsKey(index);

  @override
  void evictOutside(int center, {int margin = 5}) {
    final remove = _cache.keys
        .where((i) => (i - center).abs() > margin)
        .toList();
    for (final index in remove) {
      _cacheBytes -= _cache.remove(index)!.length;
    }
  }

  @override
  Future<void> cancelSolidExtraction() async {
    if (!isSolid) return;
    _solidCancelled = true;
    _solidPollTimer?.cancel();
    _solidPollTimer = null;
    try {
      await rust.cbrCancelSolidExtraction(handle: _handle);
    } catch (_) {}
    _progress = ComicProgress(
      running: false,
      completed: _progress.completed,
      total: _progress.total,
      cancelled: true,
      error: _progress.error,
    );
    if (!_progressController.isClosed) {
      _progressController.add(_progress);
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _solidPollTimer?.cancel();
    _solidPollTimer = null;
    _cache.clear();
    _cacheBytes = 0;
    unawaited(_progressController.close());
    unawaited(_disposeAsync());
  }

  Future<void> _disposeAsync() async {
    // Release any readers blocked waiting on a solid extraction pass before
    // waiting for those calls to settle.
    try {
      await rust.cbrCancelSolidExtraction(handle: _handle);
    } catch (_) {}
    // The bridge consumes the handle on close; wait for borrowed reads first.
    final reads = _pending.values.toList();
    await Future.wait(
      reads.map(
        (f) => f.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      ),
    );
    try {
      await rust.closeComic(handle: _handle);
    } catch (_) {}
    await _disposeStorage();
  }

  Future<void> _disposeStorage() async {
    if (_disposedCleanupStarted) return;
    _disposedCleanupStarted = true;
    await _deleteQuietly(_cacheRoot);
  }

  static Future<void> _deleteQuietly(Directory dir) async {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }
}

/// Metadata for a single comic page (no image bytes).
class ComicPageMeta {
  const ComicPageMeta({
    required this.index,
    required this.entryName,
    required this.intrinsicWidth,
    required this.intrinsicHeight,
  });

  final int index;
  final String entryName;
  final int intrinsicWidth;
  final int intrinsicHeight;
}
