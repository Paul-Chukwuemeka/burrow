import 'dart:io';

import 'package:flutter/material.dart';

import '../models/async_phase.dart';
import '../models/book.dart';
import '../services/metadata_api_service.dart';
import '../theme/burrow_tokens.dart';
import '../utils/book_title.dart';

/// Builds the auto-fetch search query from the book's own data.
///
/// Prefers a normalized ISBN, otherwise uses the cleaned display title with
/// series prefixes removed and the author appended in `First Last` order.
/// Never uses the raw store-filename title, which is full of search-hostile
/// cruft, and never changes the book's saved title.
String? buildAutoMetadataQuery(Book book) {
  final isbn = MetadataApiService.normalizeIsbn(book.isbn);
  if (isbn != null) return isbn;

  final cleanTitle = _stripSeriesPrefix(book.displayTitle.trim());
  final author = displayAuthorName(book.author);
  if (cleanTitle.isNotEmpty) {
    return author.isEmpty ? cleanTitle : '$cleanTitle $author';
  }

  final rawTitle = book.title.trim();
  if (rawTitle.isEmpty) return null;
  return author.isEmpty ? rawTitle : '$rawTitle $author';
}

/// Removes leading series labels such as `Darktower 4 - ` or `Series #2: `.
String _stripSeriesPrefix(String title) {
  final match = RegExp(
    r'^(.+?)\s+#?\d+(?:\.\d+)?\s*[-–—:]\s*(.+)$',
  ).firstMatch(title);
  if (match == null) return title;
  final rest = match.group(2)!.trim();
  return rest.isEmpty ? title : rest;
}

/// Screen for fetching book metadata from online APIs.
///
/// Auto-fetches based on the book's existing data on open, allows manual
/// searching, and opens a preview where the user chooses which fields to
/// overwrite.
class MetadataFetchScreen extends StatefulWidget {
  const MetadataFetchScreen({
    super.key,
    required this.book,
    required this.onSelected,
    this.search,
  });

  final Book book;

  /// Called when the user applies the fields chosen in a result preview.
  final ValueChanged<ApiBookMetadata> onSelected;

  /// Injectable search for tests. Defaults to the live metadata service.
  final Future<List<ApiBookMetadata>> Function(String query)? search;

  @override
  State<MetadataFetchScreen> createState() => _MetadataFetchScreenState();
}

class _MetadataFetchScreenState extends State<MetadataFetchScreen> {
  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  AsyncPhase _phase = AsyncPhase.ready;
  List<ApiBookMetadata> _results = [];
  String? _error;
  bool _searching = false;

  /// Guards against an older response landing after a newer search.
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    final query = buildAutoMetadataQuery(widget.book);
    if (query == null) {
      _phase = AsyncPhase.error;
      _error = 'No title or ISBN available to search with';
      final fallback = widget.book.displayTitle.isNotEmpty
          ? widget.book.displayTitle
          : widget.book.title;
      _searchCtrl.text = fallback;
    } else {
      _searchCtrl.text = query;
      _phase = AsyncPhase.initialLoading;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _search(query);
      });
    }
    _searchCtrl.addListener(_onSearchTextChanged);
  }

  @override
  void dispose() {
    _searchCtrl.removeListener(_onSearchTextChanged);
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onSearchTextChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _manualSearch() async {
    final query = _searchCtrl.text.trim();
    if (query.isEmpty || _searching) return;
    await _search(query);
  }

  Future<void> _search(String query) async {
    // Ignore a second submit while a request is running, and invalidate any
    // older response that is still in flight.
    if (_searching) return;
    _searching = true;
    final request = ++_requestId;
    setState(() {
      _phase = _results.isEmpty
          ? AsyncPhase.initialLoading
          : AsyncPhase.refreshing;
      _error = null;
    });

    try {
      final search = widget.search ?? _liveSearch;
      final results = await search(query);
      if (!mounted || request != _requestId) return;
      setState(() {
        _results = results;
        _phase = results.isEmpty ? AsyncPhase.empty : AsyncPhase.ready;
      });
    } on SocketException catch (e) {
      debugPrint('Metadata search offline: $e');
      if (!mounted || request != _requestId) return;
      setState(() {
        _phase = AsyncPhase.offline;
        _error = 'No internet connection. Check your network and try again.';
      });
    } catch (e) {
      debugPrint('Metadata search failed: $e');
      if (!mounted || request != _requestId) return;
      setState(() {
        _phase = AsyncPhase.error;
        _error = 'Metadata search failed. Please try again.';
      });
    } finally {
      if (request == _requestId) _searching = false;
    }
  }

  Future<List<ApiBookMetadata>> _liveSearch(String query) =>
      MetadataApiService.search(query: query);

  Future<void> _retryFromBook() async {
    final query = buildAutoMetadataQuery(widget.book);
    if (query == null) {
      setState(() {
        _phase = AsyncPhase.error;
        _error = 'No title or ISBN available to search with';
      });
      return;
    }
    if (_searchCtrl.text != query) {
      _searchCtrl.text = query;
    }
    await _search(query);
  }

  void _clearSearch() {
    _searchCtrl.clear();
  }

  Future<void> _openPreview(ApiBookMetadata meta) async {
    final selected = await showModalBottomSheet<ApiBookMetadata>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _MetadataPreviewSheet(metadata: meta, book: widget.book),
    );
    if (selected == null || !mounted) return;
    widget.onSelected(selected);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final author = displayAuthorName(widget.book.author);

    return Scaffold(
      appBar: AppBar(title: const Text('Fetch metadata')),
      body: Column(
        children: [
          // Book context header
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.3),
            child: Row(
              children: [
                SizedBox(
                  width: 36,
                  height: 54,
                  child: widget.book.coverPath != null
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: Image.file(
                            File(widget.book.coverPath!),
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                _MiniPlaceholder(book: widget.book),
                          ),
                        )
                      : _MiniPlaceholder(book: widget.book),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.book.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (author.isNotEmpty)
                        Text(
                          author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Search field
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              controller: _searchCtrl,
              textInputAction: TextInputAction.search,
              textCapitalization: TextCapitalization.words,
              onSubmitted: (_) => _manualSearch(),
              decoration: _searchDecoration(
                context,
                showClear: _searchCtrl.text.isNotEmpty,
                onClear: _clearSearch,
              ),
            ),
          ),

          if (_results.isNotEmpty &&
              (_phase == AsyncPhase.refreshing ||
                  _phase == AsyncPhase.initialLoading))
            const LinearProgressIndicator(minHeight: 2),

          if (_results.isNotEmpty && _phase.hasError && _error != null)
            _InlineError(
              message: _error!,
              onRetry: _searching ? null : _retryFromBook,
            ),

          if (_results.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${_results.length} result${_results.length == 1 ? '' : 's'}',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),

          Expanded(child: _buildResults(context)),
        ],
      ),
    );
  }

  Widget _buildResults(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_results.isNotEmpty) {
      return ListView.separated(
        controller: _scrollCtrl,
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
        itemCount: _results.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final meta = _results[index];
          return _ResultCard(metadata: meta, onTap: () => _openPreview(meta));
        },
      );
    }

    if (_phase == AsyncPhase.initialLoading ||
        _phase == AsyncPhase.refreshing) {
      return const _SkeletonList();
    }

    if (_phase == AsyncPhase.empty) {
      return _StatePanel(
        icon: Icons.search_off_rounded,
        title: 'No results',
        message: 'Try another title, author, or ISBN, or retry the book data.',
        onRetry: _searching ? null : _retryFromBook,
      );
    }

    if (_phase == AsyncPhase.offline) {
      return _StatePanel(
        icon: Icons.cloud_off_rounded,
        title: 'You are offline',
        message:
            _error ??
            'No internet connection. Check your network and try again.',
        onRetry: _searching ? null : _retryFromBook,
      );
    }

    if (_phase == AsyncPhase.error) {
      return _StatePanel(
        icon: Icons.error_outline_rounded,
        title: 'Could not fetch metadata',
        message: _error ?? 'Metadata search failed. Please try again.',
        onRetry: _searching ? null : _retryFromBook,
      );
    }

    return _StatePanel(
      icon: Icons.search_rounded,
      title: 'Search for metadata',
      message: 'Enter a title, author, or ISBN to begin.',
      onRetry: _searching ? null : _retryFromBook,
      iconColor: scheme.onSurfaceVariant,
    );
  }
}

InputDecoration _searchDecoration(
  BuildContext context, {
  required bool showClear,
  required VoidCallback onClear,
}) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final radius = BorderRadius.circular(Burrow.shapeMd);
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: color, width: width),
        gapPadding: 6,
      );

  return InputDecoration(
    labelText: 'Search',
    labelStyle: theme.textTheme.bodyLarge?.copyWith(
      color: scheme.onSurfaceVariant,
    ),
    floatingLabelBehavior: FloatingLabelBehavior.auto,
    floatingLabelStyle: theme.textTheme.labelMedium?.copyWith(
      color: scheme.primary,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
    ),
    filled: true,
    fillColor: scheme.surfaceContainerHighest,
    isDense: false,
    constraints: const BoxConstraints(minHeight: 62),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
    prefixIcon: const Icon(Icons.search_rounded, size: 20),
    suffixIcon: showClear
        ? IconButton(
            key: const Key('metadata-clear'),
            tooltip: 'Clear search',
            onPressed: onClear,
            icon: const Icon(Icons.close_rounded, size: 18),
          )
        : null,
    prefixIconColor: scheme.onSurfaceVariant,
    suffixIconColor: scheme.onSurfaceVariant,
    border: border(Colors.transparent, 0),
    enabledBorder: border(scheme.outlineVariant.withValues(alpha: 0.55)),
    focusedBorder: border(scheme.primary, 1.5),
  );
}

// ---------------------------------------------------------------------------
// States
// ---------------------------------------------------------------------------

class _StatePanel extends StatelessWidget {
  const _StatePanel({
    required this.icon,
    required this.title,
    required this.message,
    required this.onRetry,
    this.iconColor,
  });

  final IconData icon;
  final String title;
  final String message;
  final VoidCallback? onRetry;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(32, 24, 32, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: iconColor ?? scheme.onSurfaceVariant),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.tonalIcon(
              key: const Key('metadata-retry'),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 16, color: scheme.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 13, color: scheme.error),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

class _SkeletonList extends StatelessWidget {
  const _SkeletonList();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading metadata results',
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
        itemCount: 4,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, _) => const _SkeletonCard(),
      ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = scheme.surfaceContainerHighest.withValues(alpha: 0.75);
    Widget bar(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: base,
        borderRadius: BorderRadius.circular(6),
      ),
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Container(width: 60, height: 90, color: base),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bar(180, 14),
                  const SizedBox(height: 10),
                  bar(120, 11),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      bar(58, 10),
                      const SizedBox(width: 8),
                      bar(84, 10),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Result card
// ---------------------------------------------------------------------------

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.metadata, required this.onTap});

  final ApiBookMetadata metadata;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final title = metadata.title ?? 'Unknown title';
    final author = metadata.author != null
        ? displayAuthorName(metadata.author!)
        : '';
    final year = _yearOf(metadata.publicationDate);
    final source = metadata.source?.trim() ?? '';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Row(
          children: [
            // Cover thumbnail
            SizedBox(
              width: 60,
              height: 90,
              child: metadata.coverUrl != null
                  ? Image.network(
                      metadata.coverUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          _CoverPlaceholder(title: title),
                    )
                  : _CoverPlaceholder(title: title),
            ),
            const SizedBox(width: 12),
            // Info
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (author.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (year != null || source.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (year != null)
                            _MetaTag(
                              icon: Icons.calendar_today_outlined,
                              label: year,
                            ),
                          if (source.isNotEmpty)
                            _MetaTag(icon: Icons.public_rounded, label: source),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

String? _yearOf(String? date) {
  if (date == null) return null;
  return RegExp(r'\b(\d{4})\b').firstMatch(date)?.group(1);
}

class _MetaTag extends StatelessWidget {
  const _MetaTag({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: scheme.onSurfaceVariant),
          const SizedBox(width: 3),
          Text(
            label,
            style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Preview sheet
// ---------------------------------------------------------------------------

enum _MetadataField {
  title,
  author,
  description,
  genre,
  series,
  publisher,
  isbn,
  language,
  publicationDate,
  cover,
}

class _PreviewField {
  const _PreviewField({
    required this.field,
    required this.label,
    required this.value,
    required this.current,
  });

  final _MetadataField field;
  final String label;
  final String value;
  final String current;
}

class _MetadataPreviewSheet extends StatefulWidget {
  const _MetadataPreviewSheet({required this.metadata, required this.book});

  final ApiBookMetadata metadata;
  final Book book;

  @override
  State<_MetadataPreviewSheet> createState() => _MetadataPreviewSheetState();
}

class _MetadataPreviewSheetState extends State<_MetadataPreviewSheet> {
  late final List<_PreviewField> _fields;
  late final Set<_MetadataField> _selected;

  @override
  void initState() {
    super.initState();
    _fields = _buildFields(widget.metadata, widget.book);
    _selected = _fields.map((field) => field.field).toSet();
  }

  static List<_PreviewField> _buildFields(ApiBookMetadata meta, Book book) {
    String clean(String? value) => value?.trim() ?? '';
    String formatIndex(double? index) {
      if (index == null) return '';
      return index == index.roundToDouble()
          ? index.toInt().toString()
          : index.toString();
    }

    final fields = <_PreviewField>[];
    void add(_MetadataField field, String label, String? value) {
      final text = clean(value);
      if (text.isEmpty) return;
      fields.add(
        _PreviewField(
          field: field,
          label: label,
          value: text,
          current: _currentValue(field, book),
        ),
      );
    }

    add(_MetadataField.title, 'Title', meta.title);
    add(_MetadataField.author, 'Author', meta.author);
    add(_MetadataField.description, 'Description', meta.description);
    add(_MetadataField.genre, 'Genre', meta.genre);

    final seriesParts = <String>[
      if (clean(meta.seriesName).isNotEmpty) clean(meta.seriesName),
      if (meta.seriesIndex != null) '#${formatIndex(meta.seriesIndex)}',
    ];
    add(_MetadataField.series, 'Series', seriesParts.join(' '));

    add(_MetadataField.publisher, 'Publisher', meta.publisher);
    add(_MetadataField.isbn, 'ISBN', meta.isbn);
    add(_MetadataField.language, 'Language', meta.language);
    add(
      _MetadataField.publicationDate,
      'Publication date',
      meta.publicationDate,
    );
    if (clean(meta.coverUrl).isNotEmpty) {
      fields.add(
        _PreviewField(
          field: _MetadataField.cover,
          label: 'Cover',
          value: 'Replace cover image',
          current: _currentValue(_MetadataField.cover, book),
        ),
      );
    }
    return fields;
  }

  static String _currentValue(_MetadataField field, Book book) {
    String clean(String? value) => value?.trim() ?? '';
    String formatIndex(double? index) {
      if (index == null) return '';
      return index == index.roundToDouble()
          ? index.toInt().toString()
          : index.toString();
    }

    switch (field) {
      case _MetadataField.title:
        return book.displayTitle;
      case _MetadataField.author:
        return displayAuthorName(book.author);
      case _MetadataField.description:
        return clean(book.description);
      case _MetadataField.genre:
        return clean(book.genre);
      case _MetadataField.series:
        return [
          if (clean(book.seriesName).isNotEmpty) clean(book.seriesName),
          if (book.seriesIndex != null) '#${formatIndex(book.seriesIndex)}',
        ].join(' ');
      case _MetadataField.publisher:
        return clean(book.publisher);
      case _MetadataField.isbn:
        return clean(book.isbn);
      case _MetadataField.language:
        return clean(book.language);
      case _MetadataField.publicationDate:
        return clean(book.publicationDate);
      case _MetadataField.cover:
        return book.coverPath != null ? 'Current cover' : 'No cover';
    }
  }

  ApiBookMetadata _buildResult() {
    final meta = widget.metadata;
    bool has(_MetadataField field) => _selected.contains(field);
    return ApiBookMetadata(
      title: has(_MetadataField.title) ? meta.title : null,
      author: has(_MetadataField.author) ? meta.author : null,
      description: has(_MetadataField.description) ? meta.description : null,
      genre: has(_MetadataField.genre) ? meta.genre : null,
      // A selected empty series clears the existing one.
      seriesName: has(_MetadataField.series) ? (meta.seriesName ?? '') : null,
      seriesIndex: has(_MetadataField.series) ? meta.seriesIndex : null,
      publisher: has(_MetadataField.publisher) ? meta.publisher : null,
      isbn: has(_MetadataField.isbn) ? meta.isbn : null,
      language: has(_MetadataField.language) ? meta.language : null,
      publicationDate: has(_MetadataField.publicationDate)
          ? meta.publicationDate
          : null,
      coverUrl: has(_MetadataField.cover) ? meta.coverUrl : null,
      source: meta.source,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final meta = widget.metadata;
    final title = meta.title ?? 'Unknown title';
    final author = meta.author != null ? displayAuthorName(meta.author!) : '';
    final year = _yearOf(meta.publicationDate);
    final source = meta.source?.trim() ?? '';

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Select fields to overwrite',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      width: 60,
                      height: 90,
                      child: meta.coverUrl != null
                          ? Image.network(
                              meta.coverUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  _CoverPlaceholder(title: title),
                            )
                          : _CoverPlaceholder(title: title),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (author.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (year != null)
                              _MetaTag(
                                icon: Icons.calendar_today_outlined,
                                label: year,
                              ),
                            if (source.isNotEmpty)
                              _MetaTag(
                                icon: Icons.public_rounded,
                                label: source,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: _fields.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text('This result has no usable fields.'),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: _fields.length,
                      itemBuilder: (context, index) {
                        final field = _fields[index];
                        final checked = _selected.contains(field.field);
                        return CheckboxListTile(
                          key: Key('metadata-field-${field.field.name}'),
                          value: checked,
                          onChanged: (value) {
                            setState(() {
                              if (value == true) {
                                _selected.add(field.field);
                              } else {
                                _selected.remove(field.field);
                              }
                            });
                          },
                          visualDensity: VisualDensity.compact,
                          title: Text(
                            field.label,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'New: ${field.value}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                              if (field.current.isNotEmpty)
                                Text(
                                  'Current: ${field.current}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: FilledButton.icon(
                key: const Key('metadata-apply'),
                onPressed: _selected.isEmpty
                    ? null
                    : () => Navigator.of(context).pop(_buildResult()),
                icon: const Icon(Icons.check_rounded, size: 20),
                label: const Text('Apply selected'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Placeholders
// ---------------------------------------------------------------------------

class _MiniPlaceholder extends StatelessWidget {
  const _MiniPlaceholder({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Center(
        child: Icon(
          Icons.menu_book_outlined,
          size: 16,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final hue = (title.hashCode.abs() % 60) + 200;
    final bg = HSLColor.fromAHSL(1, hue.toDouble(), 0.3, 0.35).toColor();

    return Container(
      color: bg,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Text(
            title.isNotEmpty ? title[0].toUpperCase() : '?',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.9),
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
