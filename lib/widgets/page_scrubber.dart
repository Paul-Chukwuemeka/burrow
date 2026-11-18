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
    required this.onChanged,
    this.chapterStarts = const <int>[],
    this.previewLabel,
    this.semanticLabel,
  });

  final int value;
  final int max;
  final ReaderTheme theme;
  final ValueChanged<int> onChanged;
  final List<int> chapterStarts;
  final String Function(int value)? previewLabel;
  final String? semanticLabel;

  @override
  State<PageScrubber> createState() => _PageScrubberState();
}

class _PageScrubberState extends State<PageScrubber> {
  final GlobalKey _key = GlobalKey();
  int? _previewValue;
  bool _hasMoved = false;

  int get _displayValue => _previewValue ?? widget.value;

  void _updateFromGlobal(Offset globalPosition, {bool fromDragStart = false}) {
    final box = _key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final local = box.globalToLocal(globalPosition);
    final geometry = ScrubberGeometry(
      max: widget.max,
      chapterStarts: widget.chapterStarts,
    );
    final next = geometry.valueAtOffset(local.dx, box.size.width);
    if (next != _previewValue) {
      if (fromDragStart) {
        _hasMoved = false;
      } else {
        _hasMoved = true;
      }
      setState(() => _previewValue = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final value = _displayValue;
    final dragging = _previewValue != null;
    return Semantics(
      slider: true,
      label: widget.semanticLabel ?? 'Page scrubber',
      value: '${value + 1}',
      child: SizedBox(
        height: 24,
        child: GestureDetector(
          key: _key,
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (details) => _updateFromGlobal(
                details.globalPosition,
                fromDragStart: true,
              ),
          onHorizontalDragUpdate: (details) =>
              _updateFromGlobal(details.globalPosition),
          onHorizontalDragEnd: (_) {
            final preview = _previewValue;
            if (_hasMoved && preview != null && preview != widget.value) {
              widget.onChanged(preview);
            }
            _hasMoved = false;
            if (mounted) setState(() => _previewValue = null);
          },
          child: Stack(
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
                  dragging: dragging,
                ),
              ),
              if (dragging && widget.previewLabel != null)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Center(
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
                        widget.previewLabel!(_previewValue!),
                        style: const TextStyle(color: Colors.white, fontSize: 9),
                      ),
                    ),
                  ),
                ),
            ],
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
    required this.dragging,
  });

  final int value;
  final int max;
  final List<int> chapterStarts;
  final Color accent;
  final Color muted;
  final Color background;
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
        Rect.fromLTWH(xFor(start) - 1, centerY - 4.5, 2, 9),
        Paint()..color = muted,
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
      oldDelegate.background != background;
}
