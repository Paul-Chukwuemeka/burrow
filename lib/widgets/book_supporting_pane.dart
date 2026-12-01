import 'package:flutter/material.dart';

import '../models/book.dart';
import '../theme/burrow_tokens.dart';
import '../utils/book_title.dart';
import 'book_cover.dart';
import 'linear_progress_indicator.dart';

/// Right-hand supporting pane for the expanded library layout.
///
/// The grid keeps its scroll position and selection while this pane shows the
/// tapped book. It is not a route: the back action closes it instead of
/// leaving the library.
class BookSupportingPane extends StatelessWidget {
  const BookSupportingPane({
    super.key,
    required this.book,
    required this.onRead,
    required this.onDetails,
    required this.onClose,
  });

  final Book book;
  final VoidCallback onRead;
  final VoidCallback onDetails;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final (badgeBg, badgeFg) = Burrow.formatTonal(scheme, book.format);

    return Material(
      key: const Key('supporting-book-pane'),
      color: scheme.surfaceContainerLow,
      child: SafeArea(
        left: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Selected book',
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close book details',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: onClose,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Center(
                child: SizedBox(
                  width: 140,
                  child: AspectRatio(
                    aspectRatio: Burrow.coverAspectRatio,
                    child: BookCover(book: book, borderRadius: Burrow.shapeSm),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                book.displayTitle,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (book.author.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  book.author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: Burrow.r(Burrow.shapeXs),
                    ),
                    child: Text(
                      book.format.name.toUpperCase(),
                      style: TextStyle(
                        color: badgeFg,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      book.progressSemantics,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              if (book.showProgress) ...[
                const SizedBox(height: 10),
                BurrowLinearProgressIndicator(
                  value: book.progress,
                  trackColor: scheme.surfaceContainerHighest,
                  color: scheme.primary,
                  height: 10,
                ),
              ],
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: onRead,
                icon: const Icon(Icons.menu_book_rounded),
                label: Text(
                  book.hasProgress ? 'Continue reading' : 'Start reading',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: onDetails,
                icon: const Icon(Icons.info_outline_rounded),
                label: const Text('Details'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
