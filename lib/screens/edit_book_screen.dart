import 'dart:io';

import 'package:file_picker/file_picker.dart';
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
import '../widgets/progressive_blur.dart';
import '../widgets/toast.dart';
import 'metadata_fetch_screen.dart';

const _languageNames = <String, String>{
  'af': 'Afrikaans',
  'am': 'Amharic',
  'ar': 'Arabic',
  'az': 'Azerbaijani',
  'be': 'Belarusian',
  'bg': 'Bulgarian',
  'bn': 'Bengali',
  'bs': 'Bosnian',
  'ca': 'Catalan',
  'cs': 'Czech',
  'cy': 'Welsh',
  'da': 'Danish',
  'de': 'German',
  'el': 'Greek',
  'en': 'English',
  'eng': 'English',
  'eo': 'Esperanto',
  'es': 'Spanish',
  'et': 'Estonian',
  'eu': 'Basque',
  'fa': 'Persian',
  'fi': 'Finnish',
  'fr': 'French',
  'ga': 'Irish',
  'gl': 'Galician',
  'gu': 'Gujarati',
  'he': 'Hebrew',
  'hi': 'Hindi',
  'hr': 'Croatian',
  'hu': 'Hungarian',
  'hy': 'Armenian',
  'id': 'Indonesian',
  'is': 'Icelandic',
  'it': 'Italian',
  'ja': 'Japanese',
  'ka': 'Georgian',
  'kk': 'Kazakh',
  'km': 'Khmer',
  'kn': 'Kannada',
  'ko': 'Korean',
  'la': 'Latin',
  'lo': 'Lao',
  'lt': 'Lithuanian',
  'lv': 'Latvian',
  'mk': 'Macedonian',
  'ml': 'Malayalam',
  'mn': 'Mongolian',
  'mr': 'Marathi',
  'ms': 'Malay',
  'mt': 'Maltese',
  'my': 'Burmese',
  'ne': 'Nepali',
  'nl': 'Dutch',
  'no': 'Norwegian',
  'pa': 'Punjabi',
  'pl': 'Polish',
  'pt': 'Portuguese',
  'ro': 'Romanian',
  'ru': 'Russian',
  'si': 'Sinhala',
  'sk': 'Slovak',
  'sl': 'Slovenian',
  'sq': 'Albanian',
  'sr': 'Serbian',
  'sv': 'Swedish',
  'sw': 'Swahili',
  'ta': 'Tamil',
  'te': 'Telugu',
  'th': 'Thai',
  'tl': 'Tagalog',
  'tr': 'Turkish',
  'uk': 'Ukrainian',
  'ur': 'Urdu',
  'uz': 'Uzbek',
  'vi': 'Vietnamese',
  'zh': 'Chinese',
  'zu': 'Zulu',
};

String _languageName(String code) {
  final key = code.trim().toLowerCase();
  if (key.isEmpty) return '';
  return _languageNames[key] ?? code.trim();
}

List<String> _splitGenres(String? raw) {
  if (raw == null || raw.trim().isEmpty) return [];
  final seen = <String>{};
  final out = <String>[];
  for (final part in raw.split(',')) {
    final value = part.trim();
    if (value.isEmpty) continue;
    if (seen.add(value.toLowerCase())) out.add(value);
  }
  return out;
}

/// Parses a stored publication date without applying any timezone conversion.
DateTime? _parsePublicationDate(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty) return null;

  // Read the calendar date directly from the string. DateTime.parse on a UTC
  // timestamp followed by toLocal() can move the date to the previous/next
  // day, which is exactly the shift we want to avoid.
  final iso = RegExp(r'^(\d{4})-(\d{1,2})(?:-(\d{1,2}))?').firstMatch(value);
  if (iso != null) {
    final year = int.parse(iso.group(1)!);
    final month = int.parse(iso.group(2)!);
    final day = iso.group(3) == null ? 1 : int.parse(iso.group(3)!);
    final date = DateTime(year, month, day);
    if (date.year == year && date.month == month && date.day == day) {
      return date;
    }
  }

  final monthNames = <String, int>{
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };
  final named = RegExp(
    r'^([A-Za-z]{3})\s+(\d{1,2}),?\s+(\d{4})',
  ).firstMatch(value);
  if (named != null) {
    final month = monthNames[named.group(1)!.toLowerCase()];
    if (month != null) {
      final year = int.parse(named.group(3)!);
      final day = int.parse(named.group(2)!);
      final date = DateTime(year, month, day);
      if (date.year == year && date.month == month && date.day == day) {
        return date;
      }
    }
  }

  final yearOnly = RegExp(r'^(\d{4})$').firstMatch(value);
  if (yearOnly != null) {
    return DateTime(int.parse(yearOnly.group(1)!));
  }

  return null;
}

String _formatDateOnly(DateTime date) =>
    formatDateTime(DateTime(date.year, date.month, date.day));

String _formatIsoDate(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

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
  late final TextEditingController _seriesNameCtrl;
  final _seriesNameFocusNode = FocusNode();
  late final TextEditingController _seriesIndexCtrl;
  late final TextEditingController _publisherCtrl;
  late final TextEditingController _isbnCtrl;
  late final TextEditingController _pubDateCtrl;
  late final TextEditingController _reviewCtrl;

  List<String> _genres = [];
  String? _languageCode;
  DateTime? _publicationDate;
  bool _refetching = false;
  bool _saving = false;

  Book get _book => widget.library.bookById(widget.book.id) ?? widget.book;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController();
    _authorCtrl = TextEditingController();
    _descCtrl = TextEditingController();
    _annotationCtrl = TextEditingController();
    _seriesNameCtrl = TextEditingController();
    _seriesIndexCtrl = TextEditingController();
    _publisherCtrl = TextEditingController();
    _isbnCtrl = TextEditingController();
    _pubDateCtrl = TextEditingController();
    _reviewCtrl = TextEditingController();
    _loadFromBook(widget.book);
  }

  @override
  void didUpdateWidget(covariant EditBookScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.book.id != widget.book.id) {
      _loadFromBook(widget.book);
    }
  }

  void _loadFromBook(Book b) {
    _titleCtrl.text = b.title;
    _authorCtrl.text = b.author;
    _descCtrl.text = b.description ?? '';
    _annotationCtrl.text = b.annotation ?? '';
    _seriesNameCtrl.text = b.seriesName ?? '';
    _seriesIndexCtrl.text = b.seriesIndex != null
        ? b.seriesIndex.toString()
        : '';
    _publisherCtrl.text = b.publisher ?? '';
    _isbnCtrl.text = b.isbn ?? '';
    _reviewCtrl.text = b.review ?? '';
    _genres = _splitGenres(b.genre);
    final rawLanguage = b.language?.trim() ?? '';
    _languageCode = rawLanguage.isEmpty ? null : rawLanguage;
    final rawDate = b.publicationDate?.trim() ?? '';
    _publicationDate = _parsePublicationDate(rawDate);
    _pubDateCtrl.text = _publicationDate != null
        ? _formatDateOnly(_publicationDate!)
        : rawDate;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _authorCtrl.dispose();
    _descCtrl.dispose();
    _annotationCtrl.dispose();
    _seriesNameCtrl.dispose();
    _seriesNameFocusNode.dispose();
    _seriesIndexCtrl.dispose();
    _publisherCtrl.dispose();
    _isbnCtrl.dispose();
    _pubDateCtrl.dispose();
    _reviewCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      BurrowToast.show(context, 'Title cannot be empty');
      return;
    }

    double? seriesIndex;
    final rawIndex = _seriesIndexCtrl.text.trim();
    if (rawIndex.isNotEmpty) {
      seriesIndex = double.tryParse(rawIndex);
      if (seriesIndex == null) {
        BurrowToast.show(context, 'Series number must be a number');
        return;
      }
    }

    String? optional(TextEditingController c) {
      final value = c.text.trim();
      return value.isEmpty ? null : value;
    }

    final publicationDate = _publicationDate != null
        ? _formatIsoDate(_publicationDate!)
        : optional(_pubDateCtrl);
    final stored = _book;

    setState(() => _saving = true);
    try {
      await widget.library.updateBook(
        widget.book.id,
        title: title,
        author: _authorCtrl.text.trim(),
        description: optional(_descCtrl),
        annotation: optional(_annotationCtrl),
        genre: _genres.isEmpty ? null : _genres.join(', '),
        seriesName: optional(_seriesNameCtrl),
        seriesIndex: seriesIndex,
        publisher: optional(_publisherCtrl),
        isbn: optional(_isbnCtrl),
        language: _languageCode,
        review: optional(_reviewCtrl),
        publicationDate: publicationDate,
        rights: stored.rights,
        type: stored.type,
        source: stored.source,
        titleSort: stored.titleSort,
        authorSort: stored.authorSort,
        replaceFields: true,
      );

      if (!mounted) return;
      BurrowToast.show(context, 'Metadata saved');
      Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _refetchMetadata() async {
    if (_refetching) return;
    setState(() => _refetching = true);
    try {
      final meta = await createEpubEngine(
        widget.library.epubEngine,
      ).extractMetadata(widget.book.path);
      if (!mounted) return;
      setState(() {
        _titleCtrl.text = meta.title;
        _authorCtrl.text = meta.author;
        _descCtrl.text = meta.description ?? '';
        _annotationCtrl.text = meta.annotation ?? '';
        _genres = _splitGenres(meta.genre);
        _seriesNameCtrl.text = meta.seriesName ?? '';
        _seriesIndexCtrl.text = meta.seriesIndex?.toString() ?? '';
        _publisherCtrl.text = meta.publisher ?? '';
        _isbnCtrl.text = meta.isbn ?? '';
        final language = meta.language?.trim() ?? '';
        _languageCode = language.isEmpty ? null : language;
        _publicationDate = _parsePublicationDate(meta.publicationDate);
        _pubDateCtrl.text = _publicationDate != null
            ? _formatDateOnly(_publicationDate!)
            : (meta.publicationDate ?? '');
      });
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
          book: _book,
          onSelected: (meta) => _applyMetadata(meta),
        ),
      ),
    );
  }

  Future<void> _showFetchSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final scheme = theme.colorScheme;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    'Fetch metadata',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  leading: Icon(
                    Icons.cloud_download_outlined,
                    color: scheme.primary,
                  ),
                  title: const Text('Online'),
                  subtitle: const Text('Search Google Books and Open Library'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _fetchOnlineMetadata();
                  },
                ),
                const SizedBox(height: 4),
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  enabled: !_refetching,
                  leading: Icon(Icons.refresh_rounded, color: scheme.primary),
                  title: const Text('Refetch'),
                  subtitle: const Text('Read metadata again from this file'),
                  trailing: _refetching
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: M3LoadingIndicator(size: 20),
                        )
                      : null,
                  onTap: _refetching
                      ? null
                      : () {
                          Navigator.of(sheetContext).pop();
                          _refetchMetadata();
                        },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _applyMetadata(ApiBookMetadata result) async {
    try {
      if (!mounted) return;
      setState(() {
        if (result.title != null) _titleCtrl.text = result.title!;
        if (result.author != null) _authorCtrl.text = result.author!;
        if (result.description != null) _descCtrl.text = result.description!;
        if (result.genre != null) _genres = _splitGenres(result.genre);
        // Series updates only when the user kept it in the fetched selection;
        // an empty string means clear an existing series.
        if (result.seriesName != null || result.seriesIndex != null) {
          _seriesNameCtrl.text = result.seriesName ?? '';
          _seriesIndexCtrl.text = result.seriesIndex?.toString() ?? '';
        }
        if (result.publisher != null) _publisherCtrl.text = result.publisher!;
        if (result.isbn != null) _isbnCtrl.text = result.isbn!;
        if (result.language != null) {
          final language = result.language!.trim();
          _languageCode = language.isEmpty ? null : language;
        }
        if (result.publicationDate != null) {
          _publicationDate = _parsePublicationDate(result.publicationDate);
          _pubDateCtrl.text = _publicationDate != null
              ? _formatDateOnly(_publicationDate!)
              : result.publicationDate!;
        }
      });

      if (result.coverUrl != null) {
        final bytes = await MetadataApiService.downloadCover(result.coverUrl!);
        if (bytes != null && bytes.isNotEmpty && mounted) {
          await widget.library.replaceCover(_book, bytes);
          if (mounted) setState(() {});
        }
      }

      if (!mounted) return;
      BurrowToast.show(context, 'Metadata applied');
    } catch (e) {
      if (!mounted) return;
      BurrowToast.show(context, 'Failed to apply metadata: $e');
    }
  }

  Future<void> _pickCover() async {
    try {
      final files = await FilePicker.pickFiles(type: FileType.image);
      if (files.isEmpty) return;
      final path = files.first.path;
      if (path == null) return;
      final bytes = await File(path).readAsBytes();
      await widget.library.replaceCover(_book, bytes);
      if (!mounted) return;
      setState(() {});
      BurrowToast.show(context, 'Cover updated');
    } catch (e) {
      if (!mounted) return;
      BurrowToast.show(context, 'Could not update cover');
    }
  }

  Future<void> _pickPublicationDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _publicationDate ?? DateTime.now(),
      firstDate: DateTime(1000),
      lastDate: DateTime(3000),
      helpText: 'Publication date',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _publicationDate = DateTime(picked.year, picked.month, picked.day);
      _pubDateCtrl.text = _formatDateOnly(_publicationDate!);
    });
  }

  void _clearPublicationDate() {
    setState(() {
      _publicationDate = null;
      _pubDateCtrl.text = '';
    });
  }

  Future<void> _addGenre() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add genre'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: _fieldDecoration(dialogContext, 'Genre'),
          onSubmitted: (text) => Navigator.of(dialogContext).pop(text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || !mounted) return;
    final genre = value.trim();
    if (genre.isEmpty) return;
    if (_genres.any((g) => g.toLowerCase() == genre.toLowerCase())) return;
    setState(() => _genres = [..._genres, genre]);
  }

  void _removeGenre(String genre) {
    setState(() {
      _genres = _genres.where((g) => g != genre).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final coverBook = _book;
    final bottomClearance =
        14.0 +
        ExpressiveButtons.mediumHeight +
        16.0 +
        MediaQuery.paddingOf(context).bottom +
        24.0;

    return Scaffold(
      extendBody: true,
      appBar: AppBar(title: const Text('Edit book')),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 16, 20, bottomClearance),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _HeaderRow(
              book: coverBook,
              titleController: _titleCtrl,
              authorController: _authorCtrl,
              onCoverTap: _pickCover,
              onFetchTap: _showFetchSheet,
            ),
            const SizedBox(height: 32),

            _Section(
              title: 'Basics',
              children: [
                _Field(
                  label: 'Title',
                  controller: _titleCtrl,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 16),
                _Field(label: 'Author', controller: _authorCtrl),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _SeriesField(
                        controller: _seriesNameCtrl,
                        focusNode: _seriesNameFocusNode,
                        series: widget.library.uniqueSeries,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Semantics(
                      label: 'Series number',
                      child: SizedBox(
                        width: 80,
                        child: _Field(
                          label: '#',
                          controller: _seriesIndexCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 32),

            _Section(
              title: 'Details',
              children: [
                _Field(label: 'Publisher', controller: _publisherCtrl),
                const SizedBox(height: 16),
                _Field(
                  label: 'ISBN',
                  controller: _isbnCtrl,
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 16),
                _LanguageDropdown(
                  value: _languageCode,
                  onChanged: (value) => setState(() => _languageCode = value),
                ),
                const SizedBox(height: 16),
                _DateField(
                  controller: _pubDateCtrl,
                  hasDate: _publicationDate != null,
                  onTap: _pickPublicationDate,
                  onClear: _clearPublicationDate,
                ),
                const SizedBox(height: 20),
                _GenreField(
                  genres: _genres,
                  onAdd: _addGenre,
                  onRemove: _removeGenre,
                ),
              ],
            ),
            const SizedBox(height: 32),

            _Section(
              title: 'Notes',
              children: [
                _Field(
                  label: 'Description',
                  controller: _descCtrl,
                  maxLines: 4,
                ),
                const SizedBox(height: 16),
                _Field(
                  label: 'Annotation',
                  controller: _annotationCtrl,
                  maxLines: 3,
                ),
                const SizedBox(height: 16),
                _Field(
                  label: 'Review & notes',
                  controller: _reviewCtrl,
                  maxLines: 4,
                ),
              ],
            ),
          ],
        ),
      ),
      bottomNavigationBar: Stack(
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
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(
                      ExpressiveButtons.mediumHeight,
                    ),
                    backgroundColor: scheme.primary,
                    foregroundColor: scheme.onPrimary,
                  ),
                  icon: _saving
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: M3LoadingIndicator(
                            size: 20,
                            color: scheme.onPrimary,
                          ),
                        )
                      : const Icon(Icons.check_rounded, size: 20),
                  label: const Text('Save changes'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Header
// ---------------------------------------------------------------------------

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.book,
    required this.titleController,
    required this.authorController,
    required this.onCoverTap,
    required this.onFetchTap,
  });

  final Book book;
  final TextEditingController titleController;
  final TextEditingController authorController;
  final VoidCallback onCoverTap;
  final VoidCallback onFetchTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final cover = Semantics(
      button: true,
      label: 'Change cover',
      child: SizedBox(
        width: 108,
        height: 162,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Material(
              color: scheme.surfaceContainerHighest,
              elevation: 2,
              shadowColor: scheme.shadow.withValues(alpha: 0.35),
              borderRadius: Burrow.r(Burrow.shapeMd),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onCoverTap,
                child: BookCover(
                  book: book,
                  borderRadius: Burrow.shapeMd,
                  enforceAspect: false,
                ),
              ),
            ),
            Positioned(
              right: 8,
              bottom: 8,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: scheme.shadow.withValues(alpha: 0.24),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(7),
                  child: Icon(
                    Icons.edit_rounded,
                    size: 18,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final largeText = MediaQuery.textScalerOf(context).scale(14) > 17;
            final stacked = largeText || constraints.maxWidth < 250;
            final title = ValueListenableBuilder<TextEditingValue>(
              valueListenable: titleController,
              builder: (context, value, _) => Text(
                value.text.trim().isEmpty ? 'Untitled' : value.text.trim(),
                maxLines: stacked ? 2 : 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
            );
            final author = ValueListenableBuilder<TextEditingValue>(
              valueListenable: authorController,
              builder: (context, value, _) => Text(
                value.text.trim().isEmpty
                    ? 'Unknown author'
                    : value.text.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            );
            final fetchButton = FilledButton.tonalIcon(
              onPressed: onFetchTap,
              style: FilledButton.styleFrom(
                minimumSize: stacked
                    ? const Size.fromHeight(44)
                    : const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
              label: const Text('Fetch metadata'),
            );

            if (stacked) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(alignment: Alignment.centerLeft, child: cover),
                  const SizedBox(height: 16),
                  title,
                  const SizedBox(height: 6),
                  author,
                  const SizedBox(height: 16),
                  fetchButton,
                ],
              );
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                cover,
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title,
                      const SizedBox(height: 6),
                      author,
                      const SizedBox(height: 16),
                      fetchButton,
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Sections and fields
// ---------------------------------------------------------------------------

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 14),
          child: Row(
            children: [
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: scheme.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
            ],
          ),
        ),
        ...children,
      ],
    );
  }
}

InputDecoration _fieldDecoration(
  BuildContext context,
  String label, {
  Widget? prefixIcon,
  Widget? suffixIcon,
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
    labelText: label,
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
    prefixIcon: prefixIcon,
    suffixIcon: suffixIcon,
    prefixIconColor: scheme.onSurfaceVariant,
    suffixIconColor: scheme.onSurfaceVariant,
    border: border(Colors.transparent, 0),
    enabledBorder: border(scheme.outlineVariant.withValues(alpha: 0.55)),
    focusedBorder: border(scheme.primary, 1.5),
    errorBorder: border(scheme.error),
    focusedErrorBorder: border(scheme.error, 1.5),
  );
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    this.maxLines = 1,
    this.keyboardType,
    this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final int maxLines;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      onChanged: onChanged,
      decoration: _fieldDecoration(context, label),
      textCapitalization: TextCapitalization.sentences,
    );
  }
}

class _LanguageDropdown extends StatelessWidget {
  const _LanguageDropdown({required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final entries = <String, String>{
      for (final entry in _languageNames.entries)
        if (entry.key.length == 2) entry.key: entry.value,
    };
    final current = value?.trim() ?? '';
    if (current.isNotEmpty && !entries.containsKey(current.toLowerCase())) {
      entries[current] = _languageName(current);
    }
    final selected = current.isEmpty ? null : current;
    final items = entries.entries
        .map(
          (entry) => DropdownMenuItem<String>(
            value: entry.key,
            child: Text(entry.value, overflow: TextOverflow.ellipsis),
          ),
        )
        .toList();

    return DropdownButtonFormField<String>(
      key: ValueKey('language-$selected'),
      initialValue: selected,
      isExpanded: true,
      decoration: _fieldDecoration(context, 'Language'),
      items: items,
      onChanged: onChanged,
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.controller,
    required this.hasDate,
    required this.onTap,
    required this.onClear,
  });

  final TextEditingController controller;
  final bool hasDate;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      readOnly: true,
      onTap: onTap,
      decoration: _fieldDecoration(
        context,
        'Publication date',
        prefixIcon: const Icon(Icons.event_outlined, size: 20),
        suffixIcon: hasDate
            ? IconButton(
                tooltip: 'Clear date',
                onPressed: onClear,
                icon: const Icon(Icons.close_rounded, size: 18),
              )
            : null,
      ),
    );
  }
}

class _GenreField extends StatelessWidget {
  const _GenreField({
    required this.genres,
    required this.onAdd,
    required this.onRemove,
  });

  final List<String> genres;
  final VoidCallback onAdd;
  final ValueChanged<String> onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Text(
            'Genre',
            style: theme.textTheme.labelLarge?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        if (genres.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final genre in genres)
                InputChip(
                  label: Text(genre),
                  onDeleted: () => onRemove(genre),
                  deleteIcon: const Icon(Icons.close_rounded, size: 18),
                  deleteButtonTooltipMessage: 'Remove $genre',
                  visualDensity: VisualDensity.compact,
                  backgroundColor: scheme.secondaryContainer,
                  side: BorderSide.none,
                  labelStyle: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: ActionChip(
            avatar: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add genre'),
            onPressed: onAdd,
            visualDensity: VisualDensity.compact,
            side: BorderSide(color: scheme.outlineVariant),
          ),
        ),
      ],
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
              decoration: _fieldDecoration(context, 'Series'),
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
