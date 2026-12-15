import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../models/book.dart';
import '../theme/burrow_tokens.dart';
import '../theme/motion.dart';
import '../theme/selection_springs.dart';
import '../utils/book_title.dart';
import 'book_cover.dart';
import 'book_grid.dart';
import 'linear_progress_indicator.dart';

/// Grid card for a single book. Mirrors the library screen's `_BookTile`.
class BookCard extends StatefulWidget {
  const BookCard({
    super.key,
    required this.book,
    required this.onTap,
    this.onLongPress,
    this.subtitle,
    this.selected = false,
    this.selecting = false,
  });

  final Book book;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Whether this card is part of the current multi-select set.
  final bool selected;

  /// Whether multi-select mode is active, so unselected cards show the scrim
  /// and outlined selection ring.
  final bool selecting;

  /// Optional override for the text below the title (e.g. "#3" for series).
  final String? subtitle;

  @override
  State<BookCard> createState() => _BookCardState();
}

class _BookCardState extends State<BookCard> {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final book = widget.book;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: widget.selected,
        label:
            '${book.displayTitle}${book.author.isEmpty ? '' : ' by ${book.author}'}. '
            '${book.format.name.toUpperCase()}. ${book.progressSemantics}',
        hint: widget.selecting
            ? 'Double tap to toggle selection'
            : 'Double tap to read; long press for options',
        excludeSemantics: true,
        child: SpringValue(
          value: widget.selected ? 1 : 0,
          spring: SelectionSprings.selection,
          builder: (context, t) {
            final scale = 1 - 0.06 * t;
            final radius = 20 + 8 * t;
            final showScrim = widget.selecting && !widget.selected;
            final showBadge = widget.selected || widget.selecting;
            final ringColor = Theme.of(context).brightness == Brightness.dark
                ? scheme.onSurface
                : scheme.surface;
            return AnimatedScale(
              scale: scale,
              duration: Duration.zero,
              child: CustomPaint(
                foregroundPainter: widget.selected
                    ? _SelectionOutlinePainter(
                        color: scheme.primary,
                        radius: radius + 4.5,
                      )
                    : null,
                child: Stack(
                  children: [
                    PressableScale(
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          onTap: widget.onTap,
                          onLongPress: widget.onLongPress,
                          borderRadius: BorderRadius.circular(radius),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              AspectRatio(
                                aspectRatio: Burrow.coverAspectRatio,
                                child: _CoverArea(
                                  book: book,
                                  subtitle: widget.subtitle,
                                  borderRadius: radius,
                                ),
                              ),
                              _BookCaption(book: book),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (showScrim)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(radius),
                            child: ColoredBox(
                              color: scheme.scrim.withValues(alpha: 0.55),
                            ),
                          ),
                        ),
                      ),
                    if (showBadge)
                      Positioned(
                        top: 8,
                        left: 8,
                        child: IgnorePointer(
                          child: _SelectionBadge(
                            selected: widget.selected,
                            ringColor: ringColor,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Horizontal list row for a single book. Used in list layout mode.
class BookListCard extends StatefulWidget {
  const BookListCard({
    super.key,
    required this.book,
    required this.onTap,
    this.onLongPress,
    this.selected = false,
    this.selecting = false,
  });

  final Book book;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Whether this row is part of the current multi-select set.
  final bool selected;

  /// Whether multi-select mode is active, so unselected rows show the
  /// outlined ring.
  final bool selecting;

  @override
  State<BookListCard> createState() => _BookListCardState();
}

class _BookListCardState extends State<BookListCard> {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final book = widget.book;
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
    final trackColor = scheme.outlineVariant;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        selected: widget.selected,
        label:
            '${book.displayTitle}${book.author.isEmpty ? '' : ' by ${book.author}'}. ${book.progressSemantics}',
        hint: widget.selecting
            ? 'Double tap to toggle selection'
            : 'Double tap to read; long press for options',
        excludeSemantics: true,
        child: SpringValue(
          value: widget.selected ? 1 : 0,
          spring: SelectionSprings.selection,
          builder: (context, t) {
            final radius = 20 + 8 * t;
            final selectedBackground = scheme.brightness == Brightness.dark
                ? Color.lerp(
                    scheme.secondaryContainer,
                    scheme.onSecondaryContainer,
                    0.16,
                  )!
                : Color.lerp(scheme.secondaryContainer, scheme.surface, 0.25)!;
            final background = Color.lerp(
              scheme.surfaceContainer,
              selectedBackground,
              t.clamp(0.0, 1.0),
            )!;
            final showBadge = widget.selected || widget.selecting;
            return PressableScale(
              child: Material(
                color: background,
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(radius),
                ),
                clipBehavior: Clip.hardEdge,
                child: InkWell(
                  onTap: widget.onTap,
                  onLongPress: widget.onLongPress,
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
                            borderRadius: 16,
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
                        if (showBadge) ...[
                          const SizedBox(width: 8),
                          _SelectionBadge(
                            selected: widget.selected,
                            ringColor: scheme.outline,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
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
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 8),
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
    this.subtitle,
    this.borderRadius = 16,
  });

  final Book book;
  final bool showProgress;
  final String? subtitle;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final started = book.showProgress;

    return Stack(
      fit: StackFit.expand,
      children: [
        Hero(
          tag: 'tile-${book.id}',
          child: BookCover(book: book, borderRadius: borderRadius),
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

/// Runs a [SpringDescription] simulation whenever [value] changes and rebuilds
/// with the current spring position.
class SpringValue extends StatefulWidget {
  const SpringValue({
    super.key,
    required this.value,
    required this.spring,
    required this.builder,
  });

  final double value;
  final SpringDescription spring;
  final Widget Function(BuildContext context, double value) builder;

  @override
  State<SpringValue> createState() => _SpringValueState();
}

class _SpringValueState extends State<SpringValue>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late double _target;

  @override
  void initState() {
    super.initState();
    _target = widget.value;
    _controller = AnimationController.unbounded(vsync: this)..value = _target;
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && _controller.value != _target) {
        _controller.value = _target;
      }
    });
  }

  @override
  void didUpdateWidget(covariant SpringValue oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) {
      _target = widget.value;
      if (shouldReduceMotion(context)) {
        _controller.stop();
        _controller.value = _target;
      } else {
        _controller.animateWith(
          SpringSimulation(
            widget.spring,
            _controller.value,
            _target,
            _controller.velocity,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (shouldReduceMotion(context)) {
      return widget.builder(context, widget.value);
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => widget.builder(context, _controller.value),
    );
  }
}

class _SelectionBadge extends StatelessWidget {
  const _SelectionBadge({required this.selected, required this.ringColor});

  final bool selected;
  final Color ringColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 32,
      height: 32,
      child: selected
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.primary,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.check_rounded,
                size: 20,
                color: scheme.onPrimary,
              ),
            )
          : DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: ringColor, width: 2),
              ),
            ),
    );
  }
}

class _SelectionOutlinePainter extends CustomPainter {
  const _SelectionOutlinePainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(0, 0, size.width, size.height).inflate(4.5);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(covariant _SelectionOutlinePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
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
