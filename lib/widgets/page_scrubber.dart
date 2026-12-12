import 'package:burrow/models/reader_settings.dart';
import 'package:burrow/widgets/scrubber_geometry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A purpose-built page scrubber: a thick rounded book-progress track with a
/// vertical pill handle, a current-chapter band and sparse chapter stops.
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
    this.chapterTitles = const <String>[],
    this.pageForValue,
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

  /// Chapter titles aligned with [chapterStarts]. When provided, dragging
  /// shows the title of the chapter under the handle.
  final List<String> chapterTitles;

  /// Resolves the drag position to a page number for the drag label.
  final int Function(int value)? pageForValue;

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
  DateTime? _lastHaptic;
  OverlayEntry? _labelEntry;
  String? _labelTitle;
  int? _labelPage;

  int get _displayValue => _previewValue ?? widget.value;

  @override
  void didUpdateWidget(covariant PageScrubber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) _lastCommitted = null;
    if (oldWidget.chapterStarts != widget.chapterStarts) {
      _hideLabel();
    }
  }

  @override
  void dispose() {
    _hideLabel();
    super.dispose();
  }

  int _clampToDomain(int value) {
    if (value < widget.min) return widget.min;
    if (value > widget.max) return widget.max;
    return value;
  }

  String _valueLabel(int value) =>
      widget.semanticValueLabel?.call(value) ?? '${value + 1}';

  ScrubberGeometry get _geometry =>
      ScrubberGeometry(max: widget.max, chapterStarts: widget.chapterStarts);

  String? _titleFor(int value) {
    final titles = widget.chapterTitles;
    if (titles.isEmpty) return null;
    final index = _geometry.chapterIndexFor(value);
    if (index < 0 || index >= titles.length) return null;
    return titles[index];
  }

  void _showLabel(int value) {
    final title = _titleFor(value);
    final page = widget.pageForValue?.call(value);
    if (title == null && page == null) return;
    _labelTitle = title;
    _labelPage = page;
    if (_labelEntry == null) {
      final overlay = Overlay.of(context, rootOverlay: true);
      _labelEntry = OverlayEntry(builder: _buildLabel);
      overlay.insert(_labelEntry!);
    } else {
      _labelEntry!.markNeedsBuild();
    }
  }

  void _hideLabel() {
    _labelEntry?.remove();
    _labelEntry = null;
    _labelTitle = null;
    _labelPage = null;
  }

  Widget _buildLabel(BuildContext context) {
    final box = _key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return const SizedBox.shrink();
    final origin = box.localToGlobal(Offset.zero);
    final width = box.size.width;
    final geometry = _geometry;
    final handleX = width <= 0 || widget.max <= 0
        ? width / 2
        : (geometry.clampValue(_displayValue) / widget.max) * width;
    final fraction = width <= 0 ? 0.5 : (handleX / width).clamp(0.0, 1.0);
    final screenWidth = MediaQuery.sizeOf(context).width;
    return Positioned(
      left: 0,
      right: 0,
      top: origin.dy - 44,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Align(
          alignment: Alignment(fraction * 2 - 1, 0),
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: screenWidth * 0.7),
            child: Material(
              color: widget.ringColor ?? widget.theme.chrome,
              elevation: 3,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_labelTitle != null)
                      Flexible(
                        child: Text(
                          _labelTitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0,
                            color: widget.theme.text,
                          ),
                        ),
                      ),
                    if (_labelTitle != null && _labelPage != null)
                      Text(
                        ' · p. ${_labelPage!}',
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0,
                          color: widget.theme.text,
                        ),
                      )
                    else if (_labelPage != null)
                      Text(
                        'p. ${_labelPage!}',
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0,
                          color: widget.theme.text,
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

  int _chapterFor(int value) => _geometry.chapterIndexFor(value);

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
    return _clampToDomain(_geometry.valueAtOffset(local.dx, box.size.width));
  }

  void _commitAt(Offset globalPosition) {
    final value = _valueFromGlobal(globalPosition);
    if (mounted) setState(() => _previewValue = null);
    if (value != null) _commit(value);
  }

  void _maybeHaptic(int value) {
    final chapter = _chapterFor(value);
    if (_lastChapter != null && chapter != _lastChapter) {
      final now = DateTime.now();
      final last = _lastHaptic;
      if (last == null ||
          now.difference(last) >= const Duration(milliseconds: 90)) {
        HapticFeedback.selectionClick();
        _lastHaptic = now;
      }
    }
    _lastChapter = chapter;
  }

  void _updateFromGlobal(Offset globalPosition, {bool haptics = true}) {
    final next = _valueFromGlobal(globalPosition);
    if (next == null || next == _previewValue) return;
    if (haptics) _maybeHaptic(next);
    setState(() => _previewValue = next);
    _showLabel(next);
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
            final next = _valueFromGlobal(details.globalPosition);
            if (next != null) {
              setState(() => _previewValue = next);
              _showLabel(next);
            }
          },
          onHorizontalDragUpdate: (details) =>
              _updateFromGlobal(details.globalPosition),
          onHorizontalDragEnd: (_) {
            final preview = _previewValue;
            _lastChapter = null;
            _hideLabel();
            if (mounted) setState(() => _previewValue = null);
            if (preview != null) _commit(preview);
          },
          onHorizontalDragCancel: () {
            _lastChapter = null;
            _hideLabel();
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
  static const double _minStopGap = 14;
  static const int _minStops = 6;
  static const int _maxChaptersForStops = 30;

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
    final trackTop = centerY - _trackHeight / 2;
    final trackRadius = Radius.circular(_trackHeight / 2);

    final track = Rect.fromLTWH(0, trackTop, size.width, _trackHeight);
    canvas.drawRRect(
      RRect.fromRectAndRadius(track, trackRadius),
      Paint()..color = muted.withValues(alpha: 0.3),
    );

    // The current chapter reads as a distinct band inside the track, so it
    // never changes the track height or the handle geometry.
    final band = geometry.bandFor(value);
    if (band != null && max > 0) {
      final start = xFor(band.start).clamp(0.0, size.width);
      final end = xFor(band.end + 1).clamp(0.0, size.width);
      final bandWidth = (end - start).clamp(2.0, size.width);
      final bandRect = Rect.fromLTWH(start, trackTop, bandWidth, _trackHeight);
      final rounded = RRect.fromRectAndRadius(bandRect, trackRadius);
      canvas.drawRRect(
        rounded,
        Paint()..color = accent.withValues(alpha: 0.16),
      );
      canvas.drawRRect(
        rounded,
        Paint()
          ..color = accent.withValues(alpha: 0.4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }

    // Keep the whole handle, ring included, inside the capsule.
    final inset = _handleWidth / 2 + _handleRing;
    final handleX = xFor(
      geometry.clampValue(value),
    ).clamp(inset, size.width - inset);
    if (handleX > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, trackTop, handleX, _trackHeight),
          trackRadius,
        ),
        Paint()..color = accent,
      );
    }

    for (final dotX in _stopOffsets(size, xFor)) {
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

  /// Chapter stops, thinned greedily and dropped entirely when the book is too
  /// dense or the thinned set would be too sparse to read as chapter marks.
  List<double> _stopOffsets(Size size, double Function(int) xFor) {
    if (chapterStarts.length > _maxChaptersForStops) return const <double>[];
    if (max <= 0) return const <double>[];
    final painted = <double>[];
    var last = double.negativeInfinity;
    for (final start in chapterStarts.skip(1)) {
      if (start > max) break;
      final x = xFor(start).clamp(3.0, size.width - 3);
      if (x - last < _minStopGap) continue;
      painted.add(x);
      last = x;
    }
    return painted.length < _minStops ? const <double>[] : painted;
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
