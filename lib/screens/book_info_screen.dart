import 'dart:io';
import 'dart:ui' show ImageFilter, TileMode;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../db/database.dart' as db;
import '../models/book.dart';
import '../services/library_service.dart';
import '../services/metadata_api_service.dart';
import '../utils/book_title.dart';
import '../utils/date_format.dart';
import '../theme/component_tokens.dart';
import '../widgets/book_cover.dart';
import '../widgets/dispose_on_unmount.dart';
import '../widgets/library_control_button.dart';
import '../widgets/library_sheet_widgets.dart';
import '../widgets/linear_progress_indicator.dart';
import '../widgets/press_morph.dart';
import '../widgets/progressive_blur.dart';
import 'author_screen.dart';
import 'collection_screen.dart';
import 'edit_book_screen.dart';
import 'metadata_fetch_screen.dart';
import 'reader_screen.dart';
import 'series_screen.dart';

/// Full-screen document info shown when the user taps a book in the library.
class BookInfoScreen extends StatefulWidget {
  const BookInfoScreen({
    super.key,
    required this.book,
    required this.library,
    this.heroTag,
  });

  final Book book;
  final LibraryService library;
  final String? heroTag;

  @override
  State<BookInfoScreen> createState() => _BookInfoScreenState();
}

class _BookInfoScreenState extends State<BookInfoScreen>
    with SingleTickerProviderStateMixin {
  static const _sectionCount = 6;
  static const _sectionDurationMs = 300;
  static const _sectionStaggerMs = 40;
  static const _staggerDuration = Duration(
    milliseconds: _sectionDurationMs + _sectionStaggerMs * (_sectionCount - 1),
  );
  static const _bottomBarReserve = 112.0;

  late final AnimationController _reveal;
  bool _revealStarted = false;

  List<db.Collection> _collections = [];
  bool _addCollectionSheetOpen = false;
  bool _bookMenuOpen = false;

  Book get _book => widget.library.bookById(widget.book.id) ?? widget.book;

  @override
  void initState() {
    super.initState();
    _reveal = AnimationController(vsync: this, duration: _staggerDuration);
    _loadCollections();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_revealStarted) return;
    _revealStarted = true;
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
      _reveal.value = 1;
    } else {
      _reveal.forward();
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  Future<void> _loadCollections() async {
    final collections = await widget.library.getCollectionsForBook(
      widget.book.id,
    );
    if (!mounted) return;
    setState(() => _collections = collections);
  }

  Future<void> _fetchOnlineMetadata() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MetadataFetchScreen(
          book: _book,
          onSelected: (meta) => _applyMetadata(meta),
        ),
      ),
    );
  }

  Future<void> _applyMetadata(ApiBookMetadata result) async {
    try {
      final book = _book;

      await widget.library.updateBook(
        book.id,
        title: result.title,
        author: result.author,
        description: result.description,
        genre: result.genre,
        seriesName: result.seriesName,
        seriesIndex: result.seriesIndex,
        publisher: result.publisher,
        isbn: result.isbn,
        language: result.language,
        publicationDate: result.publicationDate,
        replaceSeries: result.seriesName != null || result.seriesIndex != null,
      );

      if (result.coverUrl != null) {
        final bytes = await MetadataApiService.downloadCover(result.coverUrl!);
        if (bytes != null && bytes.isNotEmpty && mounted) {
          await widget.library.setCoverIfMissing(book, bytes);
        }
      }

      if (!mounted) return;
      _showMessage('Metadata applied');
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      _showMessage('Failed to apply metadata: $e');
    }
  }

  Future<void> _openReader() async {
    final book = _book;
    final library = widget.library;
    if (!await File(book.path).exists()) {
      if (!mounted) return;
      final missing = library.isMissing(book.id);
      _showMessage(
        missing
            ? '"${book.displayTitle}" is marked Missing — locate or remove it'
            : '"${book.displayTitle}" is no longer on this device',
      );
      return;
    }
    if (!mounted) return;
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ReaderScreen(book: book, library: library, heroTag: widget.heroTag),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _markFinished() async {
    final book = _book;
    await widget.library.savePosition(
      id: book.id,
      chapter: book.lastChapter,
      offset: book.lastOffset,
      progress: 1,
    );
    if (!mounted) return;
    setState(() {});
    _showMessage('Marked as finished');
  }

  Future<void> _resetProgress() async {
    await widget.library.resetProgress(_book.id);
    if (!mounted) return;
    setState(() {});
    _showMessage('Progress reset');
  }

  Future<void> _shareBook() async {
    try {
      await SharePlus.instance.share(ShareParams(files: [XFile(_book.path)]));
    } catch (_) {
      if (!mounted) return;
      _showMessage('Could not share this file');
    }
  }

  Future<void> _showBookMenu(BuildContext anchorContext) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    final box = anchorContext.findRenderObject() as RenderBox?;
    if (overlay == null || box == null) return;
    final offset = box.localToGlobal(Offset.zero, ancestor: overlay);
    setState(() => _bookMenuOpen = true);
    final _BookMenuAction? action;
    try {
      action = await showMenu<_BookMenuAction>(
        context: context,
        position: RelativeRect.fromRect(
          Rect.fromLTWH(offset.dx, offset.dy, box.size.width, box.size.height),
          Offset.zero & overlay.size,
        ),
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        items: const [
          PopupMenuItem(
            value: _BookMenuAction.finished,
            child: _MenuItem(
              icon: Icons.done_all_rounded,
              label: 'Mark as finished',
            ),
          ),
          PopupMenuItem(
            value: _BookMenuAction.reset,
            child: _MenuItem(
              icon: Icons.restart_alt_rounded,
              label: 'Reset progress',
            ),
          ),
          PopupMenuItem(
            value: _BookMenuAction.share,
            child: _MenuItem(icon: Icons.share_outlined, label: 'Share'),
          ),
        ],
      );
    } finally {
      if (mounted) setState(() => _bookMenuOpen = false);
    }
    if (!mounted) return;
    switch (action) {
      case _BookMenuAction.finished:
        await _markFinished();
      case _BookMenuAction.reset:
        await _resetProgress();
      case _BookMenuAction.share:
        await _shareBook();
      case null:
        break;
    }
  }

  Future<void> _showAddToCollectionSheet() async {
    if (_addCollectionSheetOpen) return;
    final book = _book;
    final collections = widget.library.collections;
    final scheme = Theme.of(context).colorScheme;
    setState(() => _addCollectionSheetOpen = true);
    try {
      await showModalBottomSheet<void>(
        context: context,
        builder: (sheetContext) => StatefulBuilder(
          builder: (context, setSheetState) => SafeArea(
            minimum: const EdgeInsets.only(bottom: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(24, 20, 24, 8),
                  child: Text(
                    'Add to collection',
                    textAlign: TextAlign.start,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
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
                    (collection) => CollectionPickerTile(
                      collection: collection,
                      isInCollection: widget.library.isBookInCollection(
                        collection.id,
                        book.id,
                      ),
                      onToggle: () async {
                        final isIn = await widget.library.isBookInCollection(
                          collection.id,
                          book.id,
                        );
                        if (isIn) {
                          await widget.library.removeBookFromCollection(
                            collection.id,
                            book.id,
                          );
                        } else {
                          await widget.library.addBookToCollection(
                            collection.id,
                            book.id,
                          );
                        }
                        if (sheetContext.mounted) setSheetState(() {});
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
                        _createCollectionAndAdd();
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
    } finally {
      if (mounted) setState(() => _addCollectionSheetOpen = false);
    }
    if (!mounted) return;
    await _loadCollections();
  }

  Future<void> _createCollectionAndAdd() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => DisposeOnUnmount(
        onDispose: controller.dispose,
        child: AlertDialog(
          title: const Text('New collection'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Name',
              border: OutlineInputBorder(),
            ),
            textCapitalization: TextCapitalization.words,
            onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, controller.text.trim()),
              child: const Text('Create & add'),
            ),
          ],
        ),
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    final id = await widget.library.createCollection(name);
    if (id.isEmpty) return;
    await widget.library.addBookToCollection(id, _book.id);
    if (!mounted) return;
    await _loadCollections();
    if (!mounted) return;
    _showMessage('Added to "$name"');
  }

  void _showMessage(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final book = _book;
    final parsedTitle = _parseDisplayTitle(book.displayTitle);
    final file = File(book.path);
    final fileSize = file.existsSync()
        ? _formatFileSize(file.lengthSync())
        : 'Unknown';
    final added = book.addedAt > 0 ? formatShortDate(book.addedAt) : '—';
    final lastRead = book.lastReadAt > 0
        ? formatShortDate(book.lastReadAt)
        : null;
    final heroTag = widget.heroTag ?? 'tile-${book.id}';

    return Scaffold(
      backgroundColor: scheme.surface,
      body: Stack(
        children: [
          CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: _StaggeredReveal(
                  controller: _reveal,
                  index: 0,
                  child: _HeaderSection(
                    book: book,
                    topInset: MediaQuery.paddingOf(context).top,
                    heroTag: heroTag,
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: _StaggeredReveal(
                  controller: _reveal,
                  index: 1,
                  child: _TitleBlock(
                    book: book,
                    parsed: parsedTitle,
                    onAuthorTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => AuthorScreen(
                          author: book.author,
                          library: widget.library,
                        ),
                      ),
                    ),
                    onSeriesTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SeriesScreen(
                          series: book.seriesName!,
                          library: widget.library,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: _StaggeredReveal(
                  controller: _reveal,
                  index: 2,
                  child: _FormatProgressSection(book: book),
                ),
              ),
              SliverToBoxAdapter(
                child: _StaggeredReveal(
                  controller: _reveal,
                  index: 3,
                  child: _StatCards(
                    fileSize: fileSize,
                    added: added,
                    lastRead: lastRead,
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: _StaggeredReveal(
                  controller: _reveal,
                  index: 4,
                  child: _FileLocationTile(path: book.path),
                ),
              ),
              SliverToBoxAdapter(
                child: _StaggeredReveal(
                  controller: _reveal,
                  index: 5,
                  child: _CollectionsSection(
                    collections: _collections,
                    addActive: _addCollectionSheetOpen,
                    onOpenCollection: (collection) =>
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => CollectionScreen(
                              collection: collection,
                              library: widget.library,
                            ),
                          ),
                        ),
                    onAdd: _showAddToCollectionSheet,
                  ),
                ),
              ),
              const SliverToBoxAdapter(
                child: SizedBox(height: _bottomBarReserve),
              ),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _BottomBar(
              book: book,
              onRead: _openReader,
              onMenu: _showBookMenu,
              menuActive: _bookMenuOpen,
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: _TopBar(
                  onBack: () => Navigator.of(context).pop(),
                  onDownload: _fetchOnlineMetadata,
                  onEdit: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            EditBookScreen(book: book, library: widget.library),
                      ),
                    );
                    if (mounted) setState(() {});
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _BookMenuAction { finished, reset, share }

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.onBack,
    required this.onDownload,
    required this.onEdit,
  });

  final VoidCallback onBack;
  final VoidCallback onDownload;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _GlassIconButton(
          icon: Icons.arrow_back_rounded,
          tooltip: 'Back',
          onTap: onBack,
        ),
        const Spacer(),
        Wrap(
          spacing: BurrowComponents.libraryControlGap,
          children: [
            LibraryControlButton(
              icon: Icons.cloud_download_outlined,
              corners: const BorderRadius.only(
                topLeft: Radius.circular(BurrowComponents.libraryControlPill),
                bottomLeft: Radius.circular(
                  BurrowComponents.libraryControlPill,
                ),
                topRight: Radius.circular(BurrowComponents.libraryControlTight),
                bottomRight: Radius.circular(
                  BurrowComponents.libraryControlTight,
                ),
              ),
              onTap: onDownload,
              semanticsLabel: 'Fetch metadata online',
            ),
            LibraryControlButton(
              icon: Icons.edit_outlined,
              corners: const BorderRadius.only(
                topLeft: Radius.circular(BurrowComponents.libraryControlTight),
                bottomLeft: Radius.circular(
                  BurrowComponents.libraryControlTight,
                ),
                topRight: Radius.circular(BurrowComponents.libraryControlPill),
                bottomRight: Radius.circular(
                  BurrowComponents.libraryControlPill,
                ),
              ),
              onTap: onEdit,
              semanticsLabel: 'Edit metadata',
            ),
          ],
        ),
      ],
    );
  }
}

class _GlassIconButton extends StatelessWidget {
  const _GlassIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: 44,
        height: 44,
        child: PressMorphSurface(
          onTap: onTap,
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.75),
          restShape: const CircleBorder(),
          builder: (context, shape, pressed) =>
              Icon(icon, size: 20, color: scheme.onSurface),
        ),
      ),
    );
  }
}

class _HeaderSection extends StatelessWidget {
  const _HeaderSection({
    required this.book,
    required this.topInset,
    required this.heroTag,
  });

  final Book book;
  final double topInset;
  final String heroTag;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final coverPath = book.coverPath;
    final hasCover = coverPath != null && File(coverPath).existsSync();

    return SizedBox(
      height: topInset + 360,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: scheme.surfaceContainer),
            if (hasCover) ...[
              Positioned.fill(
                child: ClipRect(
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(
                      sigmaX: 40,
                      sigmaY: 40,
                      tileMode: TileMode.mirror,
                    ),
                    child: Transform.scale(
                      scale: 1.3,
                      child: Image.file(
                        File(coverPath),
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (_, _, _) =>
                            ColoredBox(color: scheme.surfaceContainer),
                      ),
                    ),
                  ),
                ),
              ),
              ColoredBox(color: Colors.black.withValues(alpha: 0.55)),
            ],
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.6, 1],
                  colors: [Colors.transparent, scheme.surface],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.only(top: topInset + 55, bottom: 20),
              child: Center(
                child: SizedBox(
                  width: 190,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: scheme.shadow.withValues(alpha: 0.38),
                          blurRadius: 24,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: Hero(
                      tag: heroTag,
                      child: BookCover(book: book, borderRadius: 24),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TitleBlock extends StatelessWidget {
  const _TitleBlock({
    required this.book,
    required this.parsed,
    required this.onAuthorTap,
    required this.onSeriesTap,
  });

  final Book book;
  final _ParsedTitle parsed;
  final VoidCallback onAuthorTap;
  final VoidCallback onSeriesTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final seriesName = book.seriesName?.trim() ?? '';
    final hasSeries = seriesName.isNotEmpty;
    final year = parsed.year;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            parsed.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              height: 1.2,
            ),
          ),
          if (book.author.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            InkWell(
              onTap: onAuthorTap,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  book.author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  semanticsLabel: 'Books by ${book.author}',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
          if (hasSeries || year != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                if (hasSeries)
                  Flexible(
                    child: _SeriesLink(
                      label: book.seriesIndex != null
                          ? '$seriesName #${book.seriesIndex}'
                          : seriesName,
                      onTap: onSeriesTap,
                    ),
                  ),
                if (hasSeries && year != null) ...[
                  const SizedBox(width: 4),
                  Text(
                    '· $year',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ] else if (year != null)
                  Text(
                    year,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ],
          if (parsed.tags.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final tag in parsed.tags) _TagChip(label: tag)],
            ),
          ],
        ],
      ),
    );
  }
}

class _SeriesLink extends StatelessWidget {
  const _SeriesLink({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: scheme.primary),
          ],
        ),
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Center(
        widthFactor: 1,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _FormatProgressSection extends StatelessWidget {
  const _FormatProgressSection({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final percent = (book.progress.clamp(0.0, 1.0) * 100).round();
    final pageProgress = _pageProgressFor(book);
    final status = pageProgress != null
        ? '$percent% · page ${pageProgress.page} of ${pageProgress.total}'
        : '$percent% read';

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                height: 28,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: scheme.tertiaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  book.format.name.toUpperCase(),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onTertiaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          BurrowLinearProgressIndicator(
            value: book.progress.clamp(0.0, 1.0),
            height: 34,
            strokeWidth: 7.8,
            waveAmplitude: 8.5,
            ensureMinWave: true,
            gap: 4,
            stopSize: 0,
            color: scheme.primary,
            trackColor: scheme.primary.withValues(alpha: 0.35),
            animate: false,
            semanticsLabel: 'Reading progress',
          ),
        ],
      ),
    );
  }
}

class _StatCards extends StatelessWidget {
  const _StatCards({
    required this.fileSize,
    required this.added,
    required this.lastRead,
  });

  final String fileSize;
  final String added;
  final String? lastRead;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _StatCard(
                icon: Icons.album_outlined,
                value: fileSize,
                label: 'File size',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _StatCard(
                icon: Icons.calendar_today_outlined,
                value: added,
                label: 'Added',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _StatCard(
                icon: Icons.schedule_rounded,
                value: lastRead ?? '—',
                label: 'Last read',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 96),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Icon(icon, size: 22, color: scheme.primary),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FileLocationTile extends StatefulWidget {
  const _FileLocationTile({required this.path});

  final String path;

  @override
  State<_FileLocationTile> createState() => _FileLocationTileState();
}

class _FileLocationTileState extends State<_FileLocationTile> {
  bool _expanded = false;

  Future<void> _copyPath() async {
    await Clipboard.setData(ClipboardData(text: widget.path));
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(const SnackBar(content: Text('File path copied')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: Material(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              child: SizedBox(
                height: 56,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Icon(
                        Icons.folder_outlined,
                        size: 22,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'File location',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Icon(
                        _expanded
                            ? Icons.expand_less_rounded
                            : Icons.chevron_right_rounded,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _expanded
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 8, 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: SelectableText(
                              widget.path,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                height: 1.4,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            tooltip: 'Copy path',
                            onPressed: _copyPath,
                            icon: const Icon(Icons.copy_rounded, size: 20),
                          ),
                        ],
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}

class _CollectionsSection extends StatelessWidget {
  const _CollectionsSection({
    required this.collections,
    required this.onOpenCollection,
    required this.onAdd,
    this.addActive = false,
  });

  final List<db.Collection> collections;
  final ValueChanged<db.Collection> onOpenCollection;
  final VoidCallback onAdd;
  final bool addActive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Collections',
            style: theme.textTheme.labelLarge?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final collection in collections)
                SizedBox(
                  height: 40,
                  child: Semantics(
                    button: true,
                    selected: true,
                    label: collection.name,
                    excludeSemantics: true,
                    child: PressMorphSurface(
                      onTap: () => onOpenCollection(collection),
                      active: true,
                      color: scheme.primaryContainer,
                      restShape: const StadiumBorder(),
                      builder: (context, shape, pressed) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.check,
                              size: 18,
                              color: scheme.onPrimaryContainer,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              collection.name,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: scheme.onPrimaryContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              SizedBox(
                height: 40,
                child: Semantics(
                  button: true,
                  label: '+ Add',
                  excludeSemantics: true,
                  child: PressMorphSurface(
                    onTap: onAdd,
                    active: addActive,
                    color: scheme.surface,
                    restShape: StadiumBorder(
                      side: BorderSide(color: scheme.outlineVariant),
                    ),
                    builder: (context, shape, pressed) => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '+ Add',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: scheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.book,
    required this.onRead,
    required this.onMenu,
    this.menuActive = false,
  });

  final Book book;
  final VoidCallback onRead;
  final ValueChanged<BuildContext> onMenu;
  final bool menuActive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = book.isFinished
        ? 'Read again'
        : book.progress <= 0
        ? 'Start reading'
        : 'Continue';

    return Stack(
      children: [
        Positioned.fill(
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                const IgnorePointer(
                  child: ProgressiveBlur(
                    maxSigma: 16,
                    direction: ProgressiveBlurDirection.bottomToTop,
                  ),
                ),
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [
                          scheme.surface.withValues(alpha: 0.80),
                          scheme.surface.withValues(alpha: 0.35),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SafeArea(
          top: false,
          minimum: const EdgeInsets.only(bottom: 28),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 28, 16, 0),
            child: Row(
              children: [
                Expanded(
                  flex: 1,
                  child: Builder(
                    builder: (anchorContext) => SizedBox(
                      height: 56,
                      child: _BottomBarSegment(
                        onTap: () => onMenu(anchorContext),
                        tooltip: 'More actions',
                        semanticsLabel: 'More actions',
                        color: scheme.secondaryContainer,
                        foreground: scheme.onSecondaryContainer,
                        restShape: const RoundedRectangleBorder(
                          borderRadius: BorderRadiusDirectional.only(
                            topStart: Radius.circular(28),
                            bottomStart: Radius.circular(28),
                            topEnd: Radius.circular(6),
                            bottomEnd: Radius.circular(6),
                          ),
                        ),
                        active: menuActive,
                        child: const Center(
                          child: Icon(Icons.more_vert_rounded, size: 24),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: BurrowComponents.libraryControlGap),
                Expanded(
                  flex: 4,
                  child: SizedBox(
                    height: 56,
                    child: _BottomBarSegment(
                      onTap: onRead,
                      semanticsLabel: label,
                      color: scheme.primary,
                      foreground: scheme.onPrimary,
                      restShape: const RoundedRectangleBorder(
                        borderRadius: BorderRadiusDirectional.only(
                          topStart: Radius.circular(6),
                          bottomStart: Radius.circular(6),
                          topEnd: Radius.circular(28),
                          bottomEnd: Radius.circular(28),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.menu_book_rounded, size: 20),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: scheme.onPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _BottomBarSegment extends StatelessWidget {
  const _BottomBarSegment({
    required this.onTap,
    required this.semanticsLabel,
    required this.color,
    required this.foreground,
    required this.restShape,
    required this.child,
    this.tooltip,
    this.active = false,
  });

  final VoidCallback onTap;
  final String semanticsLabel;
  final Color color;
  final Color foreground;
  final OutlinedBorder restShape;
  final Widget child;
  final String? tooltip;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final segment = Semantics(
      button: true,
      label: semanticsLabel,
      excludeSemantics: true,
      child: PressMorphSurface(
        onTap: onTap,
        active: active,
        color: color,
        restShape: restShape,
        builder: (context, shape, pressed) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: IconTheme.merge(
            data: IconThemeData(color: foreground),
            child: DefaultTextStyle.merge(
              style: TextStyle(color: foreground),
              child: child,
            ),
          ),
        ),
      ),
    );
    final message = tooltip;
    return message == null
        ? segment
        : Tooltip(message: message, child: segment);
  }
}

class _MenuItem extends StatelessWidget {
  const _MenuItem({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 12),
        Flexible(
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}

class _StaggeredReveal extends StatelessWidget {
  const _StaggeredReveal({
    required this.controller,
    required this.index,
    required this.child,
  });

  final AnimationController controller;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final totalMs =
        _BookInfoScreenState._sectionDurationMs +
        _BookInfoScreenState._sectionStaggerMs *
            (_BookInfoScreenState._sectionCount - 1);
    final startMs = index * _BookInfoScreenState._sectionStaggerMs;
    final animation = controller.drive(
      CurveTween(
        curve: Interval(
          startMs / totalMs,
          (startMs + _BookInfoScreenState._sectionDurationMs) / totalMs,
          curve: Curves.easeOutCubic,
        ),
      ),
    );
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final t = animation.value;
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 12 * (1 - t)),
            child: child,
          ),
        );
      },
    );
  }
}

class _ParsedTitle {
  const _ParsedTitle({
    required this.title,
    required this.year,
    required this.tags,
  });

  final String title;
  final String? year;
  final List<String> tags;
}

final RegExp _yearRe = RegExp(r'\b((?:19|20)\d{2})\b');
final RegExp _trailingGlueRe = RegExp(r'[\s\-–—:|]+$');
final RegExp _tagGlueRe = RegExp(r'^[\s\-–—:|]+|[\s\-–—:|]+$');

/// Display-only title cleanup. Strips trailing parenthesised groups, including
/// a final group cut off before its closing bracket, then pulls a four-digit
/// year out of the stripped parts. The stored title and filename are untouched.
_ParsedTitle _parseDisplayTitle(String raw) {
  var remaining = raw.trim();
  final stripped = <String>[];

  while (remaining.isNotEmpty) {
    final text = remaining.trimRight();
    if (text.endsWith(')')) {
      var depth = 0;
      var open = -1;
      for (var i = text.length - 1; i >= 0; i--) {
        final char = text[i];
        if (char == ')') {
          depth++;
        } else if (char == '(') {
          depth--;
          if (depth == 0) {
            open = i;
            break;
          }
        }
      }
      if (open < 0) break;
      final tag = text.substring(open + 1, text.length - 1).trim();
      if (tag.isNotEmpty) stripped.insert(0, tag);
      remaining = text.substring(0, open).trimRight();
      continue;
    }

    final open = text.lastIndexOf('(');
    if (open >= 0 && !text.substring(open).contains(')')) {
      final tag = text.substring(open + 1).trim();
      if (tag.isNotEmpty) stripped.insert(0, tag);
      remaining = text.substring(0, open).trimRight();
      continue;
    }
    break;
  }

  String? year;
  final tags = <String>[];
  for (final tag in stripped) {
    var value = tag;
    final match = _yearRe.firstMatch(value);
    if (match != null) {
      year ??= match.group(1);
      value = (value.substring(0, match.start) + value.substring(match.end))
          .replaceAll(_tagGlueRe, '')
          .trim();
    }
    if (value.isNotEmpty) tags.add(value);
  }

  var title = remaining.replaceAll(_trailingGlueRe, '').trim();
  if (title.isEmpty) title = raw.trim();
  return _ParsedTitle(title: title, year: year, tags: tags);
}

({int page, int total})? _pageProgressFor(Book book) {
  if (book.progress <= 0 || book.progress > 1) return null;
  if (book.format != BookFormat.cbz &&
      book.format != BookFormat.cbr &&
      book.format != BookFormat.pdf) {
    return null;
  }
  if (book.lastChapter <= 0) return null;
  final page = book.lastChapter + 1;
  final total = (page / book.progress).round();
  if (total < page || total > 100000) return null;
  return (page: page, total: total);
}
