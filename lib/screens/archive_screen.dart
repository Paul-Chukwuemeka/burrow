import 'dart:io';

import 'package:flutter/material.dart';

import '../controllers/book_selection.dart';
import '../models/book.dart';
import '../services/library_service.dart';
import '../theme/burrow_tokens.dart';
import '../utils/book_title.dart';
import '../widgets/book_card.dart';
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

  List<Book> get _books => widget.library.archivedBooks;

  @override
  void initState() {
    super.initState();
    _selection.addListener(_onSelectionChanged);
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

  @override
  Widget build(BuildContext context) {
    final books = _books;
    return Scaffold(
      appBar: AppBar(
        leading: _selection.isSelecting
            ? IconButton(
                icon: const Icon(Icons.close_rounded),
                tooltip: 'Clear selection',
                onPressed: _selection.clear,
              )
            : null,
        title: Text(
          _selection.isSelecting ? '${_selection.count} selected' : 'Archive',
        ),
        actions: [
          if (_selection.isSelecting) ...[
            IconButton(
              icon: const Icon(Icons.select_all_rounded),
              tooltip: 'Select all',
              onPressed: () => _selection.selectAll(books.map((b) => b.id)),
            ),
            IconButton(
              icon: const Icon(Icons.restore_rounded),
              tooltip: 'Restore',
              onPressed: () => _restore(_selection.selectedIds),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded),
              tooltip: 'Delete permanently',
              onPressed: () => _delete(_selection.selectedIds),
            ),
          ],
        ],
      ),
      body: books.isEmpty
          ? const _EmptyArchive()
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(
                20,
                8,
                20,
                Burrow.fabClearance,
              ),
              itemCount: books.length,
              itemBuilder: (context, index) {
                final book = books[index];
                return BookListCard(
                  book: book,
                  selected: _selection.selectedIds.contains(book.id),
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
