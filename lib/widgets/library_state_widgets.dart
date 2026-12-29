import 'package:flutter/material.dart';

import '../models/book.dart';
import '../theme/burrow_tokens.dart';
import '../theme/expressive_buttons.dart';
import '../utils/book_title.dart';
import 'book_card.dart';
import 'book_cover.dart';
import 'linear_progress_indicator.dart';
import 'm3_loading_indicator.dart';

enum StatusType { scanning, importing, extracting, completed, failed }

class BusyState extends StatelessWidget {
  const BusyState({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const M3LoadingIndicator(
            size: 44,
            semanticsLabel: 'Growing your burrow',
          ),
          const SizedBox(height: 20),
          Text(
            'Growing your burrow…',
            style: Theme.of(
              context,
            ).textTheme.bodyLarge?.copyWith(color: Theme.of(context).hintColor),
          ),
        ],
      ),
    );
  }
}

/// Compact notice shown when a search or filter hides every book in scope.
///
/// Deliberately not a centred empty-library hero: it sits directly under the
/// control toolbar as a quiet, left-aligned card so the two empty states read
/// as different situations.
class NoResults extends StatelessWidget {
  const NoResults({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            border: Border.all(color: scheme.outlineVariant),
            borderRadius: Burrow.r(Burrow.shapeSm),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(
                  Icons.filter_alt_off_outlined,
                  size: 22,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Nothing matches',
                        textAlign: TextAlign.start,
                        style: text.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.1,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Try another word or clear the filters.',
                        textAlign: TextAlign.start,
                        style: text.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.35,
                        ),
                      ),
                    ],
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

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.onPickFile,
    required this.onScan,
    this.title = 'Your burrow is empty',
    this.message = 'Import a file or scan your device\nfor EPUB, TXT and PDF books.',
    this.scanLabel = 'Scan device',
  });

  final VoidCallback onPickFile;
  final VoidCallback onScan;
  final String title;
  final String message;
  final String scanLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 104,
              height: 104,
              decoration: ShapeDecoration(
                color: scheme.secondaryContainer,
                shape: RoundedSuperellipseBorder(
                  borderRadius: Burrow.r(Burrow.shapeXl),
                ),
              ),
              child: Icon(
                Icons.auto_stories_outlined,
                size: 46,
                color: scheme.onSecondaryContainer,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 30),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(210, ExpressiveButtons.mediumHeight),
              ),
              onPressed: onPickFile,
              icon: const Icon(Icons.upload_file_outlined),
              label: const Text('Import file'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(210, ExpressiveButtons.mediumHeight),
              ),
              onPressed: onScan,
              icon: const Icon(Icons.travel_explore_outlined),
              label: Text(scanLabel),
            ),
          ],
        ),
      ),
    );
  }
}

class EmptyTabState extends StatelessWidget {
  const EmptyTabState({
    super.key,
    required this.icon,
    required this.message,
    required this.detail,
  });

  final IconData icon;
  final String message;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 64, color: scheme.outlineVariant),
          const SizedBox(height: 16),
          Text(
            message,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            detail,
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class StatusBanner extends StatelessWidget {
  const StatusBanner({
    super.key,
    required this.status,
    required this.completed,
    required this.total,
    this.bookTitle,
    this.result,
    this.onRetry,
    this.onDismiss,
  });

  final StatusType status;
  final int completed;
  final int total;
  final String? bookTitle;
  final String? result;

  /// Retry is only offered for [StatusType.failed], where repeating the
  /// operation is safe.
  final VoidCallback? onRetry;

  /// Dismisses a failed banner. Completion banners disappear on their own.
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = switch (status) {
      StatusType.scanning => 'Scanning for books…',
      StatusType.importing =>
        total > 0 ? 'Importing books… $completed / $total' : 'Importing books…',
      StatusType.extracting =>
        total > 0
            ? 'Extracting metadata… $completed / $total'
            : 'Extracting metadata…',
      StatusType.completed => result ?? 'Done',
      StatusType.failed => result ?? 'Something went wrong',
    };
    final failed = status == StatusType.failed;
    // Scanning has no denominator, so it shows the morph loader; import and
    // extraction report a real fraction and keep the determinate ring.
    final scanProgress = status != StatusType.scanning && total > 0
        ? completed / total
        : null;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.3)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: status == StatusType.completed
                      ? Icon(
                          Icons.check_circle_rounded,
                          size: 18,
                          color: scheme.primary,
                        )
                      : failed
                      ? Icon(
                          Icons.error_outline_rounded,
                          size: 18,
                          color: scheme.error,
                        )
                      : scanProgress != null
                      ? CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: scheme.primary,
                          value: scanProgress,
                        )
                      : M3LoadingIndicator(size: 18, color: scheme.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        text,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      if (bookTitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          bookTitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (failed && (onRetry != null || onDismiss != null)) ...[
              const SizedBox(height: 4),
              // Start-aligned so the docked FAB cannot cover the actions.
              Padding(
                padding: const EdgeInsets.only(left: 30),
                child: Row(
                  children: [
                    if (onRetry != null)
                      TextButton(
                        onPressed: onRetry,
                        child: const Text('Retry'),
                      ),
                    if (onDismiss != null)
                      TextButton(
                        onPressed: onDismiss,
                        child: const Text('Dismiss'),
                      ),
                  ],
                ),
              ),
            ],
            if (total > 0 &&
                status != StatusType.scanning &&
                status != StatusType.failed) ...[
              const SizedBox(height: 10),
              BurrowLinearProgressIndicator(
                value: completed / total,
                height: 8,
                trackColor: scheme.primaryContainer,
                color: scheme.primary,
                semanticsLabel: 'Import progress',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ContinueCard extends StatelessWidget {
  const ContinueCard({super.key, required this.book, required this.onTap});

  final Book book;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final onCard = scheme.onPrimaryContainer;
    return Semantics(
      button: true,
      label:
          '${book.hasProgress ? 'Continue reading' : 'Start reading'} '
          '${book.displayTitle}. ${book.progressSemantics}',
      excludeSemantics: true,
      child: PressableScale(
        child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: Burrow.r(Burrow.shapeSm)),
          child: Material(
            color: scheme.primaryContainer,
            shape: RoundedSuperellipseBorder(
              borderRadius: Burrow.r(Burrow.shapeSm),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(10),
                // Adaptive height: the cover pins the minimum at 165 logical
                // px, but the text column sizes itself so 1.3–2.0x system text
                // scales grow the card instead of overflowing the Row.
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 165,
                      child: AspectRatio(
                        aspectRatio: Burrow.coverAspectRatio,
                        child: Hero(
                          tag: 'hero-${book.id}',
                          child: BookCover(
                            book: book,
                            borderRadius: Burrow.shapeMd - 2,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 165),
                        child: Stack(
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  book.displayTitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleLarge
                                      ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: onCard,
                                      ),
                                ),
                                if (book.author.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      book.author,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: onCard.withValues(
                                              alpha: 0.75,
                                            ),
                                          ),
                                    ),
                                  ),
                              ],
                            ),
                            Positioned(
                              bottom: 33,
                              left: 0,
                              right: 0,
                              child: book.showProgress
                                  ? BurrowLinearProgressIndicator(
                                      value: book.progress.clamp(0, 1),
                                      height: 10,
                                      trackColor: onCard.withValues(
                                        alpha: 0.22,
                                      ),
                                      color: onCard,
                                    )
                                  : Text(
                                      'Not started',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: onCard.withValues(
                                              alpha: 0.75,
                                            ),
                                          ),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
