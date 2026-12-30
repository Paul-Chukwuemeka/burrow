import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show Drag, DragStartBehavior;
import '../theme/breakpoints.dart';
import '../theme/component_tokens.dart';
import '../theme/burrow_tokens.dart';
import '../theme/motion.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:share_plus/share_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../config/features.dart';
import '../controllers/bookmark_helper.dart';
import '../controllers/comic_controller.dart';
import '../controllers/highlight_controller.dart';
import '../controllers/selection_toolbar.dart';
import '../controllers/pdf_controller.dart';
import '../controllers/reader_selection.dart';
import '../controllers/read_aloud_controller.dart';
import '../controllers/read_aloud_player.dart';
import '../controllers/reading_session.dart';
import '../controllers/search_controller.dart';
import '../db/database.dart' as db;
import '../services/brightness_controller.dart';
import '../services/comic_decode_ahead.dart';
import '../services/import_helper.dart';
import '../models/book.dart';
import '../models/highlight_palette.dart';
import '../models/page_spread.dart';
import '../models/reader_settings.dart';
import '../models/style_run.dart';
import '../services/book_search.dart';
import '../services/comic_errors.dart';
import '../services/comic_page_provider.dart';
import '../models/document.dart';
import '../services/epub/epub_engine_factory.dart';
import '../services/epub_css_parser.dart';
import '../services/highlight_exporter.dart';
import '../services/library_service.dart';
import '../services/system_ui.dart';
import '../services/paginator.dart';
import '../services/read_aloud_platform.dart';
import '../utils/comic_issues.dart';
import '../utils/book_title.dart';
import '../utils/display_cutout.dart';
import '../utils/highlight_locator.dart';
import '../utils/page_spans.dart';
import '../utils/pdf_highlight_geometry.dart';
import '../utils/text_selection.dart';
import '../widgets/book_cover.dart';
import '../widgets/comic_image.dart';
import '../widgets/highlight_actions_sheet.dart';
import '../widgets/linear_progress_indicator.dart';
import '../widgets/page_scrubber.dart';
import '../widgets/read_aloud_card.dart';
import '../widgets/reader_circle_button.dart';
import '../widgets/reader_glass_band.dart';
import '../widgets/m3_loading_indicator.dart';
import '../widgets/press_morph.dart';
import '../widgets/progressive_blur.dart';
import '../widgets/scrubber_geometry.dart';
import '../widgets/selection_toolbar.dart' show SelectionToolbarAnchor;
import '../widgets/settings_sheet.dart';
import '../widgets/toc_sheet.dart';
import '../widgets/toast.dart';

/// Height of the bottom chrome bar above its safe-area inset. The player pill
/// sits above the bar when the chrome is open.
const kBottomChromeBarHeight = 80.0;

/// Secondary reader commands, grouped under the single More button so the
/// top chrome stays one calm row.
/// Order in which the background pass should lay out chapters: the reader's
/// chapter first, then forward to the end, then backward to the start.
///
/// Opening mid-book used to fill from chapter 0, so forward paging reached
/// unlaid chapters long before the pass did.
@visibleForTesting
List<int> fillOrderFor(int count, int anchor) {
  final a = anchor.clamp(0, count - 1);
  return [
    for (var c = a; c < count; c++) c,
    for (var c = a - 1; c >= 0; c--) c,
  ];
}

enum _PdfFitAction { width, page }

/// Landscape spread state icon: one rectangle for a single page, two side by
/// side for a dual-page spread.
class _LandscapeSpreadIcon extends StatelessWidget {
  const _LandscapeSpreadIcon({required this.dual});

  final bool dual;

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final color =
        iconTheme.color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    final size = iconTheme.size ?? 24;
    final border = Border.all(color: color, width: 1.8);

    Widget page(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        border: border,
        borderRadius: BorderRadius.circular(1.5),
      ),
    );

    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: dual
              ? [page(8, 17), const SizedBox(width: 2), page(8, 17)]
              : [page(13, 18)],
        ),
      ),
    );
  }
}

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.book,
    required this.library,
    this.heroTag,
    this.readAloudEngine,
  });

  final Book book;
  final LibraryService library;

  /// Optional speech engine. Tests inject a fake; the app uses the Android
  /// platform engine.
  final ReadAloudEngine? readAloudEngine;

  /// Hero tag matching the library cover that launched this screen; drives
  /// the shared-element cover morph. Null when opened without one (e.g. from
  /// the book-actions sheet).
  final String? heroTag;

  @override
  State<ReaderScreen> createState() => ReaderScreenState();
}

/// State for [ReaderScreen]. Public so tests can reach the settings-change
/// seam without going through the bottom sheet.
class ReaderScreenState extends State<ReaderScreen>
    with WidgetsBindingObserver {
  ReaderSettings get _settings => widget.library.settings;
  Book get _book {
    // Resolve via library so a relink (new path) is picked up without
    // reopening the reader. Falls back to the opening snapshot.
    for (final b in widget.library.books) {
      if (b.id == widget.book.id) return b;
    }
    return widget.book;
  }

  // Reflowable state.
  ParsedDocument? _doc;
  String? _error;
  String? _layoutSignature; // viewport+style fingerprint of current paginators.

  /// The viewport the reflowable [LayoutBuilder] last laid out with. Settings
  /// changes reuse it so they can never disagree with the layout that produced
  /// the current paginators.
  Size? _lastViewport;
  final List<Paginator> _paginators = [];
  final List<int> _charsBefore = [];
  int _totalChars = 0;

  /// Prefix sums over `_paginators`: `_flatStart[c]` is the flat page index at
  /// which chapter `c` begins, and `_flatTotal` is the number of pages in the
  /// book. Rebuilt whenever the paginator set changes so flat<->chapter mapping
  /// stays O(log chapters) instead of rescanning every chapter per frame.
  List<int> _flatStart = const [];
  int _flatTotal = 0;

  void _recomputeFlatIndexes() {
    final starts = List<int>.filled(_paginators.length, 0);
    var acc = 0;
    for (var i = 0; i < _paginators.length; i++) {
      starts[i] = acc;
      acc += _paginators[i].pages.length;
    }
    _flatStart = starts;
    _flatTotal = acc;
  }

  /// True once every chapter has a real paginator. The live set is complete at
  /// rest, so this is true whenever a pass is not mid-flight.
  bool get _allPaginatorsReady =>
      _paginationReady.isNotEmpty &&
      _paginationReady.length >= _paginators.length &&
      _paginationReady.every((ready) => ready);

  /// True when no layout pass is running and none is queued.
  bool get _passSettled => !_paginationRunning && !_reflowActive;

  /// Flat page index holding `(chapter, offset)` in the current paginator set.
  int _flatIndexForPosition(int chapter, int offset) {
    if (chapter < 0 || chapter >= _paginators.length) return 0;
    final pageIdx = offset > 0 ? _paginators[chapter].pageIndexFor(offset) : 0;
    return _flatStart[chapter] + pageIdx;
  }

  PageController? _pageController;
  int _flatPage = 0;

  /// The [TextStyle] each `_paginators[i]` was laid out with. Rendering always
  /// uses the chapter's own style, never a freshly-read settings style: during
  /// a lazy repagination the reader's chapter is re-laid out first while the
  /// rest keeps its old layout, so each chapter must render with the style
  /// that produced its page boundaries. Only the color is refreshed (theme
  /// changes re-color instantly and never affect layout).
  List<TextStyle> _chapterStyles = const [];

  // Pagination state.
  bool _paginationRunning = false;

  /// Whether `_paginators[i]` is a real layout. The live set is always
  /// complete (the initial pass and every reflow install a full set), so at
  /// rest every entry is true.
  List<bool> _paginationReady = const [];

  /// Anchor `(chapter, offsetInChapter)` of the visible page.
  int _anchorChapter = 0;
  int _anchorOffset = 0;

  /// Flat page a programmatic jump is heading to. The resulting
  /// `onPageChanged` must not overwrite the reading anchor, or repeated
  /// re-layouts would drift the position backwards.
  int? _programmaticTarget;

  /// Full-book layouts cached by signature, swapped in on a settings toggle
  /// back to a previously-used layout. Capped at [_maxCacheSize] entries with
  /// LRU eviction (oldest = first insertion-order key in the map).
  static const _maxCacheSize = 5;
  final Map<String, List<Paginator>> _paginationCache = {};

  void _cacheLayout(String sig, List<Paginator> pages) {
    // Remove first to reset insertion-order position (LRU bump).
    _paginationCache.remove(sig);
    // Evict oldest entry that isn't the currently active layout.
    if (_paginationCache.length >= _maxCacheSize) {
      final oldest = _paginationCache.keys.firstWhere(
        (k) => k != _layoutSignature,
        orElse: () => _paginationCache.keys.first,
      );
      _paginationCache.remove(oldest);
    }
    _paginationCache[sig] = List.unmodifiable(pages);
  }

  /// Drivers for chapters being laid out incrementally.
  final Map<int, ChapterPaginationDriver> _paginationDrivers = {};

  // Atomic reflow for layout-setting changes. The live paginator set stays
  // complete (old layout) while a fully-new set is built in this buffer and
  // swapped in at the end, so the page count and scrubber never break.
  List<Paginator>? _reflowPages;
  List<TextStyle>? _reflowStyles;
  List<bool> _reflowReady = const [];
  int _reflowNext = 0;
  int _reflowGeneration = 0;

  /// Chapters in the order the background pass should lay them out (outward
  /// from the anchor), indexed by [_reflowNext].
  List<int> _reflowOrder = const [];
  String? _reflowSignature;
  final Map<int, ChapterPaginationDriver> _reflowDrivers = {};

  bool get _reflowActive => _reflowPages != null;

  /// Per-frame time budget for background pagination.
  static const Duration _paginationFrameBudget = Duration(milliseconds: 8);

  bool _chromeVisible = false;
  bool _replacingIssue = false;
  bool _issuePopupVisible = false;
  Timer? _saveDebounce;

  // Zoom state (PDF + comic).
  bool _zoomMode = false;
  double _zoomLevel = 1.0;
  static const double _zoomMax = 4.0;
  TransformationController? _comicTransformationController;

  /// True while the zoomed comic page sits past fit scale (see
  /// [_anyComicTransformZoomed]). While true, the outer pager/list gives up
  /// its drag gestures so the [InteractiveViewer] can pan the zoomed page.
  bool _comicZoomed = false;

  /// Transformation controllers already wired to [_onComicTransformChanged].
  final Set<TransformationController> _comicTransformListeners = {};

  // Guards the async brightness seed: a stale `current()` future must not
  // overwrite a mode toggle made while it was in flight.

  // Reading session state.
  late final ReadingSessionManager _sessionCtrl;

  // Bookmark state.
  late final BookmarkHelper _bookmarkCtrl;

  // Highlight state.
  late final HighlightController _highlightCtrl;
  ({String text, int page, String segments})? _pendingPdfSelection;
  PdfTextSelection? _pdfSelection;

  // Search state.
  late final ReaderSearchController _searchCtrl;
  final ScrollController _searchResultsScroll = ScrollController();

  /// Rough height of one result row plus its gap, used only to bring a match
  /// selected with the prev/next pill roughly into view. The exact offset is
  /// not needed because the page jump is the real navigation signal.
  static const double _searchRowExtent = 104;

  // Read aloud only consumes reflowable chapter bodies (EPUB/TXT).
  late final ReadAloudPlayer _readAloud;
  int? _readAloudChapter;

  /// The player card is visible only while read aloud is active or paused and
  /// the reader has not dismissed it. Dismiss stops narration and sets this.
  bool _readAloudCardDismissed = false;

  bool _advancingReadAloud = false;
  Timer? _readAloudCheckpointDebounce;
  Timer? _sleepTimer;
  bool _sleepAtChapterEnd = false;

  // PDF state.
  late final PdfReaderController _pdfCtrl;

  // Comic state.
  late final ComicReaderController _comicCtrl;

  bool _tocSheetOpen = false;
  bool _settingsSheetOpen = false;

  // Selection toolbar state.
  SelectionToolbarOverlay? _selectionToolbar;
  final ReaderSelection _selection = ReaderSelection();

  void _onSelectionChanged() {
    if (mounted) setState(() {});
  }

  bool get _isPdf => _book.format == BookFormat.pdf;

  bool _isLandscape(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width > size.height;
  }

  bool _pdfSpreadsActive(BuildContext context) =>
      _settings.landscapeSpreads && _isLandscape(context);

  String _spreadLabel({
    required int pageIndex,
    required int pageCount,
    required bool spreads,
  }) {
    if (pageCount == 0) return '-/-';
    if (!spreads) return 'Page ${pageIndex + 1} of $pageCount';
    final spread = PageSpreads.spreadIndexForPage(pageIndex);
    final pages = PageSpreads.pagesOfSpread(spread, pageCount);
    if (pages.length < 2) return 'Page ${pages[0] + 1} of $pageCount';
    return 'Pages ${pages[0] + 1}-${pages[1] + 1} of $pageCount';
  }

  bool get _isComic =>
      _book.format == BookFormat.cbz || _book.format == BookFormat.cbr;
  bool get _showSearch => !_isComic;
  bool get _showToc => !_isComic;
  bool get _showBookmark => !_isComic;
  bool get _showReadAloud => Features.readAloud && !_isPdf && !_isComic;

  @override
  void initState() {
    super.initState();
    _sessionCtrl = ReadingSessionManager(library: widget.library, book: _book);
    _bookmarkCtrl = BookmarkHelper(
      library: widget.library,
      book: _book,
      isPdf: _isPdf,
      getCurrentPosition: () {
        if (_isPdf) {
          return (
            chapter: _pdfCtrl.pdfPage,
            offset: 0,
            snippet: 'Page ${_pdfCtrl.pdfPage}',
          );
        }
        final ref = _refAt(_flatPage);
        if (ref == null || _doc == null) return null;
        final offset = _paginators[ref.$1].pages[ref.$2].start;
        final pageText = _doc!.chapters[ref.$1].body;
        final end = (offset + 60).clamp(0, pageText.length);
        final snippet = pageText.substring(offset, end).trim();
        return (chapter: ref.$1, offset: offset, snippet: snippet);
      },
    );
    _pdfCtrl = PdfReaderController(book: _book, settings: _settings);
    _pdfCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    _comicCtrl = ComicReaderController(
      book: _book,
      settings: _settings,
      library: widget.library,
      onPageFlipped: _sessionCtrl.onPageFlipped,
      onHorizontalPageTarget: _advanceComicWindow,
    );
    _comicCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    _searchCtrl = ReaderSearchController(book: _book);
    _searchCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    final speechPlatform = widget.readAloudEngine ?? ReadAloudPlatform();
    _readAloud = ReadAloudPlayer(engine: speechPlatform);
    _readAloud.addListener(_onReadAloudNotified);
    _selection.addListener(_onSelectionChanged);
    _bookmarkCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    _highlightCtrl = HighlightController(library: widget.library, book: _book);
    _highlightCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _applyOrientation();
    if (_settings.keepScreenOn) WakelockPlus.enable();
    BrightnessController.instance.apply(_settings.brightness);
    _bookmarkCtrl.loadBookmarks();
    _highlightCtrl.load();
    _sessionCtrl.startSession();
    // The reader is on screen: a process death from here (foreground task
    // killed, backgrounded then killed by the OS, task swiped in recents)
    // leaves this persisted key true, so the next cold start resumes.
    _settings.readerOpenAtLastExit = true;
    unawaited(widget.library.saveSettings());
    if (_isPdf) {
      _pdfCtrl.pdfController.addListener(_pdfCtrl.onPdfViewChanged);
    } else if (!_isComic) {
      _loadDocument();
    }
    if (_isComic) {
      _comicDecodeAhead = _createComicDecodeAhead();
      _loadComicPages();
    }
    _searchCtrl.searchController.addListener(_searchCtrl.onSearchTextChanged);
  }

  Future<void> _loadPdfOutline(PdfDocument document) =>
      _pdfCtrl.loadPdfOutline(document);

  void _jumpToPdfPage(int pageNumber) {
    _pdfCtrl.jumpToPdfPage(pageNumber);
    if (!_chromeVisible) {
      setState(() => _chromeVisible = true);
    }
  }

  Future<void> _loadDocument() async {
    try {
      final engine = createEpubEngine(widget.library.epubEngine);
      var doc = await engine.parse(_book.path);
      // Engines that defer font bytes across the parse boundary (Rust defers
      // them across the FFI, D15) materialise them here before
      // `loadEmbeddedFonts`, or embedded fonts silently never load. Engines
      // that embed font bytes at parse time return the document unchanged.
      doc = await engine.hydrateFonts(doc, _book.path);
      // Load embedded fonts (e.g. from @font-face rules in EPUB stylesheets).
      if (doc.fontFaces.isNotEmpty) {
        await EpubCssParser.loadEmbeddedFonts(doc.fontFaces);
      }
      var cumulative = 0;
      _charsBefore.clear();
      for (final c in doc.chapters) {
        _charsBefore.add(cumulative);
        cumulative += c.body.length;
      }
      _totalChars = cumulative;
      if (!mounted) return;
      // A reload replaces the body that any live selection points into; drop
      // it before the new document is installed. Guarding on isActive keeps
      // the initState kick-off (which has no selection) off the setState path.
      if (_selection.isActive) _clearSelection();
      // Pagination is kicked off by the reflowable LayoutBuilder, which owns
      // the viewport. Deriving it from a second place risks a signature that
      // disagrees with the layout and repaginating forever.
      setState(() => _doc = doc);
      // The cache-hit path defers inline-image bytes; hydrate them after the
      // first paint so the open never waits on them. Only swap if the reader
      // is still showing this same document. Hydration goes through the
      // active engine (D15): Rust reads through its own handle so a Rust open
      // never pays a second full-archive Dart inflate; Dart re-reads the
      // archive in an isolate.
      unawaited(
        engine.hydrateImages(doc, _book.path).then((hydrated) {
          if (mounted && identical(_doc, doc)) setState(() => _doc = hydrated);
        }),
      );
    } on FileSystemException {
      if (!mounted) return;
      setState(() => _error = 'File not found — it was moved or deleted.');
    } on FormatException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (e) {
      if (!mounted) return;
      debugPrint('Failed to open document: $e');
      final text = e.toString();
      final missing =
          text.contains('No such file') ||
          text.contains('os error 2') ||
          text.contains('File not found');
      setState(
        () => _error = missing
            ? 'File not found'
            : 'Could not open this document',
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sessionCtrl.dispose();
    _bookmarkCtrl.dispose();
    _highlightCtrl.dispose();
    _saveDebounce?.cancel();
    _flushSave();
    _flushComicPosition();
    _settingsSaveDebounce?.cancel();
    // Backed out of the reader before the app exited: a later close must not
    // auto-resume. Set before the save below persists it.
    _settings.readerOpenAtLastExit = false;
    widget.library.saveSettings();
    _pageController?.dispose();
    _disposeDrivers();
    _cancelReflow();
    _paginationCache.clear();
    _pdfCtrl.dispose();
    _comicCtrl.dispose();
    _searchCtrl.searchController.removeListener(
      _searchCtrl.onSearchTextChanged,
    );
    _searchCtrl.dispose();
    _searchResultsScroll.dispose();
    _readAloudCheckpointDebounce?.cancel();
    _sleepTimer?.cancel();
    _readAloud.removeListener(_onReadAloudNotified);
    unawaited(_readAloud.stop());
    _readAloud.dispose();
    _selection.removeListener(_onSelectionChanged);
    _selection.dispose();
    _selectionToolbar?.dismiss();
    _comicDecodeAhead?.dispose();
    for (final tc in _comicTransformListeners) {
      tc.removeListener(_onComicTransformChanged);
    }
    _comicTransformListeners.clear();
    _comicTransformationController?.dispose();
    _doc = null;
    WakelockPlus.disable();
    BrightnessController.instance.reset();
    unawaited(SystemChrome.setPreferredOrientations(const []));
    unawaited(applyDefaultSystemUi());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _sessionCtrl.onLifecycleChanged(state);
    if (state == AppLifecycleState.resumed) {
      BrightnessController.instance.apply(_settings.brightness);
    }
  }

  Future<void> _toggleReadAloud() async {
    if (_readAloud.isPlaying) {
      await _readAloud.stop();
      return;
    }
    // Starting or resuming from the chrome brings the player card back.
    if (mounted) setState(() => _readAloudCardDismissed = false);
    if (_readAloud.isStopped) {
      await _readAloud.resume();
      return;
    }
    final ref = _refAt(_flatPage);
    if (_doc == null || ref == null) return;
    final hasCheckpoint = _settings.readAloudBookId == _book.id;
    final chapter = hasCheckpoint
        ? _settings.readAloudChapter.clamp(0, _doc!.chapters.length - 1)
        : ref.$1;
    final offset = hasCheckpoint
        ? _settings.readAloudOffset.clamp(
            0,
            _doc!.chapters[chapter].body.length,
          )
        : _paginators[ref.$1].pages[ref.$2].start;
    // The native bridge is recreated on each app launch, while the chosen
    // voice is persisted with reader settings. Restore it before speaking.
    _sleepAtChapterEnd = false;
    await _startReadAloud(
      _doc!.chapters[chapter].body,
      startOffset: offset,
      chapter: chapter,
    );
  }

  Future<void> _startReadAloud(
    String text, {
    required int startOffset,
    int? chapter,
  }) async {
    _readAloudCardDismissed = false;
    _readAloudChapter = chapter;
    await _readAloud.setMediaMetadata(
      title: _book.title,
      author: _book.author,
      chapter: chapter == null ? 'Selection' : 'Chapter ${chapter + 1}',
      coverPath: _book.coverPath,
    );
    await _readAloud.setVoice(_settings.readAloudVoice);
    await _readAloud.start(
      text,
      startOffset: startOffset,
      rate: _settings.readAloudRate,
      pitch: _settings.readAloudPitch,
    );
  }

  Future<void> _readFromSelection() async {
    final doc = _doc;
    final start = _selection.start;
    if (doc == null || start == null) return;
    var chapter = 0;
    while (chapter + 1 < _charsBefore.length &&
        _charsBefore[chapter + 1] <= start) {
      chapter++;
    }
    _sleepAtChapterEnd = false;
    await _startReadAloud(
      doc.chapters[chapter].body,
      startOffset: start - _charsBefore[chapter],
      chapter: chapter,
    );
  }

  Future<void> _readOnlySelection() async {
    final text = selectionTextForCurrentSelection;
    if (text == null || text.trim().isEmpty) return;
    _sleepAtChapterEnd = false;
    await _startReadAloud(text, startOffset: 0);
  }

  void _onReadAloudNotified() {
    _onReadAloudChanged();
    if (mounted) setState(() {});
  }

  void _onReadAloudChanged() {
    if (_readAloud.ttsUnavailable) {
      _readAloud.acknowledgeUnavailable();
      if (mounted) {
        BurrowToast.show(
          context,
          "Text-to-speech isn't available on this device",
          centered: true,
        );
      }
      return;
    }
    _saveReadAloudCheckpoint();
    if (_sleepAtChapterEnd && _readAloud.status == ReadAloudStatus.completed) {
      _sleepAtChapterEnd = false;
      _stopReadAloud();
      return;
    }
    if (_readAloud.isPlaying) _followReadAloud();
    if (_readAloud.status == ReadAloudStatus.completed) {
      unawaited(_advanceReadAloudChapter());
    }
  }

  void _saveReadAloudCheckpoint() {
    final sentence = _readAloud.current;
    final chapter = _readAloudChapter;
    if (sentence != null && chapter != null) {
      _settings
        ..readAloudBookId = _book.id
        ..readAloudChapter = chapter
        ..readAloudOffset = sentence.start;
    } else if (_readAloud.status == ReadAloudStatus.completed &&
        chapter != null &&
        _doc != null &&
        chapter >= _doc!.chapters.length - 1) {
      _settings
        ..readAloudBookId = null
        ..readAloudChapter = 0
        ..readAloudOffset = 0;
    } else {
      return;
    }
    _readAloudCheckpointDebounce?.cancel();
    _readAloudCheckpointDebounce = Timer(
      const Duration(milliseconds: 500),
      () => unawaited(widget.library.saveSettings()),
    );
  }

  Future<void> _advanceReadAloudChapter() async {
    if (_advancingReadAloud) return;
    final doc = _doc;
    final chapter = _readAloudChapter;
    if (doc == null || chapter == null || chapter + 1 >= doc.chapters.length) {
      return;
    }
    _advancingReadAloud = true;
    try {
      await _startReadAloud(
        doc.chapters[chapter + 1].body,
        startOffset: 0,
        chapter: chapter + 1,
      );
    } finally {
      _advancingReadAloud = false;
    }
  }

  void _followReadAloud() {
    final chapter = _readAloudChapter;
    final sentence = _readAloud.current;
    final controller = _pageController;
    if (chapter == null || sentence == null || controller == null) return;
    _ensureChapterReady(chapter);
    if (!_isChapterReady(chapter)) return;
    final flat = _flatIndexForPosition(chapter, sentence.start);
    if (flat == _flatPage) return;
    _programmaticTarget = flat;
    controller.jumpToPage(flat);
    if (mounted) setState(() => _flatPage = flat);
  }

  void _stopReadAloud() => unawaited(_readAloud.stop());

  void _setSleepTimer(Duration? duration, {bool endOfChapter = false}) {
    _sleepTimer?.cancel();
    _sleepAtChapterEnd = endOfChapter;
    if (duration != null) {
      _sleepTimer = Timer(duration, _stopReadAloud);
    }
    if (mounted) setState(() {});
  }

  void _showNowReadingSheet() {
    final theme = _settings.colors;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: readerColorScheme(theme).surfaceContainerLow,
      showDragHandle: true,
      builder: (context) => ListenableBuilder(
        listenable: _readAloud,
        builder: (context, _) {
          final sentence = _readAloud.current;
          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 150,
                    child: BookCover(book: _book, borderRadius: 14),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _book.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.text,
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                    ),
                  ),
                  if (_book.author.isNotEmpty)
                    Text(_book.author, style: TextStyle(color: theme.muted)),
                  const SizedBox(height: 16),
                  Text(
                    sentence?.text ?? 'Ready to resume',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.text, height: 1.35),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Zoom (PDF + comic)
  // ---------------------------------------------------------------------------

  bool get _supportsZoom => _isPdf || _isComic;

  void _toggleZoomMode() {
    if (!_supportsZoom) return;
    setState(() {
      _zoomMode = !_zoomMode;
      if (_zoomMode) {
        // Enter zoom: restore last level or default to 1.1x
        final saved = _settings.lastZoomLevel;
        _zoomLevel = saved > 1.0 ? saved : 1.1;
      } else {
        // Exit zoom: reset to 1x
        _zoomLevel = 1.0;
      }
    });
    if (_isComic && !_zoomMode) {
      // Reset every comic page back to fit scale; the per-page vertical
      // transformers become uncontrolled when zoom mode leaves and keeping
      // their matrices would strand those pages zoomed in.
      _resetComicTransforms();
    }
    _applyZoom();
  }

  void _applyZoom() {
    if (_isPdf) {
      _applyPdfZoom();
    } else if (_isComic) {
      _applyComicZoom();
    }
  }

  void _applyPdfZoom() {
    if (!_pdfCtrl.pdfController.isReady) return;
    final controller = _pdfCtrl.pdfController;
    if (_zoomLevel <= 1.0) {
      // Reset to fit: go to current page with center anchor
      controller.goToPage(
        pageNumber: _pdfCtrl.pdfPage,
        anchor: PdfPageAnchor.center,
      );
    } else {
      // Set zoom by going to current position with custom zoom
      final currentZoom = controller.currentZoom;
      if ((currentZoom - _zoomLevel).abs() > 0.01) {
        controller.goToPosition(
          documentOffset: controller.visibleRect.topLeft,
          zoom: _zoomLevel,
          duration: motionDuration(context, const Duration(milliseconds: 200)),
        );
      }
    }
  }

  void _applyComicZoom() {
    final tc = _isComic
        ? _comicCtrl.verticalTransformer(_comicCtrl.comicPage)
        : null;
    final controller =
        _zoomMode && _settings.comicReadingMode == ComicReadingMode.vertical
        ? tc
        : _comicTransformationController;
    if (controller == null) return;
    final currentScale = controller.value.getMaxScaleOnAxis();
    if ((currentScale - _zoomLevel).abs() <= 0.01) return;
    final size = MediaQuery.sizeOf(context);
    final center = Offset(size.width / 2, size.height / 2);
    controller.value = Matrix4.identity()
      ..translateByDouble(center.dx, center.dy, 0, 1)
      ..scaleByDouble(_zoomLevel, _zoomLevel, 1, 1)
      ..translateByDouble(-center.dx, -center.dy, 0, 1);
  }

  // ---------------------------------------------------------------------------
  // Comic zoom gesture arbitration
  // ---------------------------------------------------------------------------

  /// A page is effectively zoomed when its transform scale sits above fit.
  /// The 1% hysteresis keeps single-pixel rounding from toggling page swipes.
  static bool _comicTransformZoomed(TransformationController? tc) =>
      (tc?.value.getMaxScaleOnAxis() ?? 1.0) > 1.01;

  /// True when any comic transform is zoomed past fit scale. The outer
  /// pager/list takes its drag gestures away while this is true, so drags
  /// and pinches on the page are owned by the [InteractiveViewer] instead
  /// of turning pages underneath it.
  bool _anyComicTransformZoomed() {
    if (_comicTransformZoomed(_comicTransformationController)) return true;
    for (final tc in _comicCtrl.verticalTransformers) {
      if (_comicTransformZoomed(tc)) return true;
    }
    return false;
  }

  /// Idempotently wires [tc] to the zoomed-state listener.
  void _listenComicTransform(TransformationController tc) {
    if (_comicTransformListeners.add(tc)) {
      tc.addListener(_onComicTransformChanged);
    }
  }

  /// Rebuilds when the effective zoom state crosses in or out, which flips
  /// the outer scroller between "turn pages" and "pan the zoomed page".
  void _onComicTransformChanged() {
    if (!mounted) return;
    final zoomed = _anyComicTransformZoomed();
    if (zoomed != _comicZoomed) {
      setState(() => _comicZoomed = zoomed);
    }
  }

  /// Resets every comic transform to fit scale, including off-screen pages
  /// whose transforms are still retained.
  void _resetComicTransforms() {
    _comicTransformationController?.value = Matrix4.identity();
    for (final tc in _comicCtrl.verticalTransformers.toList()) {
      tc.value = Matrix4.identity();
    }
    if (_comicZoomed && mounted) setState(() => _comicZoomed = false);
  }

  // ---------------------------------------------------------------------------
  // Position persistence
  // ---------------------------------------------------------------------------

  void _onPositionChanged(int chapter, int offsetInChapter) {
    _sessionCtrl.onPageFlipped();
    _anchorChapter = chapter;
    _anchorOffset = offsetInChapter;
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 600), () {
      _saveCurrentPosition();
    });
  }

  void _saveComicPosition(int page, int offset, double progress) {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 300), () {
      widget.library.savePosition(
        id: _book.id,
        chapter: page,
        offset: offset,
        progress: progress,
      );
    });
  }

  void _flushComicPosition() {
    _saveDebounce?.cancel();
    if (!_isComic) return;
    final count = _comicCtrl.comicPageCount;
    if (count == 0) return;
    final vertical = _settings.comicReadingMode == ComicReadingMode.vertical;
    final scroll = _comicCtrl.comicVerticalScrollController;
    final offset = vertical && scroll != null && scroll.hasClients
        ? scroll.offset.toInt()
        : 0;
    widget.library.savePosition(
      id: _book.id,
      chapter: _comicCtrl.comicPage,
      offset: offset,
      progress: (_comicCtrl.comicPage + 1) / count,
    );
  }

  void _flushSave() {
    if (_isPdf) {
      if (_pdfCtrl.pdfPageCount > 0) {
        widget.library.savePosition(
          id: _book.id,
          chapter: _pdfCtrl.pdfPage - 1,
          offset: 0,
          progress: _pdfCtrl.pdfPage / _pdfCtrl.pdfPageCount,
        );
      }
      return;
    }
    if (_doc == null) return;
    // The initial full-book pass shows the layout spinner and has no page
    // view yet. Its live paginators are all empty placeholders, so `_flatPage`
    // says nothing about where the reader is; deriving a position from it
    // would clobber the stored one with chapter 0, offset 0 (progress 0).
    if (_pageController == null && _paginationRunning) return;
    // The anchor is captured whenever the page changes and survives
    // background pagination, so it is always real text even while some
    // chapters are still placeholder layouts.
    if (_pageController != null) {
      _savePositionFor(_anchorChapter, _anchorOffset);
      return;
    }
    final ref = _refAt(_flatPage);
    if (ref == null) return;
    _savePositionFor(ref.$1, _paginators[ref.$1].pages[ref.$2].start);
  }

  void _savePositionFor(int chapter, int offset) {
    var progress = _totalChars == 0
        ? 0.0
        : (_charsBefore[chapter] + offset) / _totalChars;
    if (_flatTotal > 0 && _flatPage >= _flatTotal - 1) progress = 1.0;
    widget.library.savePosition(
      id: _book.id,
      chapter: chapter,
      offset: offset,
      progress: progress,
    );
  }

  void _saveCurrentPosition() {
    _savePositionFor(_anchorChapter, _anchorOffset);
  }

  // ---------------------------------------------------------------------------
  // Reflowable pagination
  // ---------------------------------------------------------------------------

  String _signatureFor(Size viewport, TextStyle style, TextScaler scaler) =>
      '${viewport.width}x${viewport.height}|${style.fontSize}|'
      '${style.height}|${style.fontFamily}|${scaler.scale(10)}|'
      '${_settings.textJustification.name}|${_settings.horizontalMargin}|'
      '${_settings.respectCssStyles}';

  Paginator _emptyPaginator() => Paginator.paginate(
    text: '',
    style: const TextStyle(),
    maxWidth: 100,
    maxHeight: 100,
    direction: TextDirection.ltr,
  );

  /// Maps a flat page index to `(chapter, pageIndex)`, or null when out of
  /// range.
  (int, int)? _refAt(int flatIndex) {
    if (flatIndex < 0 || flatIndex >= _flatTotal) return null;
    // Largest chapter whose start is <= flatIndex.
    var lo = 0, hi = _flatStart.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_flatStart[mid] <= flatIndex) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    // A chapter with zero pages shares its start with the next one; skip
    // forward until we land on the chapter that actually holds this page.
    var chapter = lo;
    var pageIndex = flatIndex - _flatStart[chapter];
    while (pageIndex >= _paginators[chapter].pages.length) {
      chapter++;
      if (chapter >= _paginators.length) return null;
      pageIndex = flatIndex - _flatStart[chapter];
    }
    return (chapter, pageIndex);
  }

  int get _flatPageCount => _flatTotal;

  Size _contentViewport(Size screen, EdgeInsets cutout) => Size(
    screen.width - cutout.horizontal - _settings.horizontalMargin * 2,
    screen.height - cutout.vertical - 56,
  );

  // ---------------------------------------------------------------------------
  // Repagination (settings change or rotation), keeping position stable
  // ---------------------------------------------------------------------------

  /// Re-lay out the whole book for a new viewport or text style, landing back
  /// on the text the reader was on.
  ///
  /// Uses a cache keyed by layout signature: if we've paginated at this
  /// exact (viewport, font, lineHeight, fontFamily, textScaler) before,
  /// the swap is instant. Otherwise the chapter the reader is on is re-laid
  /// out synchronously so the new style is visible immediately, and every
  /// other chapter is paginated into a background buffer and swapped in
  /// atomically when the pass finishes. No progress indicator; the reader
  /// stays interactive throughout.
  void _repaginateKeepingPosition() {
    if (_doc == null || !mounted) return;
    final viewport = _lastViewport;
    if (viewport == null) return;
    final style = _settings.textStyle(context);
    const scaler = TextScaler.noScaling;
    final sig = _signatureFor(viewport, style, scaler);

    final anchor = _currentAnchor();

    // Cache hit: swap the full previous layout in instantly.
    final cached = _paginationCache.remove(sig);
    if (cached != null) _paginationCache[sig] = cached;
    if (cached != null && cached.length >= _doc!.chapters.length) {
      _applyFullLayout(cached, style, sig, anchor);
      return;
    }

    _startReflow(viewport, style, scaler, sig, anchor);
  }

  /// The `(chapter, offset)` the reader is currently on. Prefers the live page
  /// when it points at a real paginator, falling back to the stored anchor
  /// while a pass is mid-flight.
  (int, int) _currentAnchor() {
    // Mid-pass the live page is from a partially-changed layout; the first
    // change's target is kept for the whole pass instead.
    if (!_passSettled) return (_anchorChapter, _anchorOffset);
    // If the stored anchor is still on the page the reader is looking at,
    // keep its exact offset. Re-deriving the page start here would lose
    // intra-page position and drift backwards on every re-layout.
    final c = _anchorChapter;
    if (c >= 0 && c < _paginators.length) {
      final pages = _paginators[c].pages;
      final idx = _flatPage - _flatStart[c];
      if (idx >= 0 &&
          idx < pages.length &&
          pages[idx].start <= _anchorOffset &&
          _anchorOffset < pages[idx].end) {
        return (c, _anchorOffset);
      }
    }
    final ref = _refAt(_flatPage);
    if (ref == null) return (_anchorChapter, _anchorOffset);
    final rc = ref.$1;
    if (rc < 0 || rc >= _paginators.length) {
      return (_anchorChapter, _anchorOffset);
    }
    return (rc, _paginators[rc].pages[ref.$2].start);
  }

  /// Paginate every chapter into a buffer behind the progress view and swap
  /// in atomically once done.  The reader opens fully laid out — no
  /// placeholders, no `…` page counts, no re-anchor jumps.
  void _startInitialFullPass(
    Size viewport,
    TextStyle style,
    TextScaler scaler,
    (int, int) anchor,
    String signature,
  ) {
    final n = _doc!.chapters.length;
    _disposeDrivers();
    _cancelReflow();

    _chapterStyles = List.filled(n, style);
    _paginators
      ..clear()
      ..addAll(List.generate(n, (_) => _emptyPaginator()));
    _paginationReady = List.filled(n, false);
    _layoutSignature = signature;
    _anchorChapter = anchor.$1.clamp(0, n - 1);
    _anchorOffset = anchor.$2;
    _recomputeFlatIndexes();

    final old = _pageController;
    _pageController = null;
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }

    // Delay the first paint until the WHOLE book is paginated (deliberate
    // product choice). The controller is left null so the "Laying out pages…"
    // view stays up while the full pass below runs; when it completes,
    // _applyReflow swaps the complete layout in atomically and only then is the
    // controller created. There is no anchor-chapter early paint.
    _paginationRunning = true;

    // Build every chapter into the reflow buffer and swap when done. The buffer
    // starts entirely empty (no anchor pre-layout) so nothing paints until the
    // whole book is ready.
    _reflowPages = List.of(_paginators);
    _reflowStyles = List.of(_chapterStyles);
    _reflowReady = List.filled(n, false);
    _reflowNext = 0;
    _reflowOrder = fillOrderFor(n, _anchorChapter);
    _reflowSignature = signature;
    _reflowGeneration++;
    final generation = _reflowGeneration;
    if (mounted) setState(() {});
    _reflowNextBatch(viewport, style, scaler, generation);
  }

  /// Adopt a fully-built layout (cache hit or completed pass) and land on
  /// [anchor] without further work.
  void _applyFullLayout(
    List<Paginator> pages,
    TextStyle style,
    String? signature,
    (int, int) anchor,
  ) {
    _disposeDrivers();
    _cancelReflow();
    _paginators
      ..clear()
      ..addAll(pages);
    _chapterStyles = List.filled(_paginators.length, style);
    _paginationReady = List.filled(_paginators.length, true);
    if (signature != null) _layoutSignature = signature;
    _recomputeFlatIndexes();
    _anchorChapter = anchor.$1.clamp(0, _paginators.length - 1);
    _anchorOffset = anchor.$2;
    _paginationRunning = false;
    _setControllerToAnchor(recreate: true);
  }

  /// Begin an atomic reflow for a new layout. The current and next chapters are
  /// re-laid out in the live set immediately (so the new style is visible on
  /// screen and when paging forward); the rest are built into a buffer and
  /// swapped in when the whole pass finishes. The live set stays complete
  /// throughout, so the page count and scrubber never break.
  void _startReflow(
    Size viewport,
    TextStyle style,
    TextScaler scaler,
    String signature,
    (int, int) anchor,
  ) {
    // If the live set is not complete (a layout change arrived while the
    // initial full pass was still building), do a full pass instead of a
    // reflow so the reader opens fully laid out.
    if (!_allPaginatorsReady) {
      _startInitialFullPass(viewport, style, scaler, anchor, signature);
      return;
    }
    final n = _doc!.chapters.length;
    // Supersede any in-flight initial pass or reflow.
    _disposeDrivers();
    _cancelReflow();
    _paginationRunning = false;

    // Normalize the live set to the full chapter count.
    while (_paginators.length < n) {
      _paginators.add(_emptyPaginator());
    }
    if (_paginationReady.length < n) {
      _paginationReady = List.filled(n, false);
    }
    if (_chapterStyles.length < n) {
      _chapterStyles = List.filled(n, style);
    }

    _anchorChapter = anchor.$1.clamp(0, n - 1);
    _anchorOffset = anchor.$2;

    // Re-layout the visible chapter now so the new style shows immediately;
    // navigation lays out further chapters on demand.
    _paginateChapterSync(_anchorChapter, viewport, style, scaler);
    _recomputeFlatIndexes();
    _setControllerToAnchor(recreate: true);

    // Build the rest into a buffer seeded from the live (mixed) set.
    _reflowPages = List.of(_paginators);
    _reflowStyles = List.of(_chapterStyles);
    _reflowReady = List.filled(n, false);
    _reflowReady[_anchorChapter] = true;
    _reflowNext = 0;
    _reflowOrder = fillOrderFor(n, _anchorChapter);
    _reflowSignature = signature;
    _reflowGeneration++;
    final generation = _reflowGeneration;
    if (mounted) setState(() {});
    _reflowNextBatch(viewport, style, scaler, generation);
  }

  /// Advance the reflow pass within the frame budget, then yield.
  void _reflowNextBatch(
    Size viewport,
    TextStyle style,
    TextScaler scaler,
    int generation,
  ) {
    if (!mounted || _doc == null) return;
    if (debugSuspendBackgroundFill) return;
    if (generation != _reflowGeneration) return;
    final pages = _reflowPages;
    final styles = _reflowStyles;
    if (pages == null || styles == null) return;
    final stopwatch = Stopwatch()..start();
    final order = _reflowOrder;

    while (_reflowNext < order.length) {
      final c = order[_reflowNext];
      if (_reflowReady[c]) {
        _reflowNext++;
        continue;
      }
      var driver = _reflowDrivers[c];
      driver ??= _makeDriver(c, viewport, style, scaler);
      _reflowDrivers[c] = driver;

      driver.nextChunkUntil(minPages: 1, budget: _paginationFrameBudget);

      if (driver.isDone) {
        pages[c] = driver.toPaginator();
        styles[c] = style;
        _reflowReady[c] = true;
        driver.dispose();
        _reflowDrivers.remove(c);
        _reflowNext++;
      }

      if (stopwatch.elapsedMilliseconds > 12) {
        if (mounted) setState(() {});
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _reflowNextBatch(viewport, style, scaler, generation);
        });
        return;
      }
    }

    _applyReflow(style, _reflowSignature, generation);
  }

  /// Swap the completed reflow buffer in atomically.
  void _applyReflow(TextStyle style, String? signature, int generation) {
    // Don't cancel a page turn the reader is making; swap once it settles.
    _whenPageIdle(() {
      if (!mounted) return;
      if (generation != _reflowGeneration) return;
      final pages = _reflowPages;
      if (pages == null) return;
      _paginationRunning = false;
      _paginators
        ..clear()
        ..addAll(pages);
      _chapterStyles = List.filled(pages.length, style);
      _paginationReady = List.filled(pages.length, true);
      if (signature != null) _layoutSignature = signature;
      _recomputeFlatIndexes();
      _cancelReflow();
      _setControllerToAnchor(recreate: true);
      if (_allPaginatorsReady && _layoutSignature != null) {
        _cacheLayout(_layoutSignature!, _paginators);
      }
      if (mounted) setState(() {});
    });
  }

  void _cancelReflow() {
    _reflowGeneration++;
    for (final d in _reflowDrivers.values) {
      d.dispose();
    }
    _reflowDrivers.clear();
    _reflowPages = null;
    _reflowStyles = null;
    _reflowReady = const [];
    _reflowNext = 0;
    _reflowOrder = const [];
    _reflowSignature = null;
  }

  /// Lay out [chapter] synchronously and mark it ready. Used for the anchor
  /// chapter at open time and for on-demand jumps (TOC, search, bookmarks).
  void _paginateChapterSync(
    int chapter,
    Size viewport,
    TextStyle style,
    TextScaler scaler,
  ) {
    debugSyncLayouts++;
    _paginators[chapter] = Paginator.paginate(
      text: _doc!.chapters[chapter].body,
      style: style,
      maxWidth: viewport.width,
      maxHeight: viewport.height,
      direction: TextDirection.ltr,
      textScaler: scaler,
      runs: _doc!.chapters[chapter].runs,
      images: _doc!.chapters[chapter].images,
      settings: _settings,
      theme: _settings.colors,
    );
    _chapterStyles[chapter] = style;
    _paginationReady[chapter] = true;
  }

  /// True when `_paginators[chapter]` is a real layout, not a placeholder.
  bool _isChapterReady(int chapter) =>
      chapter >= 0 &&
      chapter < _paginationReady.length &&
      _paginationReady[chapter];

  /// Lays out [chapter] on demand when a jump lands ahead of the background
  /// pass, so navigation never shows a blank page. Only the requested chapter
  /// is laid out — the pass fills forward from the anchor on its own — and an
  /// already-laid-out chapter is left alone. Mirrors the result into the
  /// in-flight reflow buffer when one exists so the atomic swap can't regress
  /// it back to a placeholder.
  void _ensureChapterReady(int chapter) {
    final viewport = _lastViewport;
    if (_doc == null || viewport == null) return;
    if (chapter < 0 || chapter >= _paginators.length) return;
    if (_isChapterReady(chapter)) return;
    final style = _settings.textStyle(context);
    const scaler = TextScaler.noScaling;
    _paginateChapterSync(chapter, viewport, style, scaler);
    _recomputeFlatIndexes();
    if (_reflowActive && chapter < _reflowPages!.length) {
      _reflowPages![chapter] = _paginators[chapter];
      _reflowStyles![chapter] = _chapterStyles[chapter];
      _reflowReady[chapter] = true;
    }
    if (mounted) setState(() {});
  }

  ChapterPaginationDriver _makeDriver(
    int chapter,
    Size viewport,
    TextStyle style,
    TextScaler scaler,
  ) {
    return ChapterPaginationDriver(
      text: _doc!.chapters[chapter].body,
      style: style,
      maxWidth: viewport.width,
      maxHeight: viewport.height,
      direction: TextDirection.ltr,
      textScaler: scaler,
      runs: _doc!.chapters[chapter].runs,
      images: _doc!.chapters[chapter].images,
      settings: _settings,
      theme: _settings.colors,
    );
  }

  /// Runs [action] once the page view is not mid-drag or mid-animation, so a
  /// background pass can never cancel a page turn the reader is making.
  void _whenPageIdle(VoidCallback action) {
    final controller = _pageController;
    if (controller != null &&
        controller.hasClients &&
        controller.position.isScrollingNotifier.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _whenPageIdle(action);
      });
      return;
    }
    action();
  }

  void _setControllerToAnchor({required bool recreate}) {
    final flat = _flatIndexForPosition(_anchorChapter, _anchorOffset);
    _programmaticTarget = flat;
    if (recreate) {
      final old = _pageController;
      _pageController = null;
      if (old != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
      setState(() {
        _pageController = PageController(initialPage: flat, keepPage: false);
        _flatPage = flat;
      });
      final controller = _pageController;
      // Scroll-offset retention can restore the previous controller's page
      // instead of [initialPage]; jump explicitly after the first frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _pageController != controller) return;
        if (controller!.hasClients) controller.jumpToPage(flat);
      });
      return;
    }
    setState(() => _flatPage = flat);
    final controller = _pageController;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pageController != controller) return;
      if (controller!.hasClients) controller.jumpToPage(flat);
    });
  }

  void _disposeDrivers() {
    for (final d in _paginationDrivers.values) {
      d.dispose();
    }
    _paginationDrivers.clear();
  }

  /// Test-only: runs the same path [SettingsSheet]'s `onChanged` callback does
  /// after the caller has mutated `library.settings`.
  @visibleForTesting
  void debugApplySettingsChange() => _onSettingsChanged();

  /// Test-only: starts read aloud on a short fixed sentence.
  @visibleForTesting
  Future<void> debugStartReadAloud() =>
      _readAloud.start('One. Two.', startOffset: 0);

  @visibleForTesting
  bool get debugChromeVisible => _chromeVisible;

  /// Test-only: whether the document has finished parsing.
  @visibleForTesting
  bool get debugHasDocument => _doc != null;

  /// Test-only: whether a chunked pagination pass is in flight.
  @visibleForTesting
  bool get debugPaginationRunning => _paginationRunning;

  @visibleForTesting
  bool get debugLazyRunning => _paginationRunning || _reflowActive;

  @visibleForTesting
  int get debugChapterCount => _doc?.chapters.length ?? -1;

  /// The parsed body of [chapter], for tests that need real offsets.
  @visibleForTesting
  String debugChapterBody(int chapter) {
    final doc = _doc;
    if (doc == null || chapter < 0 || chapter >= doc.chapters.length) {
      return '';
    }
    return doc.chapters[chapter].body;
  }

  @visibleForTesting
  int get debugPaginatorCount => _paginators.length;
  @visibleForTesting
  int get debugFlatPageCount => _flatPageCount;
  @visibleForTesting
  bool get debugAllReady => _allPaginatorsReady;
  @visibleForTesting
  int get debugReadyCount => _paginationReady.where((r) => r).length;
  @visibleForTesting
  List<int> get debugFlatStart => _flatStart;

  /// Per-page measured line heights of [chapter]'s live paginator (parallel to
  /// its pages). Test-only diagnostic for image-measurement mismatches.
  @visibleForTesting
  List<List<double>> debugPageHeights(int chapter) =>
      chapter >= 0 && chapter < _paginators.length
      ? _paginators[chapter].pageLineHeights
      : const [];

  /// Test-only: the live word selection model.
  @visibleForTesting
  ReaderSelection get debugSelection => _selection;

  /// The plain text of the current selection, or `null` when there is no
  /// selection (or no document). Production read-aloud reads from this.
  String? get selectionTextForCurrentSelection {
    final doc = _doc;
    final start = _selection.start;
    final end = _selection.end;
    if (doc == null || start == null || end == null) return null;
    return selectionText(
      start: start,
      end: end,
      chapterBodies: doc.chapters.map((c) => c.body).toList(),
      charsBefore: _charsBefore,
    );
  }

  /// Test-only alias of [selectionTextForCurrentSelection].
  @visibleForTesting
  String? get debugSelectionText => selectionTextForCurrentSelection;

  /// Test-only: suspends the background layout pass so a test can observe the
  /// first-paint state deterministically instead of racing the frame budget.
  @visibleForTesting
  static bool debugSuspendBackgroundFill = false;

  /// Test-only: how many synchronous chapter layouts have been performed.
  @visibleForTesting
  int debugSyncLayouts = 0;
  @visibleForTesting
  bool get debugHasController => _pageController != null;

  @visibleForTesting
  int get debugComicPage => _comicCtrl.comicPage;

  @visibleForTesting
  bool get debugComicZoomed => _comicZoomed;

  @visibleForTesting
  TransformationController? get debugComicTransform =>
      _comicTransformationController;

  @visibleForTesting
  TransformationController debugVerticalTransformerFor(int index) =>
      _comicCtrl.verticalTransformer(index);

  @visibleForTesting
  Iterable<TransformationController> get debugAllVerticalTransformers =>
      _comicCtrl.verticalTransformers;

  @visibleForTesting
  double get debugComicPreviewOffset =>
      _comicCtrl.comicPreviewScrollController.hasClients
      ? _comicCtrl.comicPreviewScrollController.offset
      : 0;

  /// Coalesces settings persistence: a slider drag commits once, but the
  /// debounce net or a quick run of discrete tweaks shouldn't hit disk each
  /// time.
  Timer? _settingsSaveDebounce;

  ReaderOrientationMode _orientationMode = ReaderOrientationMode.system;
  _PdfFitAction _pdfFitAction = _PdfFitAction.width;

  void _applyOrientation() {
    final orientations = switch (_orientationMode) {
      ReaderOrientationMode.system => const <DeviceOrientation>[],
      ReaderOrientationMode.portrait => const [DeviceOrientation.portraitUp],
      ReaderOrientationMode.landscape => const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ],
    };
    unawaited(SystemChrome.setPreferredOrientations(orientations));
  }

  void _setOrientation(ReaderOrientationMode mode) {
    if (_orientationMode == mode) return;
    setState(() => _orientationMode = mode);
    _applyOrientation();
  }

  void _cycleOrientation() {
    const values = ReaderOrientationMode.values;
    final next = values[(values.indexOf(_orientationMode) + 1) % values.length];
    _setOrientation(next);
  }

  void _updateReaderSetting(void Function() mutate) {
    mutate();
    _onSettingsChanged();
  }

  void _togglePaginatedReading() {
    _updateReaderSetting(() {
      _settings.comicReadingMode =
          _settings.comicReadingMode == ComicReadingMode.paginated
          ? ComicReadingMode.vertical
          : ComicReadingMode.paginated;
    });
  }

  void _toggleLandscapeSpreads() {
    _updateReaderSetting(
      () => _settings.landscapeSpreads = !_settings.landscapeSpreads,
    );
  }

  void _setComicFitMode(ComicFitMode mode) {
    if (_settings.comicFitMode == mode) return;
    _updateReaderSetting(() => _settings.comicFitMode = mode);
  }

  void _cycleComicFitMode() {
    const values = ComicFitMode.values;
    final next =
        values[(values.indexOf(_settings.comicFitMode) + 1) % values.length];
    _setComicFitMode(next);
  }

  void _cyclePdfFit() {
    final next = _pdfFitAction == _PdfFitAction.width
        ? _PdfFitAction.page
        : _PdfFitAction.width;
    setState(() => _pdfFitAction = next);
    if (next == _PdfFitAction.width) {
      _fitPdfWidth();
    } else {
      _fitPdfPage();
    }
  }

  void _fitPdfWidth() {
    if (!_isPdf) return;
    _pdfCtrl.pdfController.goToPage(
      pageNumber: _pdfCtrl.pdfPage,
      anchor: PdfPageAnchor.left,
    );
  }

  void _fitPdfPage() {
    if (!_isPdf) return;
    _pdfCtrl.pdfController.goToPage(
      pageNumber: _pdfCtrl.pdfPage,
      anchor: PdfPageAnchor.center,
    );
  }

  IconData get _orientationIcon => switch (_orientationMode) {
    ReaderOrientationMode.system => Icons.screen_rotation,
    ReaderOrientationMode.portrait => Icons.stay_current_portrait,
    ReaderOrientationMode.landscape => Icons.stay_current_landscape,
  };

  String get _orientationLabel => switch (_orientationMode) {
    ReaderOrientationMode.system => 'Auto',
    ReaderOrientationMode.portrait => 'Portrait',
    ReaderOrientationMode.landscape => 'Landscape',
  };

  String get _comicFitLabel => switch (_settings.comicFitMode) {
    ComicFitMode.contain => 'Fit',
    ComicFitMode.fitWidth => 'Width',
    ComicFitMode.fitHeight => 'Height',
  };

  IconData get _comicFitIcon => switch (_settings.comicFitMode) {
    ComicFitMode.contain => Icons.aspect_ratio,
    ComicFitMode.fitWidth => Icons.width_full,
    ComicFitMode.fitHeight => Icons.height,
  };

  IconData get _pdfFitIcon => switch (_pdfFitAction) {
    _PdfFitAction.width => Icons.width_full,
    _PdfFitAction.page => Icons.aspect_ratio,
  };

  String get _pdfFitLabel => switch (_pdfFitAction) {
    _PdfFitAction.width => 'Fit width',
    _PdfFitAction.page => 'Fit page',
  };

  IconData get _comicPaginationIcon =>
      _settings.comicReadingMode == ComicReadingMode.paginated
      ? Icons.chrome_reader_mode
      : Icons.swap_vert;

  void _onSettingsChanged() {
    _settingsSaveDebounce?.cancel();
    _settingsSaveDebounce = Timer(const Duration(milliseconds: 600), () {
      widget.library.saveSettings();
    });
    // Recreate the selection toolbar with fresh theme on next use.
    _selectionToolbar?.dismiss();
    _selectionToolbar = null;
    // Update wakelock.
    if (_settings.keepScreenOn) {
      WakelockPlus.enable();
    } else {
      WakelockPlus.disable();
    }
    // Apply hardware brightness.
    BrightnessController.instance.apply(_settings.brightness);
    // Live-apply read-aloud speed/pitch: the Android engine stores them per
    // utterance, so the change lands when the current sentence completes.
    // The voice is applied when read-aloud starts from the saved setting.
    if (_readAloudChapter != null) {
      unawaited(
        _readAloud.applySettings(
          rate: _settings.readAloudRate,
          pitch: _settings.readAloudPitch,
        ),
      );
    }
    // Relayout PDF when scroll direction changes.
    if (_isPdf && _pdfCtrl.pdfController.isReady) {
      _pdfCtrl.pdfController.invalidate();
    }
    // Repaginate only when the layout-affecting signature changed.
    final viewport = _lastViewport;
    if (!_isPdf && _doc != null && viewport != null) {
      final style = _settings.textStyle(context);
      const scaler = TextScaler.noScaling;
      final sig = _signatureFor(viewport, style, scaler);
      // Repaginate when the requested style differs from the live layout, or
      // when a reflow is still building a different one (e.g. the user changed
      // a setting and changed it straight back).
      final needsRepaginate = _reflowActive
          ? sig != _reflowSignature
          : sig != _layoutSignature;
      if (needsRepaginate) {
        _repaginateKeepingPosition();
      }
    }
    setState(() {});
  }

  // USB HID Consumer usage codes for volume keys.
  static const _volumeUpHid = 0x000C00E9;
  static const _volumeDownHid = 0x000C00EA;

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (!_settings.volumeKeyTurns) return KeyEventResult.ignored;
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final usage = event.physicalKey.usbHidUsage;
    if (usage == _volumeUpHid) {
      _flip(-1);
      return KeyEventResult.handled;
    } else if (usage == _volumeDownHid) {
      _flip(1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ---------------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------------

  void _initSearch() {
    if (_isPdf) {
      _searchCtrl.initPdfSearch(_pdfCtrl.pdfController);
      return;
    }
    if (_doc == null) return;
    final currentChapter = _refAt(_flatPage)?.$1 ?? 0;
    _searchCtrl.setChapters(_doc!.chapters, startChapter: currentChapter);
  }

  void _submitSearch() => _searchCtrl.submitSearch();

  /// A tap on the reading page ends the search and removes its highlights.
  void _clearSearchHighlight() => _searchCtrl.endSearch();

  void _toggleSearch() {
    _searchCtrl.toggleSearch();
    if (_searchCtrl.searchOpen) {
      _initSearch();
    }
  }

  void _jumpToResult(int index) {
    _clearSelection();
    _searchCtrl.searchFocusNode.unfocus();
    if (index < 0 || index >= _searchCtrl.searchResults.length) return;
    _searchCtrl.jumpToResult(index);
    if (!_isPdf) {
      final result = _searchCtrl.searchResults[index];
      if (result.chapter < 0 || result.chapter >= _paginators.length) return;
      _ensureChapterReady(result.chapter);
      final pag = _paginators[result.chapter];
      final pageIndex = result.offset > 0 ? pag.pageIndexFor(result.offset) : 0;
      final flat = _flatIndexForChapter(result.chapter) + pageIndex;
      _anchorChapter = result.chapter;
      _anchorOffset = result.offset;
      _programmaticTarget = flat;
      _pageController?.jumpToPage(flat);
      setState(() => _flatPage = flat);
    }
    if (!_chromeVisible) {
      setState(() => _chromeVisible = true);
    }
  }

  void _prevResult() => _stepResult(-1);

  void _nextResult() => _stepResult(1);

  /// Move to the previous or next match, wrapping at either end. Uses the row
  /// jump for both formats so the list and the page always change together.
  void _stepResult(int delta) {
    final results = _searchCtrl.searchResults;
    if (results.isEmpty) return;
    final current = _searchCtrl.currentResultIndex;
    // Until a row is tapped the pill shows match 1 as current, so step from
    // that displayed position even though no result is selected yet.
    final shown = current < 0 ? 0 : current;
    final int next;
    if (delta < 0) {
      next = shown <= 0 ? results.length - 1 : shown - 1;
    } else {
      next = shown >= results.length - 1 ? 0 : shown + 1;
    }
    _jumpToResult(next);
    _scrollSearchTo(next);
  }

  /// Flat page number for a result, when that chapter has been paginated.
  int? _searchPageFor(SearchResult result) {
    if (_isPdf) return null;
    if (result.chapter < 0 ||
        result.chapter >= _flatStart.length ||
        !_isChapterReady(result.chapter)) {
      return null;
    }
    return _flatIndexForPosition(result.chapter, result.offset) + 1;
  }

  /// Bold the query inside a result snippet.
  List<TextSpan> _snippetSpans(
    String snippet,
    String query,
    TextStyle base,
    TextStyle match,
  ) {
    if (query.isEmpty) return [TextSpan(text: snippet, style: base)];
    final lowerSnippet = snippet.toLowerCase();
    final lowerQuery = query.toLowerCase();
    final spans = <TextSpan>[];
    var start = 0;
    while (true) {
      final index = lowerSnippet.indexOf(lowerQuery, start);
      if (index < 0) break;
      if (index > start) {
        spans.add(TextSpan(text: snippet.substring(start, index), style: base));
      }
      spans.add(
        TextSpan(
          text: snippet.substring(index, index + lowerQuery.length),
          style: match,
        ),
      );
      start = index + lowerQuery.length;
    }
    if (start < snippet.length) {
      spans.add(TextSpan(text: snippet.substring(start), style: base));
    }
    return spans.isEmpty ? [TextSpan(text: snippet, style: base)] : spans;
  }

  void _scrollSearchTo(int index) {
    if (!_searchResultsScroll.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_searchResultsScroll.hasClients) return;
      final position = _searchResultsScroll.position;
      final target = (index * _searchRowExtent).clamp(
        0.0,
        position.maxScrollExtent,
      );
      _searchResultsScroll.animateTo(
        target,
        duration: motionDuration(context, MotionTokens.standard),
        curve: MotionTokens.spatialCurve,
      );
    });
  }

  Widget _buildSearchOverlay(ReaderTheme theme) {
    final scheme = readerColorScheme(theme);
    final results = _searchCtrl.searchResults;
    final count = results.length;
    final isDone = _searchCtrl.searchDone;
    final query = _searchCtrl.searchController.text.trim();
    final current = _searchCtrl.currentResultIndex;
    return Positioned.fill(
      child: Material(
        key: const Key('reader-search-overlay'),
        color: theme.background,
        child: SafeArea(
          minimum: displayCutoutInsets(MediaQuery.of(context)),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: _buildSearchBar(theme, scheme),
              ),
              if (query.isNotEmpty && !isDone)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: BurrowLinearProgressIndicator(
                      height: 6,
                      color: scheme.primary,
                      trackColor: scheme.primaryContainer,
                      semanticsLabel: 'Searching in this book',
                    ),
                  ),
                ),
              Expanded(
                child: Stack(
                  children: [
                    if (count > 0)
                      ListView.separated(
                        controller: _searchResultsScroll,
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                        itemCount: count,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, i) => _buildSearchResult(
                          theme,
                          scheme,
                          index: i,
                          result: results[i],
                          query: query,
                          isCurrent: i == current,
                        ),
                      )
                    else if (query.isEmpty)
                      Align(
                        alignment: Alignment.topCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 28),
                          child: Text(
                            'Search in this book',
                            style: TextStyle(color: theme.muted, fontSize: 13),
                          ),
                        ),
                      )
                    else if (isDone)
                      Align(
                        alignment: Alignment.topCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 28),
                          child: Text(
                            "No matches for '$query'",
                            textAlign: TextAlign.center,
                            style: TextStyle(color: theme.muted, fontSize: 13),
                          ),
                        ),
                      ),
                    if (count > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 12,
                        child: Center(
                          child: _buildMatchPill(
                            scheme,
                            count: count,
                            current: current,
                            truncated: _searchCtrl.isTruncated,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBar(ReaderTheme theme, ColorScheme scheme) {
    final hasText = _searchCtrl.searchController.text.isNotEmpty;
    return Material(
      color: scheme.surfaceContainerLow.withValues(alpha: 0.92),
      shape: StadiumBorder(
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: 56,
        child: Row(
          children: [
            const SizedBox(width: 4),
            ReaderCircleButton(
              flat: true,
              icon: const Icon(Icons.arrow_back, size: 22),
              label: 'Close search',
              onPressed: _toggleSearch,
            ),
            Expanded(
              child: TextField(
                controller: _searchCtrl.searchController,
                focusNode: _searchCtrl.searchFocusNode,
                style: TextStyle(color: theme.text, fontSize: 16),
                textAlignVertical: TextAlignVertical.center,
                decoration: InputDecoration(
                  isCollapsed: true,
                  hintText: 'Search book…',
                  hintStyle: TextStyle(color: theme.muted, fontSize: 16),
                  border: InputBorder.none,
                ),
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _submitSearch(),
              ),
            ),
            if (hasText)
              ReaderCircleButton(
                flat: true,
                icon: const Icon(Icons.close, size: 20),
                label: 'Clear search',
                onPressed: _searchCtrl.searchController.clear,
              ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchResult(
    ReaderTheme theme,
    ColorScheme scheme, {
    required int index,
    required SearchResult result,
    required String query,
    required bool isCurrent,
  }) {
    final page = _searchPageFor(result);
    final chapterTitle =
        !_isPdf &&
            result.chapter >= 0 &&
            result.chapter < (_doc?.chapters.length ?? 0)
        ? _doc!.chapters[result.chapter].title
        : '';
    final title = _isPdf
        ? 'Page ${result.chapter}'
        : chapterTitle.isEmpty
        ? 'Chapter ${result.chapter + 1}'
        : chapterTitle;
    final location = _isPdf || page == null ? title : '$title · page $page';
    final snippet = result.snippet.isEmpty
        ? (_isPdf ? 'Match on this page' : '')
        : result.snippet;
    final base = TextStyle(color: theme.text, fontSize: 14, height: 1.4);
    final match = base.copyWith(fontWeight: FontWeight.w700);
    final semanticsLabel = _isPdf
        ? 'Page ${result.chapter}: $snippet'
        : 'Chapter ${result.chapter + 1}'
              '${page == null ? '' : ', page $page'}: $snippet';
    return Semantics(
      button: true,
      label: semanticsLabel,
      excludeSemantics: true,
      child: PressMorphSurface(
        onTap: () {
          _jumpToResult(index);
          // Keep the matches so the page can highlight them after the
          // overlay closes.
          _searchCtrl.dismissSearch();
        },
        active: isCurrent,
        color: isCurrent
            ? scheme.secondaryContainer
            : scheme.surfaceContainerLow,
        restShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        builder: (context, shape, pressed) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  location,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text.rich(
                  TextSpan(
                    children: _snippetSpans(snippet, query, base, match),
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMatchPill(
    ColorScheme scheme, {
    required int count,
    required int current,
    required bool truncated,
  }) {
    final index = current >= 0 && current < count ? current + 1 : 1;
    return Material(
      color: scheme.surfaceContainerLow.withValues(alpha: 0.94),
      elevation: 3,
      shadowColor: Colors.black.withValues(alpha: 0.18),
      shape: StadiumBorder(
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ReaderCircleButton(
              icon: const Icon(Icons.keyboard_arrow_up, size: 22),
              label: 'Previous match',
              onPressed: _prevResult,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                '$index / $count${truncated ? '+' : ''}',
                style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            ReaderCircleButton(
              icon: const Icon(Icons.keyboard_arrow_down, size: 22),
              label: 'Next match',
              onPressed: _nextResult,
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Word selection toolbar
  // ---------------------------------------------------------------------------

  void _showSelectionToolbar(
    Offset globalPosition, {
    SelectionToolbarAnchor? anchor,
    required bool singleWord,
    required String word,
    required String text,
    required VoidCallback onHighlight,
    required VoidCallback onNote,
    VoidCallback? onReadFromHere,
    VoidCallback? onReadSelection,
  }) {
    final existing = _currentSelectionHighlight();
    final hasExisting = existing != null;
    final underlineExisting =
        existing != null && isUnderlineHighlight(existing.color);
    final currentColor =
        existing != null &&
            !underlineExisting &&
            existing.color >= 0 &&
            existing.color < kHighlightColorCount
        ? existing.color
        : _settings.highlightColorIndex;

    _selectionToolbar ??= SelectionToolbarOverlay(
      context: context,
      theme: _settings.colors,
      library: widget.library,
      // The reflowable reader relies on its own page tap layer (links, page
      // flips, centre clear) when the toolbar is up, so it must not install a
      // barrier. The PDF reader has no such layer and keeps one.
      modalBarrier: _isPdf,
    );
    _selectionToolbar!.show(
      globalPosition,
      anchor: anchor,
      singleWord: singleWord,
      word: word,
      text: text,
      onHighlight: onHighlight,
      onHighlightColor: (index) =>
          unawaited(_applyHighlightColor(index, existing: existing)),
      onUnderline: () => unawaited(_applyUnderline(existing: existing)),
      onRemoveHighlight: existing == null
          ? null
          : () => unawaited(_removeSelectionHighlight(existing)),
      currentHighlightColor: currentColor,
      hasHighlight: hasExisting,
      isUnderlineHighlight: underlineExisting,
      onNote: onNote,
      onReadFromHere: onReadFromHere,
      onReadSelection: onReadSelection,
    );
    setState(() {});
  }

  /// Shows the toolbar for the live selection (if any) anchored around
  /// [anchor], measured from the rendered selection.
  void _showSelectionToolbarAt(SelectionToolbarAnchor anchor) {
    final doc = _doc;
    final start = _selection.start;
    final end = _selection.end;
    if (doc == null || start == null || end == null) return;

    final bodies = doc.chapters.map((c) => c.body).toList();
    final text = selectionText(
      start: start,
      end: end,
      chapterBodies: bodies,
      charsBefore: _charsBefore,
    );
    if (text.trim().isEmpty) return;

    final singleWord = isSingleWordRange(
      start: start,
      end: end,
      chapterBodies: bodies,
      charsBefore: _charsBefore,
    );
    _showSelectionToolbar(
      anchor.anchorPoint,
      anchor: anchor,
      singleWord: singleWord,
      word: firstWordOf(text),
      text: text,
      onHighlight: () => _saveReflowableHighlight(),
      onNote: _promptHighlightNote,
      onReadFromHere: () => unawaited(_readFromSelection()),
      onReadSelection: () => unawaited(_readOnlySelection()),
    );
  }

  /// The existing highlight matching the live selection, when there is one.
  db.HighlightRow? _currentSelectionHighlight() {
    if (_isPdf) {
      final pending = _pendingPdfSelection;
      if (pending == null) return null;
      for (final row in _highlightCtrl.highlights) {
        if (row.page == pending.page && row.segments == pending.segments) {
          return row;
        }
      }
      return null;
    }
    final start = _selection.start;
    final end = _selection.end;
    if (start == null || end == null || _doc == null) return null;
    final locator = reflowableLocatorFromFlat(
      start: start,
      end: end,
      charsBefore: _charsBefore,
    );
    final candidates = _highlightCtrl.forChapter(locator.chapter);
    for (final row in candidates) {
      if (row.chapter == locator.chapter &&
          row.startOffset == locator.startOffset &&
          row.endChapter == locator.endChapter &&
          row.endOffset == locator.endOffset) {
        return row;
      }
    }
    for (final row in candidates) {
      final startChapter = row.chapter;
      if (startChapter == null ||
          startChapter < 0 ||
          startChapter >= _charsBefore.length) {
        continue;
      }
      final endChapter = row.endChapter ?? startChapter;
      if (endChapter < 0 || endChapter >= _charsBefore.length) continue;
      final rowStart = _charsBefore[startChapter] + (row.startOffset ?? 0);
      final rowEnd = _charsBefore[endChapter] + (row.endOffset ?? 0);
      if (rowStart <= start && end <= rowEnd) return row;
    }
    return null;
  }

  Future<void> _clearSelectionAfterAction() async {
    if (_isPdf) {
      _pendingPdfSelection = null;
      _dismissSelectionToolbar();
      final selection = _pdfSelection;
      _pdfSelection = null;
      if (selection is PdfTextSelectionDelegate) {
        await selection.clearTextSelection();
      }
      return;
    }
    _clearSelection();
  }

  Future<void> _applyHighlightColor(
    int index, {
    db.HighlightRow? existing,
  }) async {
    final color = index.clamp(0, kHighlightColorCount - 1);
    if (_settings.highlightColorIndex != color) {
      _settings.highlightColorIndex = color;
      unawaited(widget.library.saveSettings());
    }
    if (existing != null) {
      await _highlightCtrl.updateColor(existing.id, color);
      if (!mounted) return;
      await _clearSelectionAfterAction();
      return;
    }
    if (_isPdf) {
      await _savePdfHighlight(color: color);
    } else {
      await _saveReflowableHighlight(color: color);
    }
  }

  Future<void> _applyUnderline({db.HighlightRow? existing}) async {
    if (existing != null) {
      await _highlightCtrl.updateColor(existing.id, kUnderlineHighlightColor);
      if (!mounted) return;
      await _clearSelectionAfterAction();
      return;
    }
    if (_isPdf) {
      await _savePdfHighlight(color: kUnderlineHighlightColor);
    } else {
      await _saveReflowableHighlight(color: kUnderlineHighlightColor);
    }
  }

  Future<void> _removeSelectionHighlight(db.HighlightRow row) async {
    await _clearSelectionAfterAction();
    if (!mounted) return;
    await _deleteHighlightWithUndo(row);
  }

  Future<void> _saveReflowableHighlight({String note = '', int? color}) async {
    if (_isPdf) return _savePdfHighlight(note: note, color: color);
    final doc = _doc;
    final start = _selection.start;
    final end = _selection.end;
    if (doc == null || start == null || end == null) return;

    final text = selectionText(
      start: start,
      end: end,
      chapterBodies: doc.chapters.map((c) => c.body).toList(),
      charsBefore: _charsBefore,
    );
    if (text.trim().isEmpty) return;

    await _highlightCtrl.addReflowable(
      text: text,
      start: start,
      end: end,
      charsBefore: _charsBefore,
      color: color ?? _settings.highlightColorIndex,
      note: note,
    );
    if (!mounted) return;
    _clearSelection();
    _showHighlightSaved();
  }

  Future<void> _savePdfHighlight({String note = '', int? color}) async {
    final pending = _pendingPdfSelection;
    if (pending == null) return;

    await _highlightCtrl.addPdf(
      text: pending.text,
      page: pending.page,
      segments: pending.segments,
      color: color ?? _settings.highlightColorIndex,
      note: note,
    );
    if (!mounted) return;
    _pendingPdfSelection = null;
    _dismissSelectionToolbar();
    final selection = _pdfSelection;
    _pdfSelection = null;
    if (selection is PdfTextSelectionDelegate) {
      await selection.clearTextSelection();
    }
    if (!mounted) return;
    _showHighlightSaved();
  }

  /// Paints the open book's PDF highlights for one page.
  ///
  /// The rectangle math lives in `pdf_highlight_geometry.dart`; this reads the
  /// already-loaded rows and never queries the database.
  void _paintPdfHighlights(Canvas canvas, Rect pageRect, PdfPage page) {
    final dark = _settings.colors.brightness == Brightness.dark;
    for (final item in _highlightCtrl.pdfRectsForPage(page.pageNumber)) {
      final rect = item.rect;
      final target = PdfRect(
        rect.left,
        rect.top,
        rect.right,
        rect.bottom,
      ).toRectInDocument(page: page, pageRect: pageRect);
      if (isUnderlineHighlight(item.color)) {
        final y = target.bottom - 2;
        canvas.drawLine(
          Offset(target.left, y),
          Offset(target.right, y),
          Paint()
            ..color = _settings.colors.accent
            ..strokeWidth = 2,
        );
      } else {
        canvas.drawRect(
          target,
          Paint()..color = highlightBackground(item.color, dark: dark),
        );
      }
      if (item.note) {
        // Same note marker as reflowable text: a dashed underline, never a
        // solid one.
        _paintDashedUnderline(
          canvas,
          target,
          highlightNoteUnderline(
            isUnderlineHighlight(item.color) ? 0 : item.color,
            dark: dark,
          ),
        );
      }
    }
  }

  /// Draws a dashed underline along the lower edge of [rect].
  void _paintDashedUnderline(Canvas canvas, Rect rect, Color color) {
    final y = rect.bottom - 1;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    const dash = 5.0;
    const gap = 3.0;
    var x = rect.left;
    while (x < rect.right) {
      final end = math.min(x + dash, rect.right);
      canvas.drawLine(Offset(x, y), Offset(end, y), paint);
      x = end + gap;
    }
  }

  /// Clips this chapter's highlights to [page] for painting.
  List<HighlightSlice> _highlightSlicesForPage(int chapter, TextPage page) {
    final doc = _doc;
    if (doc == null || chapter < 0 || chapter >= doc.chapters.length) {
      return const [];
    }

    final length = doc.chapters[chapter].body.length;
    final slices = <HighlightSlice>[];
    for (final row in _highlightCtrl.forChapter(chapter)) {
      final clipped = clipHighlightToPage(
        highlightChapter: row.chapter!,
        startOffset: row.startOffset ?? 0,
        endChapter: row.endChapter ?? row.chapter!,
        endOffset: row.endOffset ?? 0,
        chapter: chapter,
        pageStart: page.start,
        pageEnd: page.end,
        chapterLength: length,
      );
      if (clipped != null) {
        slices.add((
          start: clipped.start,
          end: clipped.end,
          color: row.color,
          note: row.note.trim().isNotEmpty,
        ));
      }
    }
    return slices;
  }

  ({int start, int end})? _spokenRangeForPage(int chapter, TextPage page) {
    final spoken = _readAloud.current;
    if (spoken == null || chapter != _readAloudChapter) return null;
    final start = spoken.start.clamp(page.start, page.end);
    final end = spoken.end.clamp(page.start, page.end);
    return start < end ? (start: start, end: end) : null;
  }

  /// Opens the actions for the highlight covering [offset] on [chapter].
  ///
  /// Returns `true` when a highlight was hit, so the page tap does not also
  /// flip. Cross-chapter highlights are resolved per chapter: the start
  /// chapter begins at its stored offset, the end chapter ends at its stored
  /// offset, and any chapter between is covered end to end.
  bool _openHighlightAt(int chapter, int offset) {
    final doc = _doc;
    if (doc == null || chapter < 0 || chapter >= doc.chapters.length) {
      return false;
    }
    final length = doc.chapters[chapter].body.length;

    for (final row in _highlightCtrl.forChapter(chapter)) {
      final startChapter = row.chapter;
      if (startChapter == null) continue;
      final endChapter = row.endChapter ?? startChapter;
      final start = startChapter == chapter ? (row.startOffset ?? 0) : 0;
      final end = endChapter == chapter ? (row.endOffset ?? 0) : length;
      if (offset >= start && offset < end) {
        _openHighlightActions(row);
        return true;
      }
    }
    return false;
  }

  Future<void> _openHighlightActions(db.HighlightRow row) async {
    await showHighlightActions(
      context,
      row: row,
      theme: _settings.colors,
      onOpenNote: () => _showHighlightNote(row),
      onEditNote: () => _editHighlightNote(row),
      onChangeColor: () => _changeHighlightColor(row),
      onDelete: () => _deleteHighlightWithUndo(row),
    );
  }

  Future<void> _showHighlightNote(db.HighlightRow row) async {
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Note'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                row.quote,
                style: const TextStyle(fontStyle: FontStyle.italic),
              ),
              const SizedBox(height: 12),
              SelectableText(row.note),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, 'edit'),
            child: const Text('Edit'),
          ),
        ],
      ),
    );
    if (action == 'edit' && mounted) {
      await _editHighlightNote(row);
    }
  }

  Future<void> _editHighlightNote(db.HighlightRow row) async {
    final controller = TextEditingController(text: row.note);
    final note = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit note'),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 2,
          maxLines: 5,
          decoration: const InputDecoration(hintText: 'Your note'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (note == null || !mounted) return;
    await _highlightCtrl.updateNote(row.id, note);
  }

  Future<void> _changeHighlightColor(db.HighlightRow row) async {
    final color = await showHighlightColorPicker(
      context,
      current: row.color,
      theme: _settings.colors,
    );
    if (color == null || !mounted) return;
    await _highlightCtrl.updateColor(row.id, color);
  }

  Future<void> _deleteHighlightWithUndo(db.HighlightRow row) async {
    await _highlightCtrl.delete(row.id);
    if (!mounted) return;

    BurrowToast.show(
      context,
      'Highlight deleted',
      actionLabel: 'Undo',
      centered: true,
      onAction: () async {
        await _highlightCtrl.restore(row);
      },
    );
  }

  void _showHighlightSaved() {
    BurrowToast.show(
      context,
      'Highlight saved',
      duration: const Duration(seconds: 1),
      centered: true,
    );
  }

  Future<void> _promptHighlightNote() async {
    final controller = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add note'),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 2,
          maxLines: 5,
          decoration: const InputDecoration(hintText: 'Your note'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (note == null) return;
    if (_isPdf) {
      await _savePdfHighlight(note: note);
    } else {
      await _saveReflowableHighlight(note: note);
    }
  }

  void _dismissSelectionToolbar() {
    _selectionToolbar?.dismiss();
    if (mounted) setState(() {});
  }

  void _clearSelection() {
    _selection.clear();
    _dismissSelectionToolbar();
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = _settings.colors;
    _comicCtrl.flipDuration = motionDuration(
      context,
      const Duration(milliseconds: 220),
    );
    Widget body;
    if (_error != null) {
      body = _ErrorView(
        message: _error!,
        book: _book,
        library: widget.library,
        onRelinked: _retryAfterRelink,
      );
    } else if (_isPdf) {
      body = _buildPdf(theme);
    } else if (_isComic) {
      body = _buildComic(theme);
    } else {
      // Keep the running text at a readable measure on large windows
      // instead of stretching lines across the full display.
      body = Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: kReaderMeasureMaxWidth),
          child: _buildReflowable(context, theme),
        ),
      );
    }
    final scheme = readerColorScheme(theme);
    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme: scheme,
        textSelectionTheme: TextSelectionThemeData(
          cursorColor: scheme.primary,
          selectionColor: scheme.primary.withValues(alpha: 0.3),
          selectionHandleColor: scheme.primary,
        ),
      ),
      child: Scaffold(
        backgroundColor: theme.background,
        // The reader runs immersive and draws edge to edge. Page viewers are
        // inset away from camera holes, while the chrome paints behind them
        // so its bars still reach the screen edge.
        body: Focus(
          autofocus: true,
          onKeyEvent: _handleKeyEvent,
          child: Stack(
            children: [
              body,
              if (_showReadAloudCard) _buildReadAloudCardOverlay(theme),
              if (widget.heroTag != null)
                Hero(
                  tag: widget.heroTag!,
                  child: _CoverIntroOverlay(book: _book),
                ),
            ],
          ),
        ),
      ),
    );
  }

  bool get _showReadAloudCard =>
      _showReadAloud &&
      !_readAloudCardDismissed &&
      (_readAloud.isPlaying || _readAloud.isStopped);

  /// Pins the player to the bottom left of the reader. When chrome is open the
  /// pill sits above the bottom chrome bar so it never covers those controls.
  Widget _buildReadAloudCardOverlay(ReaderTheme theme) {
    final cutout = displayCutoutInsets(MediaQuery.of(context));
    final bottomInset = math.max(
      MediaQuery.paddingOf(context).bottom,
      cutout.bottom,
    );
    return AnimatedPositioned(
      duration: motionDuration(context, const Duration(milliseconds: 180)),
      curve: Curves.easeOut,
      bottom: bottomInset + (_chromeVisible ? kBottomChromeBarHeight : 8),
      left: cutout.left,
      child: ReadAloudCard(
        theme: theme,
        playing: _readAloud.isPlaying,
        rate: _settings.readAloudRate,
        pitch: _settings.readAloudPitch,
        showPitch: true,
        onTogglePlay: _toggleReadAloud,
        onPrevious: () => unawaited(_readAloud.skipBySentence(-1)),
        onNext: () => unawaited(_readAloud.skipBySentence(1)),
        onDismiss: _dismissReadAloudCard,
        onNowReading: _showNowReadingSheet,
        onRateChanged: (rate) {
          setState(() => _settings.readAloudRate = rate);
          _onSettingsChanged();
        },
        onPitchChanged: (pitch) {
          setState(() => _settings.readAloudPitch = pitch);
          _onSettingsChanged();
        },
        onSleepTimerChanged: (duration) => _setSleepTimer(
          duration != null && duration.isNegative ? null : duration,
          endOfChapter: duration?.isNegative ?? false,
        ),
      ),
    );
  }

  void _dismissReadAloudCard() {
    setState(() => _readAloudCardDismissed = true);
    _sleepTimer?.cancel();
    _sleepAtChapterEnd = false;
    unawaited(_readAloud.stop());
  }

  // ------------------------------- PDF ---------------------------------------

  Widget _buildPdf(ReaderTheme theme) {
    if (_pdfCtrl.pdfFileExists == false) {
      return _ErrorView(
        message: 'File not found',
        book: _book,
        library: widget.library,
        onRelinked: _retryAfterRelink,
      );
    }
    final spreads = _settings.landscapeSpreads && _isLandscape(context);
    final viewer = PdfViewer.file(
      _book.path,
      key: ValueKey(_book.path),
      initialPageNumber: _book.lastChapter + 1 < 1 ? 1 : _book.lastChapter + 1,
      controller: _pdfCtrl.pdfController,
      params: PdfViewerParams(
        backgroundColor: theme.background,
        buildContextMenu: (context, params) => null,
        onGeneralTap: (context, controller, details) {
          if (details.type != PdfViewerGeneralTapType.tap) return false;
          _clearSearchHighlight();
          final hit = controller.getPdfPageHitTestResult(
            details.documentPosition,
            useDocumentLayoutCoordinates: true,
          );
          if (hit == null) return false;

          final point = hit.offset;
          for (final row in _highlightCtrl.pdfRowsForPage(
            hit.page.pageNumber,
          )) {
            for (final segment in decodePdfSegments(row.segments)) {
              if (segment.page != hit.page.pageNumber) continue;
              for (final rect in segment.rects) {
                final inside =
                    point.x >= rect.left &&
                    point.x <= rect.right &&
                    point.y >= rect.bottom &&
                    point.y <= rect.top;
                if (inside) {
                  _openHighlightActions(row);
                  return true;
                }
              }
            }
          }
          return false;
        },
        textSelectionParams: PdfTextSelectionParams(
          enabled: true,
          onTextSelectionChange: (selection) async {
            if (!selection.hasSelectedText) {
              _pendingPdfSelection = null;
              _pdfSelection = null;
              _dismissSelectionToolbar();
              return;
            }

            final selectedText = (await selection.getSelectedText()).trim();
            final ranges = await selection.getSelectedTextRanges();
            if (!mounted || selectedText.isEmpty || ranges.isEmpty) {
              return;
            }

            final segments = <PdfHighlightSegment>[];
            for (final range in ranges) {
              final rects = <PdfHighlightRect>[];
              for (final fragment in range.enumerateFragmentBoundingRects()) {
                final bounds = fragment.bounds;
                rects.add(
                  PdfHighlightRect(
                    left: bounds.left,
                    top: bounds.top,
                    right: bounds.right,
                    bottom: bounds.bottom,
                  ),
                );
              }
              if (rects.isNotEmpty) {
                segments.add(
                  PdfHighlightSegment(page: range.pageNumber, rects: rects),
                );
              }
            }
            if (segments.isEmpty) return;

            _pendingPdfSelection = (
              text: selectedText,
              page: segments.first.page,
              segments: encodePdfSegments(segments),
            );
            _pdfSelection = selection;
            final size = MediaQuery.sizeOf(context);
            final center = Offset(size.width / 2, size.height / 2);
            _showSelectionToolbar(
              center,
              anchor: SelectionToolbarAnchor(
                selectionRect: Rect.fromCenter(
                  center: center,
                  width: 1,
                  height: 1,
                ),
                top: center.dy,
                bottom: center.dy,
                anchorPoint: center,
              ),
              singleWord: false,
              word: '',
              text: selectedText,
              onHighlight: () => _savePdfHighlight(),
              onNote: _promptHighlightNote,
            );
          },
        ),
        scrollPhysics: _settings.pdfContinuousScroll
            ? null
            : const NeverScrollableScrollPhysics(),
        layoutPages: spreads
            ? (pages, params) {
                final geometry = layoutPageSpreads(
                  pageSizes: [
                    for (final page in pages) Size(page.width, page.height),
                  ],
                  margin: params.margin,
                  rtl:
                      _settings.pdfLayoutDirection ==
                      PdfLayoutDirection.horizontalRtl,
                  horizontal:
                      _settings.pdfLayoutDirection !=
                      PdfLayoutDirection.vertical,
                );
                return PdfPageLayout(
                  pageLayouts: geometry.pageRects,
                  documentSize: geometry.documentSize,
                );
              }
            : _settings.pdfLayoutDirection == PdfLayoutDirection.vertical
            ? null
            : (pages, params) {
                final margin = params.margin;
                final height =
                    pages.fold(
                      0.0,
                      (prev, page) => math.max(prev, page.height),
                    ) +
                    margin * 2;
                final pageLayouts = <Rect>[];
                double x = margin;
                final rtl =
                    _settings.pdfLayoutDirection ==
                    PdfLayoutDirection.horizontalRtl;
                for (final page in pages) {
                  pageLayouts.add(
                    Rect.fromLTWH(
                      x,
                      (height - page.height) / 2,
                      page.width,
                      page.height,
                    ),
                  );
                  x += page.width + margin;
                }
                if (rtl) {
                  final totalWidth = x;
                  for (var i = 0; i < pageLayouts.length; i++) {
                    final r = pageLayouts[i];
                    pageLayouts[i] = Rect.fromLTWH(
                      totalWidth - r.right,
                      r.top,
                      r.width,
                      r.height,
                    );
                  }
                }
                return PdfPageLayout(
                  pageLayouts: pageLayouts,
                  documentSize: Size(x, height),
                );
              },
        onDocumentChanged: (document) {
          if (document == null) return;
          setState(() => _pdfCtrl.pdfLoading = false);
          _loadPdfOutline(document);
        },
        viewerOverlayBuilder: (context, size, handleLinkTap) => [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTapUp: _handleTapZones(
                onCenter: () =>
                    setState(() => _chromeVisible = !_chromeVisible),
              ),
              onDoubleTapDown: (_) => _toggleZoomMode(),
            ),
          ),
        ],
        pagePaintCallbacks: [
          if (_searchCtrl.pdfSearcher != null)
            _searchCtrl.pdfSearcher!.pageTextMatchPaintCallback,
          _paintPdfHighlights,
        ],
      ),
    );

    return Stack(
      children: [
        Positioned.fill(
          child: Padding(
            padding: displayCutoutInsets(MediaQuery.of(context)),
            child: viewer,
          ),
        ),
        if (_pdfCtrl.pdfLoading)
          Positioned.fill(
            child: Container(
              color: theme.background,
              child: Center(
                child: M3LoadingIndicator(
                  size: 44,
                  color: readerColorScheme(theme).primary,
                  semanticsLabel: 'Loading document',
                ),
              ),
            ),
          ),
        IgnorePointer(
          ignoring: !_chromeVisible,
          child: _chrome(
            centerLabel: _spreadLabel(
              pageIndex: _pdfCtrl.pdfPage - 1,
              pageCount: _pdfCtrl.pdfPageCount,
              spreads: spreads,
            ),
            sliderMax: _pdfCtrl.pdfPageCount > 1 ? _pdfCtrl.pdfPageCount : 1,
            sliderValue: _pdfCtrl.pdfPage.clamp(
              1,
              _pdfCtrl.pdfPageCount > 0 ? _pdfCtrl.pdfPageCount : 1,
            ),
            scrubberPageForValue: (v) => v,
            scrubberSemanticLabel: 'Page scrubber',
            scrubberMin: 1,
            scrubberSemanticValueLabel: (v) =>
                'Page $v of ${_pdfCtrl.pdfPageCount}',
            onSliderChanged: (v) {
              if (_pdfCtrl.pdfController.isReady) {
                _pdfCtrl.pdfController.goToPage(pageNumber: v);
              }
            },
          ),
        ),
      ],
    );
  }

  // ---------------------------- Comic ----------------------------------------

  Future<void> _loadComicPages() async {
    _comicDecodeAhead?.reset();
    await _comicCtrl.loadComicPages(
      onLoaded: () {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _advanceComicWindow(_comicCtrl.comicPage);
          _comicCtrl.restoreComicPosition();
        });
      },
    );
    if (!mounted) return;
  }

  /// Reloads the current document after a successful Locate (relink).
  /// Covers reflowable, comic and PDF paths. PDF re-checks file existence
  /// (cached [PdfReaderController.pdfFileExists]) and resets loading state
  /// so the viewer rebuilds with the new [_book.path] instead of
  /// re-rendering the same _ErrorView.
  Future<void> _retryAfterRelink() async {
    if (!mounted) return;
    setState(() {
      _error = null;
      _doc = null;
    });
    if (_isComic) {
      await _loadComicPages();
    } else if (_isPdf) {
      _pdfCtrl.pdfLoading = true;
      await _pdfCtrl.recheckExists(_book.path);
      if (!mounted) return;
      setState(() {});
    } else {
      await _loadDocument();
    }
  }

  Widget _buildComic(ReaderTheme theme) {
    if (_comicCtrl.comicLoading) {
      final progress = _comicCtrl.comicProgress;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            M3LoadingIndicator(
              size: 44,
              color: readerColorScheme(theme).primary,
              semanticsLabel: 'Loading comic pages',
            ),
            if (progress.running && progress.total > 0) ...[
              const SizedBox(height: 12),
              Text(
                'Extracting page ${progress.completed + 1} of ${progress.total}',
                style: TextStyle(fontSize: 13, color: theme.muted),
              ),
            ],
          ],
        ),
      );
    }
    if (_comicCtrl.comicError != null) {
      return _ErrorView(
        message: _comicCtrl.comicError!,
        book: _book,
        library: widget.library,
        onRelinked: _retryAfterRelink,
      );
    }
    if (_comicCtrl.comicPages.isEmpty) {
      return _ErrorView(
        message: 'No pages found in comic',
        book: _book,
        library: widget.library,
        onRelinked: _retryAfterRelink,
      );
    }
    if (_settings.comicReadingMode == ComicReadingMode.vertical) {
      return _buildComicVertical(theme);
    }
    return _buildComicPaginated(theme);
  }

  Widget _buildComicPaginated(ReaderTheme theme) {
    final rtl = _settings.comicReadingDirection == ComicReadingDirection.rtl;
    final pageCount = _comicCtrl.comicPageCount;
    final spreads = _settings.landscapeSpreads && _isLandscape(context);
    _comicCtrl.ensurePagingController(spreads: spreads);
    final pageController = _comicCtrl.comicPageController!;
    final visualCount = _comicCtrl.visualPageCount;
    _comicTransformationController ??= TransformationController();
    _listenComicTransform(_comicTransformationController!);
    // While the page is zoomed in, the pager must not compete for the drag:
    // one-finger drags pan the zoomed page and two-finger pinches reach the
    // InteractiveViewer instead of flipping to the next page.
    final zoomed = _anyComicTransformZoomed();
    final cutout = displayCutoutInsets(MediaQuery.of(context));
    return Stack(
      children: [
        Padding(
          padding: cutout,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              if (zoomed) return; // let the zoomed page keep its gestures
              final w =
                  (context.size?.width ?? MediaQuery.sizeOf(context).width) -
                  cutout.horizontal;
              final dx = details.localPosition.dx;
              if (dx < w * 0.3) {
                _flip(-1);
              } else if (dx > w * 0.7) {
                _flip(1);
              } else {
                setState(() => _chromeVisible = !_chromeVisible);
              }
            },
            onDoubleTapDown: (_) => _toggleZoomMode(),
            child: PageView.builder(
              reverse: rtl,
              controller: pageController,
              physics: zoomed ? const NeverScrollableScrollPhysics() : null,
              // Warm the adjacent pages during flips: combined with the
              // decode-ahead window they render without a decode stall.
              allowImplicitScrolling: true,
              itemCount: visualCount,
              onPageChanged: (i) {
                final page = _comicCtrl.pageForVisualIndex(i);
                _comicCtrl.notePageChanged(page);
                _updateIssuePopup(userDriven: true);
                widget.library.savePosition(
                  id: _book.id,
                  chapter: page,
                  offset: 0,
                  progress: pageCount == 0 ? 0 : (page + 1) / pageCount,
                );
                _advanceComicWindow(page);
                if (_comicCtrl.comicPreviewVisible) _scrollToPreviewPage(page);
              },
              itemBuilder: (context, i) {
                final pages = spreads
                    ? PageSpreads.pagesOfSpread(i, pageCount)
                    : [i];
                if (pages.isEmpty) return const SizedBox.shrink();
                final viewport = MediaQuery.sizeOf(context);
                final pageViewport = pages.length == 2
                    ? Size(viewport.width / 2, viewport.height)
                    : viewport;

                Widget buildPage(int pageIndex) {
                  final meta = _comicCtrl.pageMetaAt(pageIndex);
                  final bounds = meta == null
                      ? null
                      : comicPageDecodeBounds(
                          fit: _comicCtrl.boxFit,
                          viewport: pageViewport,
                          devicePixelRatio: MediaQuery.devicePixelRatioOf(
                            context,
                          ),
                          intrinsic: (
                            meta.intrinsicWidth,
                            meta.intrinsicHeight,
                          ),
                        );
                  if (_comicCtrl.isLazy) {
                    return _LazyComicPageWidget(
                      provider: _comicCtrl.comicPageProvider!,
                      pageIndex: pageIndex,
                      fit: _comicCtrl.boxFit,
                      bounds: bounds,
                    );
                  }
                  return ComicImage(
                    bytes: _comicCtrl.comicPages[pageIndex],
                    fit: _comicCtrl.boxFit,
                    provider: bounds == null
                        ? null
                        : comicPageImageProvider(
                            _comicCtrl.comicPages[pageIndex],
                            bounds,
                          ),
                  );
                }

                final Widget content;
                if (pages.length == 2) {
                  content = Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                    children: [
                      Expanded(child: buildPage(pages[0])),
                      Expanded(child: buildPage(pages[1])),
                    ],
                  );
                } else {
                  content = Center(child: buildPage(pages[0]));
                }
                return InteractiveViewer(
                  transformationController: _comicTransformationController,
                  minScale: 1.0,
                  maxScale: _zoomMax,
                  panEnabled: zoomed,
                  child: content,
                );
              },
            ),
          ),
        ),
        IgnorePointer(
          ignoring: !_chromeVisible,
          child: _chrome(
            centerLabel: _spreadLabel(
              pageIndex: _comicCtrl.comicPage,
              pageCount: pageCount,
              spreads: spreads,
            ),
            sliderMax: pageCount > 1 ? pageCount : 1,
            sliderValue: (_comicCtrl.comicPage + 1).clamp(
              1,
              pageCount > 0 ? pageCount : 1,
            ),
            scrubberPageForValue: (v) => v,
            scrubberSemanticLabel: 'Page scrubber',
            scrubberMin: 1,
            scrubberSemanticValueLabel: (v) => 'Page $v of $pageCount',
            onSliderChanged: (v) {
              _comicCtrl.jumpToPage(v - 1);
            },
          ),
        ),
        if (_issuePopupVisible) _buildIssuePopupBanner(theme),
      ],
    );
  }

  Drag? _verticalComicDrag;

  Widget _buildComicVertical(ReaderTheme theme) {
    _comicCtrl.noteVerticalLayout();
    _comicCtrl.comicVerticalScrollController ??= ScrollController();
    final controller = _comicCtrl.comicVerticalScrollController!;
    final cutout = displayCutoutInsets(MediaQuery.of(context));
    if (!_comicCtrl.comicVerticalListenerAttached) {
      _comicCtrl.comicVerticalListenerAttached = true;
      controller.addListener(() {
        if (!mounted) return;
        final count = _comicCtrl.comicPageCount;
        if (count == 0) return;
        final newIndex = _comicCtrl.nearestPageIndex(
          math.max(MediaQuery.paddingOf(context).top, cutout.top),
        );
        if (newIndex != _comicCtrl.comicPage) {
          _comicCtrl.notePageChanged(newIndex);
          _updateIssuePopup(userDriven: true);
          _saveComicPosition(
            newIndex,
            controller.offset.toInt(),
            (newIndex + 1) / count,
          );
          if (_comicCtrl.isLazy) _prefetchComicPages(newIndex);
          if (_comicCtrl.comicPreviewVisible) _scrollToPreviewPage(newIndex);
        }
      });
    }
    return Stack(
      children: [
        Padding(
          padding: cutout,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => setState(() => _chromeVisible = !_chromeVisible),
            onDoubleTapDown: (_) => _toggleZoomMode(),
            child: ListView.builder(
              controller: controller,
              padding: EdgeInsets.zero,
              itemCount: _comicCtrl.comicPageCount,
              // While a page is zoomed in, the list must not compete for the
              // drag: drags pan the zoomed page instead of scrolling pages.
              physics: _anyComicTransformZoomed()
                  ? const NeverScrollableScrollPhysics()
                  : null,
              itemBuilder: (context, i) {
                final transform = _comicCtrl.verticalTransformer(i);
                _listenComicTransform(transform);
                return Stack(
                  key: _comicCtrl.verticalPageKey(i),
                  children: [
                    InteractiveViewer(
                      transformationController: transform,
                      minScale: 1.0,
                      maxScale: _zoomMax,
                      panEnabled: _comicTransformZoomed(transform),
                      child: Center(
                        child: _comicCtrl.isLazy
                            ? _LazyComicPageWidget(
                                provider: _comicCtrl.comicPageProvider!,
                                pageIndex: i,
                                fit: _comicCtrl.boxFit,
                                reserveFitWidth:
                                    _comicCtrl.boxFit == BoxFit.fitWidth,
                              )
                            : ComicImage(
                                bytes: _comicCtrl.comicPages[i],
                                fit: _comicCtrl.boxFit,
                              ),
                      ),
                    ),
                    if (!_anyComicTransformZoomed())
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          dragStartBehavior: DragStartBehavior.down,
                          onVerticalDragStart: (details) {
                            _verticalComicDrag = controller.position.drag(
                              details,
                              () => _verticalComicDrag = null,
                            );
                          },
                          onVerticalDragUpdate: (details) =>
                              _verticalComicDrag?.update(details),
                          onVerticalDragEnd: (details) {
                            _verticalComicDrag?.end(details);
                            _verticalComicDrag = null;
                          },
                          onVerticalDragCancel: () {
                            _verticalComicDrag?.cancel();
                            _verticalComicDrag = null;
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        IgnorePointer(
          ignoring: !_chromeVisible,
          child: _chrome(
            centerLabel:
                'Page ${_comicCtrl.comicPage + 1} of ${_comicCtrl.comicPageCount}',
            sliderMax: _comicCtrl.comicPageCount > 1
                ? _comicCtrl.comicPageCount
                : 1,
            sliderValue: (_comicCtrl.comicPage + 1).clamp(
              1,
              _comicCtrl.comicPageCount > 0 ? _comicCtrl.comicPageCount : 1,
            ),
            scrubberPageForValue: (v) => v,
            scrubberSemanticLabel: 'Page scrubber',
            scrubberMin: 1,
            scrubberSemanticValueLabel: (v) =>
                'Page $v of ${_comicCtrl.comicPageCount}',
            onSliderChanged: (v) {
              _comicCtrl.jumpToPage(v - 1);
            },
          ),
        ),
        if (_issuePopupVisible) _buildIssuePopupBanner(theme),
      ],
    );
  }

  /// Warmup pass for horizontal comic reading: decodes the configured
  /// window around the reader position into the image cache so flips paint
  /// without a decode stall (vertical mode keeps widget-built lazy loads).
  ComicDecodeAhead? _comicDecodeAhead;

  @visibleForTesting
  ComicDecodeAhead? get debugComicDecodeAhead => _comicDecodeAhead;

  /// Prefetch pages within ±3 of [center] and evict those further out.
  void _prefetchComicPages(int center) =>
      unawaited(_comicCtrl.prefetchComicPages(center));

  /// Advances the bounded decode-ahead queue, which also performs the page
  /// byte prefetch, then trims bytes outside its window. Byte-cache and
  /// decoded-image budgets stay independent.
  void _advanceComicWindow(int center) {
    final ahead = _comicDecodeAhead;
    if (ahead != null) {
      ahead.advance(center);
      _comicCtrl.comicPageProvider?.evictOutside(center, margin: ahead.window);
    } else if (_comicCtrl.isLazy) {
      _prefetchComicPages(center);
    }
  }

  /// Wires the decode-ahead pass to the live comic state. Closures run on
  /// later frames, so reading [context]/[MediaQuery] here is safe even
  /// though this is built during [initState].
  ComicDecodeAhead _createComicDecodeAhead() => ComicDecodeAhead(
    window: comicDecodeAheadDefaultWindow,
    maxConcurrentReads: comicDecodeAheadDefaultMaxReads,
    maxConcurrentWarmups: comicDecodeAheadDefaultMaxWarmups,
    loadBytes: (index) async {
      final ctrl = _comicCtrl;
      if (index < 0 || index >= ctrl.comicPageCount) return null;
      final provider = ctrl.comicPageProvider;
      if (provider != null) return provider.loadPage(index);
      return index < ctrl.comicPages.length ? ctrl.comicPages[index] : null;
    },
    resolveBounds: (index) {
      final meta = _comicCtrl.pageMetaAt(index);
      if (meta == null) return null;
      return comicPageDecodeBounds(
        fit: _comicCtrl.boxFit,
        viewport: MediaQuery.sizeOf(context),
        devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
        intrinsic: (meta.intrinsicWidth, meta.intrinsicHeight),
      );
    },
    warmup: (provider) {
      if (!mounted) return Future<void>.value();
      return precacheImage(provider, context);
    },
    onSkip: (index, reason) =>
        debugPrint('comic decode-ahead skipped page $index: $reason'),
    onEvict: (provider) {
      unawaited(provider.evict());
    },
  );

  void _scrollToPreviewPage(int page) => _comicCtrl.scrollToPreviewPage(page);

  // ---------------------------- Reflowable -----------------------------------

  /// Fraction of chapters laid out in the pass currently running.
  double get _paginationProgress {
    final n = _doc?.chapters.length ?? 0;
    if (n == 0) return 0;
    final ready = _reflowActive ? _reflowReady : _paginationReady;
    if (ready.isEmpty) return 0;
    return ready.where((r) => r).length / n;
  }

  /// Progress view shown while the whole book is being laid out on first open.
  Widget _buildLayingOutView(ReaderTheme theme) {
    final progress = _paginationProgress;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BurrowLinearProgressIndicator(
              value: progress > 0 ? progress : null,
              height: 10,
              trackColor: theme.muted.withValues(alpha: 0.2),
              color: readerColorScheme(theme).primary,
              semanticsLabel: 'Laying out pages',
            ),
            const SizedBox(height: 16),
            Text(
              'Laying out pages…',
              style: TextStyle(fontSize: 14, color: theme.muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReflowable(BuildContext context, ReaderTheme theme) {
    if (_doc == null) {
      // Parsing phase, distinct from the pagination phase below: the spinner
      // is labeled so the two waits read differently on screen.
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            M3LoadingIndicator(
              size: 44,
              color: readerColorScheme(theme).primary,
              semanticsLabel: 'Opening book',
            ),
            const SizedBox(height: 16),
            Text(
              'Opening book…',
              style: TextStyle(fontSize: 14, color: theme.muted),
            ),
          ],
        ),
      );
    }

    if (_paginationRunning && _pageController == null) {
      return _buildLayingOutView(theme);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final cutout = displayCutoutInsets(MediaQuery.of(context));
        final viewport = _contentViewport(constraints.biggest, cutout);
        final style = _settings.textStyle(context);
        const scaler = TextScaler.noScaling;
        final signature = _signatureFor(viewport, style, scaler);
        // Cache so settings changes measure against the layout that actually
        // produced the current paginators.
        _lastViewport = viewport;

        if (_layoutSignature != signature && _reflowSignature != signature) {
          final needsFirstLayout = _paginators.isEmpty;
          if (needsFirstLayout) {
            // Initial layout: nothing live yet, so this signature is the
            // layout being built. Record it so later frames don't re-schedule.
            _layoutSignature = signature;
          }
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _doc == null) return;
            if (needsFirstLayout) {
              // No layout exists yet: this is the initial pass after load.
              _restartPagination(viewport, style, scaler);
            } else {
              // Viewport or style changed mid-read.
              _repaginateKeepingPosition();
            }
          });
        }

        final controller = _pageController;
        if (controller == null) {
          // First layout is starting; show the same view so there is no flash.
          return _buildLayingOutView(theme);
        }

        final itemCount = _flatPageCount;
        return Stack(
          children: [
            Padding(
              padding: cutout,
              child: PageView.builder(
                controller: controller,
                itemCount: itemCount,
                // While a word selection is live, a drag belongs to the
                // selection handles, not to page swiping. Programmatic flips
                // (`_flip` / `animateToPage`) still work under this physics.
                physics: _selection.isActive
                    ? const NeverScrollableScrollPhysics()
                    : null,
                onPageChanged: (i) {
                  // Slider and volume-key flips also land here; the tap paths
                  // dismiss the toolbar explicitly, so do it for every page
                  // change. The selection itself persists.
                  _dismissSelectionToolbar();
                  final programmatic = _programmaticTarget == i;
                  _programmaticTarget = null;
                  setState(() => _flatPage = i);
                  final ref = _refAt(i);
                  // Record user-driven page changes even while a background pass
                  // is running, or the pass would re-anchor back to the page the
                  // reader was on before they navigated.
                  if (!programmatic && ref != null) {
                    final c = ref.$1;
                    // A swipe can land on a chapter the background pass has not
                    // laid out yet; lay it out so the page shows text, not a
                    // placeholder.
                    _ensureChapterReady(c);
                    _onPositionChanged(c, _paginators[c].pages[ref.$2].start);
                  }
                  _bookmarkCtrl.checkBookmarkState();
                },
                itemBuilder: (context, i) {
                  final ref = _refAt(i);
                  if (ref == null) return const SizedBox.shrink();
                  final chapter = ref.$1;
                  final page = _paginators[chapter].pages[ref.$2];
                  // Compute highlights for this page.
                  List<SearchResult>? highlights;
                  if (_searchCtrl.bookSearch != null &&
                      _searchCtrl.searchResults.isNotEmpty) {
                    highlights = _searchCtrl.bookSearch!.matchesForPage(
                      chapter,
                      page.start,
                      page.end,
                    );
                  }
                  // Render with the style this chapter's paginator was laid out
                  // at, so page boundaries always match their text: during lazy
                  // repagination the reader's chapter is new while the rest is
                  // still old. Refresh only the color, which never affects
                  // layout but must re-apply instantly on a theme change.
                  final chapterStyle = chapter < _chapterStyles.length
                      ? _chapterStyles[chapter]
                      : style;
                  final renderStyle = chapterStyle.copyWith(
                    color: _settings.colors.text,
                  );
                  // Selection handles render only on the page the reader is on,
                  // so their keys stay unique across the PageView's window.
                  final pageFlatStart = _charsBefore[chapter] + page.start;
                  final pageFlatEnd = _charsBefore[chapter] + page.end;
                  final selStart = _selection.start;
                  final selEnd = _selection.end;
                  final showStart =
                      i == _flatPage &&
                      selStart != null &&
                      selStart >= pageFlatStart &&
                      selStart < pageFlatEnd;
                  // Only a selection that covers the previous page's final
                  // character can continue across the boundary; it waits at the
                  // top of this page. A selection ending mid-page is complete.
                  int? previousPageFlatEnd;
                  if (i > 0) {
                    final prev = _refAt(i - 1);
                    if (prev != null) {
                      previousPageFlatEnd =
                          _charsBefore[prev.$1] +
                          _paginators[prev.$1].pages[prev.$2].end;
                    }
                  }
                  final showEnd = showsSelectionEndHandle(
                    isCurrentPage: i == _flatPage,
                    selectionEnd: selEnd,
                    pageFlatStart: pageFlatStart,
                    pageFlatEnd: pageFlatEnd,
                    previousPageFlatEnd: previousPageFlatEnd,
                    isLastPage: i == itemCount - 1,
                  );
                  return _PageContent(
                    text: _doc!.chapters[chapter].body,
                    runs: _doc!.chapters[chapter].runs,
                    images: _doc!.chapters[chapter].images,
                    links: _doc!.chapters[chapter].links,
                    chapterStartFlat: _charsBefore[chapter],
                    selectionStart: _selection.start,
                    selectionEnd: _selection.end,
                    onWordSelected: (start, end) =>
                        _selection.beginWord(start, end),
                    onSelectionDragged: _selection.dragToOffset,
                    onSelectionMissed: _clearSelection,
                    onSelectionSettled: _showSelectionToolbarAt,
                    onSelectionDragStarted: _dismissSelectionToolbar,
                    onHandleDragged: (isStart, offset) => isStart
                        ? _selection.setStart(offset)
                        : _selection.setEnd(offset),
                    showStartHandle: showStart,
                    showEndHandle: showEnd,
                    onTapLink: (target) {
                      _clearSelection();
                      _jumpToChapter(target);
                    },
                    onTapHighlight: (offset) =>
                        _openHighlightAt(chapter, offset),
                    page: page,
                    style: renderStyle,
                    theme: theme,
                    settings: _settings,
                    onTapPrev: () {
                      _dismissSelectionToolbar();
                      _flip(-1);
                    },
                    onTapNext: () {
                      _dismissSelectionToolbar();
                      _flip(1);
                    },
                    onTapCenter: () {
                      if (_selection.isActive) {
                        _clearSelection();
                      } else {
                        setState(() => _chromeVisible = !_chromeVisible);
                      }
                    },
                    onTapPage: _clearSearchHighlight,
                    highlightMatches: highlights,
                    highlightSlices: _highlightSlicesForPage(chapter, page),
                    spokenRange: _spokenRangeForPage(chapter, page),
                    currentMatch:
                        _searchCtrl.currentResultIndex >= 0 &&
                            _searchCtrl.currentResultIndex <
                                _searchCtrl.searchResults.length
                        ? _searchCtrl.searchResults[_searchCtrl
                              .currentResultIndex]
                        : null,
                    pageMaxHeight: _lastViewport?.height ?? double.infinity,
                    textAlign:
                        _settings.textJustification == TextJustification.justify
                        ? TextAlign.justify
                        : TextAlign.left,
                    horizontalMargin: _settings.horizontalMargin,
                  );
                },
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom:
                  math.max(
                    MediaQuery.paddingOf(context).bottom,
                    cutout.bottom,
                  ) +
                  6,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _chromeVisible ? 0 : 1,
                  duration: motionDuration(
                    context,
                    const Duration(milliseconds: 180),
                  ),
                  curve: Curves.easeOut,
                  child: _buildHiddenProgressFooter(
                    scheme: readerColorScheme(theme),
                    page: _flatTotal > 0
                        ? (_flatPage + 1).clamp(1, _flatTotal)
                        : null,
                    total: _flatTotal > 0 ? _flatTotal : null,
                  ),
                ),
              ),
            ),
            IgnorePointer(
              ignoring: !_chromeVisible,
              child: _chrome(
                centerLabel: _pageLabel(),
                sliderMax: (itemCount - 1).clamp(0, 1 << 30),
                sliderValue: _flatPage.clamp(0, itemCount - 1),
                scrubberChapterStarts: _flatStart,
                scrubberChapterTitles: _doc == null
                    ? const <String>[]
                    : [for (final c in _doc!.chapters) c.title],
                progressPage: _flatTotal > 0
                    ? (_flatPage + 1).clamp(1, _flatTotal)
                    : null,
                progressTotal: _flatTotal > 0 ? _flatTotal : null,
                scrubberPageForValue: (v) => v + 1,
                scrubberSemanticLabel: 'Page scrubber',
                scrubberSemanticValueLabel: (v) =>
                    'Page ${v + 1} of $_flatPageCount',
                onSliderChanged: (v) {
                  if (v == _flatPage) return;
                  var target = v;
                  final ref = _refAt(v);
                  if (ref != null) {
                    // The tooltip and the jump resolve through the same helper,
                    // so the page shown while dragging is where we land.
                    target = scrubberTargetFor(
                      v,
                      chapterReady: _isChapterReady(ref.$1),
                      chapterStart: _flatStart[ref.$1],
                    );
                    if (target != v) _ensureChapterReady(ref.$1);
                  }
                  controller.jumpToPage(target);
                },
              ),
            ),
            if (_searchCtrl.searchOpen) _buildSearchOverlay(theme),
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Initial pagination
  // ---------------------------------------------------------------------------

  /// Open the book at the saved position, laying out only the anchor chapter
  /// up front. The remaining chapters are scheduled in the background.
  void _restartPagination(Size viewport, TextStyle style, TextScaler scaler) {
    final n = _doc!.chapters.length;
    final target = _book.lastChapter.clamp(0, n - 1);
    final offset = _book.lastOffset;
    final sig = _signatureFor(viewport, style, scaler);

    final cached = _paginationCache.remove(sig);
    if (cached != null) _paginationCache[sig] = cached;
    if (cached != null && cached.length >= n) {
      _applyFullLayout(cached, style, sig, (target, offset));
      return;
    }

    _startInitialFullPass(viewport, style, scaler, (target, offset), sig);
  }

  void _flip(int direction) {
    if (_isPdf) {
      if (!_pdfCtrl.pdfController.isReady) return;
      if (_pdfSpreadsActive(context)) {
        final count = _pdfCtrl.pdfPageCount;
        if (count == 0) return;
        final currentSpread = PageSpreads.spreadIndexForPage(
          (_pdfCtrl.pdfPage - 1).clamp(0, count - 1),
        );
        final targetSpread = currentSpread + direction;
        if (targetSpread < 0 ||
            targetSpread >= PageSpreads.spreadCount(count)) {
          return;
        }
        final targetPage = PageSpreads.firstPageOfSpread(targetSpread, count);
        _pdfCtrl.pdfController.goToPage(pageNumber: targetPage + 1);
        return;
      }
      final target = _pdfCtrl.pdfPage + direction;
      if (target < 1 || target > _pdfCtrl.pdfPageCount) return;
      _pdfCtrl.pdfController.goToPage(pageNumber: target);
      return;
    }
    if (_isComic) {
      // Delegates to the controller, which branches vertical mode through
      // the vertical scroll controller (no PageView clients there).
      _comicCtrl.flip(
        direction,
        verticalViewportHeight: MediaQuery.sizeOf(context).height,
      );
      return;
    }
    final controller = _pageController;
    if (controller == null) return;
    var target = _flatPage + direction;
    if (target < 0 || target >= _flatPageCount) return;
    final ref = _refAt(target);
    if (ref != null && !_isChapterReady(ref.$1)) {
      _ensureChapterReady(ref.$1);
      // The target chapter was a one-page placeholder. Now that it is laid
      // out, pick the end the turn belongs to: the last page for a backward
      // turn, the first for a forward one.
      target = direction < 0
          ? _flatStart[ref.$1] + _paginators[ref.$1].pages.length - 1
          : _flatStart[ref.$1];
    }
    if (target < 0 || target >= _flatPageCount) return;
    controller.animateToPage(
      target,
      duration: motionDuration(context, const Duration(milliseconds: 220)),
      curve: Curves.easeOutCubic,
    );
  }

  /// Flat page index where [chapter] begins.
  int _flatIndexForChapter(int chapter) {
    if (chapter <= 0) return 0;
    if (chapter >= _flatStart.length) return _flatTotal;
    return _flatStart[chapter];
  }

  /// Jump directly to the start of [chapterIndex].
  void _jumpToChapter(int chapterIndex) {
    _clearSelection();
    if (_doc == null || _pageController == null) return;
    _ensureChapterReady(chapterIndex);
    final flat = _flatIndexForChapter(chapterIndex);
    _anchorChapter = chapterIndex;
    _anchorOffset = 0;
    _programmaticTarget = flat;
    _pageController!.jumpToPage(flat);
    setState(() => _flatPage = flat);
  }

  Future<void> _showTocSheet() async {
    if (_tocSheetOpen) return;
    if (!_isPdf && _doc == null) return;
    setState(() => _tocSheetOpen = true);
    try {
      if (_isPdf) {
        await TocSheet.showPdf(
          context,
          settings: _settings,
          outline: _pdfCtrl.pdfOutline,
          currentPage: _pdfCtrl.pdfPage,
          onJump: _jumpToPdfPage,
          bookmarks: _bookmarkCtrl.bookmarks,
          onDeleteBookmark: (bm) async {
            await widget.library.deleteBookmark(bm.id);
            await _bookmarkCtrl.loadBookmarks();
          },
          highlightTab: _buildHighlightTab(),
        );
        return;
      }
      final currentChapter = _refAt(_flatPage)?.$1 ?? 0;
      await TocSheet.show(
        context,
        settings: _settings,
        chapters: _doc!.chapters,
        paginators: _paginators,
        readiness: _paginationReady,
        currentIndex: currentChapter,
        onJump: _jumpToChapter,
        bookmarks: _bookmarkCtrl.bookmarks,
        onDeleteBookmark: (bm) async {
          await widget.library.deleteBookmark(bm.id);
          await _bookmarkCtrl.loadBookmarks();
        },
        highlightTab: _buildHighlightTab(),
      );
    } finally {
      if (mounted) setState(() => _tocSheetOpen = false);
    }
  }

  HighlightTab _buildHighlightTab() {
    return HighlightTab(
      highlights: _highlightCtrl.highlights,
      onJump: (row) {
        if (_isPdf) {
          final page = row.page;
          if (page == null) return;
          Navigator.of(context).pop();
          _jumpToPdfPage(page);
          return;
        }
        final clamped = _clampHighlight(row);
        if (clamped == null) return;
        Navigator.of(context).pop();
        final flat = _flatIndexForPosition(clamped.chapter, clamped.start);
        _pageController?.jumpToPage(flat);
        setState(() => _flatPage = flat);
      },
      onNoteChanged: (row, note) => _highlightCtrl.updateNote(row.id, note),
      onColorChanged: (row, color) => _highlightCtrl.updateColor(row.id, color),
      onDelete: (row) => _highlightCtrl.delete(row.id),
      onRestore: (row) => _highlightCtrl.restore(row),
      locatorLabel: _highlightLocatorLabel,
      canJump: (row) {
        if (row.page != null) return true;
        return _clampHighlight(row) != null;
      },
      onExport: _exportHighlights,
    );
  }

  String _highlightLocatorLabel(db.HighlightRow row) {
    if (row.page != null) return 'Page ${row.page}';
    final doc = _doc;
    final chapter = row.chapter;
    if (doc == null ||
        chapter == null ||
        chapter < 0 ||
        chapter >= doc.chapters.length) {
      return 'Location unavailable';
    }
    final title = doc.chapters[chapter].title;
    return title.isEmpty ? 'Chapter ${chapter + 1}' : title;
  }

  Future<void> _exportHighlights() async {
    final highlights = _highlightCtrl.highlights;
    if (highlights.isEmpty) return;

    final format = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 20, 24, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Export highlights',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: const Text('Markdown'),
              onTap: () => Navigator.pop(sheetContext, 'md'),
            ),
            ListTile(
              leading: const Icon(Icons.data_object),
              title: const Text('JSON'),
              onTap: () => Navigator.pop(sheetContext, 'json'),
            ),
          ],
        ),
      ),
    );
    if (format == null || !mounted) return;

    try {
      final content = format == 'md'
          ? highlightsToMarkdown(
              book: _book,
              highlights: highlights,
              locatorLabel: _highlightLocatorLabel,
            )
          : highlightsToJson(book: _book, highlights: highlights);
      final extension = format == 'md' ? 'md' : 'json';
      final safeTitle = _book.title
          .replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '')
          .trim();
      final name = safeTitle.isEmpty ? 'highlights' : safeTitle;
      final directory = await getTemporaryDirectory();
      final file = File('${directory.path}/$name — highlights.$extension');
      await file.writeAsString(content);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
    } catch (_) {
      if (!mounted) return;
      BurrowToast.show(context, 'Could not export highlights', centered: true);
    }
  }

  ({int chapter, int start, int end})? _clampHighlight(db.HighlightRow row) {
    final doc = _doc;
    final chapter = row.chapter;
    if (doc == null || chapter == null) return null;
    return clampReflowableLocator(
      chapter: chapter,
      startOffset: row.startOffset ?? 0,
      endChapter: row.endChapter ?? chapter,
      endOffset: row.endOffset ?? 0,
      chapterCount: doc.chapters.length,
      chapterLength: (c) => doc.chapters[c].body.length,
    );
  }

  String _pageLabel() {
    final ref = _refAt(_flatPage);
    if (ref == null || _doc == null) return '';
    return _doc!.chapters[ref.$1].title;
  }

  // ------------------------------ Chrome -------------------------------------

  GestureTapUpCallback _handleTapZones({required VoidCallback onCenter}) {
    return (details) {
      _dismissSelectionToolbar();
      final w =
          MediaQuery.sizeOf(context).width -
          displayCutoutInsets(MediaQuery.of(context)).horizontal;
      final dx = details.localPosition.dx;
      if (dx < w * 0.3) {
        _flip(-1);
      } else if (dx > w * 0.7) {
        _flip(1);
      } else {
        onCenter();
      }
    };
  }

  /// The next issue in the current comic's series, or null. Computed on
  /// demand from the live library so metadata edits reflect immediately.
  Book? _nextIssue() {
    final series = _book.seriesName;
    if (!_isComic || series == null) return null;
    return nextComicIssue(widget.library.booksBySeries(series), _book);
  }

  /// Shows or hides the end-of-issue popup. Only user-driven arrivals on the
  /// last page (with a next issue available) trigger it: a reader that opens
  /// straight onto the last page after resuming stays clean.
  void _updateIssuePopup({required bool userDriven}) {
    var show = false;
    if (userDriven &&
        _comicCtrl.comicPageCount > 0 &&
        _comicCtrl.comicPage == _comicCtrl.comicPageCount - 1 &&
        _nextIssue() != null) {
      show = true;
    }
    if (_issuePopupVisible == show || !mounted) return;
    setState(() => _issuePopupVisible = show);
  }

  /// The tappable end-of-issue banner, positioned above the bottom edge of
  /// the comic body. Offered when the reader has reached the last page of a
  /// non-final issue in a series.
  Widget _buildIssuePopupBanner(ReaderTheme theme) {
    final next = _nextIssue();
    if (next == null) return const SizedBox.shrink();
    final cutout = displayCutoutInsets(MediaQuery.of(context));
    return Positioned(
      left: 16 + cutout.left,
      right: 16 + cutout.right,
      bottom: 24 + cutout.bottom,
      child: Material(
        color: readerColorScheme(theme).surfaceContainerLow,
        borderRadius: Burrow.r(BurrowComponents.card),
        elevation: 6,
        child: InkWell(
          onTap: () => _goToIssue(next),
          borderRadius: Burrow.r(BurrowComponents.card),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              children: [
                Icon(Icons.skip_next_rounded, color: theme.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'End of issue — Next: ${next.displayTitle}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: theme.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Swaps this reader for [target] (the adjacent issue) using
  /// pushReplacement so the back stack still returns to the library.
  void _goToIssue(Book target) {
    if (target.id == _book.id || _replacingIssue) return;
    // Save this issue's position before the swap, exactly as backing out
    // would. The outgoing reader also flushes in dispose; this covers the
    // debounced writes that have not landed yet.
    _replacingIssue = true;
    _flushSave();
    _flushComicPosition();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ReaderScreen(book: target, library: widget.library),
      ),
    );
  }

  Widget _chrome({
    required String centerLabel,
    required int sliderMax,
    required int sliderValue,
    required ValueChanged<int> onSliderChanged,
    List<int> scrubberChapterStarts = const <int>[],
    List<String> scrubberChapterTitles = const <String>[],
    int? progressPage,
    int? progressTotal,
    int Function(int value)? scrubberPageForValue,
    String? scrubberSemanticLabel,
    int scrubberMin = 0,
    String Function(int value)? scrubberSemanticValueLabel,
  }) {
    final theme = _settings.colors;
    final scheme = readerColorScheme(theme);
    final landscape = _isLandscape(context);
    // Chrome panels float inside the safe area, so they read as controls over
    // the page instead of full-width bands that fence it in.
    final cutout = displayCutoutInsets(MediaQuery.of(context));
    final systemPadding = MediaQuery.paddingOf(context);
    final leftInset = math.max(systemPadding.left, cutout.left) + 12;
    final rightInset = math.max(systemPadding.right, cutout.right) + 12;
    // Issue navigation only exists for comics that belong to a series. The
    // order mirrors the Series screen's default "Order" sort.
    List<Book> issues = const [];
    var issuePosition = -1;
    if (_isComic && _book.seriesName != null) {
      issues = orderedComicIssues(
        widget.library.booksBySeries(_book.seriesName!),
      );
      issuePosition = issues.indexWhere((b) => b.id == _book.id);
    }
    final inSeries = issuePosition >= 0;
    final issuesLabel = inSeries
        ? 'Issue ${issuePosition + 1} of ${issues.length}'
        : '';
    final chapterLabel = issuesLabel.isEmpty
        ? centerLabel
        : '$centerLabel · $issuesLabel';
    final topInset = math.max(systemPadding.top, cutout.top);
    final bottomInset = math.max(systemPadding.bottom, cutout.bottom);
    final progressCapsule = _buildReaderProgressCapsule(
      theme: theme,
      scheme: scheme,
      sliderMax: sliderMax,
      sliderValue: sliderValue,
      sliderMin: scrubberMin,
      chapterStarts: scrubberChapterStarts,
      chapterTitles: scrubberChapterTitles,
      pageForValue: scrubberPageForValue,
      semanticLabel: scrubberSemanticLabel,
      semanticValueLabel: scrubberSemanticValueLabel,
      onSliderChanged: onSliderChanged,
    );
    final toolbar = _buildReaderToolbar(
      theme: theme,
      scheme: scheme,
      marked: _bookmarkCtrl.isCurrentPageBookmarked,
    );
    return AnimatedOpacity(
      opacity: _chromeVisible ? 1 : 0,
      duration: motionDuration(context, const Duration(milliseconds: 180)),
      curve: Curves.easeOut,
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ReaderGlassBand(
              visible: _chromeVisible,
              height: topInset + 80,
              background: theme.background,
              direction: ProgressiveBlurDirection.topToBottom,
            ),
          ),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: ReaderGlassBand(
              visible: _chromeVisible,
              height: bottomInset + (landscape ? 104 : 144),
              background: theme.background,
              direction: ProgressiveBlurDirection.bottomToTop,
            ),
          ),
          Positioned(
            left: leftInset,
            right: rightInset,
            top: topInset + 16,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: kReaderMeasureMaxWidth,
                ),
                child: _buildReaderTopBar(
                  theme,
                  scheme,
                  chapterLabel: chapterLabel,
                  page: progressPage,
                  total: progressTotal,
                  onSubtitleTap: _showToc ? _showTocSheet : null,
                  subtitleActive: _tocSheetOpen,
                ),
              ),
            ),
          ),
          Positioned(
            left: leftInset,
            right: rightInset,
            bottom: bottomInset + 16,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_isComic && _comicCtrl.comicPreviewVisible) ...[
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: kReaderMeasureMaxWidth,
                      ),
                      child: _buildComicPreviewSurface(theme, scheme),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (landscape)
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: kReaderMeasureMaxWidth,
                      ),
                      child: LayoutBuilder(
                        builder: (context, constraints) => Row(
                          children: [
                            Expanded(child: progressCapsule),
                            const SizedBox(width: 12),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: math.min(
                                  constraints.maxWidth * 0.6,
                                  340,
                                ),
                              ),
                              child: toolbar,
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else ...[
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: kReaderMeasureMaxWidth,
                      ),
                      child: progressCapsule,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: kReaderMeasureMaxWidth,
                      ),
                      child: toolbar,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHiddenProgressFooter({
    required ColorScheme scheme,
    required int? page,
    required int? total,
  }) {
    if (page == null || total == null || total <= 0) {
      return const SizedBox.shrink();
    }
    return Semantics(
      label: 'Page $page of $total',
      child: ExcludeSemantics(
        child: Center(
          child: Opacity(
            opacity: 0.7,
            child: Text(
              '$page / $total',
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReaderTopBar(
    ReaderTheme theme,
    ColorScheme scheme, {
    required String chapterLabel,
    int? page,
    int? total,
    VoidCallback? onSubtitleTap,
    bool subtitleActive = false,
  }) {
    final hasPages = page != null && total != null && total > 0;
    final clampedPage = hasPages ? page.clamp(1, total) : 0;
    final pageLabel = hasPages ? '$clampedPage / $total' : '';
    final subtitleLabel = hasPages
        ? '$chapterLabel, page $clampedPage of $total'
        : chapterLabel;
    final semanticLabel = onSubtitleTap != null
        ? 'Contents, $subtitleLabel'
        : subtitleLabel;
    final subtitleStyle = TextStyle(
      fontSize: 12,
      height: 1.15,
      fontWeight: FontWeight.w500,
      letterSpacing: 0,
      color: scheme.onSurfaceVariant,
    );
    final pageStyle = subtitleStyle.copyWith(
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final pill = PressMorphSurface(
      onTap: onSubtitleTap,
      active: subtitleActive,
      color: scheme.secondaryContainer.withValues(alpha: 0.85),
      restShape: StadiumBorder(
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      builder: (context, shape, pressed) => Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _book.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
            ),
            Flexible(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      chapterLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: subtitleStyle,
                    ),
                  ),
                  if (hasPages) ...[
                    Text(' · ', maxLines: 1, softWrap: false, style: pageStyle),
                    Text(
                      pageLabel,
                      maxLines: 1,
                      softWrap: false,
                      style: pageStyle,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return Row(
      children: [
        ReaderCircleButton(
          icon: const Icon(Icons.arrow_back),
          label: 'Back',
          onPressed: () => Navigator.of(context).pop(),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: onSubtitleTap == null
              ? pill
              : Semantics(
                  button: true,
                  label: semanticLabel,
                  excludeSemantics: true,
                  child: pill,
                ),
        ),
        if (_showSearch) ...[
          const SizedBox(width: 8),
          ReaderCircleButton(
            icon: const Icon(Icons.search),
            label: 'Search',
            onPressed: _toggleSearch,
          ),
        ],
      ],
    );
  }

  void _toggleComicPreview() {
    setState(
      () => _comicCtrl.comicPreviewVisible = !_comicCtrl.comicPreviewVisible,
    );
    if (_comicCtrl.comicPreviewVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToPreviewPage(_comicCtrl.comicPage);
      });
    }
  }

  Future<void> _showDisplaySettings() async {
    if (_settingsSheetOpen) return;
    setState(() => _settingsSheetOpen = true);
    try {
      await SettingsSheet.show(
        context,
        settings: _settings,
        onChanged: _onSettingsChanged,
        format: _book.format,
      );
    } finally {
      if (mounted) setState(() => _settingsSheetOpen = false);
    }
  }

  Widget _buildReaderProgressCapsule({
    required ReaderTheme theme,
    required ColorScheme scheme,
    required int sliderMax,
    required int sliderValue,
    required int sliderMin,
    required List<int> chapterStarts,
    required List<String> chapterTitles,
    int Function(int value)? pageForValue,
    required String? semanticLabel,
    required String Function(int value)? semanticValueLabel,
    required ValueChanged<int> onSliderChanged,
  }) => Material(
    color: scheme.surfaceContainerLow.withValues(alpha: 0.85),
    elevation: 3,
    shadowColor: Colors.black.withValues(alpha: 0.18),
    shape: StadiumBorder(
      side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
    ),
    clipBehavior: Clip.antiAlias,
    child: SizedBox(
      height: 48,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: PageScrubber(
          height: 48,
          value: sliderValue,
          max: sliderMax,
          theme: theme,
          ringColor: scheme.surfaceContainerLow,
          onChanged: onSliderChanged,
          chapterStarts: chapterStarts,
          chapterTitles: chapterTitles,
          pageForValue: pageForValue,
          semanticLabel: semanticLabel,
          min: sliderMin,
          semanticValueLabel: semanticValueLabel,
        ),
      ),
    ),
  );

  List<Widget> _buildReaderLayoutActions() {
    final paginated = _settings.comicReadingMode == ComicReadingMode.paginated;
    return [
      ReaderCircleButton(
        icon: Icon(_orientationIcon),
        label: 'Rotation: $_orientationLabel',
        selected: _orientationMode != ReaderOrientationMode.system,
        onPressed: _cycleOrientation,
      ),
      if (_isComic)
        ReaderCircleButton(
          icon: Icon(_comicPaginationIcon),
          label: 'Paginated reading',
          selected: paginated,
          onPressed: _togglePaginatedReading,
        ),
      if (_isPdf || (_isComic && paginated))
        ReaderCircleButton(
          icon: _LandscapeSpreadIcon(dual: _settings.landscapeSpreads),
          label: 'Landscape spreads',
          selected: _settings.landscapeSpreads,
          onPressed: _toggleLandscapeSpreads,
        ),
      if (_isPdf)
        ReaderCircleButton(
          icon: Icon(_pdfFitIcon),
          label: 'Image fit: $_pdfFitLabel',
          onPressed: _cyclePdfFit,
        )
      else if (_isComic)
        ReaderCircleButton(
          icon: Icon(_comicFitIcon),
          label: 'Image fit: $_comicFitLabel',
          onPressed: _cycleComicFitMode,
        ),
    ];
  }

  Widget _buildReaderToolbar({
    required ReaderTheme theme,
    required ColorScheme scheme,
    required bool marked,
  }) {
    final actions = <Widget>[
      if (_showReadAloud && !_showReadAloudCard)
        ReaderCircleButton(
          icon: const Icon(Icons.volume_up),
          label: 'Listen',
          onPressed: _toggleReadAloud,
        ),
      if (_showBookmark)
        ReaderCircleButton(
          icon: Icon(marked ? Icons.bookmark : Icons.bookmark_border),
          label: 'Bookmark',
          selected: marked,
          onPressed: _bookmarkCtrl.toggleBookmark,
        ),
      ..._buildReaderLayoutActions(),
      if (_isComic)
        ReaderCircleButton(
          icon: Icon(
            _comicCtrl.comicPreviewVisible
                ? Icons.view_carousel
                : Icons.view_carousel_outlined,
          ),
          label: 'Comic page preview',
          selected: _comicCtrl.comicPreviewVisible,
          onPressed: _toggleComicPreview,
        ),
    ];
    return Material(
      color: scheme.surfaceContainerLow.withValues(alpha: 0.85),
      elevation: 3,
      shadowColor: Colors.black.withValues(alpha: 0.18),
      shape: StadiumBorder(
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const ClampingScrollPhysics(),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < actions.length; i++) ...[
                      if (i > 0) const SizedBox(width: 4),
                      actions[i],
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(width: 4),
            ReaderCircleButton(
              icon: const Icon(Icons.settings),
              label: 'Display settings',
              active: _settingsSheetOpen,
              onPressed: _showDisplaySettings,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildComicPreviewSurface(ReaderTheme theme, ColorScheme scheme) =>
      Material(
        color: scheme.surfaceContainerLow,
        elevation: 3,
        shadowColor: Colors.black.withValues(alpha: 0.18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: _buildComicPreviewStrip(theme),
        ),
      );

  Widget _buildComicPreviewStrip(ReaderTheme theme) {
    final count = _comicCtrl.comicPageCount;
    if (count == 0) return const SizedBox.shrink();
    return SizedBox(
      height: 80,
      child: ListView.builder(
        controller: _comicCtrl.comicPreviewScrollController,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        itemCount: count,
        itemBuilder: (context, i) {
          final isCurrent = i == _comicCtrl.comicPage;
          return GestureDetector(
            onTap: () {
              // jumpToPage branches vertical mode (no PageView clients)
              // through the vertical scroll controller internally.
              _comicCtrl.jumpToPage(
                i,
                verticalViewportHeight: MediaQuery.sizeOf(context).height,
              );
            },
            child: Container(
              width: 52,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: isCurrent
                              ? theme.accent
                              : theme.muted.withValues(alpha: 0.3),
                          width: isCurrent ? 2 : 1,
                        ),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _comicCtrl.isLazy
                          ? _LazyComicPageWidget(
                              provider: _comicCtrl.comicPageProvider!,
                              pageIndex: i,
                              fit: BoxFit.cover,
                              cacheWidth: 104,
                            )
                          : (i < _comicCtrl.comicPages.length
                                ? ComicImage(
                                    bytes: _comicCtrl.comicPages[i],
                                    fit: BoxFit.cover,
                                    cacheWidth: 104,
                                  )
                                : Container(
                                    color: theme.muted.withValues(alpha: 0.2),
                                  )),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${i + 1}',
                    style: TextStyle(
                      fontSize: 9,
                      color: isCurrent ? theme.accent : theme.muted,
                      fontWeight: isCurrent
                          ? FontWeight.w600
                          : FontWeight.normal,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Displays a single comic page from a [ComicPageSource], loading the
/// image bytes on demand and showing a sized placeholder while loading.
class _LazyComicPageWidget extends StatefulWidget {
  const _LazyComicPageWidget({
    required this.provider,
    required this.pageIndex,
    required this.fit,
    this.bounds,
    this.cacheWidth,
    this.reserveFitWidth = false,
  });

  final ComicPageSource provider;
  final int pageIndex;
  final BoxFit fit;

  /// Decode bounds shared with the decode-ahead pass; when set, the rendered
  /// provider matches the warmed cache key exactly.
  final (int, int)? bounds;
  final int? cacheWidth;
  final bool reserveFitWidth;

  @override
  State<_LazyComicPageWidget> createState() => _LazyComicPageWidgetState();
}

class _LazyComicPageWidgetState extends State<_LazyComicPageWidget> {
  Uint8List? _bytes;
  bool _loading = false;
  Object? _error;
  ImageProvider? _activeProvider;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _bytes = widget.provider.peekPage(widget.pageIndex);
    if (_bytes == null) _load();
  }

  @override
  void didUpdateWidget(covariant _LazyComicPageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageIndex != widget.pageIndex) {
      _evictActiveProvider();
      _loadGeneration++;
      _loading = false;
      _bytes = widget.provider.peekPage(widget.pageIndex);
      _error = null;
      if (_bytes == null) _load();
    }
  }

  void _evictActiveProvider() {
    final provider = _activeProvider;
    _activeProvider = null;
    if (provider != null) unawaited(provider.evict());
  }

  @override
  void dispose() {
    _loadGeneration++;
    _evictActiveProvider();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    final generation = ++_loadGeneration;
    final index = widget.pageIndex;
    try {
      final bytes = await widget.provider.loadPage(index);
      if (!mounted ||
          generation != _loadGeneration ||
          index != widget.pageIndex) {
        return;
      }
      setState(() {
        _bytes = bytes;
        _loading = false;
      });
    } catch (e) {
      if (!mounted ||
          generation != _loadGeneration ||
          index != widget.pageIndex) {
        return;
      }
      debugPrint('Failed to load comic page $index: $e');
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_bytes != null) {
      // Prefer the parent's bounds, but recompute after bytes resolve the
      // page's intrinsic dimensions so a page built before metadata arrives
      // never falls back to a full-resolution decode. Thumbnail callers use
      // cacheWidth and keep their small thumbnail decode.
      var bounds = widget.bounds;
      if (bounds == null && widget.cacheWidth == null) {
        final meta = widget.provider.pages[widget.pageIndex];
        bounds = comicPageDecodeBounds(
          fit: widget.fit,
          viewport: MediaQuery.sizeOf(context),
          devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
          intrinsic: (meta.intrinsicWidth, meta.intrinsicHeight),
        );
      }
      final provider = bounds == null
          ? null
          : comicPageImageProvider(_bytes!, bounds);
      if (provider == null) {
        _evictActiveProvider();
      } else if (provider != _activeProvider) {
        final previous = _activeProvider;
        _activeProvider = provider;
        if (previous != null) unawaited(previous.evict());
      }
      Widget image = ComicImage(
        bytes: _bytes!,
        fit: widget.fit,
        provider: provider,
        cacheWidth: widget.cacheWidth,
      );
      if (widget.reserveFitWidth) {
        final meta = widget.provider.pages[widget.pageIndex];
        if (meta.intrinsicWidth > 0 && meta.intrinsicHeight > 0) {
          image = AspectRatio(
            aspectRatio: meta.intrinsicWidth / meta.intrinsicHeight,
            child: image,
          );
        }
      }
      return image;
    }
    if (_error != null) {
      return const _ComicPageError();
    }
    final meta = widget.provider.pages[widget.pageIndex];
    final screenW = MediaQuery.sizeOf(context).width;
    final aspect = meta.intrinsicHeight > 0
        ? meta.intrinsicWidth / meta.intrinsicHeight
        : 0.67;
    final h = screenW / aspect;
    return Container(width: screenW, height: h, color: const Color(0xFF1A1A2E));
  }
}

/// Graceful fallback for a comic page whose bytes could not be loaded,
/// matching the key and copy used by [ComicImage]'s decode-error tile.
class _ComicPageError extends StatelessWidget {
  const _ComicPageError();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('comic-image-error'),
      alignment: Alignment.center,
      color: scheme.surfaceContainerHighest,
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.broken_image_outlined, color: scheme.onSurfaceVariant),
          const SizedBox(height: 8),
          Text(
            'Page could not be displayed',
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// One rendered page of a reflowable document with tap zones.
class _PageContent extends StatefulWidget {
  const _PageContent({
    required this.text,
    required this.page,
    required this.style,
    required this.theme,
    required this.settings,
    required this.onTapPrev,
    required this.onTapNext,
    required this.onTapCenter,
    this.onTapPage,
    required this.chapterStartFlat,
    this.runs = const [],
    this.images = const [],
    this.links = const [],
    this.onTapLink,
    this.onTapHighlight,
    this.highlightMatches,
    this.highlightSlices = const [],
    this.currentMatch,
    this.spokenRange,
    this.pageMaxHeight = double.infinity,
    this.selectionStart,
    this.selectionEnd,
    this.onWordSelected,
    this.onSelectionDragged,
    this.onSelectionMissed,
    this.onSelectionDragStarted,
    this.onHandleDragged,
    this.onSelectionSettled,
    this.showStartHandle = false,
    this.showEndHandle = false,
    this.textAlign = TextAlign.justify,
    this.horizontalMargin = 20,
  });

  final String text;
  final TextPage page;
  final TextStyle style;
  final ReaderTheme theme;
  final ReaderSettings settings;
  final VoidCallback onTapPrev;
  final VoidCallback onTapNext;
  final VoidCallback onTapCenter;

  /// Runs on every tap on the reading page, before tap zones and links.
  final VoidCallback? onTapPage;
  final int chapterStartFlat;
  final int? selectionStart;
  final int? selectionEnd;

  final List<StyleRun> runs;
  final List<ImageRun> images;
  final List<ChapterLink> links;
  final void Function(int target)? onTapLink;

  /// Called with the chapter-local offset under a tap. Returns `true` when a
  /// highlight was hit and the tap should not also flip the page.
  final bool Function(int chapterOffset)? onTapHighlight;
  final List<SearchResult>? highlightMatches;
  final List<HighlightSlice> highlightSlices;
  final SearchResult? currentMatch;
  final ({int start, int end})? spokenRange;
  final double pageMaxHeight;
  final void Function(int wordStart, int wordEnd)? onWordSelected;

  /// Called with the exact character offset under a drag to extend the
  /// selection. Long-press picks a word; dragging then follows characters.
  final void Function(int offset)? onSelectionDragged;

  /// Called when a long press lands on no word (punctuation, whitespace, an
  /// image), so a new press that selects nothing clears the old selection.
  final VoidCallback? onSelectionMissed;

  /// Called when a handle or long-press drag begins, so the toolbar can hide
  /// until the drag settles.
  final VoidCallback? onSelectionDragStarted;
  final void Function(bool isStart, int offset)? onHandleDragged;
  final void Function(SelectionToolbarAnchor anchor)? onSelectionSettled;
  final bool showStartHandle;
  final bool showEndHandle;
  final TextAlign textAlign;
  final double horizontalMargin;

  @override
  State<_PageContent> createState() => _PageContentState();
}

class _PageContentState extends State<_PageContent> {
  /// The body paragraph, used for all paragraph-relative hit-testing.
  final GlobalKey _bodyKey = GlobalKey();

  TextPage get page => widget.page;

  /// Caret positions and line heights of the shown selection handles, in the
  /// body [Stack]'s coordinate space (the paragraph sits at its top-left).
  /// Measured from the rendered paragraph after layout, since caret offsets
  /// depend on the real line breaks.
  ({Offset caret, double lineHeight})? _startHandleMetrics;
  ({Offset caret, double lineHeight})? _endHandleMetrics;

  /// Pointer-to-caret offset captured when a handle drag starts. The handles
  /// sit below their line, so a drag has to be mapped back to the caret before
  /// hit-testing or it would select text on the line below.
  Offset _handleDragOffset = Offset.zero;

  /// Whether the current long press has started extending the word selection.
  /// The toolbar appears as soon as the word is selected; it hides once the
  /// finger actually moves, and reappears when the drag ends.
  bool _longPressDragging = false;

  @override
  void initState() {
    super.initState();
    _scheduleHandleMeasure();
  }

  @override
  void didUpdateWidget(_PageContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Selection or page changed: re-measure against the laid-out paragraph.
    _scheduleHandleMeasure();
  }

  void _scheduleHandleMeasure() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureHandles());
  }

  /// Measures both handle carets and rebuilds only when they actually moved.
  void _measureHandles() {
    if (!mounted) return;
    final start = _metricsForHandle(isStart: true);
    final end = _metricsForHandle(isStart: false);
    if (start == _startHandleMetrics && end == _endHandleMetrics) return;
    setState(() {
      _startHandleMetrics = start;
      _endHandleMetrics = end;
    });
  }

  /// The caret point and line height for a handle in the body [Stack]'s space,
  /// or `null` when the handle is hidden or the paragraph is not mounted.
  ({Offset caret, double lineHeight})? _metricsForHandle({
    required bool isStart,
  }) {
    final show = isStart ? widget.showStartHandle : widget.showEndHandle;
    if (!show) return null;
    return _metricsForOffset(
      isStart ? widget.selectionStart : widget.selectionEnd,
    );
  }

  /// The caret point and line height for [selection] in the body [Stack]'s
  /// space, or `null` when the selection or paragraph is unavailable.
  ({Offset caret, double lineHeight})? _metricsForOffset(int? selection) {
    if (selection == null) return null;
    final paragraph = _bodyKey.currentContext?.findRenderObject();
    if (paragraph is! RenderParagraph) return null;
    // The selection boundary is a flat chapter offset; clamp it to this page
    // and rebase to the page-relative offset the RichText actually renders.
    final chapterLocal = selection - widget.chapterStartFlat;
    final clamped = chapterLocal.clamp(page.start, page.end).toInt();
    final paragraphOffset = (clamped - page.start)
        .clamp(0, page.end - page.start)
        .toInt();
    final position = TextPosition(offset: paragraphOffset);
    return (
      caret: paragraph.getOffsetForCaret(position, Rect.zero),
      lineHeight: paragraph.getFullHeightForCaret(position),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) {
        // Any tap on the page dismisses a search highlight left behind after
        // the search overlay closed.
        widget.onTapPage?.call();
        // A tap on link text jumps to the link's target chapter instead of
        // flipping: the check runs before the tap zones so a link living in
        // the 30% prev/next bands is still tappable. Hit-testing maps the tap
        // onto the body's own rendered text (the same mechanism the
        // long-press word lookup uses), so it follows the real layout rather
        // than a reconstructed TextPainter.
        if (widget.onTapLink != null && widget.links.isNotEmpty) {
          final bodyOffset = _bodyTextOffsetAt(details.globalPosition);
          if (bodyOffset != null) {
            for (final link in widget.links) {
              if (bodyOffset >= link.start && bodyOffset < link.end) {
                widget.onTapLink!(link.target);
                return;
              }
            }
          }
        }
        // Tapping painted highlight text opens that highlight's actions; the
        // page does not flip underneath the sheet.
        if (widget.onTapHighlight != null) {
          final bodyOffset = _bodyTextOffsetAt(details.globalPosition);
          if (bodyOffset != null && widget.onTapHighlight!(bodyOffset)) {
            return;
          }
        }
        final w = context.size?.width ?? MediaQuery.sizeOf(context).width;
        final dx = details.localPosition.dx;
        if (dx < w * 0.3) {
          widget.onTapPrev();
        } else if (dx > w * 0.7) {
          widget.onTapNext();
        } else {
          widget.onTapCenter();
        }
      },
      onLongPressStart: (details) {
        widget.onSelectionDragStarted?.call();
        _longPressDragging = false;
        final bounds = _wordAt(details.globalPosition);
        if (bounds == null) {
          // A fresh long-press that hits no word starts no selection; clear any
          // previous one so an old highlight cannot linger.
          widget.onSelectionMissed?.call();
          return;
        }
        widget.onWordSelected?.call(bounds.start, bounds.end);
        // Reveal the popup as soon as the word is selected. If the pointer is
        // later cancelled (a competing scroll or an OS gesture), onLongPressEnd
        // never fires, so waiting for release would leave the user with a
        // selection and no actions until they grab a handle.
        _settleSelection(_caretGlobalAt(details.globalPosition));
      },
      onLongPressMoveUpdate: (details) {
        if (!_longPressDragging) {
          _longPressDragging = true;
          widget.onSelectionDragStarted?.call();
        }
        final offset = _caretFlatAt(details.globalPosition);
        if (offset == null) return;
        widget.onSelectionDragged?.call(offset);
      },
      onLongPressEnd: (details) {
        // A plain word selection already showed the popup on long-press start;
        // only re-settle after an actual drag.
        if (_longPressDragging) {
          _settleSelection(_caretGlobalAt(details.globalPosition));
        }
        _longPressDragging = false;
      },
      // Reading text is independent of the app-wide "Text size" scale: the
      // paginator measures at no scaling, so the page content must render at
      // no scaling too (the body RichText already ignores MediaQuery).
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: widget.horizontalMargin,
            vertical: 28,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                // The handle boxes are kept entirely inside the body box (see
                // `_buildHandle`): `Clip.none` only affects painting, and a
                // box hanging outside its parent is rejected by hit-testing.
                child: LayoutBuilder(
                  builder: (context, constraints) => Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.topLeft,
                    children: [
                      RichText(
                        key: _bodyKey,
                        textAlign: widget.textAlign,
                        text: TextSpan(
                          style: widget.style,
                          children: _buildPageText(
                            context,
                            constraints.maxWidth,
                          ),
                        ),
                      ),
                      if (widget.showStartHandle && _startHandleMetrics != null)
                        _buildHandle(
                          isStart: true,
                          metrics: _startHandleMetrics!,
                          stackSize: constraints.biggest,
                        ),
                      if (widget.showEndHandle && _endHandleMetrics != null)
                        _buildHandle(
                          isStart: false,
                          metrics: _endHandleMetrics!,
                          stackSize: constraints.biggest,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Maps a global tap point to a body offset, or `null` when the tap misses
  /// the rendered body text (or hits the chapter title).
  int? _bodyTextOffsetAt(Offset global) {
    final paragraph = _bodyKey.currentContext?.findRenderObject();
    if (paragraph is! RenderParagraph) return null;
    final local = paragraph.globalToLocal(global);
    if (!paragraph.size.contains(local)) return null;
    return page.start + paragraph.getPositionForOffset(local).offset;
  }

  /// Maps a global point to the caret's flat document offset inside this page
  /// (an insertion point between characters, so the page-end offset is
  /// reachable), or `null` when the body is not mounted or the point misses the
  /// rendered text.
  ///
  /// The offset is clamped to `[page.start, page.end]` so a press in the padding
  /// or past the last line cannot reach a neighbouring page.
  int? _caretFlatAt(Offset global) {
    if (page.end <= page.start) return null;
    final paragraph = _bodyKey.currentContext?.findRenderObject();
    if (paragraph is! RenderParagraph) return null;
    final local = paragraph.globalToLocal(global);
    // Reject presses outside the rendered body (chapter-title band, blank
    // space below a short page) rather than selecting the nearest line's word.
    if (!paragraph.size.contains(local)) return null;
    final offset = paragraph.getPositionForOffset(local).offset;
    final pageOffset = (page.start + offset).clamp(page.start, page.end);
    return widget.chapterStartFlat + pageOffset;
  }

  /// Maps a global point to the flat offset of the character under it, clamped
  /// to the page's last character (for whole-word lookup).
  int? _flatAt(Offset global) {
    final caret = _caretFlatAt(global);
    if (caret == null) return null;
    final lastChar = widget.chapterStartFlat + page.end - 1;
    return math.min(caret, lastChar);
  }

  /// The whole-word flat range under [global], bounded to this page.
  ({int start, int end})? _wordAt(Offset global) {
    final flat = _flatAt(global);
    if (flat == null) return null;
    return wordBoundsAt(
      flat,
      widget.text,
      widget.chapterStartFlat,
      loFlat: widget.chapterStartFlat + page.start,
      hiFlat: widget.chapterStartFlat + page.end,
    );
  }

  /// The global position of the caret at [global]'s offset. Used to anchor the
  /// selection toolbar where the finger lifted.
  Offset _caretGlobalAt(Offset global) {
    final paragraph = _bodyKey.currentContext?.findRenderObject();
    if (paragraph is! RenderParagraph) return global;
    final local = paragraph.globalToLocal(global);
    final position = paragraph.getPositionForOffset(local);
    // Collapsed selection: the caret rect's top-left is the insertion point.
    final caret = paragraph.getOffsetForCaret(position, Rect.zero);
    return paragraph.localToGlobal(caret);
  }

  /// Schedules the toolbar reveal after the selection rebuild has settled, so
  /// handle metrics and the selection range both describe the released drag.
  void _settleSelection(Offset fallback) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The parent reads the authoritative selection model, so do not bail on
      // a widget snapshot that may predate the word selection rebuild.
      widget.onSelectionSettled?.call(_selectionToolbarAnchor(fallback));
    });
  }

  /// Global rectangle enclosing the selected text on this page, or `null`.
  Rect? _selectionGlobalRect() {
    final paragraph = _bodyKey.currentContext?.findRenderObject();
    if (paragraph is! RenderParagraph) return null;
    final range = _selectedPageRange();
    if (range == null) return null;
    final total = page.end - page.start;
    if (total <= 0) return null;
    final localStart = (range.start - page.start).clamp(0, total).toInt();
    final localEnd = (range.end - page.start).clamp(0, total).toInt();
    if (localEnd <= localStart) return null;
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: localStart, extentOffset: localEnd),
    );
    if (boxes.isEmpty) return null;
    Rect? union;
    for (final box in boxes) {
      final local = box.toRect();
      final global = Rect.fromPoints(
        paragraph.localToGlobal(local.topLeft),
        paragraph.localToGlobal(local.bottomRight),
      );
      union = union == null ? global : union.expandToInclude(global);
    }
    return union;
  }

  /// Global visual teardrop rectangle for a selection boundary, if measurable.
  Rect? _handleVisualRect(int? selection) {
    final metrics = _metricsForOffset(selection);
    if (metrics == null) return null;
    final paragraph = _bodyKey.currentContext?.findRenderObject();
    if (paragraph is! RenderParagraph) return null;
    const handleHeight = 18.0;
    final top = metrics.caret.dy + metrics.lineHeight + 2;
    final local = Rect.fromLTWH(metrics.caret.dx - 7, top, 14, handleHeight);
    return Rect.fromPoints(
      paragraph.localToGlobal(local.topLeft),
      paragraph.localToGlobal(local.bottomRight),
    );
  }

  /// Builds the global geometry for the selection toolbar, covering both the
  /// selected text and the visible handles so the toolbar never covers them.
  SelectionToolbarAnchor _selectionToolbarAnchor(Offset fallback) {
    final fallbackCaret = _caretGlobalAt(fallback);
    var selectionRect = _selectionGlobalRect();
    var top = selectionRect?.top ?? fallbackCaret.dy;
    var bottom = selectionRect?.bottom ?? (fallbackCaret.dy + 20);
    final centerX = selectionRect?.center.dx ?? fallbackCaret.dx;

    final startRect = widget.showStartHandle
        ? _handleVisualRect(widget.selectionStart)
        : null;
    final endRect = widget.showEndHandle
        ? _handleVisualRect(widget.selectionEnd)
        : null;
    final handleRects = <Rect>[?startRect, ?endRect];
    for (final rect in handleRects) {
      if (rect.top < top) top = rect.top;
      if (rect.bottom > bottom) bottom = rect.bottom;
    }

    selectionRect ??= Rect.fromLTRB(centerX, top, centerX + 1, bottom);
    return SelectionToolbarAnchor(
      selectionRect: selectionRect,
      top: top,
      bottom: bottom,
      anchorPoint: Offset(centerX, top),
    );
  }

  /// A draggable selection handle: a small accent teardrop inside a larger
  /// transparent hit area. Both handles hang below their line and point
  /// upward.
  ///
  /// The 44px hit box is clamped fully inside [stackSize] so it is always
  /// hit-testable: `Clip.none` only affects painting, and `RenderBox.hitTest`
  /// rejects a point outside the box's own size, so a box hanging past the
  /// first or last line would silently let taps fall through to the page
  /// triage. The teardrop is then translated inside the box to stay near the
  /// caret, so clamping never moves the visible handle.
  Widget _buildHandle({
    required bool isStart,
    required ({Offset caret, double lineHeight}) metrics,
    required Size stackSize,
  }) {
    final caret = metrics.caret;
    const double hit = 44;
    const double handleWidth = 14;
    const double handleHeight = 18;
    // The teardrop hangs 2px below the line with its tip pointing up toward
    // the caret. Centre the hit box on the glyph so the 44px target wraps it.
    final desiredHandleCenterY =
        caret.dy + metrics.lineHeight + handleHeight / 2 + 2;
    final desiredLeft = caret.dx - hit / 2;
    final desiredTop = desiredHandleCenterY - hit / 2;
    final maxLeft = math.max(0.0, stackSize.width - hit);
    final maxTop = math.max(0.0, stackSize.height - hit);
    final left = desiredLeft.clamp(0.0, maxLeft);
    final top = desiredTop.clamp(0.0, maxTop);
    // Clamp both axes so the painted shape stays inside its hit box: a
    // last-line handle's box clamps to the bottom of the Stack, and an
    // unclamped shape would hang outside the box where hit-testing cannot
    // reach it.
    final handleCenterX = caret.dx.clamp(
      left + handleWidth / 2,
      left + hit - handleWidth / 2,
    );
    final handleCenterY = desiredHandleCenterY.clamp(
      top + handleHeight / 2,
      top + hit - handleHeight / 2,
    );
    return Positioned(
      left: left,
      top: top,
      width: hit,
      height: hit,
      child: GestureDetector(
        key: Key(isStart ? 'selectionHandleStart' : 'selectionHandleEnd'),
        behavior: HitTestBehavior.opaque,
        // Swallow the tap so it never reaches the page triage below.
        onTap: () {},
        // The handle sits below its line, so remember where the finger landed
        // relative to the caret and keep that offset for the whole drag. This
        // maps the pointer back onto the caret's line instead of selecting the
        // line below it.
        onPanDown: (details) {
          widget.onSelectionDragStarted?.call();
          _handleDragOffset = Offset(
            caret.dx - left - details.localPosition.dx,
            caret.dy + metrics.lineHeight / 2 - top - details.localPosition.dy,
          );
        },
        onPanUpdate: (details) =>
            _dragHandle(isStart, details.globalPosition + _handleDragOffset),
        onPanEnd: (details) => _settleSelection(
          _caretGlobalAt(details.globalPosition + _handleDragOffset),
        ),
        child: Center(
          child: Transform.translate(
            offset: Offset(
              handleCenterX - (left + hit / 2),
              handleCenterY - (top + hit / 2),
            ),
            child: CustomPaint(
              size: const Size(handleWidth, handleHeight),
              painter: _SelectionHandlePainter(
                color: readerColorScheme(widget.theme).primary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Moves a selection boundary to the exact character under a handle drag.
  ///
  /// The model clamps a crossing to a one-character selection (`end - 1` /
  /// `start + 1`) instead of inverting the range, so character precision makes
  /// handles collapse naturally at the opposite end.
  void _dragHandle(bool isStart, Offset global) {
    final offset = _caretFlatAt(global);
    if (offset == null) return;
    widget.onHandleDragged?.call(isStart, offset);
  }

  /// Builds the page's TextSpan, merging style runs (emphasis, quotes) with
  /// search-match highlights and inline images.
  List<InlineSpan> _buildPageText(BuildContext context, double renderWidth) {
    final tappedImages = widget.images.map((img) {
      if (img.onTap != null) return img;
      // Must copy, not rebuild: a field-by-field ImageRun(...) drops its
      // css/html sizing rules, so the placeholder the paginator measured
      // (say, a css-capped 8x4) renders as an uncapped full-width image and
      // the page overflows. copyWith preserves every sizing field.
      return img.copyWith(onTap: () => _showImagePopup(context, img.bytes));
    }).toList();
    return buildPageSpans(
      text: widget.text,
      start: page.start,
      end: page.end,
      base: widget.style,
      theme: widget.theme,
      settings: widget.settings,
      runs: widget.runs,
      images: tappedImages,
      links: widget.links,
      renderWidth: renderWidth,
      maxHeight: widget.pageMaxHeight,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      matches: widget.highlightMatches ?? const [],
      currentMatch: widget.currentMatch,
      spokenRange: widget.spokenRange,
      selectedRange: _selectedPageRange(),
      highlightSlices: widget.highlightSlices,
    );
  }

  /// Clips the live selection to this page for the highlight painter.
  ({int start, int end})? _selectedPageRange() {
    final start = widget.selectionStart;
    final end = widget.selectionEnd;
    if (start == null || end == null) return null;
    return pageLocalRange(
      selectionStart: start,
      selectionEnd: end,
      chapterStartFlat: widget.chapterStartFlat,
      pageStart: page.start,
      pageEnd: page.end,
    );
  }

  void _showImagePopup(BuildContext context, Uint8List bytes) {
    showDialog(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          leading: IconButton(
            icon: const Icon(Icons.close, color: Colors.white),
            tooltip: 'Close',
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ),
        body: GestureDetector(
          onTap: () => Navigator.of(ctx).pop(),
          child: Center(
            child: InteractiveViewer(
              minScale: 0.5,
              maxScale: 4.0,
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
          ),
        ),
      ),
    );
  }
}

/// The teardrop glyph painted inside a selection handle's hit box.
///
/// The bulb sits at the bottom and the tip at the top, so both the start and
/// end handles point upward above the line they belong to.
class _SelectionHandlePainter extends CustomPainter {
  const _SelectionHandlePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final radius = w / 2;
    // Vertical mirror of the downward teardrop: tip at (w/2, 0), bulb at the
    // bottom, with the semicircle passing through (w/2, h).
    final path = Path()
      ..moveTo(w / 2, 0)
      ..cubicTo(w * 0.08, h * 0.34, 0, h * 0.55, 0, h - radius)
      ..arcToPoint(
        Offset(w, h - radius),
        radius: Radius.circular(radius),
        clockwise: false,
      )
      ..cubicTo(w, h * 0.55, w * 0.92, h * 0.34, w / 2, 0)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SelectionHandlePainter oldDelegate) =>
      color != oldDelegate.color;
}

/// Turns a raw engine failure into a sentence a reader can act on.
///
/// The engine messages are terse and sometimes name internals. Known failures
/// get plain copy; anything else falls back to one generic sentence and the
/// file path stays visible on screen so support can still identify the file.
String readerErrorDetail(String message) {
  final raw = message.toLowerCase();
  if (raw.contains('not a valid epub')) {
    return 'This EPUB file is damaged or is not a valid EPUB.';
  }
  if (raw.contains('file is empty')) {
    return 'This file is empty.';
  }
  if (raw.contains('no pages found in comic')) {
    return 'This comic has no readable pages.';
  }
  final parsed = ComicException.parse(message);
  switch (parsed.kind) {
    case ComicErrorKind.notFound:
      return "Burrow can't find this file. It may have been moved or deleted.";
    case ComicErrorKind.passwordRequired:
      return 'This file is password-protected or encrypted.';
    case ComicErrorKind.limitPage:
      return 'A comic page exceeds the page size limit. ${parsed.message}';
    case ComicErrorKind.limitArchive:
      return 'This archive exceeds the archive limit. ${parsed.message}';
    case ComicErrorKind.limitMetadata:
      return 'This archive has too much header metadata to index. ${parsed.message}';
    case ComicErrorKind.limitWorkspace:
      return 'The decoder needs more workspace than the workspace limit allows. ${parsed.message}';
    case ComicErrorKind.limitStorage:
      final detail = parsed.message.toLowerCase();
      if (detail.contains('convert') || detail.contains('quota')) {
        return parsed.message;
      }
      return 'There is not enough free storage for this archive. '
          'Convert it to CBZ to reduce its size, or free space. ${parsed.message}';
    case ComicErrorKind.invalidArchive:
      if (raw.contains('no images found') ||
          raw.contains('no readable pages')) {
        return 'This comic has no readable pages.';
      }
      return 'Burrow could not open this file. ${parsed.message}';
    case ComicErrorKind.cancelled:
      return 'Opening this file was cancelled.';
    case ComicErrorKind.io:
    case ComicErrorKind.other:
      return 'Burrow could not open this file.';
  }
}

/// Whether offering "Find the file" can address the failure: only a missing
/// or moved file can be fixed by re-linking it to a valid path.
bool readerErrorCanRelink(String message) {
  final raw = message.toLowerCase();
  if (raw.contains('no pages found') ||
      raw.contains('password') ||
      raw.contains('encrypted')) {
    return false;
  }
  if (raw.contains('too large') || raw.contains('limit')) {
    final parsed = ComicException.parse(message);
    if (parsed.kind != ComicErrorKind.notFound) return false;
  }
  return ComicException.parse(message).kind == ComicErrorKind.notFound ||
      raw.contains('file not found') ||
      raw.contains('no such file') ||
      raw.contains('os error 2') ||
      raw.contains('moved or deleted');
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.message,
    required this.book,
    required this.library,
    this.onRelinked,
  });

  final String message;
  final Book book;
  final LibraryService library;
  final Future<void> Function()? onRelinked;

  Future<void> _locate(BuildContext context) async {
    // file_picker v12 returns List<PlatformFile> (empty on cancel), same
    // pattern as library_screen _locateBook.
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['epub', 'txt', 'pdf', 'cbz', 'cbr'],
    );
    if (files.isEmpty) return;
    final picked = files.map((f) => f.path).whereType<String>().firstOrNull;
    if (picked == null) return;
    final String path;
    try {
      path = await BookImporter.persistPickedPath(picked);
    } on BookImportException catch (e) {
      if (context.mounted) {
        BurrowToast.show(context, e.message, centered: true);
      }
      return;
    }
    final relinked = await library.relinkToPath(book.id, path);
    if (!context.mounted) return;
    if (relinked != null) {
      await onRelinked?.call();
      if (context.mounted) {
        BurrowToast.show(context, 'File re-linked', centered: true);
      }
    } else {
      BurrowToast.show(context, 'Could not link that file', centered: true);
    }
  }

  Future<void> _remove(BuildContext context, {required bool deleteFile}) async {
    await library.deleteBookWithFile(book.id, deleteFile: deleteFile);
    if (context.mounted) Navigator.of(context).pop();
  }

  Future<void> _confirmRemove(BuildContext context) async {
    final scheme = Theme.of(context).colorScheme;
    final count = await library.countHighlightsForBook(book.id);
    if (!context.mounted) return;
    var deleteFile = false;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          minimum: const EdgeInsets.only(bottom: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
                child: Text(
                  'Remove "${book.displayTitle}"?',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'This removes the book from your library.',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
              if (count > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Also deletes $count highlight${count == 1 ? '' : 's'}.',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              CheckboxListTile(
                value: deleteFile,
                onChanged: (v) => setSheetState(() => deleteFile = v ?? false),
                title: const Text('Also delete file from disk'),
                controlAffinity: ListTileControlAffinity.leading,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(sheetContext),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: scheme.errorContainer,
                          foregroundColor: scheme.onErrorContainer,
                        ),
                        onPressed: () async {
                          Navigator.pop(sheetContext);
                          await _remove(context, deleteFile: deleteFile);
                        },
                        child: const Text('Remove'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Icon(
                    Icons.error_outline_rounded,
                    size: 48,
                    color: scheme.error,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  "Couldn't open this book",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  book.displayTitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  readerErrorDetail(message),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  book.path,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.75),
                  ),
                ),
                const SizedBox(height: 24),
                if (readerErrorCanRelink(message)) ...[
                  FilledButton.icon(
                    onPressed: () => _locate(context),
                    icon: const Icon(Icons.folder_open_rounded, size: 20),
                    label: const Text('Find the file'),
                  ),
                  const SizedBox(height: 10),
                ],
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Go back'),
                ),
                const SizedBox(height: 24),
                TextButton(
                  onPressed: () => _confirmRemove(context),
                  style: TextButton.styleFrom(foregroundColor: scheme.error),
                  child: const Text('Remove from library'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Landing pad for the shared-element cover morph: the cover arrives via the
/// Hero flight, holds while the reader text settles in behind it, then
/// dissolves away and unmounts.
class _CoverIntroOverlay extends StatefulWidget {
  const _CoverIntroOverlay({required this.book});

  final Book book;

  @override
  State<_CoverIntroOverlay> createState() => _CoverIntroOverlayState();
}

class _CoverIntroOverlayState extends State<_CoverIntroOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 750),
        )
        ..addStatusListener(_onStatus)
        ..forward();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!shouldReduceMotion(context)) return;
    _controller.duration = Duration.zero;
    _controller.forward(from: 0);
  }

  bool _done = false;

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      setState(() => _done = true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return const SizedBox.shrink();
    // Hold ~40% of the timeline, then dissolve with an emphasized accelerate.
    final opacity = Tween(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.4, 1, curve: Easing.emphasizedAccelerate),
      ),
    );
    return IgnorePointer(
      child: ExcludeSemantics(
        child: FadeTransition(
          opacity: opacity,
          child: Center(
            child: FractionallySizedBox(
              widthFactor: 0.62,
              child: BookCover(book: widget.book, borderRadius: 24),
            ),
          ),
        ),
      ),
    );
  }
}
