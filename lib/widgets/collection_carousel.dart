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
      child: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: CarouselView(
          itemExtent: 256,
          padding: EdgeInsets.zero,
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
    final semanticsLabel =
        '${widget.collection.name} collection, '
        '${count == null ? 'loading' : '$count book${count == 1 ? '' : 's'}'}';

    return _CarouselCard(
      title: widget.collection.name,
      count: count,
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
      count: count,
      books: books,
      semanticsLabel: '$title group, $count book${count == 1 ? '' : 's'}',
      onTap: onTap,
    );
  }
}

class _CarouselCard extends StatelessWidget {
  const _CarouselCard({
    required this.title,
    required this.count,
    required this.books,
    required this.semanticsLabel,
    required this.onTap,
    this.onLongPress,
  });

  final String title;
  final int? count;
  final List<Book> books;
  final String semanticsLabel;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  static const _radius = 16.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final covers = books.take(3).toList();
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(_radius),
    );

    final countText = count == null
        ? null
        : '$count book${count == 1 ? '' : 's'}';
    final Widget card;
    if (covers.isEmpty) {
      card = Card.filled(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: shape,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Icon(
                Icons.collections_bookmark_outlined,
                size: 44,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.55),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (countText != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      countText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Positioned.fill(
              child: Material(
                color: Colors.transparent,
                child: InkWell(onTap: onTap, onLongPress: onLongPress),
              ),
            ),
          ],
        ),
      );
    } else {
      card = Card.filled(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: shape,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final book in covers)
                  Expanded(
                    child: BookCover(
                      book: book,
                      borderRadius: 0,
                      spine: false,
                      enforceAspect: false,
                      showPlaceholderText: false,
                    ),
                  ),
              ],
            ),
            const IgnorePointer(child: _BottomScrim()),
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (countText != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      countText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: Colors.white.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Positioned.fill(
              child: Material(
                color: Colors.transparent,
                child: InkWell(onTap: onTap, onLongPress: onLongPress),
              ),
            ),
          ],
        ),
      );
    }

    return Semantics(
      button: true,
      label: semanticsLabel,
      excludeSemantics: true,
      child: card,
    );
  }
}

class _BottomScrim extends StatelessWidget {
  const _BottomScrim();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.45, 1.0],
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.80)],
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
