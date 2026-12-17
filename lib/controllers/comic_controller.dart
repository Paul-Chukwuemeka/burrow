import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/book.dart';
import '../models/page_spread.dart';
import '../models/reader_settings.dart';
import '../services/comic_page_provider.dart';
import '../services/comic_errors.dart';
import '../services/library_service.dart';

class ComicReaderController extends ChangeNotifier {
  /// Page-flip duration. The reader widget sets this to zero when the platform
  /// asks for reduced motion.
  Duration flipDuration = const Duration(milliseconds: 220);
  ComicReaderController({
    required this.book,
    required this.settings,
    required this.library,
    this.onPageFlipped,
    this.onHorizontalPageTarget,
  });

  final Book book;
  final ReaderSettings settings;
  final LibraryService library;
  final VoidCallback? onPageFlipped;

  /// Called synchronously with the target page before a horizontal flip,
  /// slider jump, or go-to-page moves the pager, so the decode-ahead queue
  /// can prioritize that page before the pager starts animating.
  final ValueChanged<int>? onHorizontalPageTarget;

  List<Uint8List> comicPages = [];

  /// Intrinsic dimensions for CBR pages, captured at parse (Rust supplies
  /// them per image) so the decode-ahead pass can bound decodes the same way
  /// the CBZ provider's metadata already does.
  List<ComicPageMeta> comicPageMetas = const [];

  /// Page metadata for either backing: the CBZ provider's list, or the
  /// parse-time list captured for CBR.
  ComicPageMeta? pageMetaAt(int index) {
    final source = comicPageProvider?.pages ?? comicPageMetas;
    return index >= 0 && index < source.length ? source[index] : null;
  }

  int comicPage = 0;
  bool comicLoading = true;

  /// Whether the paged viewer currently pairs pages side by side.
  bool spreadMode = false;
  bool _pagingSpreads = false;
  bool _pagingStale = false;
  ScrollController? comicVerticalScrollController;
  bool comicVerticalListenerAttached = false;
  ComicPageSource? comicPageProvider;
  final Set<int> comicPagesLoading = {};
  PageController? comicPageController;
  bool comicPreviewVisible = false;
  String? comicError;
  bool comicErrorCanRelink = false;
  ComicProgress comicProgress = ComicProgress.idle;
  StreamSubscription<ComicProgress>? _comicProgressSubscription;
  final ScrollController comicPreviewScrollController = ScrollController();

  /// Per-page keys for the vertical list. Comic pages have variable heights,
  /// so jumps target actual item positions via [Scrollable.ensureVisible]
  /// instead of assuming every page is exactly one viewport tall.
  final Map<int, GlobalKey> _verticalPageKeys = {};

  /// Stable key for vertical-list item [index], created on demand.
  GlobalKey verticalPageKey(int index) {
    _evictOldKeys(index);
    return _verticalPageKeys.putIfAbsent(index, () => GlobalKey());
  }

  /// Index of the page whose top edge is nearest [viewportTop], using the
  /// per-page keys. Falls back to [comicPage] before items are laid out.
  int nearestPageIndex(double viewportTop) {
    var best = comicPage;
    var bestDistance = double.infinity;
    for (final entry in _verticalPageKeys.entries) {
      final ctx = entry.value.currentContext;
      if (ctx == null) continue;
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final top = box.localToGlobal(Offset.zero).dy;
      final d = (top - viewportTop).abs();
      if (d < bestDistance) {
        bestDistance = d;
        best = entry.key;
      }
    }
    return best;
  }

  final Map<int, TransformationController> _verticalTransformers = {};

  /// Transformation controller for vertical page [index], created on demand.
  TransformationController verticalTransformer(int index) =>
      _verticalTransformers.putIfAbsent(index, TransformationController.new);

  /// All live per-page transformation controllers (unmodifiable view).
  Iterable<TransformationController> get verticalTransformers =>
      _verticalTransformers.values;

  void _evictOldKeys(int currentPage) {
    if (_verticalPageKeys.length > 50) {
      final keysToRemove = _verticalPageKeys.keys
          .where((k) => (k - currentPage).abs() > 25)
          .toList();
      for (final k in keysToRemove) {
        _verticalPageKeys.remove(k);
      }
    }
  }

  bool get isLazy => comicPageProvider != null;

  int get comicPageCount =>
      isLazy ? comicPageProvider!.pageCount : comicPages.length;

  BoxFit get boxFit {
    switch (settings.comicFitMode) {
      case ComicFitMode.fitWidth:
        return BoxFit.fitWidth;
      case ComicFitMode.fitHeight:
        return BoxFit.fitHeight;
      case ComicFitMode.contain:
        return BoxFit.contain;
    }
  }

  bool get _isVertical =>
      settings.comicReadingMode == ComicReadingMode.vertical;

  bool get _isRtl =>
      settings.comicReadingDirection == ComicReadingDirection.rtl;

  bool get _useSpreads => spreadMode && !_isVertical;

  /// Number of visual items the horizontal pager shows.
  int get visualPageCount =>
      _useSpreads ? PageSpreads.spreadCount(comicPageCount) : comicPageCount;

  /// Visual pager index that contains physical page [page].
  int visualIndexForPage(int page) =>
      _useSpreads ? PageSpreads.spreadIndexForPage(page) : page;

  /// Physical page shown first at visual pager index [index].
  int pageForVisualIndex(int index) => _useSpreads
      ? PageSpreads.firstPageOfSpread(index, comicPageCount)
      : index;

  /// Prepares the pager for the current layout when the paginated viewer
  /// builds. Rotating or toggling spreads changes the meaning of pager
  /// indices, so the controller is recreated at the same reading position.
  void ensurePagingController({required bool spreads}) {
    if (comicPageController == null) {
      spreadMode = spreads;
      _pagingSpreads = spreads;
      _pagingStale = false;
      return;
    }
    if (_pagingSpreads == spreads && !_pagingStale) return;
    _pagingSpreads = spreads;
    _pagingStale = false;
    spreadMode = spreads;
    _recreatePageController();
  }

  /// Marks the pager position stale while the vertical list owns the reading
  /// position, so returning to paginated mode lands on [comicPage].
  void noteVerticalLayout() {
    if (comicPageController != null) _pagingStale = true;
  }

  void _recreatePageController() {
    final old = comicPageController;
    final initial = _isVertical
        ? comicPage
        : _useSpreads
        ? PageSpreads.spreadIndexForPage(comicPage)
        : comicPage;
    comicPageController = PageController(
      initialPage: initial.clamp(0, math.max(0, visualPageCount - 1)),
    );
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  bool _mounted = true;

  Future<void> loadComicPages({VoidCallback? onLoaded}) async {
    _verticalPageKeys.clear();
    comicPages = [];
    comicLoading = true;
    comicError = null;
    comicErrorCanRelink = false;
    comicProgress = ComicProgress.idle;
    await _comicProgressSubscription?.cancel();
    _comicProgressSubscription = null;
    final previous = comicPageProvider;
    comicPageProvider = null;
    previous?.dispose();
    ComicPageProvider? opened;
    try {
      final provider = await ComicPageProvider.open(book.path);
      if (!_mounted) {
        provider.dispose();
        return;
      }
      opened = provider;
      _watchProgress(provider);
      comicPageProvider = provider;
      comicProgress = (provider as ComicPageProgressSource).progress;
      if (provider.pageCount == 0) {
        comicPages = [];
        comicLoading = false;
        provider.dispose();
        comicPageProvider = null;
        notifyListeners();
        return;
      }
      comicPage = book.lastChapter.clamp(0, provider.pageCount - 1);
      final firstBytes = await provider.loadPage(comicPage);
      if (!_mounted) {
        provider.dispose();
        return;
      }
      comicPages = [firstBytes];
      comicLoading = false;
      notifyListeners();
      comicPageController = PageController(
        initialPage:
            (_useSpreads
                    ? PageSpreads.spreadIndexForPage(comicPage)
                    : comicPage)
                .clamp(0, math.max(0, visualPageCount - 1)),
      );
      _pagingSpreads = _useSpreads;
      _pagingStale = false;
      onLoaded?.call();
      // Backfill deferred covers (no-op when one already exists).
      unawaited(_backfillComicCover(provider, firstBytes));
    } on ComicException catch (e) {
      _failComicLoad(
        opened,
        e.engineDetail ?? e.message,
        canRelink: e.canRelink,
      );
    } on FileSystemException {
      _failComicLoad(
        opened,
        'File not found — it was moved or deleted.',
        canRelink: true,
      );
    } on FormatException catch (e) {
      final parsed = ComicException.parse(e);
      final text = e.message.trim();
      _failComicLoad(
        opened,
        text.isEmpty
            ? 'Could not open this comic.'
            : (parsed.engineDetail ?? e.message),
        canRelink: parsed.canRelink,
      );
    } catch (e) {
      final parsed = ComicException.parse(e);
      if (parsed.kind != ComicErrorKind.other) {
        _failComicLoad(opened, parsed.message, canRelink: parsed.canRelink);
      } else {
        debugPrint('Failed to open comic: $e');
        _failComicLoad(opened, 'Could not open this comic.');
      }
    }
  }

  void _failComicLoad(
    ComicPageProvider? opened,
    String message, {
    bool canRelink = false,
  }) {
    _comicProgressSubscription?.cancel();
    _comicProgressSubscription = null;
    comicPageProvider = null;
    opened?.dispose();
    if (!_mounted) return;
    comicLoading = false;
    comicError = message;
    comicErrorCanRelink = canRelink;
    notifyListeners();
  }

  void _watchProgress(ComicPageSource provider) {
    if (provider is! ComicPageProgressSource) return;
    final source = provider as ComicPageProgressSource;
    comicProgress = source.progress;
    _comicProgressSubscription = source.progressStream.listen((next) {
      if (!_mounted) return;
      comicProgress = next;
      notifyListeners();
    });
  }

  Future<void> _backfillComicCover(
    ComicPageSource provider,
    Uint8List current,
  ) async {
    try {
      if ((library.bookById(book.id) ?? book).coverPath != null) return;
      final cover = comicPage == 0 ? current : await provider.loadPage(0);
      await library.setCoverIfMissing(book, cover);
    } catch (error) {
      debugPrint('Could not backfill comic cover: $error');
    }
  }

  void restoreComicPosition() {
    if (!_isVertical) return;
    comicVerticalScrollController ??= ScrollController();
    final offset = book.lastOffset;
    if (offset <= 0) return;
    // Retry across a few frames: the list may not have laid out enough
    // extent on the first frame, which would clamp the jump to 0.
    var attempts = 0;
    void tryRestore() {
      if (!_mounted) return;
      final c = comicVerticalScrollController;
      if (c == null || !c.hasClients) {
        if (attempts++ < 10) {
          WidgetsBinding.instance.addPostFrameCallback((_) => tryRestore());
        }
        return;
      }
      final target = offset.toDouble().clamp(0.0, c.position.maxScrollExtent);
      if (target <= 0 && c.position.maxScrollExtent > 0) {
        if (attempts++ < 10) {
          WidgetsBinding.instance.addPostFrameCallback((_) => tryRestore());
        }
        return;
      }
      c.jumpTo(target);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => tryRestore());
  }

  Future<void> prefetchComicPages(int center) async {
    final provider = comicPageProvider;
    if (provider == null) return;
    if (provider is ComicPageProgressSource) {
      final progressSource = provider as ComicPageProgressSource;
      if (progressSource.isSolid && progressSource.progress.running) {
        // Solid extraction is sequential on disk: do not queue waits for pages
        // the background pass has not reached yet.
        return;
      }
    }
    const buffer = 3;
    final futures = <Future<void>>[];
    for (var i = center - buffer; i <= center + buffer; i++) {
      if (i < 0 || i >= provider.pageCount) continue;
      if (provider.isCached(i) || comicPagesLoading.contains(i)) continue;
      comicPagesLoading.add(i);
      futures.add(
        provider
            .loadPage(i)
            .then((_) {
              if (_mounted) notifyListeners();
            })
            .whenComplete(() {
              comicPagesLoading.remove(i);
            })
            .catchError((Object e) {
              debugPrint('Comic prefetch failed for page $i: $e');
            }),
      );
    }
    provider.evictOutside(center, margin: 3);
    await Future.wait(futures);
  }

  void scrollToPreviewPage(int page) {
    if (!comicPreviewScrollController.hasClients) return;
    final target = (page * 56.0) - 80.0;
    comicPreviewScrollController.jumpTo(
      target.clamp(0.0, comicPreviewScrollController.position.maxScrollExtent),
    );
  }

  /// Flips one page in [direction] (+1 forward, -1 back).
  ///
  /// In vertical mode there is no [PageView], so the flip scrolls the vertical
  /// list (which approximates one viewport per page, matching the slider and
  /// the position listener). [verticalViewportHeight] must be supplied by the
  /// caller (it owns the [BuildContext]) when in vertical mode.
  void flip(int direction, {double? verticalViewportHeight}) {
    if (comicPageCount == 0) return;
    if (_isVertical) {
      final target = comicPage + (_isRtl ? -direction : direction);
      if (target < 0 || target >= comicPageCount) return;
      _scrollVerticalTo(target, verticalViewportHeight);
      return;
    }
    final pc = comicPageController;
    if (pc == null || !pc.hasClients) return;
    final delta = _isRtl ? -direction : direction;
    final currentVisual = visualIndexForPage(comicPage);
    final targetVisual = currentVisual + delta;
    if (targetVisual < 0 || targetVisual >= visualPageCount) return;
    final target = pageForVisualIndex(targetVisual);
    onHorizontalPageTarget?.call(target);
    pc.animateToPage(
      targetVisual,
      duration: flipDuration,
      curve: Curves.easeOutCubic,
    );
  }

  /// Records that the reader settled on [index], counting it as a page flip
  /// for the active reading session.
  void notePageChanged(int index) {
    comicPage = index;
    onPageFlipped?.call();
    notifyListeners();
  }

  /// Records that the pager settled on visual [index], mapping it to the
  /// physical page the spread starts on.
  void noteVisualPageChanged(int index) {
    notePageChanged(pageForVisualIndex(index));
  }

  void jumpToPage(int page, {double? verticalViewportHeight}) {
    if (page < 0 || page >= comicPageCount) return;
    if (_isVertical) {
      _scrollVerticalTo(page, verticalViewportHeight);
      return;
    }
    final pc = comicPageController;
    if (pc == null || !pc.hasClients) return;
    onHorizontalPageTarget?.call(page);
    final targetVisual = visualIndexForPage(page);
    final currentVisual = visualIndexForPage(comicPage);
    // Slide only to a neighbour. A long jump animated across the whole book
    // makes PageView build and decode every page along the scroll path, which
    // spikes memory and delays the target page. Jump directly instead.
    if ((targetVisual - currentVisual).abs() <= 1) {
      pc.animateToPage(
        targetVisual,
        duration: flipDuration,
        curve: Curves.easeOutCubic,
      );
    } else {
      pc.jumpToPage(targetVisual);
    }
  }

  void _scrollVerticalTo(int page, double? viewportHeight) {
    // Prefer the item's actual position: pages have variable heights, so
    // `page * viewportHeight` drifts near the end of mixed-height comics.
    final ctx = _verticalPageKeys[page]?.currentContext;
    if (ctx != null) {
      unawaited(
        Scrollable.ensureVisible(
          ctx,
          duration: flipDuration,
          curve: Curves.easeOutCubic,
          alignment: 0.0,
        ),
      );
      return;
    }
    // Fallback for the first frame (items not built yet): offset math with
    // hasClients + extent guards so it can never throw.
    final c = comicVerticalScrollController;
    if (c == null ||
        !c.hasClients ||
        viewportHeight == null ||
        viewportHeight <= 0) {
      return;
    }
    c.animateTo(
      (page * viewportHeight).clamp(0.0, c.position.maxScrollExtent),
      duration: flipDuration,
      curve: Curves.easeOutCubic,
    );
  }

  void togglePreview() {
    comicPreviewVisible = !comicPreviewVisible;
    notifyListeners();
  }

  @override
  void dispose() {
    _mounted = false;
    _comicProgressSubscription?.cancel();
    _comicProgressSubscription = null;
    comicPageController?.dispose();
    comicVerticalScrollController?.dispose();
    comicVerticalListenerAttached = false;
    comicPageProvider?.dispose();
    comicPageProvider = null;
    comicPreviewScrollController.dispose();
    for (final t in _verticalTransformers.values) {
      t.dispose();
    }
    _verticalTransformers.clear();
    super.dispose();
  }
}
