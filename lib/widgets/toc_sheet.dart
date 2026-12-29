import 'dart:async';

import 'package:flutter/material.dart';
import '../theme/burrow_tokens.dart';
import 'package:pdfrx/pdfrx.dart' show PdfOutlineNode;

import '../db/database.dart' as db;
import '../models/highlight_palette.dart';
import '../models/reader_settings.dart';
import '../models/document.dart';
import '../services/paginator.dart';

/// The Notes tab's data and callbacks.
class HighlightTab {
  const HighlightTab({
    required this.highlights,
    required this.onJump,
    required this.onNoteChanged,
    required this.onColorChanged,
    required this.onDelete,
    required this.onRestore,
    required this.locatorLabel,
    required this.canJump,
    required this.onExport,
  });

  final List<db.HighlightRow> highlights;
  final void Function(db.HighlightRow) onJump;
  final void Function(db.HighlightRow, String note) onNoteChanged;
  final void Function(db.HighlightRow, int color) onColorChanged;
  final void Function(db.HighlightRow) onDelete;
  final Future<db.HighlightRow?> Function(db.HighlightRow) onRestore;
  final String Function(db.HighlightRow) locatorLabel;
  final bool Function(db.HighlightRow) canJump;
  final VoidCallback onExport;
}

/// Bottom sheet with tabbed Contents | Bookmarks view.
/// Tapping a chapter jumps to it; tapping a bookmark jumps to its position.
abstract final class TocSheet {
  static Future<void> show(
    BuildContext context, {
    required ReaderSettings settings,
    required List<Chapter> chapters,
    required List<Paginator> paginators,
    List<bool>? readiness,
    required int currentIndex,
    required ValueChanged<int> onJump,
    required List<db.Bookmark> bookmarks,
    required ValueChanged<db.Bookmark> onDeleteBookmark,
    required HighlightTab highlightTab,
  }) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _TocSheetContent(
        settings: settings,
        chapters: chapters,
        paginators: paginators,
        readiness: readiness,
        currentIndex: currentIndex,
        onJump: onJump,
        bookmarks: bookmarks,
        onDeleteBookmark: onDeleteBookmark,
        highlightTab: highlightTab,
      ),
    );
  }

  static Future<void> showPdf(
    BuildContext context, {
    required ReaderSettings settings,
    required List<PdfOutlineNode> outline,
    required int currentPage,
    required ValueChanged<int> onJump,
    required List<db.Bookmark> bookmarks,
    required ValueChanged<db.Bookmark> onDeleteBookmark,
    required HighlightTab highlightTab,
  }) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _TocSheetContent.pdf(
        settings: settings,
        outline: outline,
        currentPage: currentPage,
        onJump: onJump,
        bookmarks: bookmarks,
        onDeleteBookmark: onDeleteBookmark,
        highlightTab: highlightTab,
      ),
    );
  }
}

class _TocSheetContent extends StatefulWidget {
  const _TocSheetContent({
    required this.settings,
    required this.chapters,
    required this.paginators,
    this.readiness,
    required this.currentIndex,
    required this.onJump,
    required this.bookmarks,
    required this.onDeleteBookmark,
    required this.highlightTab,
  }) : outline = const [],
       currentPage = 0,
       onJumpPdf = null,
       isPdf = false;

  const _TocSheetContent.pdf({
    required this.settings,
    required this.outline,
    required this.currentPage,
    required ValueChanged<int> onJump,
    required this.bookmarks,
    required this.onDeleteBookmark,
    required this.highlightTab,
  }) : chapters = const [],
       paginators = const [],
       readiness = null,
       currentIndex = 0,
       onJumpPdf = onJump,
       onJump = null,
       isPdf = true;

  final ReaderSettings settings;
  final List<Chapter> chapters;
  final List<Paginator> paginators;

  /// `true` for chapters whose paginator is a real layout; `null` means all
  /// entries are real. Chapters still being laid out show a `…` count.
  final List<bool>? readiness;
  final int currentIndex;
  final ValueChanged<int>? onJumpPdf;
  final bool isPdf;
  final List<PdfOutlineNode> outline;
  final int currentPage;
  final ValueChanged<int>? onJump;
  final List<db.Bookmark> bookmarks;
  final ValueChanged<db.Bookmark> onDeleteBookmark;
  final HighlightTab highlightTab;

  @override
  State<_TocSheetContent> createState() => _TocSheetContentState();
}

class _TocSheetContentState extends State<_TocSheetContent>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late final ValueNotifier<int> _notesCount;

  // Decided when the sheet opens. A count that drops to zero while the sheet
  // is open (deleting the last note) keeps its tab so Undo stays reachable;
  // the tab disappears the next time the sheet is opened.
  late final bool _showBookmarks;
  late final bool _showNotes;

  /// Bounds of the visible sheet, used to tell backdrop taps from sheet taps.
  final _sheetKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _showBookmarks = widget.bookmarks.isNotEmpty;
    _showNotes = widget.highlightTab.highlights.isNotEmpty;
    _tabController = TabController(
      length: 1 + (_showBookmarks ? 1 : 0) + (_showNotes ? 1 : 0),
      vsync: this,
    );
    _notesCount = ValueNotifier(widget.highlightTab.highlights.length);
  }

  @override
  void dispose() {
    _notesCount.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Widget _notesTab() => ValueListenableBuilder<int>(
    valueListenable: _notesCount,
    builder: (context, count, _) => Tab(text: 'Notes $count'),
  );

  /// Tabs in the same order as their TabBarView children. The first tab
  /// (Outline/Contents) is always present; empty Bookmarks/Notes are omitted
  /// for this sheet's lifetime.
  List<Widget> _tabs(String firstLabel) {
    final tabs = <Widget>[Tab(text: firstLabel)];
    if (_showBookmarks) tabs.add(const Tab(text: 'Bookmarks'));
    if (_showNotes) tabs.add(_notesTab());
    return tabs;
  }

  /// Splice these into the sheet's own Column: Expanded needs the bounded
  /// height the sheet gives its direct children, not a nested Column.
  List<Widget> _tabbed(
    ReaderTheme theme,
    List<Widget> tabs,
    List<Widget> views,
  ) => [
    TabBar(
      controller: _tabController,
      labelColor: readerColorScheme(theme).primary,
      unselectedLabelColor: theme.muted,
      indicatorColor: readerColorScheme(theme).primary,
      tabs: tabs,
    ),
    const Divider(height: 1),
    Expanded(
      child: TabBarView(controller: _tabController, children: views),
    ),
  ];

  /// The modal sheet's transparent Material spans the whole screen and eats
  /// taps meant for the barrier. A translucent target over the full area
  /// checks each tap against the visible sheet's bounds and dismisses only
  /// taps that land on the shaded backdrop.
  Widget _withBackdrop(Widget sheet) => Stack(
    fit: StackFit.expand,
    alignment: Alignment.bottomCenter,
    children: [
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTapUp: (details) {
            final renderObject = _sheetKey.currentContext?.findRenderObject();
            if (renderObject is! RenderBox) return;
            final rect =
                renderObject.localToGlobal(Offset.zero) & renderObject.size;
            if (!rect.contains(details.globalPosition)) {
              Navigator.of(context).pop();
            }
          },
        ),
      ),
      sheet,
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = widget.settings.colors;

    // PDF mode: show outline + bookmarks.
    if (widget.isPdf) {
      return _withBackdrop(
        DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.3,
          maxChildSize: 0.9,
          builder: (context, scrollController) {
            return Container(
              key: _sheetKey,
              decoration: BoxDecoration(
                color: readerColorScheme(theme).surfaceContainerLow,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 8),
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: theme.muted.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  ..._tabbed(theme, _tabs('Outline'), [
                    _PdfOutlineList(
                      outline: widget.outline,
                      currentPage: widget.currentPage,
                      theme: theme,
                      scrollController: scrollController,
                      onJump: (pageNumber) {
                        Navigator.of(context).pop();
                        widget.onJumpPdf?.call(pageNumber);
                      },
                    ),
                    if (_showBookmarks)
                      _BookmarksList(
                        bookmarks: widget.bookmarks,
                        chapters: const [],
                        theme: theme,
                        scrollController: scrollController,
                        onJump: (pageNumber) {
                          Navigator.of(context).pop();
                          widget.onJumpPdf?.call(pageNumber);
                        },
                        onDelete: widget.onDeleteBookmark,
                      ),
                    if (_showNotes)
                      _HighlightsList(
                        tab: widget.highlightTab,
                        count: _notesCount,
                        theme: theme,
                        scrollController: scrollController,
                      ),
                  ]),
                ],
              ),
            );
          },
        ),
      );
    }

    // Reflowable mode: chapters + bookmarks.
    final titled = <(int index, Chapter chapter)>[];
    for (var i = 0; i < widget.chapters.length; i++) {
      if (widget.chapters[i].title.isNotEmpty) {
        titled.add((i, widget.chapters[i]));
      }
    }

    return _withBackdrop(
      DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.3,
        maxChildSize: 0.9,
        builder: (context, scrollController) {
          return Container(
            key: _sheetKey,
            decoration: BoxDecoration(
              color: readerColorScheme(theme).surfaceContainerLow,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(20),
              ),
            ),
            child: Column(
              children: [
                // Drag handle.
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 8),
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: theme.muted.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                // Tab bar and content.
                ..._tabbed(theme, _tabs('Contents'), [
                  // Contents tab.
                  _ContentsList(
                    titled: titled,
                    paginators: widget.paginators,
                    readiness: widget.readiness,
                    currentIndex: widget.currentIndex,
                    theme: theme,
                    scrollController: scrollController,
                    onJump: (chapterIndex) {
                      Navigator.of(context).pop();
                      widget.onJump?.call(chapterIndex);
                    },
                  ),
                  // Bookmarks tab.
                  if (_showBookmarks)
                    _BookmarksList(
                      bookmarks: widget.bookmarks,
                      chapters: widget.chapters,
                      theme: theme,
                      scrollController: scrollController,
                      onJump: (chapterIndex) {
                        Navigator.of(context).pop();
                        widget.onJump?.call(chapterIndex);
                      },
                      onDelete: widget.onDeleteBookmark,
                    ),
                  if (_showNotes)
                    _HighlightsList(
                      tab: widget.highlightTab,
                      count: _notesCount,
                      theme: theme,
                      scrollController: scrollController,
                    ),
                ]),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _PdfOutlineList extends StatelessWidget {
  const _PdfOutlineList({
    required this.outline,
    required this.currentPage,
    required this.theme,
    required this.scrollController,
    required this.onJump,
  });

  final List<PdfOutlineNode> outline;
  final int currentPage;
  final ReaderTheme theme;
  final ScrollController scrollController;
  final ValueChanged<int> onJump;

  @override
  Widget build(BuildContext context) {
    if (outline.isEmpty) {
      return Center(
        child: Text(
          'No outline available',
          style: TextStyle(color: theme.muted, fontSize: BurrowType.bodyMedium),
        ),
      );
    }

    // Flatten the outline tree into a list of (title, pageNumber, depth).
    final items = <(String title, int pageNumber, int depth)>[];
    void flatten(List<PdfOutlineNode> nodes, int depth) {
      for (final node in nodes) {
        final pageNumber = node.dest?.pageNumber ?? 0;
        if (pageNumber > 0) {
          items.add((node.title, pageNumber, depth));
        }
        flatten(node.children, depth + 1);
      }
    }

    flatten(outline, 0);

    return ListView.builder(
      controller: scrollController,
      itemCount: items.length,
      itemBuilder: (context, i) {
        final (title, pageNumber, depth) = items[i];
        final isCurrent = pageNumber == currentPage;
        return InkWell(
          onTap: () => onJump(pageNumber),
          child: Container(
            padding: EdgeInsets.only(
              left: 20.0 + depth * 20,
              right: 20,
              top: 12,
              bottom: 12,
            ),
            color: isCurrent ? theme.accent.withValues(alpha: 0.12) : null,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: BurrowType.bodyMedium,
                      fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400,
                      color: isCurrent ? theme.accent : theme.text,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Text(
                    'p. $pageNumber',
                    style: TextStyle(fontSize: BurrowType.bodySmall, color: theme.muted),
                  ),
                ),
                if (isCurrent)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Icon(
                      Icons.arrow_forward_ios,
                      size: 14,
                      color: theme.accent,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ContentsList extends StatelessWidget {
  const _ContentsList({
    required this.titled,
    required this.paginators,
    this.readiness,
    required this.currentIndex,
    required this.theme,
    required this.scrollController,
    required this.onJump,
  });

  final List<(int index, Chapter chapter)> titled;
  final List<Paginator> paginators;
  final List<bool>? readiness;
  final int currentIndex;
  final ReaderTheme theme;
  final ScrollController scrollController;
  final ValueChanged<int> onJump;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      controller: scrollController,
      itemCount: titled.length,
      itemBuilder: (context, i) {
        final (chapterIndex, chapter) = titled[i];
        final isCurrent = chapterIndex == currentIndex;
        final title = chapter.title;
        final ready =
            readiness == null ||
            (chapterIndex < readiness!.length && readiness![chapterIndex]);
        final pageCount = ready && chapterIndex < paginators.length
            ? paginators[chapterIndex].pages.length
            : 0;
        return InkWell(
          onTap: () => onJump(chapterIndex),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            color: isCurrent ? theme.accent.withValues(alpha: 0.12) : null,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400,
                      color: isCurrent ? theme.accent : theme.text,
                    ),
                  ),
                ),
                if (ready && pageCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Text(
                      '$pageCount pages',
                      style: TextStyle(fontSize: BurrowType.bodySmall, color: theme.muted),
                    ),
                  )
                else if (!ready)
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Text(
                      '…',
                      style: TextStyle(fontSize: BurrowType.bodySmall, color: theme.muted),
                    ),
                  ),
                if (isCurrent)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Icon(
                      Icons.arrow_forward_ios,
                      size: 14,
                      color: theme.accent,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _BookmarksList extends StatelessWidget {
  const _BookmarksList({
    required this.bookmarks,
    required this.chapters,
    required this.theme,
    required this.scrollController,
    required this.onJump,
    required this.onDelete,
  });

  final List<db.Bookmark> bookmarks;
  final List<Chapter> chapters;
  final ReaderTheme theme;
  final ScrollController scrollController;
  final ValueChanged<int> onJump;
  final ValueChanged<db.Bookmark> onDelete;

  @override
  Widget build(BuildContext context) {
    if (bookmarks.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'No bookmarks yet.\nTap the bookmark icon in the reader to add one.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: BurrowType.bodyMedium, color: theme.muted),
          ),
        ),
      );
    }

    return ListView.builder(
      controller: scrollController,
      itemCount: bookmarks.length,
      itemBuilder: (context, i) {
        final bm = bookmarks[i];
        final chapterTitle = bm.chapter < chapters.length
            ? chapters[bm.chapter].title
            : '';
        return Dismissible(
          key: ValueKey(bm.id),
          direction: DismissDirection.endToStart,
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 20),
            color: Theme.of(context).colorScheme.error,
            child: const Icon(Icons.delete, color: Colors.white),
          ),
          onDismissed: (_) => onDelete(bm),
          child: InkWell(
            // No pop here: the onJump callbacks own the single pop (the same
            // contract as the contents and outline lists). Popping here as
            // well double-pops past the sheet onto the reader itself.
            onTap: () => onJump(bm.chapter),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (chapterTitle.isNotEmpty)
                    Text(
                      chapterTitle,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: theme.accent,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    bm.snippet,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: BurrowType.bodyMedium, color: theme.text),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HighlightsList extends StatefulWidget {
  const _HighlightsList({
    required this.tab,
    required this.count,
    required this.theme,
    required this.scrollController,
  });

  final HighlightTab tab;
  final ValueNotifier<int> count;
  final ReaderTheme theme;
  final ScrollController scrollController;

  @override
  State<_HighlightsList> createState() => _HighlightsListState();
}

class _HighlightsListState extends State<_HighlightsList>
    with AutomaticKeepAliveClientMixin<_HighlightsList> {
  late List<db.HighlightRow> _items;
  db.HighlightRow? _lastDeleted;
  Timer? _undoTimer;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _items = _sorted(widget.tab.highlights);
    widget.count.value = _items.length;
  }

  @override
  void dispose() {
    _undoTimer?.cancel();
    super.dispose();
  }

  List<db.HighlightRow> _sorted(Iterable<db.HighlightRow> rows) {
    final list = List<db.HighlightRow>.of(rows);
    list.sort((a, b) {
      final page = (a.page ?? 0).compareTo(b.page ?? 0);
      if (page != 0) return page;
      final chapter = (a.chapter ?? 0).compareTo(b.chapter ?? 0);
      if (chapter != 0) return chapter;
      return (a.startOffset ?? 0).compareTo(b.startOffset ?? 0);
    });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = widget.theme;
    if (_items.isEmpty) {
      return _frame(
        theme,
        Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'No highlights yet.',
                  style: TextStyle(
                    color: theme.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Select text while reading to keep a quote.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.muted, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return _frame(
      theme,
      ListView.separated(
        controller: widget.scrollController,
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemCount: _items.length,
        separatorBuilder: (_, _) =>
            Divider(height: 1, color: theme.muted.withValues(alpha: 0.15)),
        itemBuilder: (context, index) {
          final row = _items[index];
          final canJump = widget.tab.canJump(row);
          final locator = canJump
              ? widget.tab.locatorLabel(row)
              : 'Location unavailable';
          final color = isUnderlineHighlight(row.color)
              ? theme.accent
              : kHighlightColors[row.color.clamp(0, kHighlightColorCount - 1)];

          return Material(
            color: Colors.transparent,
            child: ListTile(
              onTap: canJump ? () => widget.tab.onJump(row) : null,
              leading: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              title: Text(
                row.quote,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: theme.text, fontSize: BurrowType.bodyMedium),
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (row.note.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        row.note,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: theme.muted, fontSize: BurrowType.bodySmall),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '$locator · ${_date(row.createdAt)}',
                      style: TextStyle(color: theme.muted, fontSize: BurrowType.labelSmall),
                    ),
                  ),
                ],
              ),
              trailing: PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert),
                onSelected: (value) {
                  switch (value) {
                    case 'edit':
                      _editNote(row);
                    case 'color':
                      _pickColor(row);
                    case 'delete':
                      _delete(row);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit note')),
                  PopupMenuItem(value: 'color', child: Text('Change colour')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _editNote(db.HighlightRow row) async {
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

    widget.tab.onNoteChanged(row, note);
    setState(() {
      final index = _items.indexWhere((item) => item.id == row.id);
      if (index >= 0) _items[index] = _items[index].copyWith(note: note);
    });
  }

  Future<void> _pickColor(db.HighlightRow row) async {
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Highlight colour'),
        children: [
          for (var i = 0; i < kHighlightColorCount; i++)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, i),
              child: Row(
                children: [
                  Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: kHighlightColors[i],
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(kHighlightColorNames[i])),
                  if (row.color == i) const Icon(Icons.check, size: 18),
                ],
              ),
            ),
        ],
      ),
    );
    if (selected == null || !mounted) return;

    widget.tab.onColorChanged(row, selected);
    setState(() {
      final index = _items.indexWhere((item) => item.id == row.id);
      if (index >= 0) _items[index] = _items[index].copyWith(color: selected);
    });
  }

  void _delete(db.HighlightRow row) {
    setState(() {
      _items.removeWhere((item) => item.id == row.id);
      _lastDeleted = row;
    });
    widget.count.value = _items.length;
    widget.tab.onDelete(row);

    _undoTimer?.cancel();
    _undoTimer = Timer(const Duration(seconds: 6), () {
      if (mounted && _lastDeleted?.id == row.id) {
        setState(() => _lastDeleted = null);
      }
    });
  }

  Widget _frame(ReaderTheme theme, Widget child) => Column(
    children: [
      Row(
        children: [
          const Spacer(),
          PopupMenuButton<String>(
            tooltip: 'Export highlights',
            icon: const Icon(Icons.ios_share),
            enabled: _items.isNotEmpty,
            onSelected: (_) => widget.tab.onExport(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'export', child: Text('Export highlights')),
            ],
          ),
        ],
      ),
      if (_lastDeleted != null) _undoBanner(theme),
      Expanded(child: child),
    ],
  );

  Widget _undoBanner(ReaderTheme theme) => Material(
    color: theme.accent.withValues(alpha: 0.12),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Highlight deleted',
              style: TextStyle(color: theme.text, fontSize: 13),
            ),
          ),
          TextButton(onPressed: _undo, child: const Text('Undo')),
        ],
      ),
    ),
  );

  Future<void> _undo() async {
    final row = _lastDeleted;
    if (row == null) return;
    final restored = await widget.tab.onRestore(row);
    if (!mounted || restored == null) return;

    _undoTimer?.cancel();
    setState(() {
      _lastDeleted = null;
      _items = _sorted([..._items, restored]);
    });
    widget.count.value = _items.length;
  }

  String _date(int ms) => DateTime.fromMillisecondsSinceEpoch(
    ms,
  ).toIso8601String().split('T').first;
}
