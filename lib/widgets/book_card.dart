import 'package:flutter/material.dart';
import '../theme/motion.dart';

import '../models/book.dart';
import '../theme/burrow_tokens.dart';
import '../utils/book_title.dart';
import 'book_cover.dart';
import 'book_grid.dart';
import 'linear_progress_indicator.dart';

/// Grid card for a single book. Mirrors the library screen's `_BookTile`.
class BookCard extends StatelessWidget {
  const BookCard({
    super.key,
    required this.book,
    required this.onTap,
    this.onLongPress,
    this.subtitle,
    this.selected = false,
  });

  final Book book;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Whether the card shows the multi-select checkbox overlay.
  final bool selected;

  /// Optional override for the text below the title (e.g. "#3" for series).
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        button: true,
        label:
            '${book.displayTitle}${book.author.isEmpty ? '' : ' by ${book.author}'}. '
            '${book.format.name.toUpperCase()}. ${book.progressSemantics}',
        hint: 'Double tap to read; long press for options',
        excludeSemantics: true,
        child: PressableScale(
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              onLongPress: onLongPress,
              borderRadius: Burrow.r(Burrow.shapeMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(
                    aspectRatio: Burrow.coverAspectRatio,
                    child: _CoverArea(
                      book: book,
                      selected: selected,
                      subtitle: subtitle,
                    ),
                  ),
                  _BookCaption(book: book),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Horizontal list row for a single book. Used in list layout mode.
class BookListCard extends StatelessWidget {
  const BookListCard({
    super.key,
    required this.book,
    required this.onTap,
    this.onLongPress,
    this.selected = false,
  });

  final Book book;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Whether the card shows the multi-select checkbox overlay.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final titleStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w700,
      fontSize: 14,
      height: 1.25,
      color: scheme.onSurface,
    );
    final metaStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontSize: 12,
    );

    final formatLabel = book.format.name.toUpperCase();
    // The card surface is surfaceContainerHighest, so a track of the same
    // colour is invisible. outlineVariant follows the theme in light, dark
    // and OLED, keeping the unfilled part of the bar visible in every mode.
    final trackColor = scheme.outlineVariant;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        label:
            '${book.displayTitle}${book.author.isEmpty ? '' : ' by ${book.author}'}. ${book.progressSemantics}',
        hint: 'Double tap to read; long press for options',
        excludeSemantics: true,
        child: PressableScale(
          child: DecoratedBox(
            decoration: BoxDecoration(borderRadius: Burrow.r(Burrow.shapeMd)),
            child: Material(
              color: scheme.surfaceContainerHighest,
              shape: RoundedSuperellipseBorder(
                borderRadius: Burrow.r(Burrow.shapeMd),
              ),
              clipBehavior: Clip.hardEdge,
              child: InkWell(
                onTap: onTap,
                onLongPress: onLongPress,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 88,
                        height: 132,
                        child: _CoverArea(
                          book: book,
                          showProgress: false,
                          selected: selected,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 132),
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
                                    style: titleStyle,
                                  ),
                                  const SizedBox(height: 2),
                                  if (book.author.isNotEmpty)
                                    Text(
                                      book.author,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: metaStyle,
                                    ),
                                  const SizedBox(height: 3),
                                  Text(formatLabel, style: metaStyle),
                                ],
                              ),
                              if (book.showProgress)
                                Positioned(
                                  bottom: 26,
                                  left: 0,
                                  right: 0,
                                  child: BurrowLinearProgressIndicator(
                                    value: book.progress,
                                    trackColor: trackColor,
                                    color: scheme.primary,
                                    height: 8,
                                    waveAmplitude: 0,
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
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Private helpers
// ---------------------------------------------------------------------------

class _BookCaption extends StatelessWidget {
  const _BookCaption({required this.book});

  final Book book;

  String get _formatLabel => book.format.name.toUpperCase();

  String? get _trailingLabel {
    // A finished card already shows a "Finished" badge over the cover.
    if (book.isFinished) return null;
    if (book.progress > 0) return '${(book.progress * 100).round()}%';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final metaStyle = TextStyle(
      fontSize: kBookCardMetaSize,
      height: 1.3,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.05,
      color: scheme.onSurfaceVariant,
    );
    final trailing = _trailingLabel;
    return Padding(
      padding: const EdgeInsets.only(top: 7, left: 1, right: 1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            book.displayTitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: kBookCardTitleSize,
              height: 1.28,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.01,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            book.author.isEmpty ? ' ' : book.author,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: kBookCardMetaSize,
              height: 1.36,
              fontWeight: FontWeight.w400,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              Expanded(
                child: Text(
                  _formatLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: metaStyle,
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 6),
                Text(trailing, maxLines: 1, style: metaStyle),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _CoverArea extends StatelessWidget {
  const _CoverArea({
    required this.book,
    this.showProgress = true,
    this.selected = false,
    this.subtitle,
  });

  final Book book;
  final bool showProgress;
  final bool selected;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final started = book.showProgress;

    return Stack(
      fit: StackFit.expand,
      children: [
        Hero(
          tag: 'tile-${book.id}',
          child: BookCover(book: book, borderRadius: 4),
        ),
        if (started && showProgress)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 26,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.5),
                  ],
                ),
              ),
            ),
          ),
        if (selected)
          Positioned(
            top: 8,
            left: 8,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: scheme.onPrimaryContainer.withValues(alpha: 0.35),
                ),
              ),
              child: Icon(
                Icons.check_box_rounded,
                size: 18,
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
        if (subtitle != null || book.isFinished)
          Positioned(
            left: 8,
            bottom: started && showProgress ? 16 : 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.surface.withValues(alpha: 0.82),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                subtitle ?? 'Finished',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        if (started && showProgress)
          Positioned(
            left: 7,
            right: 7,
            bottom: 7,
            child: BurrowLinearProgressIndicator(
              value: book.progress.clamp(0, 1),
              height: 6,
              animate: false,
              waveAmplitude: 0,
              trackColor: Colors.white.withValues(alpha: 0.38),
              color: Colors.white,
            ),
          ),
      ],
    );
  }
}

/// Press-to-scale animation wrapper. Shrinks to 96 % on pointer-down and
/// springs back on release.
class PressableScale extends StatefulWidget {
  const PressableScale({super.key, required this.child});

  final Widget child;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return Listener(
      // A pointer sequence can outlive its widget if the tree changes
      // mid-gesture; never call setState on a disposed state.
      onPointerDown: (_) {
        if (mounted) setState(() => _down = true);
      },
      onPointerUp: (_) {
        if (mounted) setState(() => _down = false);
      },
      onPointerCancel: (_) {
        if (mounted) setState(() => _down = false);
      },
      child: AnimatedScale(
        scale: _down ? 0.96 : 1,
        duration: motionDuration(context, MotionTokens.spatialFast),
        curve: _down ? MotionTokens.spatialCurve : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}
