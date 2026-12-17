import 'package:flutter/material.dart';

import '../models/book.dart';
import '../services/epub/epub_engine_factory.dart';
import '../services/library_service.dart';
import '../services/metadata_api_service.dart';
import '../theme/burrow_tokens.dart';
import '../theme/component_tokens.dart';
import '../theme/expressive_buttons.dart';
import '../utils/date_format.dart';
import '../widgets/book_cover.dart';
import '../widgets/m3_loading_indicator.dart';
import '../widgets/toast.dart';
import 'metadata_fetch_screen.dart';

class EditBookScreen extends StatefulWidget {
  const EditBookScreen({super.key, required this.book, required this.library});

  final Book book;
  final LibraryService library;

  @override
  State<EditBookScreen> createState() => _EditBookScreenState();
}

class _EditBookScreenState extends State<EditBookScreen> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _authorCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _annotationCtrl;
  late final TextEditingController _genreCtrl;
  late final TextEditingController _seriesNameCtrl;
  final _seriesNameFocusNode = FocusNode();
  late final TextEditingController _seriesIndexCtrl;
  late final TextEditingController _publisherCtrl;
  late final TextEditingController _isbnCtrl;
  late final TextEditingController _languageCtrl;
  late final TextEditingController _reviewCtrl;
  late final TextEditingController _pubDateCtrl;
  late final TextEditingController _rightsCtrl;
  late final TextEditingController _typeCtrl;
  late final TextEditingController _sourceCtrl;
  late final TextEditingController _titleSortCtrl;
  late final TextEditingController _authorSortCtrl;
  bool _refetching = false;

  @override
  void initState() {
    super.initState();
    final b = widget.book;
    _titleCtrl = TextEditingController(text: b.title);
    _authorCtrl = TextEditingController(text: b.author);
    _descCtrl = TextEditingController(text: b.description ?? '');
    _annotationCtrl = TextEditingController(text: b.annotation ?? '');
    _genreCtrl = TextEditingController(text: b.genre ?? '');
    _seriesNameCtrl = TextEditingController(text: b.seriesName ?? '');
    _seriesIndexCtrl = TextEditingController(
      text: b.seriesIndex != null ? b.seriesIndex.toString() : '',
    );
    _publisherCtrl = TextEditingController(text: b.publisher ?? '');
    _isbnCtrl = TextEditingController(text: b.isbn ?? '');
    _languageCtrl = TextEditingController(text: b.language ?? '');
    _reviewCtrl = TextEditingController(text: b.review ?? '');
    _pubDateCtrl = TextEditingController(
      text: formatPublicationDate(b.publicationDate ?? ''),
    );
    _rightsCtrl = TextEditingController(text: b.rights ?? '');
    _typeCtrl = TextEditingController(text: b.type ?? '');
    _sourceCtrl = TextEditingController(text: b.source ?? '');
    _titleSortCtrl = TextEditingController(text: b.titleSort ?? '');
    _authorSortCtrl = TextEditingController(text: b.authorSort ?? '');
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _authorCtrl.dispose();
    _descCtrl.dispose();
    _annotationCtrl.dispose();
    _genreCtrl.dispose();
    _seriesNameCtrl.dispose();
    _seriesNameFocusNode.dispose();
    _seriesIndexCtrl.dispose();
    _publisherCtrl.dispose();
    _isbnCtrl.dispose();
    _languageCtrl.dispose();
    _reviewCtrl.dispose();
    _pubDateCtrl.dispose();
    _rightsCtrl.dispose();
    _typeCtrl.dispose();
    _sourceCtrl.dispose();
    _titleSortCtrl.dispose();
    _authorSortCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      BurrowToast.show(context, 'Title cannot be empty');
      return;
    }

    double? seriesIndex;
    final raw = _seriesIndexCtrl.text.trim();
    if (raw.isNotEmpty) {
      seriesIndex = double.tryParse(raw);
      if (seriesIndex == null) {
        BurrowToast.show(context, 'Series number must be a number');
        return;
      }
    }

    final desc = _descCtrl.text.trim();
    final annotation = _annotationCtrl.text.trim();
    final genre = _genreCtrl.text.trim();
    final seriesName = _seriesNameCtrl.text.trim();
    final publisher = _publisherCtrl.text.trim();
    final isbn = _isbnCtrl.text.trim();
    final language = _languageCtrl.text.trim();
    final review = _reviewCtrl.text.trim();
    final pubDate = _pubDateCtrl.text.trim();
    final rights = _rightsCtrl.text.trim();
    final type = _typeCtrl.text.trim();
    final source = _sourceCtrl.text.trim();
    final titleSort = _titleSortCtrl.text.trim();
    final authorSort = _authorSortCtrl.text.trim();

    await widget.library.updateBook(
      widget.book.id,
      title: title,
      author: _authorCtrl.text.trim(),
      description: desc.isEmpty ? null : desc,
      annotation: annotation.isEmpty ? null : annotation,
      genre: genre.isEmpty ? null : genre,
      seriesName: seriesName.isEmpty ? null : seriesName,
      seriesIndex: seriesIndex,
      publisher: publisher.isEmpty ? null : publisher,
      isbn: isbn.isEmpty ? null : isbn,
      language: language.isEmpty ? null : language,
      review: review.isEmpty ? null : review,
      publicationDate: pubDate.isEmpty ? null : pubDate,
      rights: rights.isEmpty ? null : rights,
      type: type.isEmpty ? null : type,
      source: source.isEmpty ? null : source,
      titleSort: titleSort.isEmpty ? null : titleSort,
      authorSort: authorSort.isEmpty ? null : authorSort,
    );

    if (!mounted) return;
    BurrowToast.show(context, 'Metadata saved');
    Navigator.of(context).pop();
  }

  Future<void> _refetchMetadata() async {
    if (_refetching) return;
    setState(() => _refetching = true);
    try {
      final meta = await createEpubEngine(
        widget.library.epubEngine,
      ).extractMetadata(widget.book.path);
      if (!mounted) return;
      _titleCtrl.text = meta.title;
      _authorCtrl.text = meta.author;
      _descCtrl.text = meta.description ?? '';
      _annotationCtrl.text = meta.annotation ?? '';
      _genreCtrl.text = meta.genre ?? '';
      _seriesNameCtrl.text = meta.seriesName ?? '';
      _seriesIndexCtrl.text = meta.seriesIndex?.toString() ?? '';
      _publisherCtrl.text = meta.publisher ?? '';
      _isbnCtrl.text = meta.isbn ?? '';
      _languageCtrl.text = meta.language ?? '';
      _pubDateCtrl.text = formatPublicationDate(meta.publicationDate ?? '');
      _rightsCtrl.text = meta.rights ?? '';
      _typeCtrl.text = meta.type ?? '';
      _sourceCtrl.text = meta.source ?? '';
      _titleSortCtrl.text = meta.titleSort ?? '';
      _authorSortCtrl.text = meta.authorSort ?? '';
      BurrowToast.show(context, 'Metadata refetched');
    } catch (e) {
      if (!mounted) return;
      BurrowToast.show(context, 'Refetch failed: $e');
    } finally {
      if (mounted) setState(() => _refetching = false);
    }
  }

  Future<void> _fetchOnlineMetadata() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MetadataFetchScreen(
          book: widget.book,
          onSelected: (meta) => _applyMetadata(meta),
        ),
      ),
    );
  }

  Future<void> _applyMetadata(ApiBookMetadata result) async {
    try {
      if (result.title != null) _titleCtrl.text = result.title!;
      if (result.author != null) _authorCtrl.text = result.author!;
      if (result.description != null) _descCtrl.text = result.description!;
      if (result.genre != null) _genreCtrl.text = result.genre!;
      if (result.seriesName != null) _seriesNameCtrl.text = result.seriesName!;
      if (result.seriesIndex != null) {
        _seriesIndexCtrl.text = result.seriesIndex.toString();
      }
      if (result.publisher != null) _publisherCtrl.text = result.publisher!;
      if (result.isbn != null) _isbnCtrl.text = result.isbn!;
      if (result.language != null) _languageCtrl.text = result.language!;
      if (result.publicationDate != null) {
        _pubDateCtrl.text = result.publicationDate!;
      }

      if (result.coverUrl != null) {
        final bytes = await MetadataApiService.downloadCover(result.coverUrl!);
        if (bytes != null && bytes.isNotEmpty && mounted) {
          await widget.library.setCoverIfMissing(widget.book, bytes);
        }
      }

      if (!mounted) return;
      BurrowToast.show(context, 'Metadata applied');
    } catch (e) {
      if (!mounted) return;
      BurrowToast.show(context, 'Failed to apply metadata: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit book'),
        // The labeled actions live in a second toolbar row so the title always
        // has room, even in a narrow window.
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(kToolbarHeight),
          // Reversed horizontal scroll keeps the row right-aligned when it
          // fits and lets narrow windows reach every action.
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            reverse: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton.icon(
                  onPressed: _fetchOnlineMetadata,
                  icon: const Icon(Icons.cloud_download_outlined, size: 20),
                  label: const Text('Online'),
                ),
                TextButton.icon(
                  onPressed: _refetching ? null : _refetchMetadata,
                  icon: _refetching
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: M3LoadingIndicator(size: 16),
                        )
                      : const Icon(Icons.refresh, size: 20),
                  label: const Text('Refetch'),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TextButton(
                    onPressed: _save,
                    child: const Text('Save'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Cover preview
            Center(
              child: SizedBox(
                width: 120,
                child: BookCover(
                  book: widget.book,
                  borderRadius: Burrow.shapeMd,
                ),
              ),
            ),
            const SizedBox(height: 28),

            // Title
            _Field(label: 'Title', controller: _titleCtrl, autofocus: true),
            const SizedBox(height: 16),

            // Author
            _Field(label: 'Author', controller: _authorCtrl),
            const SizedBox(height: 16),

            // Description
            _Field(label: 'Description', controller: _descCtrl, maxLines: 4),
            const SizedBox(height: 16),

            // Annotation
            _Field(
              label: 'Annotation',
              controller: _annotationCtrl,
              maxLines: 3,
            ),
            const SizedBox(height: 16),

            // Genre
            _Field(label: 'Genre', controller: _genreCtrl),
            const SizedBox(height: 16),

            // Series name + index
            Row(
              children: [
                Expanded(
                  child: _SeriesField(
                    controller: _seriesNameCtrl,
                    focusNode: _seriesNameFocusNode,
                    series: widget.library.uniqueSeries,
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 80,
                  child: _Field(
                    label: '#',
                    controller: _seriesIndexCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Publisher
            _Field(label: 'Publisher', controller: _publisherCtrl),
            const SizedBox(height: 16),

            // ISBN
            _Field(label: 'ISBN', controller: _isbnCtrl),
            const SizedBox(height: 16),

            // Language
            _Field(label: 'Language', controller: _languageCtrl),
            const SizedBox(height: 16),

            // Publication date
            _Field(label: 'Publication date', controller: _pubDateCtrl),
            const SizedBox(height: 16),

            // Rights
            _Field(label: 'Rights', controller: _rightsCtrl),
            const SizedBox(height: 16),

            // Type
            _Field(label: 'Type', controller: _typeCtrl),
            const SizedBox(height: 16),

            // Source
            _Field(label: 'Source', controller: _sourceCtrl),
            const SizedBox(height: 16),

            // Title sort
            _Field(label: 'Title sort', controller: _titleSortCtrl),
            const SizedBox(height: 16),

            // Author sort
            _Field(label: 'Author sort', controller: _authorSortCtrl),
            const SizedBox(height: 16),

            // Review / Notes
            _Field(
              label: 'Review & notes',
              controller: _reviewCtrl,
              maxLines: 4,
            ),
            const SizedBox(height: 32),

            // Save button
            FilledButton(
              onPressed: _save,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(
                  ExpressiveButtons.mediumHeight,
                ),
              ),
              child: const Text('Save'),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

InputDecoration _fieldDecoration(String label) => InputDecoration(
  labelText: label,
  border: const OutlineInputBorder(),
  isDense: true,
);

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    this.maxLines = 1,
    this.autofocus = false,
    this.keyboardType,
  });

  final String label;
  final TextEditingController controller;
  final int maxLines;
  final bool autofocus;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      autofocus: autofocus,
      maxLines: maxLines,
      keyboardType: keyboardType,
      decoration: _fieldDecoration(label),
      textCapitalization: TextCapitalization.sentences,
    );
  }
}

class _SeriesField extends StatelessWidget {
  const _SeriesField({
    required this.controller,
    required this.focusNode,
    required this.series,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final List<String> series;

  @override
  Widget build(BuildContext context) {
    return Autocomplete<String>(
      textEditingController: controller,
      focusNode: focusNode,
      optionsBuilder: (value) {
        final query = value.text.trim().toLowerCase();
        if (query.isEmpty) return const Iterable<String>.empty();
        return series.where((name) => name.toLowerCase().contains(query));
      },
      fieldViewBuilder:
          (context, textEditingController, fieldFocusNode, onFieldSubmitted) {
            return TextField(
              controller: textEditingController,
              focusNode: fieldFocusNode,
              decoration: _fieldDecoration('Series'),
              textCapitalization: TextCapitalization.sentences,
              onSubmitted: (_) => onFieldSubmitted(),
            );
          },
      optionsViewBuilder: (context, onSelected, options) {
        return _SeriesOptions(
          options: options.toList(),
          onSelected: onSelected,
        );
      },
    );
  }
}

class _SeriesOptions extends StatelessWidget {
  const _SeriesOptions({required this.options, required this.onSelected});

  final List<String> options;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final highlightedIndex = AutocompleteHighlightedOption.of(context);

    return Material(
      elevation: 4,
      color: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: Burrow.r(BurrowComponents.menu),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 240),
        child: ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: 4),
          shrinkWrap: true,
          itemCount: options.length,
          itemBuilder: (context, index) {
            final option = options[index];
            final highlighted = highlightedIndex == index;
            return InkWell(
              onTap: () => onSelected(option),
              child: ColoredBox(
                color: highlighted ? theme.focusColor : Colors.transparent,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Text(option, style: theme.textTheme.bodyLarge),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
