import 'dart:io';

import 'package:flutter/material.dart';

import '../controllers/book_selection.dart';
import '../models/book.dart';
import '../models/library_enums.dart';
import '../services/library_service.dart';
import '../theme/breakpoints.dart';
import '../theme/burrow_tokens.dart';
import '../theme/motion.dart';
import '../theme/touch_target.dart';
import '../utils/book_title.dart';
import '../widgets/book_card.dart';
import '../widgets/library_control_button.dart';
import '../widgets/library_filter_widgets.dart';
import '../widgets/library_state_widgets.dart';
import '../widgets/sort_popup.dart';
import '../widgets/toast.dart';
import 'reader_screen.dart';

/// Lists archived books and offers restore and permanent-delete actions.
///
/// Tapping a book opens it in the reader; management actions live behind
/// long-press selection.
class ArchiveScreen extends StatefulWidget {
  const ArchiveScreen({super.key, required this.library});

  final LibraryService library;

  static Future<void> show(
    BuildContext context, {
    required LibraryService library,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => ArchiveScreen(library: library)),
    );
  }

  @override
  State<ArchiveScreen> createState() => _ArchiveScreenState();
}

class _ArchiveScreenState extends State<ArchiveScreen> {
  final _selection = BookSelection();
  final GlobalKey _sortChipKey = GlobalKey();

  SortMode _sort = SortMode.recent;
  bool _descending = true;
  Set<BookFormat> _formatFilters = {};
  ReadingStatus _statusFilter = ReadingStatus.all;
  String? _genreFilter;
  String? _seriesFilter;

  List<Book> get _books => widget.library.archivedBooks;

  @override
  void initState() {
    super.initState();
    _selection.addListener(_onSelectionChanged);
    _loadFilters();
  }

  @override
  void dispose() {
    _selection
      ..removeListener(_onSelectionChanged)
      ..dispose();
    super.dispose();
  }

  void _onSelectionChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadFilters() async {
    final data = await widget.library.loadArchiveFilters();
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
        _statusFilter = ReadingStatus.values.firstWhere(
          (e) => e.name == statusName,
          orElse: () => ReadingStatus.all,
        );
      }
      _genreFilter = data['genre'] as String?;
      _seriesFilter = data['series'] as String?;
      final formatNames = data['formats'] as List<dynamic>?;
      if (formatNames != null) {
        _formatFilters = {
          for (final f in formatNames)
            for (final match in BookFormat.values.where((e) => e.name == f))
              match,
        };
      }
    });
  }

  void _saveFilters() {
    widget.library.saveArchiveFilters(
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
    if (_statusFilter != ReadingStatus.all) count++;
    if (_genreFilter != null) count++;
    if (_seriesFilter != null) count++;
    return count;
  }

  Future<void> _showFilterSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      builder: (context) => FilterSheet(
        statusFilter: _statusFilter,
        genreFilter: _genreFilter,
        seriesFilter: _seriesFilter,
        formatFilters: _formatFilters,
        books: _books,
        onStatusChanged: (s) {
          _onFilterChanged(() => _statusFilter = s);
        },
        onGenreChanged: (g) => _onFilterChanged(() => _genreFilter = g),
        onSeriesChanged: (s) => _onFilterChanged(() => _seriesFilter = s),
        onFormatsChanged: (f) =>
            _onFilterChanged(() => _formatFilters = Set.of(f)),
        onClearAll: () => _onFilterChanged(() {
          _statusFilter = ReadingStatus.all;
          _genreFilter = null;
          _seriesFilter = null;
          _formatFilters = {};
        }),
      ),
    );
  }

  void _onFilterChanged(VoidCallback change) {
    if (_selection.isSelecting) _selection.clear();
    setState(change);
    _saveFilters();
  }

  List<Book> get _visibleBooks {
    final genreLower = _genreFilter?.toLowerCase();
    final seriesLower = _seriesFilter?.toLowerCase();
    var books = _books.where((b) {
      if (_formatFilters.isNotEmpty && !_formatFilters.contains(b.format)) {
        return false;
      }
      switch (_statusFilter) {
        case ReadingStatus.all:
          break;
        case ReadingStatus.reading:
          if (!(b.isStarted && !b.isFinished)) return false;
        case ReadingStatus.finished:
          if (!b.isFinished) return false;
        case ReadingStatus.new_:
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
      return true;
    }).toList();

    switch (_sort) {
      case SortMode.recent:
        int recentCompare(Book a, Book b) {
          if ((a.lastReadAt > 0) != (b.lastReadAt > 0)) {
            return a.lastReadAt > 0 ? -1 : 1;
          }
          final read = b.lastReadAt.compareTo(a.lastReadAt);
          return read != 0 ? read : b.addedAt.compareTo(a.addedAt);
        }

        books.sort(
          (a, b) => _descending ? recentCompare(a, b) : recentCompare(b, a),
        );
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
    return books;
  }

  void _snack(String message) {
    if (!mounted) return;
    BurrowToast.show(context, message);
  }

  Future<void> _restore(Iterable<String> ids) async {
    final count = await widget.library.restoreBooks(ids);
    _selection.clear();
    if (!mounted) return;
    setState(() {});
    _snack(count == 1 ? 'Restored 1 book' : 'Restored $count books');
  }

  Future<void> _delete(Iterable<String> ids) async {
    final list = ids.toList();
    if (list.isEmpty) return;
    var deleteFile = false;
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              title: Text(
                list.length == 1
                    ? 'Delete this book permanently?'
                    : 'Delete ${list.length} books permanently?',
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'The book will be removed from the archive. This cannot be '
                    'undone.',
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: deleteFile,
                    onChanged: (v) =>
                        setDialogState(() => deleteFile = v ?? false),
                    title: const Text('Also delete files from disk'),
                    controlAffinity: ListTileControlAffinity.leading,
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                    foregroundColor: Theme.of(context).colorScheme.onError,
                  ),
                  child: const Text('Delete'),
                ),
              ],
            ),
          ),
        ) ??
        false;
    if (!confirmed) return;
    final (deleted, errors) = await widget.library.deleteBooks(
      list,
      deleteFile: deleteFile,
    );
    _selection.clear();
    if (!mounted) return;
    setState(() {});
    if (errors.isNotEmpty) {
      _snack('Deleted $deleted; ${errors.length} failed');
    } else {
      _snack(deleted == 1 ? 'Deleted 1 book' : 'Deleted $deleted books');
    }
  }

  /// Mirrors the library's open flow: missing files never reach the reader.
  ///
  /// The existence check is synchronous because widget tests drive tap
  /// handlers inside a fake-async zone where a real `await exists()` never
  /// completes.
  Future<void> _openBook(Book book) async {
    if (!File(book.path).existsSync()) {
      _snack('"${book.displayTitle}" is no longer on this device');
      return;
    }
    if (!mounted) return;
    try {
      await Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (_) => ReaderScreen(book: book, library: widget.library),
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

  /// Floating action button group shown while books are selected, matching
  /// the main library's selection toolbar.
  Widget _selectionToolbar() {
    final scheme = Theme.of(context).colorScheme;
    final sizeClass = windowSizeClass(context);
    final actionSize = selectionActionSize(sizeClass);
    final actionIconSize = selectionActionIconSize(sizeClass);
    final actionGap = selectionActionGap(sizeClass);
    final actionConstraints = BoxConstraints(
      minWidth: actionSize,
      minHeight: actionSize,
    );
    final visible = _visibleBooks;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Semantics(
              container: true,
              label: 'Selection actions',
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton.filledTonal(
                    icon: const Icon(Icons.close_rounded),
                    iconSize: actionIconSize,
                    tooltip: 'Cancel selection',
                    onPressed: _selection.clear,
                    constraints: actionConstraints,
                  ),
                  SizedBox(width: actionGap),
                  IconButton(
                    icon: const Icon(Icons.select_all_rounded),
                    iconSize: actionIconSize,
                    tooltip: 'Select all',
                    onPressed: () =>
                        _selection.selectAll(visible.map((b) => b.id)),
                    constraints: actionConstraints,
                  ),
                  SizedBox(width: actionGap),
                  IconButton(
                    icon: const Icon(Icons.restore_rounded),
                    iconSize: actionIconSize,
                    tooltip: 'Restore',
                    onPressed: () => _restore(_selection.selectedIds),
                    constraints: actionConstraints,
                  ),
                  SizedBox(width: actionGap),
                  IconButton(
                    icon: const Icon(Icons.delete_outline_rounded),
                    iconSize: actionIconSize,
                    tooltip: 'Delete permanently',
                    style: IconButton.styleFrom(
                      backgroundColor: scheme.errorContainer,
                      foregroundColor: scheme.onErrorContainer,
                    ),
                    onPressed: () => _delete(_selection.selectedIds),
                    constraints: actionConstraints,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final books = _books;
    final visible = books.isEmpty ? const <Book>[] : _visibleBooks;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _selection.isSelecting ? '${_selection.count} selected' : 'Archive',
        ),
      ),
      body: Stack(
        children: [
          if (books.isEmpty)
            const _EmptyArchive()
          else
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: LibraryControlGroup(
                      sortKey: _sortChipKey,
                      sortLabel: _sortLabelFor(_sort),
                      sortIcon: _descending
                          ? Icons.arrow_downward_rounded
                          : Icons.arrow_upward_rounded,
                      onSort: _showSortMenu,
                      filterActiveCount: _activeFilterCount,
                      onFilter: _showFilterSheet,
                    ),
                  ),
                ),
                Expanded(
                  child: visible.isEmpty
                      ? const NoResults()
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(
                            20,
                            0,
                            20,
                            Burrow.fabClearance,
                          ),
                          itemCount: visible.length,
                          itemBuilder: (context, index) {
                            final book = visible[index];
                            return BookListCard(
                              key: ValueKey(book.id),
                              book: book,
                              selected: _selection.selectedIds.contains(
                                book.id,
                              ),
                              onTap: () {
                                if (_selection.isSelecting) {
                                  _selection.toggle(book.id);
                                } else {
                                  _openBook(book);
                                }
                              },
                              onLongPress: () {
                                if (_selection.isSelecting) {
                                  _selection.toggle(book.id);
                                } else {
                                  _selection.enter(book.id);
                                }
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: AnimatedSwitcher(
              duration: motionDuration(context, MotionTokens.emphasized),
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
        ],
      ),
    );
  }
}

class _EmptyArchive extends StatelessWidget {
  const _EmptyArchive();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.archive_outlined,
            size: 48,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            'No archived books',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            'Long-press a book in the library to select and archive it.',
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
