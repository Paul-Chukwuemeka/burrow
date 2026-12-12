import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/widgets/scrubber_geometry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A purpose-built page scrubber: a thick rounded book-progress track with a
/// vertical pill handle and small dots at real chapter boundaries.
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
    this.semanticLabel,
    this.semanticValueLabel,
    this.height = 24,
    this.ringColor,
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
  final String? semanticLabel;
  final String Function(int value)? semanticValueLabel;

  /// Colour of the ring around the handle. Pass the surface the scrubber sits
  /// on so the handle separates from the track.
  final Color? ringColor;

  @override
  State<PageScrubber> createState() => _PageScrubberState();
}

class _PageScrubberState extends State<PageScrubber> {
  final GlobalKey _key = GlobalKey();
  int? _previewValue;
  int? _lastCommitted;
  int? _lastChapter;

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

  void _updateFromGlobal(Offset globalPosition, {bool haptics = true}) {
    final next = _valueFromGlobal(globalPosition);
    if (next == null || next == _previewValue) return;
    if (haptics) {
      final geometry = ScrubberGeometry(
        max: widget.max,
        chapterStarts: widget.chapterStarts,
      );
      final chapter = geometry.chapterIndexFor(next);
      if (_lastChapter != null && chapter != _lastChapter) {
        HapticFeedback.selectionClick();
      }
      _lastChapter = chapter;
    }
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
          onHorizontalDragStart: (details) {
            _lastChapter = null;
            _updateFromGlobal(details.globalPosition, haptics: false);
          },
          onHorizontalDragUpdate: (details) =>
              _updateFromGlobal(details.globalPosition),
          onHorizontalDragEnd: (_) {
            final preview = _previewValue;
            _lastChapter = null;
            if (mounted) setState(() => _previewValue = null);
            if (preview != null) _commit(preview);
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
                  ringColor: widget.ringColor ?? theme.chrome,
                  dotColor: theme.text.withValues(alpha: 0.55),
                  dragging: dragging,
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
    required this.ringColor,
    required this.dotColor,
    required this.dragging,
  });

  static const double _trackHeight = 14;
  static const double _handleWidth = 6;
  static const double _handleHeight = 28;
  static const double _handleRing = 3;

  final int value;
  final int max;
  final List<int> chapterStarts;
  final Color accent;
  final Color muted;
  final Color ringColor;
  final Color dotColor;
  final bool dragging;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    final geometry = ScrubberGeometry(max: max, chapterStarts: chapterStarts);
    double xFor(int v) => max <= 0 ? size.width / 2 : (v / max) * size.width;
    final centerY = size.height / 2;

    final track = Rect.fromLTWH(
      0,
      centerY - _trackHeight / 2,
      size.width,
      _trackHeight,
    );
    final trackRadius = Radius.circular(_trackHeight / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(track, trackRadius),
      Paint()..color = muted.withValues(alpha: 0.3),
    );

    // Keep the whole handle, ring included, inside the capsule.
    final inset = _handleWidth / 2 + _handleRing;
    final handleX = xFor(
      geometry.clampValue(value),
    ).clamp(inset, size.width - inset);
    if (handleX > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, centerY - _trackHeight / 2, handleX, _trackHeight),
          trackRadius,
        ),
        Paint()..color = accent,
      );
    }

    // Chapter stops sit at real chapter start offsets, not evenly spaced ticks.
    for (final start in geometry.visibleTicks()) {
      if (start > max) break;
      final dotX = xFor(start).clamp(3.0, size.width - 3);
      canvas.drawCircle(Offset(dotX, centerY), 3, Paint()..color = dotColor);
    }

    final handle = Rect.fromLTWH(
      handleX - _handleWidth / 2,
      centerY - _handleHeight / 2,
      _handleWidth,
      _handleHeight,
    );
    final handleRRect = RRect.fromRectAndRadius(
      handle,
      Radius.circular(_handleWidth / 2),
    );
    canvas.drawRRect(handleRRect, Paint()..color = accent);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        handle.inflate(_handleRing / 2),
        Radius.circular((_handleWidth + _handleRing) / 2),
      ),
      Paint()
        ..color = ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = _handleRing,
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
      oldDelegate.ringColor != ringColor ||
      oldDelegate.dotColor != dotColor;
}
