import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/widgets/scrubber_geometry.dart';
import 'package:flutter/material.dart';

/// A purpose-built page scrubber: a thin book-progress track with chapter
/// ticks, a band for the current chapter, and a pill thumb.
///
/// The value domain is the caller's: EPUB uses a 0-based flat page index,
/// PDF and comics use a 1-based page number. Dragging previews locally;
/// [onChanged] is called once on release.
class PageScrubber extends StatefulWidget {
  const PageScrubber({
    super.key,
    required this.value,
    required this.max,
    required this.theme,
    this.onChanged,
    this.min = 0,
    this.chapterStarts = const <int>[],
    this.previewLabel,
    this.semanticLabel,
    this.semanticValueLabel,
    this.height = 24,
  });

  /// Height of the scrubber's touch target. The track is painted centred in
  /// this box, so callers can make the bottom chrome taller without changing
  /// the track geometry.
  final double height;

  final int value;
  final int max;
  final ReaderTheme theme;
  final ValueChanged<int>? onChanged;
  final int min;
  final List<int> chapterStarts;
  final String Function(int value)? previewLabel;
  final String? semanticLabel;
  final String Function(int value)? semanticValueLabel;

  @override
  State<PageScrubber> createState() => _PageScrubberState();
}

class _PageScrubberState extends State<PageScrubber> {
  final GlobalKey _key = GlobalKey();
  int? _previewValue;
  int? _lastCommitted;

  int get _displayValue => _previewValue ?? widget.value;

  @override
  void didUpdateWidget(covariant PageScrubber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) _lastCommitted = null;
  }

  int _clampToDomain(int value) {
    if (value < widget.min) return widget.min;
    if (value > widget.max) return widget.max;
    return value;
  }

  String _valueLabel(int value) =>
      widget.semanticValueLabel?.call(value) ?? '${value + 1}';

  void _commit(int value) {
    // A tap and the drag recognizer can both deliver pointer-up; commit once.
    if (_lastCommitted == value) return;
    _lastCommitted = value;
    if (value != widget.value) widget.onChanged?.call(value);
  }

  int? _valueFromGlobal(Offset globalPosition) {
    final box = _key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    final local = box.globalToLocal(globalPosition);
    final geometry = ScrubberGeometry(
      max: widget.max,
      chapterStarts: widget.chapterStarts,
    );
    return _clampToDomain(geometry.valueAtOffset(local.dx, box.size.width));
  }

  void _commitAt(Offset globalPosition) {
    final value = _valueFromGlobal(globalPosition);
    if (mounted) setState(() => _previewValue = null);
    if (value != null) _commit(value);
  }

  void _updateFromGlobal(Offset globalPosition) {
    final next = _valueFromGlobal(globalPosition);
    if (next == null || next == _previewValue) return;
    setState(() => _previewValue = next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final value = _displayValue;
    final dragging = _previewValue != null;
    final increased = _clampToDomain(value + 1);
    final decreased = _clampToDomain(value - 1);
    return Semantics(
      slider: true,
      label: widget.semanticLabel ?? 'Page scrubber',
      value: _valueLabel(value),
      increasedValue: _valueLabel(increased),
      decreasedValue: _valueLabel(decreased),
      onIncrease: () => _commit(increased),
      onDecrease: () => _commit(decreased),
      child: SizedBox(
        height: widget.height,
        child: GestureDetector(
          key: _key,
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) => _commitAt(details.globalPosition),
          onHorizontalDragStart: (details) =>
              _updateFromGlobal(details.globalPosition),
          onHorizontalDragUpdate: (details) =>
              _updateFromGlobal(details.globalPosition),
          onHorizontalDragEnd: (_) {
            final preview = _previewValue;
            if (mounted) setState(() => _previewValue = null);
            if (preview != null) _commit(preview);
          },
          child: LayoutBuilder(
            builder: (context, constraints) {
              final fraction = widget.max <= 0
                  ? 0.0
                  : (value / widget.max).toDouble();
              final bubbleLeft = (fraction * constraints.maxWidth)
                  .clamp(0.0, constraints.maxWidth)
                  .toDouble();
              return Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(
                    size: Size.infinite,
                    painter: _ScrubberPainter(
                      value: value,
                      max: widget.max,
                      chapterStarts: widget.chapterStarts,
                      accent: theme.accent,
                      muted: theme.muted,
                      background: theme.background,
                      tickColor: theme.text.withValues(alpha: 0.55),
                      dragging: dragging,
                    ),
                  ),
                  if (dragging && widget.previewLabel != null)
                    Positioned(
                      left: bubbleLeft,
                      top: 0,
                      child: FractionalTranslation(
                        translation: const Offset(-0.5, 0),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black87,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            widget.previewLabel?.call(_previewValue!) ?? '',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ScrubberPainter extends CustomPainter {
  _ScrubberPainter({
    required this.value,
    required this.max,
    required this.chapterStarts,
    required this.accent,
    required this.muted,
    required this.background,
    required this.tickColor,
    required this.dragging,
  });

  final int value;
  final int max;
  final List<int> chapterStarts;
  final Color accent;
  final Color muted;
  final Color background;
  final Color tickColor;
  final bool dragging;

  @override
  void paint(Canvas canvas, Size size) {
    final geometry = ScrubberGeometry(max: max, chapterStarts: chapterStarts);
    double xFor(int v) => max <= 0 ? 0.0 : (v / max) * size.width;
    final centerY = size.height / 2;

    final track = Rect.fromLTWH(0, centerY - 2, size.width, 4);
    canvas.drawRRect(
      RRect.fromRectAndRadius(track, const Radius.circular(2)),
      Paint()..color = muted.withValues(alpha: 0.3),
    );

    final fillWidth = xFor(value);
    if (fillWidth > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, centerY - 2, fillWidth, 4),
          const Radius.circular(2),
        ),
        Paint()..color = accent,
      );
    }

    final band = geometry.bandFor(value);
    if (band != null && max > 0) {
      final start = xFor(band.start);
      final end = xFor(band.end);
      final bandRect = Rect.fromLTWH(
        start,
        centerY - 4.5,
        (end - start).clamp(2.0, size.width),
        9,
      );
      final rounded = RRect.fromRectAndRadius(bandRect, const Radius.circular(3));
      canvas.drawRRect(rounded, Paint()..color = accent.withValues(alpha: 0.16));
      canvas.drawRRect(
        rounded,
        Paint()
          ..color = accent.withValues(alpha: 0.4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }

    for (final start in geometry.visibleTicks()) {
      canvas.drawRect(
        Rect.fromLTWH(xFor(start) - 1, centerY - 5, 2, 10),
        Paint()..color = tickColor,
      );
    }

    final pillWidth = dragging ? 7.0 : 5.0;
    final pillHeight = dragging ? 15.0 : 12.0;
    final pill = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        xFor(value) - pillWidth / 2,
        centerY - pillHeight / 2,
        pillWidth,
        pillHeight,
      ),
      Radius.circular(pillWidth / 2),
    );
    if (dragging) {
      canvas.drawRRect(
        pill.shift(const Offset(0, 1)),
        Paint()..color = const Color(0x33000000),
      );
    }
    canvas.drawRRect(pill, Paint()..color = accent);
    canvas.drawRRect(
      pill,
      Paint()
        ..color = background
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant _ScrubberPainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.max != max ||
      oldDelegate.chapterStarts != chapterStarts ||
      oldDelegate.dragging != dragging ||
      oldDelegate.accent != accent ||
      oldDelegate.muted != muted ||
      oldDelegate.background != background ||
      oldDelegate.tickColor != tickColor;
}
