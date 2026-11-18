/// Resolves the page a scrubber gesture will land on. A chapter that has not
/// been laid out yet has no placeholder to land on, so the jump is retargeted
/// to the chapter's first real page. Both the drag tooltip and the jump
/// callback use this, so the shown page and the landed page agree.
int scrubberTargetFor(
  int value, {
  required bool chapterReady,
  required int chapterStart,
}) => chapterReady ? value : chapterStart;

/// Pure value math for the reader's page scrubber.
///
/// Values are in the caller's domain: EPUB uses a 0-based flat page index,
/// PDF and comics use a 1-based page number. This class never interprets the
/// meaning of a value, only its position within `[0, max]`.
class ScrubberGeometry {
  const ScrubberGeometry({
    required this.max,
    this.chapterStarts = const <int>[],
  });

  final int max;
  final List<int> chapterStarts;

  int clampValue(num value) {
    final rounded = value.round();
    if (rounded < 0) return 0;
    if (rounded > max) return max;
    return rounded;
  }

  int valueAtOffset(double offsetX, double width) {
    if (width <= 0) return 0;
    final clamped = offsetX.clamp(0.0, width).toDouble();
    return clampValue((clamped / width) * max);
  }

  int chapterIndexFor(int value) {
    var result = -1;
    for (var i = 0; i < chapterStarts.length; i++) {
      if (chapterStarts[i] > value) break;
      result = i;
    }
    return result;
  }

  ({int start, int end})? bandFor(int value) {
    final index = chapterIndexFor(value);
    if (index < 0) return null;
    final start = chapterStarts[index];
    final next = index + 1 < chapterStarts.length ? chapterStarts[index + 1] - 1 : max;
    return (start: start, end: next < start ? start : next);
  }

  List<int> visibleTicks() {
    if (chapterStarts.length > 20) return const <int>[];
    return chapterStarts.skip(1).toList();
  }
}
