import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controllers/book_selection.dart';
import '../controllers/library_tab_controller.dart';
import '../db/database.dart' as db;
import '../models/book.dart';
import '../models/library_enums.dart';
import '../models/reader_settings.dart';
import '../services/import_helper.dart';
import '../services/library_service.dart';
import '../services/scan_service.dart';
import '../services/dictionary_router.dart';
import '../services/share_intent_service.dart';
import '../theme/breakpoints.dart';
import '../theme/burrow_tokens.dart';
import '../theme/touch_target.dart';
import '../theme/motion.dart';
import '../utils/book_title.dart';
import '../utils/date_format.dart';
import '../utils/file_size.dart';
import '../widgets/book_card.dart';
import '../widgets/book_cover.dart';
import '../widgets/book_grid.dart';
import '../widgets/book_supporting_pane.dart';
import '../widgets/burrow_refresh_indicator.dart';
import '../widgets/library_control_button.dart';
import '../widgets/library_filter_widgets.dart';
import '../widgets/library_header.dart';
import '../widgets/library_rail.dart';
import '../widgets/library_sheet_widgets.dart';
import '../widgets/library_state_widgets.dart';
import '../widgets/library_tile_widgets.dart';
import '../widgets/progressive_blur.dart';
import '../widgets/sort_popup.dart';
import '../widgets/toast.dart';
import '../widgets/dispose_on_unmount.dart';
import 'archive_screen.dart';
import 'author_screen.dart';
import 'book_info_screen.dart';
import 'collection_screen.dart';
import 'reader_screen.dart';
import 'settings_screen.dart';
import 'smart_group_screen.dart';
import 'stats_screen.dart';

/// Opt-in guard for manual onboarding testing. The library is open by
/// default; build with --dart-define=BURROW_BLOCK_LIBRARY=true, or set this
/// global in a test, to hold the library closed while exercising onboarding.
bool blockLibraryForOnboardingTest = const bool.fromEnvironment(
  'BURROW_BLOCK_LIBRARY',
  defaultValue: false,
);

enum _ReadingStatus { all, reading, finished, new_ }

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.library,
    this.pickScanFolder = _defaultPickScanFolder,
    this.scanFolder = _defaultScanFolder,
    this.scanDevice = _defaultScanDevice,
    this.requestPermission = ScanService.ensurePermission,
    this.autoScanOnOpen = false,
    this.openOnLaunch,
    this.onReturnToOnboarding,
    this.tabController,
    this.showRail = true,
  });

  final LibraryService library;

  /// Seeded by tests; production picks a folder via the system picker.
  final Future<String?> Function() pickScanFolder;

  /// Folder walk and full device scan; seeded by tests so widget tests never
  /// spawn isolates.
  final ScanFolderFn scanFolder;
  final ScanDeviceFn scanDevice;

  /// Request storage access; returns whether access was granted.
  final Future<bool> Function() requestPermission;

  /// When true, the scan runs automatically the first time the library is
  /// opened in a session, so new files show up without a pull-to-refresh.
  /// Enabled by the app shell (main.dart); tests opt out by default.
  final bool autoScanOnOpen;

  /// Book to open straight into the reader on mount, on top of the library.
  /// Set by the app shell for auto-resume on relaunch; hand-navigated sessions
  /// never pass it (and a fresh onboarding `onDone` keeps it null).
  final Book? openOnLaunch;

  /// Used by the temporary onboarding-test block to restart the flow.
  final void Function(BuildContext)? onReturnToOnboarding;

  /// Tab selection shared with the persistent sidebar. When null the screen
  /// owns its tab, as it does in standalone widget tests.
  final LibraryTabController? tabController;

  /// Whether this screen renders its own sidebar. The app shell passes false
  /// and draws the rail around the whole navigation stack.
  final bool showRail;

  /// Auto-scan on open runs at most once per app session.
  static bool _autoScanRan = false;

  /// Tests share process state, so each auto-scan test resets the flag.
  @visibleForTesting
  static void resetAutoScanForTest() => _autoScanRan = false;

  static Future<String?> _defaultPickScanFolder() =>
      FilePicker.getDirectoryPath();

  static Future<List<String>> _defaultScanFolder(
    String folder, {
    Set<String> knownPaths = const {},
  }) => ScanService.scanFolder(folder, knownPaths: knownPaths);

  static Future<List<String>> _defaultScanDevice({
    Set<String> knownPaths = const {},
  }) => ScanService.scanDevice(knownPaths: knownPaths);

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

/// Scan a single folder for supported documents.
typedef ScanFolderFn =
    Future<List<String>> Function(String folder, {Set<String> knownPaths});

/// Full-device walk for supported documents.
typedef ScanDeviceFn = Future<List<String>> Function({Set<String> knownPaths});

class _LibraryScreenState extends State<LibraryScreen>
    with WidgetsBindingObserver {
  bool _busy = false;
  bool _importing = false;
  bool _fabOpen = false;
  bool _searchOpen = false;

  /// Set once [openOnLaunch] has been consumed, so a widget rebuild can't
  /// reopen the resume book on top of itself.
  bool _launchHandled = false;

  String _query = '';
  Set<BookFormat> _formatFilters = {};
  SortMode _sort = SortMode.recent;

  /// Sort direction. Descending is the default for Recent and Added, and it
  /// keeps the popup's order card meaningful for A–Z too.
  bool _descending = true;

  /// Anchor for the sort popup. The chip owns the key so the popup can line up
  /// with its top-right corner.
  final GlobalKey _sortChipKey = GlobalKey();
  late LayoutMode _layout;
  LibraryTab _tab = LibraryTab.books;

  /// Expanded-layout supporting pane, keyed by book id so edits and deletes
  /// flow through the live library list.
  String? _previewBookId;

  Book? get _previewBook {
    final id = _previewBookId;
    if (id == null) return null;
    for (final book in widget.library.activeBooks) {
      if (book.id == id) return book;
    }
    return null;
  }

  _ReadingStatus _statusFilter = _ReadingStatus.all;
  String? _genreFilter;
  String? _seriesFilter;

  StatusType? _activeStatus;
  int _statusCompleted = 0;
  int _statusTotal = 0;
  String? _statusBookTitle;
  String? _statusResult;

  List<Book>? _cachedVisibleBooks;
  String? _cacheKey;
  bool _storageBannerDismissed = false;
  bool _wasStorageUnavailable = false;

  final _searchController = TextEditingController();
  StreamSubscription<MetadataStatus>? _metadataSubscription;
  bool _drainingShares = false;

  /// True while an inbound define-word drain is in flight.
  bool _drainingDefine = false;

  late final _selection = BookSelection();

  void _onSelectionChanged() {
    if (!mounted) return;
    if (_fabOpen && _selection.isSelecting) _fabOpen = false;
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _tab = widget.tabController?.tab ?? _tab;
    widget.tabController?.addListener(_onExternalTab);
    _selection.addListener(_onSelectionChanged);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _drainSharedFiles();
      _autoScanOnOpen();
      _drainDefineWord();
      _openLaunchBook();
    });
    final saved = widget.library.libraryLayout;
    _layout = saved == 'list' ? LayoutMode.list : LayoutMode.grid;
    widget.library.addListener(_onLibraryChanged);

    _loadFilters();

    _metadataSubscription = widget.library.metadataStatus.listen((status) {
      if (!mounted) return;
      setState(() {
        switch (status.type) {
          case MetadataStatusType.started:
            _activeStatus = StatusType.extracting;
            _statusTotal = status.total;
            _statusCompleted = status.completed;
            _statusBookTitle = null;
            break;
          case MetadataStatusType.progress:
            _activeStatus = StatusType.extracting;
            _statusTotal = status.total;
            _statusCompleted = status.completed;
            _statusBookTitle = status.bookTitle;
            break;
          case MetadataStatusType.completed:
            _activeStatus = null;
            _statusBookTitle = null;
            break;
        }
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.tabController?.removeListener(_onExternalTab);
    widget.library.removeListener(_onLibraryChanged);
    _selection.removeListener(_onSelectionChanged);
    _selection.dispose();
    _metadataSubscription?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onLibraryChanged() {
    if (!mounted) return;
    final saved = widget.library.libraryLayout;
    final newLayout = saved == 'list' ? LayoutMode.list : LayoutMode.grid;
    _cacheKey = null;
    // Storage just dropped (false→true): re-arm the banner so a previous
    // dismissal doesn't hide the new outage.
    final unavailable = widget.library.storageUnavailable;
    if (unavailable && !_wasStorageUnavailable) {
      _storageBannerDismissed = false;
    }
    _wasStorageUnavailable = unavailable;
    setState(() => _layout = newLayout);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A share intent arriving while the app is open lands via onNewIntent;
    // drain on every resume (cold-start shares are caught post-frame above).
    if (state == AppLifecycleState.resumed) {
      _drainSharedFiles();
      _drainDefineWord();
    }
  }

  /// Resolves the definition word another app handed Burrow (system Define
  /// menu, ColorDict-style lookup) through the same router as in-reader
  /// lookups. Re-entrant calls collapse: native hands each word out once,
  /// and a mid-drain resume must not fire the router twice.
  Future<void> _drainDefineWord() async {
    if (_drainingDefine) return;
    _drainingDefine = true;
    try {
      final word = await ShareIntentService.drainDefineWord();
      if (word == null || !mounted) return;
      DictionaryRouter.resolve(
        context,
        library: widget.library,
        theme: widget.library.settings.colors,
        word: word,
      );
    } finally {
      _drainingDefine = false;
    }
  }

  /// Imports files shared from other apps (one tap opens a single book).
  /// Re-entrant calls collapse: the native bridge hands each file out once.
  Future<void> _drainSharedFiles() async {
    if (_drainingShares) return;
    _drainingShares = true;
    try {
      final (:supported, :unsupported) =
          await ShareIntentService.drainSharedFiles();
      if (!mounted) return;
      if (supported.isEmpty) {
        if (unsupported > 0) {
          _snack('Only EPUB, PDF, TXT, CBZ and CBR files are supported');
        }
        return;
      }
      await _importPaths(supported, openFirst: supported.length == 1);
      if (unsupported > 0 && mounted) {
        _snack('Skipped $unsupported unsupported file(s)');
      }
    } finally {
      _drainingShares = false;
    }
  }

  Future<void> _loadFilters() async {
    final data = await widget.library.loadFilters();
    if (data == null || !mounted) return;
    setState(() {
      final sortName = data['sort'] as String?;
      if (sortName != null) {
        _sort = SortMode.values.firstWhere(
          (e) => e.name == sortName,
          orElse: () => SortMode.recent,
        );
      }
      final descending = data['descending'];
      if (descending is bool) _descending = descending;
      final statusName = data['status'] as String?;
      if (statusName != null) {
        _statusFilter = _ReadingStatus.values.firstWhere(
          (e) => e.name == statusName,
          orElse: () => _ReadingStatus.all,
        );
      }
      _genreFilter = data['genre'] as String?;
      _seriesFilter = data['series'] as String?;
      final formatNames = data['formats'] as List<dynamic>?;
      if (formatNames != null) {
        // Skip persisted names that no longer parse instead of falling back
        // to epub (which would force an epub-only filter hiding the library).
        _formatFilters = {
          for (final f in formatNames)
            for (final match in BookFormat.values.where((e) => e.name == f))
              match,
        };
      }
    });
  }

  void _saveFilters() {
    widget.library.saveFilters(
      sort: _sort.name,
      descending: _descending,
      status: _statusFilter.name,
      genre: _genreFilter,
      series: _seriesFilter,
      formats: [for (final f in _formatFilters) f.name],
    );
  }

  String _sortLabelFor(SortMode mode) => switch (mode) {
    SortMode.recent => 'Recent',
    SortMode.added => 'Added',
    SortMode.title => 'A–Z',
  };

  IconData _sortIconFor(SortMode mode) => switch (mode) {
    SortMode.recent => Icons.history_rounded,
    SortMode.added => Icons.calendar_today_rounded,
    SortMode.title => Icons.sort_by_alpha_rounded,
  };

  String get _sortLabel => _sortLabelFor(_sort);

  /// Opens the anchored sort popup below the sort chip.
  ///
  /// Picking a field closes the popup. Toggling the order applies at once and
  /// keeps the popup open, so the user can try both directions.
  Future<void> _showSortMenu() async {
    await showSortPopup<SortMode>(
      context: context,
      anchorKey: _sortChipKey,
      selected: _sort,
      descending: _descending,
      options: [
        for (final mode in SortMode.values)
          SortOption(
            value: mode,
            label: _sortLabelFor(mode),
            icon: _sortIconFor(mode),
          ),
      ],
      onSelected: (mode) {
        setState(() => _sort = mode);
        _saveFilters();
      },
      onDescendingChanged: (descending) {
        setState(() => _descending = descending);
        _saveFilters();
      },
    );
  }

  int get _activeFilterCount {
    var count = _formatFilters.length;
    if (_statusFilter != _ReadingStatus.all) count++;
    if (_genreFilter != null) count++;
    if (_seriesFilter != null) count++;
    return count;
  }

  Future<void> _showFilterSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      builder: (context) => FilterSheet(
        statusFilter: _statusFilter == _ReadingStatus.all
            ? ReadingStatus.all
            : _statusFilter == _ReadingStatus.reading
            ? ReadingStatus.reading
            : _statusFilter == _ReadingStatus.finished
            ? ReadingStatus.finished
            : ReadingStatus.new_,
        genreFilter: _genreFilter,
        seriesFilter: _seriesFilter,
        formatFilters: _formatFilters,
        books: widget.library.activeBooks,
        onStatusChanged: (s) {
          if (_selection.isSelecting) _selection.clear();
          setState(() {
            _statusFilter = switch (s) {
              ReadingStatus.all => _ReadingStatus.all,
              ReadingStatus.reading => _ReadingStatus.reading,
              ReadingStatus.finished => _ReadingStatus.finished,
              ReadingStatus.new_ => _ReadingStatus.new_,
            };
          });
          _saveFilters();
        },
        onGenreChanged: (g) {
          if (_selection.isSelecting) _selection.clear();
          setState(() => _genreFilter = g);
          _saveFilters();
        },
        onSeriesChanged: (s) {
          if (_selection.isSelecting) _selection.clear();
          setState(() => _seriesFilter = s);
          _saveFilters();
        },
        onFormatsChanged: (f) {
          if (_selection.isSelecting) _selection.clear();
          setState(() => _formatFilters = Set.of(f));
          _saveFilters();
        },
        onClearAll: () {
          if (_selection.isSelecting) _selection.clear();
          setState(() {
            _statusFilter = _ReadingStatus.all;
            _genreFilter = null;
            _seriesFilter = null;
            _formatFilters = {};
          });
          _saveFilters();
        },
      ),
    );
  }

  List<Book> get _visibleBooks {
    final settings = widget.library.settings;
    final folderScope =
        settings.scanMode == ScanMode.folder && settings.scanFolder.isNotEmpty
        ? '${settings.scanFolder}/'
        : null;
    final missingCount = widget.library.missingActiveIds.length;
    final key =
        '$_formatFilters:$_statusFilter:$_genreFilter:$_seriesFilter:$_query:$_sort:$_descending:${widget.library.activeBooks.length}:${settings.scanMode.index}:$folderScope:$missingCount';
    if (_cacheKey == key && _cachedVisibleBooks != null) {
      return _cachedVisibleBooks!;
    }

    final genreLower = _genreFilter?.toLowerCase();
    final seriesLower = _seriesFilter?.toLowerCase();
    final q = _query.trim().toLowerCase();

    var books = widget.library.sorted.where((b) {
      // Archive tiers are separate views; only active books belong here.
      if (b.isArchived) return false;
      // Deleted files move out of the view; the missing snack lists them.
      if (widget.library.isMissing(b.id)) return false;
      // Folder scan type scopes the library to the remembered folder.
      if (folderScope != null && !b.path.startsWith(folderScope)) return false;
      if (_formatFilters.isNotEmpty && !_formatFilters.contains(b.format)) {
        return false;
      }
      switch (_statusFilter) {
        case _ReadingStatus.all:
          break;
        case _ReadingStatus.reading:
          if (!(b.isStarted && !b.isFinished)) return false;
        case _ReadingStatus.finished:
          if (!b.isFinished) return false;
        case _ReadingStatus.new_:
          if (b.isStarted) return false;
      }
      if (genreLower != null) {
        if (b.genre == null) return false;
        if (!b.genre!
            .split(',')
            .any((g) => g.trim().toLowerCase() == genreLower)) {
          return false;
        }
      }
      if (seriesLower != null) {
        if (b.seriesName?.toLowerCase() != seriesLower) return false;
      }
      if (q.isNotEmpty) {
        if (!b.displayTitle.toLowerCase().contains(q) &&
            !b.author.toLowerCase().contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

    switch (_sort) {
      case SortMode.recent:
        // [LibraryService.sorted] is recent-first, so only the ascending
        // direction needs work.
        if (!_descending) books = books.reversed.toList();
      case SortMode.added:
        books.sort(
          (a, b) => _descending
              ? b.addedAt.compareTo(a.addedAt)
              : a.addedAt.compareTo(b.addedAt),
        );
      case SortMode.title:
        books.sort(
          (a, b) => _descending
              ? b.displayTitle.toLowerCase().compareTo(
                  a.displayTitle.toLowerCase(),
                )
              : a.displayTitle.toLowerCase().compareTo(
                  b.displayTitle.toLowerCase(),
                ),
        );
    }

    _cacheKey = key;
    _cachedVisibleBooks = books;
    return books;
  }

  void _snack(String message) {
    if (!mounted) return;
    BurrowToast.show(context, message);
  }

  /// Cold-start resume: opens the reader once, on top of the library, with
  /// no hero morph (there is no cover under it yet). The launch candidate was
  /// already existence-checked by the app shell before this screen mounted;
  /// the reader renders its own error state if the file vanishes since.
  Future<void> _openLaunchBook() async {
    final book = widget.openOnLaunch;
    if (book == null || _launchHandled) return;
    _launchHandled = true;
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => ReaderScreen(book: book, library: widget.library),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openBook(Book book, {String? heroTag}) async {
    if (!await File(book.path).exists()) {
      final missing = widget.library.isMissing(book.id);
      _snack(
        missing
            ? '"${book.displayTitle}" is marked Missing — locate or remove it'
            : '"${book.displayTitle}" is no longer on this device',
      );
      return;
    }
    if (!mounted) return;
    try {
      await Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (_) => ReaderScreen(
            book: book,
            library: widget.library,
            heroTag: heroTag,
          ),
        ),
      );
    } on IOException {
      if (mounted) {
        _snack('"${book.displayTitle}" could not be opened');
      }
      return;
    }
    if (mounted) setState(() {});
  }

  Future<void> _openBookInfo(Book book, {String? heroTag}) async {
    // Expanded windows keep the library visible and show the book in a
    // supporting pane. Compact and medium windows keep the pushed route.
    if (MediaQuery.sizeOf(context).width >= kSupportingPaneMinWidth) {
      setState(() => _previewBookId = book.id);
      return;
    }
    await _pushBookInfo(book, heroTag: heroTag);
  }

  Future<void> _pushBookInfo(Book book, {String? heroTag}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BookInfoScreen(
          book: book,
          library: widget.library,
          heroTag: heroTag,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  void _closePreview() {
    if (_previewBookId != null) setState(() => _previewBookId = null);
  }

  Future<void> _pickFile() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['epub', 'txt', 'pdf', 'cbz', 'cbr'],
    );
    if (files.isEmpty) return;
    final paths = files.map((f) => f.path).whereType<String>().toList();
    await _importPaths(paths, openFirst: paths.length == 1);
  }

  /// Scans the remembered folder without re-picking. Asks only when no folder
  /// has been chosen yet (folder scan type without a saved folder).
  Future<void> _scanSavedFolderOrAsk() async {
    var folder = widget.library.settings.scanFolder;
    if (folder.isEmpty) {
      final picked = await widget.pickScanFolder();
      if (picked == null || picked.isEmpty) return;
      folder = picked;
    }
    await _runScan(() => widget.scanFolder(folder, knownPaths: _knownPaths()));
  }

  Future<void> _scanDevice() async {
    final granted = await widget.requestPermission();
    if (!granted) {
      _snack('Storage permission is required to scan the device');
      return;
    }
    await _runScan(() => widget.scanDevice(knownPaths: _knownPaths()));
  }

  /// Runs the scan type chosen in Settings.
  Future<void> _scanPreferred() async {
    switch (widget.library.settings.scanMode) {
      case ScanMode.device:
        await _scanDevice();
      case ScanMode.folder:
        await _scanSavedFolderOrAsk();
    }
  }

  /// Pull-to-refresh is a full-device gesture only: a folder scan would
  /// silently miss books outside the scope, so folder mode disables it.
  Future<void> _onRefresh() => _scanDevice();

  /// Wraps the list in pull-to-refresh only for a full device scan.
  Widget _refreshable(Widget child) {
    if (widget.library.settings.scanMode != ScanMode.device) return child;
    return BurrowRefreshIndicator(onRefresh: _onRefresh, child: child);
  }

  /// Auto-scan on the first open of the session: pick up new files without
  /// the user having to pull-to-refresh. Never opens dialogs — in folder
  /// mode it scans only the remembered folder, and a device rescan is
  /// skipped when permission was denied.
  Future<void> _autoScanOnOpen() async {
    if (!widget.autoScanOnOpen) return;
    if (LibraryScreen._autoScanRan) return;
    // A scan handed off from onboarding already covers this open; starting a
    // second walk would race it and report zero new books.
    if (widget.library.isScanning) return;
    LibraryScreen._autoScanRan = true;

    switch (widget.library.settings.scanMode) {
      case ScanMode.device:
        if (widget.library.books.isEmpty) {
          // Fresh start: prompt for access and populate the library.
          await _scanDevice();
        } else {
          // Quiet rescan; skipped when permission was previously denied.
          if (!await ScanService.hasScanPermission()) return;
          await _runScan(() => widget.scanDevice(knownPaths: _knownPaths()));
        }
      case ScanMode.folder:
        final folder = widget.library.settings.scanFolder;
        if (folder.isNotEmpty) {
          await _runScan(
            () => widget.scanFolder(folder, knownPaths: _knownPaths()),
          );
        }
    }
  }

  Set<String> _knownPaths() => widget.library.books.map((b) => b.path).toSet();

  Future<void> _runScan(Future<List<String>> Function() scan) async {
    // One scan at a time; a second press is a no-op. A background scan from
    // onboarding also counts: running both walks races the import and the
    // slower one reports "Added 0 books".
    if (_busy || widget.library.isScanning) return;
    setState(() {
      _busy = true;
      _fabOpen = false;
      _activeStatus = StatusType.scanning;
      _statusCompleted = 0;
      _statusTotal = 0;
      _statusBookTitle = null;
      _statusResult = null;
    });
    try {
      final (paths, added, failed) = await BookImporter.runScan(
        widget.library,
        scan(),
        onScanComplete: (pathCount) {
          if (!mounted) return;
          setState(() {
            if (pathCount > 0) {
              _activeStatus = StatusType.importing;
              _statusTotal = pathCount;
              _statusCompleted = 0;
            }
          });
        },
        onProgress: (completed, total) {
          if (!mounted) return;
          setState(() {
            _statusCompleted = completed;
            _statusTotal = total;
          });
        },
      );
      if (!mounted) return;
      // Deletions since the last scan move books out of view.
      await widget.library.reconcileMissingFiles();
      if (!mounted) return;
      if (paths.isEmpty || (added.isEmpty && failed == 0)) {
        // Nothing new was found or imported: hide the status banner instead
        // of showing a misleading "Added 0 books" result.
        setState(() {
          _activeStatus = null;
          _statusResult = null;
        });
      } else {
        final msg =
            'Added ${added.length} book${added.length == 1 ? '' : 's'}'
            '${failed > 0 ? ', $failed unreadable' : ''}';
        setState(() {
          _activeStatus = StatusType.completed;
          _statusResult = msg;
        });
        await Future<void>.delayed(const Duration(seconds: 2));
        if (mounted) {
          setState(() {
            _activeStatus = null;
            _statusResult = null;
          });
        }
      }
    } catch (e) {
      debugPrint('Scan failed: $e');
      if (mounted) {
        // Keep the failure on screen with an explicit retry instead of
        // flashing a banner that looks like success. The timer-driven clear
        // used for completion must not run here.
        setState(() {
          _activeStatus = StatusType.failed;
          _statusResult = e is TimeoutException
              ? 'Scan timed out — try a specific folder'
              : 'Scan failed. Please try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importPaths(List<String> paths, {bool openFirst = true}) async {
    if (_importing) return; // Guard against a repeated import action.
    _importing = true;
    try {
      await _importPathsOnce(paths, openFirst: openFirst);
    } finally {
      _importing = false;
    }
  }

  Future<void> _importPathsOnce(
    List<String> paths, {
    bool openFirst = true,
  }) async {
    final errors = <String>[];
    final (added, failed) = await BookImporter.importPaths(
      widget.library,
      paths,
      onFormatError: (e) => errors.add(e.message),
      onError: (_) => errors.add('Could not open file'),
    );
    if (!mounted) return;
    if (openFirst) {
      final toOpen = added.isNotEmpty
          ? added.first
          : paths.length == 1
          ? widget.library.findExistingBook(paths.single)
          : null;
      if (toOpen != null) await _openBook(toOpen);
    }
    if (paths.length > 1) {
      final msg = StringBuffer(
        'Added ${added.length} book${added.length == 1 ? '' : 's'}',
      );
      if (errors.isNotEmpty) {
        msg.write(' (${errors.length} failed)');
      }
      _snack(msg.toString());
    } else if (errors.isNotEmpty) {
      if (added.isEmpty && mounted) {
        BurrowToast.show(
          context,
          errors.first,
          actionLabel: 'Retry',
          onAction: () => _importPaths(paths, openFirst: openFirst),
        );
      } else {
        _snack(errors.first);
      }
    }
  }

  void _runFromFab(Future<void> Function() action) {
    setState(() => _fabOpen = false);
    action().catchError((e) {
      debugPrint('FAB action failed: $e');
    });
  }

  void _showBookActions(Book book) {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        minimum: const EdgeInsets.only(bottom: 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                leading: SizedBox(
                  width: 46,
                  height: 69,
                  child: BookCover(book: book, borderRadius: 10, spine: false),
                ),
                title: Text(
                  book.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: book.author.isEmpty
                    ? null
                    : Text(
                        book.author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
              ),
              const SizedBox(height: 4),
              SheetAction(
                icon: Icons.menu_book_outlined,
                label: 'Read now',
                iconColor: scheme.onSecondaryContainer,
                iconBg: scheme.secondaryContainer,
                onTap: () {
                  Navigator.pop(sheetContext);
                  _openBook(book);
                },
              ),
              SheetAction(
                icon: Icons.edit_outlined,
                label: 'Edit metadata',
                iconColor: scheme.onTertiaryContainer,
                iconBg: scheme.tertiaryContainer,
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showEditMetadataSheet(book);
                },
              ),
              SheetAction(
                icon: Icons.info_outline_rounded,
                label: 'Book details',
                iconColor: scheme.onSurfaceVariant,
                iconBg: scheme.surfaceContainerHighest,
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showBookDetailsSheet(book);
                },
              ),
              SheetAction(
                icon: Icons.collections_bookmark_outlined,
                label: 'Add to collection',
                iconColor: scheme.onPrimaryContainer,
                iconBg: scheme.primaryContainer,
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showAddToCollectionSheet(book);
                },
              ),
              SheetAction(
                icon: Icons.archive_outlined,
                label: 'Archive',
                iconColor: scheme.onSecondaryContainer,
                iconBg: scheme.secondaryContainer,
                onTap: () {
                  Navigator.pop(sheetContext);
                  _archiveBooks([book.id]);
                },
              ),
              SheetAction(
                icon: Icons.delete_outline_rounded,
                label: 'Remove from library',
                iconColor: scheme.onErrorContainer,
                iconBg: scheme.errorContainer,
                labelColor: scheme.error,
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showRemoveBookSheet(book);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showEditMetadataSheet(Book book) {
    final titleController = TextEditingController(text: book.title);
    final authorController = TextEditingController(text: book.author);
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => DisposeOnUnmount(
        onDispose: () {
          titleController.dispose();
          authorController.dispose();
        },
        child: StatefulBuilder(
          builder: (context, setSheetState) => Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              24,
              24,
              MediaQuery.of(sheetContext).viewInsets.bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Edit metadata',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: 'Title',
                    border: OutlineInputBorder(),
                  ),
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setSheetState(() {}),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: authorController,
                  decoration: const InputDecoration(
                    labelText: 'Author',
                    border: OutlineInputBorder(),
                  ),
                  textCapitalization: TextCapitalization.words,
                ),
                const SizedBox(height: 20),
                Row(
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
                        onPressed: titleController.text.trim().isEmpty
                            ? null
                            : () {
                                final newTitle = titleController.text.trim();
                                final newAuthor = authorController.text.trim();
                                widget.library.updateBook(
                                  book.id,
                                  title: newTitle,
                                  author: newAuthor,
                                );
                                Navigator.pop(sheetContext);
                              },
                        child: const Text('Save'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showBookDetailsSheet(Book book) async {
    final file = File(book.path);
    String fileSize;
    try {
      fileSize = formatFileSize(await file.length());
    } catch (_) {
      fileSize = 'Unknown';
    }

    if (!mounted) return;
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        minimum: const EdgeInsets.only(bottom: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: SizedBox(
                width: 46,
                height: 69,
                child: BookCover(book: book, borderRadius: 10, spine: false),
              ),
              title: Text(
                book.displayTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: book.author.isEmpty
                  ? null
                  : Text(
                      book.author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
            ),
            const Divider(indent: 16, endIndent: 16),
            DetailRow(label: 'Format', value: book.format.name.toUpperCase()),
            DetailRow(label: 'File size', value: fileSize),
            if (widget.library.isMissing(book.id))
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 4,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'File missing — moved or deleted',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            DetailRow(label: 'Added', value: formatDate(book.addedAt)),
            if (book.lastReadAt > 0)
              DetailRow(label: 'Last read', value: formatDate(book.lastReadAt)),
            DetailRow(label: 'Progress', value: book.progressLabel),
            DetailRow(label: 'Path', value: book.path, isFile: true),
            if (widget.library.isMissing(book.id))
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.pop(sheetContext);
                          await _locateBook(book);
                        },
                        icon: const Icon(Icons.find_in_page_outlined, size: 20),
                        label: const Text('Locate…'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          _showRemoveBookSheet(book);
                        },
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 20,
                        ),
                        label: const Text('Remove'),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _showRemoveBookSheet(Book book) async {
    bool deleteFile = false;
    final count = await widget.library.countHighlightsForBook(book.id);
    if (!mounted) return;
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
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
              if (count > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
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
                          await widget.library.deleteBookWithFile(
                            book.id,
                            deleteFile: deleteFile,
                          );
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

  /// Books currently selected, in visible order.
  List<Book> get _selectedBooks {
    final ids = _selection.selectedIds;
    return _visibleBooks.where((b) => ids.contains(b.id)).toList();
  }

  void _selectAllVisible() {
    _selection.selectAll(_visibleBooks.map((b) => b.id));
  }

  void _toggleSelection(String id) {
    HapticFeedback.selectionClick();
    _selection.toggle(id);
  }

  void _enterSelection(String id) {
    HapticFeedback.selectionClick();
    _selection.enter(id);
  }

  void _onBookTap(Book book) {
    if (_selection.isSelecting) {
      _toggleSelection(book.id);
    } else {
      _openBookInfo(book, heroTag: 'tile-${book.id}');
    }
  }

  void _onBookLongPress(Book book) {
    if (_selection.isSelecting) {
      _toggleSelection(book.id);
    } else {
      _enterSelection(book.id);
    }
  }

  /// Contextual top pill shown while books are selected. Rendered as a pinned
  /// sliver so it stays below the app bar while the grid/list scrolls beneath.
  Widget _selectionBar() {
    final scheme = Theme.of(context).colorScheme;
    return SliverPersistentHeader(
      pinned: true,
      delegate: _PinnedSelectionBarDelegate(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SizedBox(
            height: 72,
            child: Material(
              color: scheme.primaryContainer,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    IconButton.filledTonal(
                      icon: const Icon(Icons.close_rounded),
                      tooltip: 'Clear selection',
                      onPressed: _selection.clear,
                      constraints: const BoxConstraints(
                        minWidth: kMinTouchTarget,
                        minHeight: kMinTouchTarget,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: motionDuration(
                          context,
                          MotionTokens.standard,
                        ),
                        switchInCurve: MotionTokens.effectsCurve,
                        switchOutCurve: MotionTokens.effectsCurve,
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SizeTransition(
                            sizeFactor: animation,
                            axis: Axis.horizontal,
                            child: child,
                          ),
                        ),
                        child: Text(
                          '${_selection.count} selected',
                          key: ValueKey(_selection.count),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(color: scheme.onPrimaryContainer),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    IconButton.filledTonal(
                      icon: const Icon(Icons.select_all_rounded),
                      tooltip: 'Select all',
                      onPressed: _selectAllVisible,
                      constraints: const BoxConstraints(
                        minWidth: kMinTouchTarget,
                        minHeight: kMinTouchTarget,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Floating bottom action pill shown while books are selected. Slides up
  /// from the bottom on enter and slides back down on exit.
  Widget _selectionToolbar() {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: Material(
            color: scheme.surfaceContainerHigh,
            elevation: 3,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, kMinTouchTarget),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                      ),
                      onPressed: () =>
                          _showAddBooksToCollectionSheet(_selectedBooks),
                      icon: const Icon(Icons.collections_bookmark_outlined),
                      label: const Text('Collect'),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      icon: const Icon(Icons.download_rounded),
                      tooltip: 'Download',
                      onPressed: _downloadSelected,
                      constraints: const BoxConstraints(
                        minWidth: kMinTouchTarget,
                        minHeight: kMinTouchTarget,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.done_all_rounded),
                      tooltip: 'Mark as read',
                      onPressed: _markSelectedRead,
                      constraints: const BoxConstraints(
                        minWidth: kMinTouchTarget,
                        minHeight: kMinTouchTarget,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.archive_outlined),
                      tooltip: 'Archive',
                      onPressed: () =>
                          _archiveBooks(_selectedBooks.map((b) => b.id)),
                      constraints: const BoxConstraints(
                        minWidth: kMinTouchTarget,
                        minHeight: kMinTouchTarget,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded),
                      tooltip: 'Delete',
                      style: IconButton.styleFrom(
                        backgroundColor: scheme.errorContainer,
                        foregroundColor: scheme.onErrorContainer,
                      ),
                      onPressed: () => _showRemoveBooksSheet(_selectedBooks),
                      constraints: const BoxConstraints(
                        minWidth: kMinTouchTarget,
                        minHeight: kMinTouchTarget,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _downloadSelected() {
    if (_selectedBooks.isEmpty) return;
    _snack('Selected books are already available offline');
  }

  Future<void> _markSelectedRead() async {
    final books = _selectedBooks;
    if (books.isEmpty) return;
    for (final book in books) {
      await widget.library.savePosition(
        id: book.id,
        chapter: book.lastChapter,
        offset: book.lastOffset,
        progress: 1,
      );
    }
    if (!mounted) return;
    _selection.clear();
    setState(() {});
    _snack(
      books.length == 1
          ? 'Marked 1 book as read'
          : 'Marked ${books.length} books as read',
    );
  }

  /// Batch confirm sheet mirroring [_showRemoveBookSheet]: one confirm step
  /// for N books, then a single [LibraryService.deleteBooks] call. Errors are
  /// collected, never thrown mid-batch.
  Future<void> _showRemoveBooksSheet(List<Book> books) async {
    if (books.isEmpty) return;
    bool deleteFile = false;
    final ids = [for (final b in books) b.id];
    final counts = await widget.library.highlightCountsForBooks(ids);
    if (!mounted) return;
    final count = counts.values.fold<int>(0, (sum, value) => sum + value);
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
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
                  books.length == 1
                      ? 'Remove "${books.first.displayTitle}"?'
                      : 'Remove ${books.length} books?',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              if (count > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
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
                title: const Text('Also delete files from disk'),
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
                          final (deleted, errors) = await widget.library
                              .deleteBooks(ids, deleteFile: deleteFile);
                          if (!mounted) return;
                          _selection.clear();
                          if (errors.isEmpty) {
                            _snack(
                              'Deleted $deleted book${deleted == 1 ? '' : 's'}',
                            );
                          } else if (deleted == 0) {
                            _snack('${errors.length} of ${ids.length} failed');
                          } else {
                            _snack(
                              'Deleted $deleted of ${ids.length} '
                              '(${errors.length} failed)',
                            );
                          }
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

  /// Batch add-to-collection picker: one tap adds every selected book via a
  /// single [LibraryService.addBooksToCollection] call.
  void _showAddBooksToCollectionSheet(List<Book> books) {
    if (books.isEmpty) return;
    final collections = widget.library.collections;
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        minimum: const EdgeInsets.only(bottom: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
              child: Text(
                books.length == 1
                    ? 'Add "${books.first.displayTitle}" to…'
                    : 'Add ${books.length} books to…',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (collections.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'No collections yet',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              )
            else
              ...collections.map(
                (c) => ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  leading: Icon(
                    Icons.collections_bookmark_outlined,
                    color: scheme.onPrimaryContainer,
                  ),
                  title: Text(c.name),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    final (added, errors) = await widget.library
                        .addBooksToCollection(c.id, [
                          for (final b in books) b.id,
                        ]);
                    if (!mounted) return;
                    _selection.clear();
                    if (errors.isEmpty) {
                      _snack(
                        'Added $added book${added == 1 ? '' : 's'} to "${c.name}"',
                      );
                    } else if (added == 0) {
                      _snack('${errors.length} of ${books.length} failed');
                    } else {
                      _snack(
                        'Added $added of ${books.length} '
                        '(${errors.length} failed)',
                      );
                    }
                  },
                ),
              ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    _showCreateCollectionAndAddBooksSheet(books);
                  },
                  icon: const Icon(Icons.add_rounded, size: 20),
                  label: const Text('Create new collection'),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _showCreateCollectionAndAddBooksSheet(List<Book> books) {
    final controller = TextEditingController();
    final scheme = Theme.of(context).colorScheme;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => DisposeOnUnmount(
        onDispose: controller.dispose,
        child: Dialog(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'New collection',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: controller,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    border: OutlineInputBorder(),
                  ),
                  textCapitalization: TextCapitalization.words,
                  onSubmitted: (_) async {
                    final name = controller.text.trim();
                    if (name.isEmpty) return;
                    final id = await widget.library.createCollection(name);
                    if (id.isNotEmpty) {
                      await widget.library.addBooksToCollection(id, [
                        for (final b in books) b.id,
                      ]);
                    }
                    if (!mounted) return;
                    _selection.clear();
                    _snack('Added ${books.length} books to "$name"');
                    if (dialogContext.mounted) {
                      Navigator.pop(dialogContext);
                    }
                  },
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonal(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () async {
                          final name = controller.text.trim();
                          if (name.isEmpty || !dialogContext.mounted) return;
                          Navigator.pop(dialogContext);
                          final id = await widget.library.createCollection(
                            name,
                          );
                          if (id.isNotEmpty) {
                            await widget.library.addBooksToCollection(id, [
                              for (final b in books) b.id,
                            ]);
                          }
                          if (!mounted) return;
                          _selection.clear();
                          _snack('Added ${books.length} books to "$name"');
                        },
                        child: const Text('Create & add'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _locateBook(Book book) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['epub', 'txt', 'pdf', 'cbz', 'cbr'],
    );
    if (files.isEmpty) return;
    final path = files.map((f) => f.path).whereType<String>().firstOrNull;
    if (path == null) return;
    final relinked = await widget.library.relinkToPath(book.id, path);
    if (!mounted) return;
    _snack(
      relinked != null
          ? 'Re-linked "${book.displayTitle}"'
          : 'Could not link that file',
    );
  }

  Future<void> _removeAllMissing() async {
    final count = await widget.library.removeAllMissing();
    if (!mounted) return;
    _snack('Removed $count missing book${count == 1 ? '' : 's'}');
  }

  void _showAddToCollectionSheet(Book book) {
    final collections = widget.library.collections;
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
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
                  'Add "${book.displayTitle}" to…',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (collections.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'No collections yet',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                )
              else
                ...collections.map(
                  (c) => CollectionPickerTile(
                    collection: c,
                    isInCollection: widget.library.isBookInCollection(
                      c.id,
                      book.id,
                    ),
                    onToggle: () async {
                      final isIn = await widget.library.isBookInCollection(
                        c.id,
                        book.id,
                      );
                      if (isIn) {
                        await widget.library.removeBookFromCollection(
                          c.id,
                          book.id,
                        );
                      } else {
                        await widget.library.addBookToCollection(c.id, book.id);
                      }
                      setSheetState(() {});
                    },
                  ),
                ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      _showCreateCollectionAndAddSheet(book);
                    },
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: const Text('Create new collection'),
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  void _showCreateCollectionAndAddSheet(Book book) {
    final controller = TextEditingController();
    final scheme = Theme.of(context).colorScheme;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => DisposeOnUnmount(
        onDispose: controller.dispose,
        child: Dialog(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'New collection',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: controller,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    border: OutlineInputBorder(),
                  ),
                  textCapitalization: TextCapitalization.words,
                  onSubmitted: (_) async {
                    final name = controller.text.trim();
                    if (name.isNotEmpty) {
                      final id = await widget.library.createCollection(name);
                      if (id.isNotEmpty) {
                        await widget.library.addBookToCollection(id, book.id);
                      }
                      if (dialogContext.mounted) {
                        Navigator.pop(dialogContext);
                      }
                    }
                  },
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonal(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () async {
                          final name = controller.text.trim();
                          if (name.isNotEmpty && dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                            final id = await widget.library.createCollection(
                              name,
                            );
                            if (id.isNotEmpty) {
                              await widget.library.addBookToCollection(
                                id,
                                book.id,
                              );
                            }
                          }
                        },
                        child: const Text('Create & add'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (blockLibraryForOnboardingTest) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Library blocked while testing onboarding',
                textAlign: TextAlign.center,
              ),
              if (widget.onReturnToOnboarding != null) ...[
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () => widget.onReturnToOnboarding?.call(context),
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: const Text('Back to onboarding'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final allBooks = widget.library.activeBooks;
    final books = _visibleBooks;
    final recent =
        (_query.isEmpty &&
            _formatFilters.isEmpty &&
            _statusFilter == _ReadingStatus.all &&
            _genreFilter == null &&
            _seriesFilter == null)
        ? widget.library.mostRecent
        : null;
    final hasLibrary = allBooks.isNotEmpty;

    return DefaultTabController(
      length: 3,
      initialIndex: _tab.index,
      child: PopScope(
        // Back clears the selection or the supporting pane first instead of
        // leaving the screen.
        canPop: !_selection.isSelecting && _previewBookId == null,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_selection.isSelecting) {
            _selection.clear();
          } else {
            _closePreview();
          }
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Read the window class from the ambient MediaQuery, not from this
            // builder's constraints: inside the shell the constraints exclude
            // the rail, and a value captured when the route was created would
            // go stale when a foldable changes size.
            final sizeClass = windowSizeClass(context);
            final workspace = Scaffold(
              body: Stack(
                children: [
                  _refreshable(
                    Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: kWorkspaceMaxWidth,
                        ),
                        child: CustomScrollView(
                          slivers: [
                            BurrowHeader(
                              tab: _tab,
                              showTabs: sizeClass == WindowSizeClass.compact,
                              showMenu: sizeClass == WindowSizeClass.compact,
                              onTabChanged: _selectTab,
                              onStats: () => StatsScreen.show(
                                context,
                                library: widget.library,
                              ),
                              onRemoveAllMissing: _removeAllMissing,
                              missingCount:
                                  widget.library.missingActiveIds.length,
                              archiveCount: widget.library.archivedBooks.length,
                              onArchive: _openArchive,
                              onSettings: () => SettingsScreen.show(
                                context,
                                library: widget.library,
                              ),
                              onSearch: () => setState(() {
                                _searchOpen = !_searchOpen;
                                if (!_searchOpen) {
                                  _query = '';
                                  _searchController.clear();
                                }
                              }),
                            ),
                            if (widget.library.settings.scanMode ==
                                    ScanMode.folder &&
                                widget.library.settings.scanFolder.isNotEmpty)
                              SliverToBoxAdapter(
                                child: _folderScopeNote(context),
                              ),
                            if (widget.library.missingActiveIds.isNotEmpty)
                              SliverToBoxAdapter(child: _missingSnack(context)),
                            if (_selection.isSelecting) _selectionBar(),
                            if (hasLibrary && widget.library.isScanning)
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    20,
                                    0,
                                    20,
                                    0,
                                  ),
                                  child: _ScanningBanner(
                                    library: widget.library,
                                  ),
                                ),
                              ),
                            if (hasLibrary &&
                                widget.library.storageUnavailable &&
                                !_storageBannerDismissed)
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    20,
                                    8,
                                    20,
                                    0,
                                  ),
                                  child: MaterialBanner(
                                    content: const Text(
                                      'Storage unavailable — missing check skipped',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => setState(
                                          () => _storageBannerDismissed = true,
                                        ),
                                        child: const Text('Dismiss'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            if (hasLibrary)
                              ..._tabContent(context, books, recent),
                            if (!hasLibrary)
                              SliverFillRemaining(
                                hasScrollBody: false,
                                child: _busy || widget.library.isScanning
                                    ? const BusyState()
                                    : EmptyState(
                                        onPickFile: _pickFile,
                                        onScan: _scanPreferred,
                                      ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      ignoring: !_fabOpen,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _fabOpen = false),
                        child: TweenAnimationBuilder<double>(
                          tween: Tween<double>(begin: 0, end: _fabOpen ? 1 : 0),
                          duration: motionDuration(
                            context,
                            const Duration(milliseconds: 240),
                          ),
                          curve: Curves.easeOut,
                          builder: (context, strength, _) => strength == 0
                              ? const SizedBox.expand()
                              : Align(
                                  alignment: Alignment.bottomCenter,
                                  child: FractionallySizedBox(
                                    widthFactor: 1,
                                    heightFactor: 0.55,
                                    child: ProgressiveBlur(
                                      maxSigma: 22 * strength,
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: AnimatedSwitcher(
                      duration: motionDuration(
                        context,
                        MotionTokens.emphasized,
                      ),
                      switchInCurve: MotionTokens.spatialCurve,
                      switchOutCurve: MotionTokens.spatialCurve,
                      transitionBuilder: (child, animation) => SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 1),
                          end: Offset.zero,
                        ).animate(animation),
                        child: FadeTransition(opacity: animation, child: child),
                      ),
                      child: _selection.isSelecting
                          ? KeyedSubtree(
                              key: const ValueKey('selection-toolbar'),
                              child: _selectionToolbar(),
                            )
                          : const SizedBox.shrink(
                              key: ValueKey('selection-toolbar-hidden'),
                            ),
                    ),
                  ),
                  if (_activeStatus != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: StatusBanner(
                        status: _activeStatus!,
                        completed: _statusCompleted,
                        total: _statusTotal,
                        bookTitle: _statusBookTitle,
                        result: _statusResult,
                        onRetry: () {
                          setState(() {
                            _activeStatus = null;
                            _statusResult = null;
                          });
                          unawaited(_scanPreferred());
                        },
                        onDismiss: () => setState(() {
                          _activeStatus = null;
                          _statusResult = null;
                        }),
                      ),
                    ),
                  if (_searchOpen) _buildSearchOverlay(context),
                ],
              ),
              floatingActionButton: !_selection.isSelecting && !_searchOpen
                  ? switch (_tab) {
                      LibraryTab.books => _buildFab(context),
                      LibraryTab.collections => _buildCollectionsFab(context),
                      LibraryTab.authors => null,
                    }
                  : null,
            );

            final preview = _previewBook;
            final showPane =
                sizeClass == WindowSizeClass.expanded &&
                MediaQuery.sizeOf(context).width >= kSupportingPaneMinWidth &&
                preview != null;

            final pane = <Widget>[
              if (preview != null && showPane) ...[
                const VerticalDivider(width: 1, thickness: 1),
                SizedBox(
                  width: kSupportingPaneWidth,
                  child: BookSupportingPane(
                    book: preview,
                    onRead: () => _openBook(preview),
                    onDetails: () => _pushBookInfo(preview),
                    onClose: _closePreview,
                  ),
                ),
              ],
            ];

            if (!widget.showRail) {
              if (pane.isEmpty) return workspace;
              return Row(
                children: [
                  Expanded(child: workspace),
                  ...pane,
                ],
              );
            }

            if (sizeClass == WindowSizeClass.compact) return workspace;

            return Scaffold(
              body: Row(
                children: [
                  SafeArea(
                    child: LibraryRail(
                      extended: sizeClass == WindowSizeClass.expanded,
                      selectedTab: _tab,
                      onTabSelected: _selectTab,
                      archiveCount: widget.library.archivedBooks.length,
                      missingCount: widget.library.missingActiveIds.length,
                      onArchive: _openArchive,
                      onRemoveAllMissing: _removeAllMissing,
                      onSettings: () =>
                          SettingsScreen.show(context, library: widget.library),
                    ),
                  ),
                  const VerticalDivider(width: 1, thickness: 1),
                  Expanded(child: workspace),
                  ...pane,
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  void _selectTab(LibraryTab tab) {
    if (_tab != tab) _applyTab(tab);
    widget.tabController?.select(tab);
  }

  void _onExternalTab() {
    final controller = widget.tabController;
    if (!mounted || controller == null || controller.tab == _tab) return;
    _applyTab(controller.tab);
  }

  void _applyTab(LibraryTab tab) {
    if (_selection.isSelecting) _selection.clear();
    setState(() {
      _tab = tab;
      _query = '';
      _searchController.clear();
      _searchOpen = false;
      _fabOpen = false;
      _previewBookId = null;
    });
  }

  List<Widget> _tabContent(
    BuildContext context,
    List<Book> books,
    Book? recent,
  ) {
    return switch (_tab) {
      LibraryTab.books => _libraryContent(context, books, recent),
      LibraryTab.authors => _authorsContent(),
      LibraryTab.collections => _collectionsContent(),
    };
  }

  List<Widget> _libraryContent(
    BuildContext context,
    List<Book> books,
    Book? recent,
  ) {
    return [
      if (recent != null)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          sliver: SliverToBoxAdapter(
            child: ContinueCard(
              book: recent,
              onTap: () => _openBookInfo(recent, heroTag: 'hero-${recent.id}'),
            ),
          ),
        ),
      // The controls stay available even when nothing matches, so the user
      // can change the sort or clear the filters that caused the empty state.
      SliverPadding(
        padding: const EdgeInsets.all(20),
        sliver: SliverToBoxAdapter(
          child: LibraryControlGroup(
            sortKey: _sortChipKey,
            sortLabel: _sortLabel,
            sortIcon: _descending
                ? Icons.arrow_downward_rounded
                : Icons.arrow_upward_rounded,
            onSort: _showSortMenu,
            layoutLabel: _layout == LayoutMode.grid ? 'Grid' : 'List',
            layoutIcon: _layout == LayoutMode.grid
                ? Icons.grid_view_rounded
                : Icons.format_list_bulleted_rounded,
            onLayout: () {
              final next = LayoutMode
                  .values[(_layout.index + 1) % LayoutMode.values.length];
              setState(() => _layout = next);
              widget.library.saveLibraryLayout(next.name);
            },
            filterActiveCount: _activeFilterCount,
            onFilter: () => _showFilterSheet(context),
          ),
        ),
      ),
      if (books.isEmpty)
        const SliverFillRemaining(hasScrollBody: false, child: NoResults())
      else
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: _layout == LayoutMode.grid
              ? SliverLayoutBuilder(
                  builder: (context, constraints) =>
                      _bookGrid(constraints.crossAxisExtent, books),
                )
              : _bookList(books),
        ),
      const SliverPadding(
        padding: EdgeInsets.only(bottom: Burrow.fabClearance),
      ),
    ];
  }

  List<Widget> _authorsContent() {
    final authors = widget.library.uniqueAuthors;
    if (authors.isEmpty) {
      return [
        const SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyTabState(
            icon: Icons.person_outline_rounded,
            message: 'No authors yet',
            detail: 'Books with author metadata will appear here',
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        sliver: SliverList.builder(
          itemCount: authors.length,
          itemBuilder: (context, i) {
            final author = authors[i];
            final count = widget.library.authorBookCount(author);
            return AuthorTile(
              name: author,
              bookCount: count,
              coverPath: widget.library.coverPathForAuthor(author),
              onTap: () => _openAuthorScreen(author),
            );
          },
        ),
      ),
      const SliverPadding(
        padding: EdgeInsets.only(bottom: Burrow.fabClearance),
      ),
    ];
  }

  List<Widget> _collectionsContent() {
    final collections = widget.library.collections;
    final activeBooks = widget.library.activeBooks;
    final readingCount = activeBooks
        .where((b) => b.isStarted && !b.isFinished)
        .length;
    final finishedCount = activeBooks.where((b) => b.isFinished).length;
    final newCount = activeBooks.where((b) => !b.isStarted).length;
    final hasSmartGroups =
        readingCount > 0 || finishedCount > 0 || newCount > 0;
    return [
      if (hasSmartGroups)
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              if (readingCount > 0)
                SmartGroupTile(
                  icon: Icons.auto_stories_outlined,
                  label: 'Reading',
                  count: readingCount,
                  onTap: () => _openSmartGroup('Reading'),
                ),
              if (finishedCount > 0)
                SmartGroupTile(
                  icon: Icons.check_circle_outline_rounded,
                  label: 'Finished',
                  count: finishedCount,
                  onTap: () => _openSmartGroup('Finished'),
                ),
              if (newCount > 0)
                SmartGroupTile(
                  icon: Icons.fiber_new_outlined,
                  label: 'New',
                  count: newCount,
                  onTap: () => _openSmartGroup('New'),
                ),
            ]),
          ),
        ),
      if (collections.isEmpty)
        const SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: EmptyTabState(
                icon: Icons.collections_bookmark_outlined,
                message: 'No collections yet',
                detail:
                    'Use the button below to create one and organize your books',
              ),
            ),
          ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverList.builder(
            itemCount: collections.length,
            itemBuilder: (context, i) {
              final c = collections[i];
              return CollectionTile(
                collection: c,
                library: widget.library,
                onTap: () => _openCollectionScreen(c),
                onLongPress: () => _showCollectionActions(c),
              );
            },
          ),
        ),
      const SliverPadding(
        padding: EdgeInsets.only(bottom: Burrow.fabClearance),
      ),
    ];
  }

  Future<void> _openAuthorScreen(String author) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AuthorScreen(author: author, library: widget.library),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _archiveBooks(Iterable<String> ids) async {
    final list = ids.toList();
    if (list.isEmpty) return;
    final count = await widget.library.archiveBooks(list);
    if (!mounted) return;
    _selection.clear();
    setState(() {});
    BurrowToast.show(
      context,
      count == 1 ? 'Archived 1 book' : 'Archived $count books',
      actionLabel: 'Undo',
      onAction: () => widget.library.restoreBooks(list),
    );
  }

  Future<void> _openArchive() async {
    await ArchiveScreen.show(context, library: widget.library);
    if (mounted) setState(() {});
  }

  Future<void> _openCollectionScreen(db.Collection collection) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            CollectionScreen(collection: collection, library: widget.library),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openSmartGroup(String group) async {
    List<Book> books;
    switch (group) {
      case 'Reading':
        books = widget.library.activeBooks
            .where((b) => b.isStarted && !b.isFinished)
            .toList();
      case 'Finished':
        books = widget.library.activeBooks.where((b) => b.isFinished).toList();
      case 'New':
        books = widget.library.activeBooks.where((b) => !b.isStarted).toList();
      default:
        books = [];
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SmartGroupScreen(
          title: group,
          books: books,
          library: widget.library,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  void _showCreateCollectionSheet() {
    final controller = TextEditingController();
    final scheme = Theme.of(context).colorScheme;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => DisposeOnUnmount(
        onDispose: controller.dispose,
        child: Dialog(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'New collection',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: controller,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    border: OutlineInputBorder(),
                  ),
                  textCapitalization: TextCapitalization.words,
                  onSubmitted: (_) async {
                    final name = controller.text.trim();
                    if (name.isNotEmpty) {
                      await widget.library.createCollection(name);
                      if (dialogContext.mounted) {
                        Navigator.pop(dialogContext);
                      }
                    }
                  },
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonal(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () async {
                          final name = controller.text.trim();
                          if (name.isNotEmpty) {
                            await widget.library.createCollection(name);
                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext);
                            }
                          }
                        },
                        child: const Text('Create'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showCollectionActions(db.Collection collection) {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        minimum: const EdgeInsets.only(bottom: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
              child: Text(
                collection.name,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ),
            SheetAction(
              icon: Icons.edit_outlined,
              label: 'Rename',
              iconColor: scheme.onTertiaryContainer,
              iconBg: scheme.tertiaryContainer,
              onTap: () {
                Navigator.pop(sheetContext);
                _showRenameCollectionSheet(collection);
              },
            ),
            SheetAction(
              icon: Icons.delete_outline_rounded,
              label: 'Delete collection',
              iconColor: scheme.onErrorContainer,
              iconBg: scheme.errorContainer,
              labelColor: scheme.error,
              onTap: () {
                Navigator.pop(sheetContext);
                widget.library.deleteCollection(collection.id);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showRenameCollectionSheet(db.Collection collection) {
    final controller = TextEditingController(text: collection.name);
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => DisposeOnUnmount(
        onDispose: controller.dispose,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            24,
            24,
            24,
            MediaQuery.of(sheetContext).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Rename collection',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  border: OutlineInputBorder(),
                ),
                textCapitalization: TextCapitalization.words,
                onSubmitted: (_) async {
                  final name = controller.text.trim();
                  if (name.isNotEmpty) {
                    await widget.library.renameCollection(collection.id, name);
                    if (sheetContext.mounted) Navigator.pop(sheetContext);
                  }
                },
              ),
              const SizedBox(height: 20),
              Row(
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
                      onPressed: () async {
                        final name = controller.text.trim();
                        if (name.isNotEmpty) {
                          await widget.library.renameCollection(
                            collection.id,
                            name,
                          );
                          if (sheetContext.mounted) Navigator.pop(sheetContext);
                        }
                      },
                      child: const Text('Save'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bookGrid(double width, List<Book> books) {
    return SliverGrid.builder(
      gridDelegate: bookGridDelegate(
        width,
        textScaler: MediaQuery.textScalerOf(context),
      ),
      itemCount: books.length,
      itemBuilder: (context, i) {
        final book = books[i];
        final missing = widget.library.isMissing(book.id);
        final card = BookCard(
          book: book,
          selected: _selection.selectedIds.contains(book.id),
          selecting: _selection.isSelecting,
          onTap: () => _onBookTap(book),
          onLongPress: () => _onBookLongPress(book),
        );
        if (!missing) return card;
        final scheme = Theme.of(context).colorScheme;
        return Stack(
          children: [
            Opacity(opacity: 0.55, child: card),
            Positioned(
              top: 36,
              left: 8,
              child: Chip(
                label: const Text('Missing'),
                backgroundColor: scheme.errorContainer,
                labelStyle: TextStyle(
                  color: scheme.onErrorContainer,
                  fontWeight: FontWeight.w600,
                ),
                side: BorderSide.none,
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _bookList(List<Book> books) {
    return SliverList.builder(
      itemCount: books.length,
      itemBuilder: (context, i) {
        final book = books[i];
        final missing = widget.library.isMissing(book.id);
        final card = BookListCard(
          book: book,
          selected: _selection.selectedIds.contains(book.id),
          selecting: _selection.isSelecting,
          onTap: () => _onBookTap(book),
          onLongPress: () => _onBookLongPress(book),
        );
        if (!missing) return card;
        final scheme = Theme.of(context).colorScheme;
        return Stack(
          children: [
            Opacity(opacity: 0.55, child: card),
            Positioned(
              top: 36,
              left: 8,
              child: Chip(
                label: const Text('Missing'),
                backgroundColor: scheme.errorContainer,
                labelStyle: TextStyle(
                  color: scheme.onErrorContainer,
                  fontWeight: FontWeight.w600,
                ),
                side: BorderSide.none,
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSearchOverlay(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final q = _query.trim().toLowerCase();
    final searchResults = q.isEmpty
        ? <Book>[]
        : widget.library.activeBooks.where((b) {
            return b.displayTitle.toLowerCase().contains(q) ||
                b.author.toLowerCase().contains(q);
          }).toList();

    return Positioned.fill(
      child: GestureDetector(
        onTap: () => setState(() {
          _searchOpen = false;
          _query = '';
          _searchController.clear();
        }),
        child: ColoredBox(
          color: scheme.scrim.withValues(alpha: 0.4),
          child: GestureDetector(
            onTap: () {},
            child: Column(
              children: [
                Material(
                  color: scheme.surface,
                  elevation: 2,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                      child: Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.arrow_back_rounded),
                            tooltip: 'Close search',
                            onPressed: () => setState(() {
                              _searchOpen = false;
                              _query = '';
                              _searchController.clear();
                            }),
                          ),
                          Expanded(
                            child: TextField(
                              controller: _searchController,
                              autofocus: true,
                              onChanged: (v) {
                                if (_selection.isSelecting) {
                                  _selection.clear();
                                }
                                setState(() => _query = v);
                              },
                              style: Theme.of(context).textTheme.bodyLarge,
                              decoration: InputDecoration(
                                hintText: 'Search your burrow',
                                suffixIcon: _query.isNotEmpty
                                    ? IconButton(
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          size: 20,
                                        ),
                                        onPressed: () {
                                          _searchController.clear();
                                          setState(() => _query = '');
                                        },
                                      )
                                    : null,
                                filled: true,
                                fillColor: scheme.surfaceContainerHighest,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                  horizontal: 16,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: Burrow.r(Burrow.shapeLg),
                                  borderSide: BorderSide.none,
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: Burrow.r(Burrow.shapeLg),
                                  borderSide: BorderSide.none,
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: Burrow.r(Burrow.shapeLg),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ColoredBox(
                    color: scheme.surface,
                    child: searchResults.isEmpty
                        ? Center(
                            child: Text(
                              q.isEmpty
                                  ? 'Search by title or author'
                                  : 'No matches for “${_query.trim()}”',
                              style: TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontSize: 16,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  12,
                                  20,
                                  4,
                                ),
                                child: Text(
                                  searchResults.length == 1
                                      ? '1 result'
                                      : '${searchResults.length} results',
                                  style: TextStyle(
                                    fontSize: BurrowType.bodySmall,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: ListView.builder(
                                  padding: const EdgeInsets.only(
                                    top: 4,
                                    bottom: 16,
                                  ),
                                  itemCount: searchResults.length,
                                  itemBuilder: (context, i) {
                                    final book = searchResults[i];
                                    return ListTile(
                                      leading: SizedBox(
                                        width: 36,
                                        height: 54,
                                        child: BookCover(
                                          book: book,
                                          borderRadius: 4,
                                          spine: false,
                                        ),
                                      ),
                                      title: Text(
                                        book.displayTitle,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      subtitle: book.author.isEmpty
                                          ? null
                                          : Text(
                                              book.author,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                      onTap: () {
                                        setState(() {
                                          _searchOpen = false;
                                          _query = '';
                                          _searchController.clear();
                                        });
                                        _openBookInfo(book);
                                      },
                                    );
                                  },
                                ),
                              ),
                            ],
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

  /// Compact pill at the top of the library: "X document(s) missing" with a
  /// View action that opens the missing sheet.
  Widget _missingSnack(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final count = widget.library.missingActiveIds.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      child: Material(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.85),
        borderRadius: Burrow.r(Burrow.shapeSm),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
          child: Row(
            children: [
              Icon(
                Icons.file_present_outlined,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  count == 1
                      ? '1 document missing'
                      : '$count documents missing',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => _showMissingSheet(context),
                child: const Text('View'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Bottom sheet listing the books whose files have vanished. Tapping a
  /// book opens its action sheet (Locate / Remove).
  void _showMissingSheet(BuildContext context) {
    final missing = widget.library.activeBooks
        .where((b) => widget.library.isMissing(b.id))
        .toList();
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          children: [
            Text(
              'Missing documents',
              style: Theme.of(sheetContext).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final book in missing)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.file_present_outlined,
                  color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                ),
                title: Text(book.displayTitle),
                subtitle: Text(book.path, maxLines: 1),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showBookActions(book);
                },
              ),
          ],
        ),
      ),
    );
  }

  /// Small tappable note naming the scoped folder; opens Settings.
  Widget _folderScopeNote(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = widget.library.settings.scanFolder.split('/').last;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: withMinTouchTarget(
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => SettingsScreen.show(context, library: widget.library),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.folder_outlined,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$name only',
                    style: TextStyle(
                      fontSize: BurrowType.bodySmall,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCollectionsFab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FloatingActionButton(
      onPressed: _showCreateCollectionSheet,
      tooltip: 'Create collection',
      backgroundColor: scheme.primaryContainer,
      foregroundColor: scheme.onPrimaryContainer,
      shape: RoundedRectangleBorder(borderRadius: Burrow.r(Burrow.shapeLg)),
      child: const Icon(Icons.add_rounded, size: 28),
    );
  }

  Widget _buildFab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final actions =
        <({IconData icon, String label, VoidCallback onTap})>[
          (
            icon: Icons.upload_file_outlined,
            label: 'Import file',
            onTap: () => _runFromFab(_pickFile),
          ),
          (
            icon: switch (widget.library.settings.scanMode) {
              ScanMode.device => Icons.travel_explore_outlined,
              ScanMode.folder => Icons.folder_open_outlined,
            },
            label: switch (widget.library.settings.scanMode) {
              ScanMode.device => 'Scan device',
              ScanMode.folder => 'Scan folder…',
            },
            onTap: () => _runFromFab(_scanPreferred),
          ),
        ]..sort((a, b) {
          final lengthOrder = b.label.length.compareTo(a.label.length);
          return lengthOrder != 0 ? lengthOrder : a.label.compareTo(b.label);
        });
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (_fabOpen) ...[
          for (var i = 0; i < actions.length; i++) ...[
            FabMenuItem(
              icon: actions[i].icon,
              label: actions[i].label,
              scheme: scheme,
              delay: i * 0.1,
              onTap: actions[i].onTap,
            ),
            if (i < actions.length - 1) const SizedBox(height: 8),
          ],
          const SizedBox(height: 12),
        ],
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: _fabOpen ? 1 : 0),
          duration: motionDuration(context, const Duration(milliseconds: 300)),
          curve: Easing.emphasizedDecelerate,
          builder: (context, t, _) => FloatingActionButton(
            onPressed: _busy
                ? null
                : () => setState(() => _fabOpen = !_fabOpen),
            tooltip: _fabOpen ? 'Close add-book actions' : 'Add book',
            backgroundColor: Color.lerp(
              scheme.primaryContainer,
              scheme.primary,
              t,
            ),
            foregroundColor: Color.lerp(
              scheme.onPrimaryContainer,
              scheme.onPrimary,
              t,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: Burrow.r(Burrow.shapeLg),
            ),
            child: AnimatedRotation(
              turns: _fabOpen ? 0.125 : 0,
              duration: motionDuration(
                context,
                const Duration(milliseconds: 300),
              ),
              curve: Easing.emphasizedDecelerate,
              child: const Icon(Icons.add_rounded, size: 28),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shows scan progress when a background scan (from onboarding) is running.
class _ScanningBanner extends StatelessWidget {
  const _ScanningBanner({required this.library});

  final LibraryService library;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = library.scanTotal;
    final imported = library.scanImported;
    final hasProgress = total > 0;

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(Burrow.shapeSm + 4),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: scheme.primary,
              value: hasProgress ? imported / total : null,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              hasProgress
                  ? 'Importing books… $imported / $total'
                  : 'Scanning for books…',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pins the selection action bar below the app bar while books are selected,
/// so the actions stay reachable while the grid/list scrolls beneath them.
///
/// The [backgroundColor] (the page surface) hides scrolling content behind
/// the pill's transparent corner/padding gaps.
class _PinnedSelectionBarDelegate extends SliverPersistentHeaderDelegate {
  _PinnedSelectionBarDelegate({required this.child});

  final Widget child;

  /// Top padding (8) + pill height (72).
  static const double _extent = 80;

  @override
  double get minExtent => _extent;

  @override
  double get maxExtent => _extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Align(alignment: Alignment.topCenter, child: child);
  }

  @override
  bool shouldRebuild(covariant _PinnedSelectionBarDelegate oldDelegate) {
    return child != oldDelegate.child;
  }
}
