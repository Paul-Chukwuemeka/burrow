import 'package:flutter/material.dart';

import '../db/database.dart' as db;
import '../models/book.dart';
import '../services/library_service.dart';
import 'book_cover.dart';

/// M3 uncontained carousel of collection cards.
class CollectionsCarousel extends StatelessWidget {
  const CollectionsCarousel({
    super.key,
    required this.collections,
    required this.library,
    required this.onOpen,
    this.onLongPress,
    this.leading = const [],
    this.trailing = const [],
  });

  final List<db.Collection> collections;
  final LibraryService library;
  final ValueChanged<db.Collection> onOpen;
  final ValueChanged<db.Collection>? onLongPress;
  final List<Widget> leading;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 200,
      child: CarouselView(
        itemExtent: 256,
        padding: const EdgeInsets.only(left: 20, right: 20),
        backgroundColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        enableSplash: false,
        children: [
          for (final item in leading)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: item,
            ),
          for (final collection in collections)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: CollectionCarouselCard(
                key: ValueKey(collection.id),
                collection: collection,
                library: library,
                onTap: () => onOpen(collection),
                onLongPress: onLongPress == null
                    ? null
                    : () => onLongPress!(collection),
              ),
            ),
          for (final item in trailing)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: item,
            ),
        ],
      ),
    );
  }
}

class CollectionCarouselCard extends StatefulWidget {
  const CollectionCarouselCard({
    super.key,
    required this.collection,
    required this.library,
    required this.onTap,
    this.onLongPress,
  });

  final db.Collection collection;
  final LibraryService library;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  State<CollectionCarouselCard> createState() => _CollectionCarouselCardState();
}

class _CollectionCarouselCardState extends State<CollectionCarouselCard> {
  CollectionPreview? _preview;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    widget.library.addListener(_reload);
    _load();
  }

  @override
  void didUpdateWidget(CollectionCarouselCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.library != widget.library) {
      oldWidget.library.removeListener(_reload);
      widget.library.addListener(_reload);
      _load();
    } else if (oldWidget.collection.id != widget.collection.id) {
      _load();
    }
  }

  @override
  void dispose() {
    widget.library.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    final preview = await widget.library.getCollectionPreview(
      widget.collection.id,
    );
    if (!mounted || request != _request) return;
    setState(() => _preview = preview);
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final books = preview?.books ?? const <Book>[];
    final count = preview?.count;
    final subtitle = count == null
        ? ''
        : count == 0
        ? 'No books yet'
        : '$count book${count == 1 ? '' : 's'}';
    final semanticsLabel =
        '${widget.collection.name} collection, '
        '${count == null ? 'loading' : '$count book${count == 1 ? '' : 's'}'}';

    return _CarouselCard(
      title: widget.collection.name,
      subtitle: subtitle,
      books: books,
      semanticsLabel: semanticsLabel,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
    );
  }
}

/// Card for a smart group (Reading, Finished, New) shown before collections.
class SmartGroupCarouselCard extends StatelessWidget {
  const SmartGroupCarouselCard({
    super.key,
    required this.title,
    required this.books,
    required this.onTap,
  });

  final String title;
  final List<Book> books;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final count = books.length;
    return _CarouselCard(
      title: title,
      subtitle: '$count book${count == 1 ? '' : 's'}',
      books: books,
      semanticsLabel: '$title group, $count book${count == 1 ? '' : 's'}',
      onTap: onTap,
    );
  }
}

class _CarouselCard extends StatelessWidget {
  const _CarouselCard({
    required this.title,
    required this.subtitle,
    required this.books,
    required this.semanticsLabel,
    required this.onTap,
    this.onLongPress,
  });

  final String title;
  final String subtitle;
  final List<Book> books;
  final String semanticsLabel;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      label: semanticsLabel,
      excludeSemantics: true,
      child: Card.filled(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: i < books.length
                            ? BookCover(
                                book: books[i],
                                borderRadius: 8,
                                enforceAspect: true,
                              )
                            : const _CoverPlaceholder(),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AspectRatio(
      aspectRatio: 2 / 3,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );
  }
}

/// Shown in place of the carousel when the library has no collections.
class CreateCollectionCard extends StatelessWidget {
  const CreateCollectionCard({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card.filled(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 140,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.add_rounded,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Create collection',
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
