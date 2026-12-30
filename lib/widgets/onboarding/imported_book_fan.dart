import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/book.dart';
import '../../utils/book_title.dart';

/// Final-screen book stack tuning.
const double kBookStackCardWidth = 96;
const double kBookStackCardHeight = 140;
const double kBookStackCardRadius = 12;
const double kBookStackSpread = 28;

/// Tablet scaling for the final book stack.
const double kBookStackPhoneReferenceWidth = 412;
const double kBookStackTabletMaxScale = 1.4;

/// Fan angles in degrees, left to right.
const List<double> kBookStackAngles = [-8, 0, 8];

/// Staggered spring entrance timing.
const Duration kBookStackSpringDuration = Duration(milliseconds: 620);
const Duration kBookStackStaggerDelay = Duration(milliseconds: 60);

/// A small fan of the newest imported covers. Gives the finished scan a
/// visual payoff instead of a bare count, using real covers when present and
/// a letter card otherwise.
class ImportedBookFan extends StatefulWidget {
  const ImportedBookFan({
    super.key,
    required this.books,
    this.totalCount,
    this.coverWidth = kBookStackCardWidth,
  });

  final List<Book> books;

  /// The true number of books added. The fan shows at most three covers, but
  /// the screen reader must hear the full count.
  final int? totalCount;

  /// Kept for callers/tests that used to size the old single-column fan.
  final double coverWidth;

  @override
  State<ImportedBookFan> createState() => _ImportedBookFanState();
}

class _ImportedBookFanState extends State<ImportedBookFan>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  bool _reduceMotion = false;
  bool _started = false;

  int get _cardCount => widget.books.length > 3 ? 3 : widget.books.length;

  Duration get _totalDuration =>
      kBookStackSpringDuration +
      kBookStackStaggerDelay * math.max(0, _cardCount - 1);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (_started && reduce == _reduceMotion) return;
    _reduceMotion = reduce;
    _started = true;
    _play();
  }

  @override
  void didUpdateWidget(covariant ImportedBookFan oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.books.length != widget.books.length) {
      _play();
    }
  }

  void _play() {
    _controller.duration = _totalDuration;
    if (_reduceMotion) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _spring(double t) {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    const damping = 0.82;
    const cycles = 1.35;
    final omega = 2 * math.pi * cycles;
    final damped = omega * math.sqrt(1 - damping * damping);
    double raw(double x) =>
        1 -
        math.exp(-damping * omega * x) *
            (math.cos(damped * x) +
                (damping / math.sqrt(1 - damping * damping)) *
                    math.sin(damped * x));
    final end = raw(1);
    return raw(t) / end;
  }

  double _cardProgress(int delayIndex) {
    if (_reduceMotion) return 1;
    final totalMs = _totalDuration.inMilliseconds;
    final springMs = kBookStackSpringDuration.inMilliseconds;
    if (totalMs <= 0 || springMs <= 0) return 1;
    final start =
        (delayIndex * kBookStackStaggerDelay.inMilliseconds) / totalMs;
    final end = start + springMs / totalMs;
    final local = ((_controller.value - start) / (end - start)).clamp(0.0, 1.0);
    return _spring(local).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.books.isEmpty) return const SizedBox.shrink();
    final shown = widget.books.take(3).toList();
    final count = widget.totalCount ?? widget.books.length;
    final widthScale =
        (MediaQuery.sizeOf(context).width / kBookStackPhoneReferenceWidth)
            .clamp(1.0, kBookStackTabletMaxScale);
    final spread = kBookStackSpread * widthScale;

    // Draw order puts the centre card last so it sits on top of the fan.
    final List<_CardSpec> specs;
    if (shown.length == 1) {
      specs = [_CardSpec(book: shown[0], delayIndex: 0, angle: 0, dx: 0)];
    } else if (shown.length == 2) {
      specs = [
        _CardSpec(
          book: shown[0],
          delayIndex: 0,
          angle: kBookStackAngles[0],
          dx: -spread * 0.65,
        ),
        _CardSpec(
          book: shown[1],
          delayIndex: 1,
          angle: kBookStackAngles[2],
          dx: spread * 0.65,
        ),
      ];
    } else {
      specs = [
        _CardSpec(
          book: shown[0],
          delayIndex: 0,
          angle: kBookStackAngles[0],
          dx: -spread,
        ),
        _CardSpec(
          book: shown[2],
          delayIndex: 2,
          angle: kBookStackAngles[2],
          dx: spread,
        ),
        _CardSpec(
          book: shown[1],
          delayIndex: 1,
          angle: kBookStackAngles[1],
          dx: 0,
        ),
      ];
    }

    return Semantics(
      label: count == 1
          ? '1 book added to your library'
          : '$count books added to your library',
      child: SizedBox(
        height: (kBookStackCardHeight + 32) * widthScale,
        width: (kBookStackCardWidth + kBookStackSpread * 2 + 36) * widthScale,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                for (final spec in specs)
                  Builder(
                    builder: (context) {
                      final t = _cardProgress(spec.delayIndex);
                      final opacity = t.clamp(0.0, 1.0);
                      final scale = 0.82 + 0.18 * t;
                      final lift = 14 * widthScale * (1 - t);
                      return Transform.translate(
                        offset: Offset(spec.dx, lift),
                        child: Opacity(
                          opacity: opacity,
                          child: Transform.scale(
                            scale: scale,
                            child: Transform.rotate(
                              angle: spec.angle * math.pi / 180,
                              child: _BookCard(
                                book: spec.book,
                                scale: widthScale,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CardSpec {
  const _CardSpec({
    required this.book,
    required this.delayIndex,
    required this.angle,
    required this.dx,
  });

  final Book book;
  final int delayIndex;
  final double angle;
  final double dx;
}

class _BookCard extends StatelessWidget {
  const _BookCard({required this.book, required this.scale});

  final Book book;
  final double scale;

  bool get _hasCover {
    final path = book.coverPath;
    if (path == null || path.isEmpty) return false;
    return File(path).existsSync();
  }

  @override
  Widget build(BuildContext context) {
    final width = kBookStackCardWidth * scale;
    final height = kBookStackCardHeight * scale;
    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(kBookStackCardRadius * scale),
        child: _hasCover
            ? Image.file(
                File(book.coverPath!),
                width: width,
                height: height,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                cacheWidth: (300 * scale).round(),
                cacheHeight: (450 * scale).round(),
                errorBuilder: (_, _, _) =>
                    _LetterCard(book: book, scale: scale),
              )
            : _LetterCard(book: book, scale: scale),
      ),
    );
  }
}

class _LetterCard extends StatelessWidget {
  const _LetterCard({required this.book, required this.scale});

  final Book book;
  final double scale;

  String get _letter {
    var title = book.displayTitle.trim();
    if (title.isEmpty) title = book.title.trim();
    final base = title.split(RegExp(r'[/\\]')).last.trim();
    if (base.isEmpty) return '?';
    return String.fromCharCode(base.runes.first).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.secondaryContainer,
      child: Center(
        child: MediaQuery.withNoTextScaling(
          child: Text(
            _letter,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Fraunces',
              fontSize: 52 * scale,
              fontWeight: FontWeight.w700,
              height: 1,
              color: scheme.onSecondaryContainer,
            ),
          ),
        ),
      ),
    );
  }
}
