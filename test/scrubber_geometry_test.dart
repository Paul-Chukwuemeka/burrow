import 'package:burrow/widgets/scrubber_geometry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('clampValue rounds and clamps to the domain', () {
    final g = ScrubberGeometry(max: 100);
    expect(g.clampValue(1.6), 2);
    expect(g.clampValue(-5), 0);
    expect(g.clampValue(999), 100);
  });

  test('valueAtOffset maps a track offset to a value and clamps', () {
    final g = ScrubberGeometry(max: 100);
    expect(g.valueAtOffset(0, 100), 0);
    expect(g.valueAtOffset(50, 100), 50);
    expect(g.valueAtOffset(100, 100), 100);
    expect(g.valueAtOffset(150, 100), 100);
  });

  test('chapterIndexFor finds the containing chapter start', () {
    final g = ScrubberGeometry(max: 40, chapterStarts: [0, 10, 25]);
    expect(g.chapterIndexFor(-1), -1);
    expect(g.chapterIndexFor(0), 0);
    expect(g.chapterIndexFor(9), 0);
    expect(g.chapterIndexFor(10), 1);
    expect(g.chapterIndexFor(24), 1);
    expect(g.chapterIndexFor(25), 2);
  });

  test('bandFor spans the current chapter and ends at max for the last one', () {
    final g = ScrubberGeometry(max: 40, chapterStarts: [0, 10, 25]);
    expect(g.bandFor(5), (start: 0, end: 9));
    expect(g.bandFor(10), (start: 10, end: 24));
    expect(g.bandFor(25), (start: 25, end: 40));
    expect(ScrubberGeometry(max: 40).bandFor(10), isNull);
  });

  test('bandFor never inverts across zero-page chapters', () {
    final g = ScrubberGeometry(max: 40, chapterStarts: [0, 10, 10, 25]);
    final band = g.bandFor(10)!;
    expect(band.end, greaterThanOrEqualTo(band.start));
  });

  test('scrubberTargetFor resolves unready chapters to their start', () {
    expect(scrubberTargetFor(17, chapterReady: false, chapterStart: 10), 10);
    expect(scrubberTargetFor(17, chapterReady: true, chapterStart: 10), 17);
  });

  test('visibleTicks skips the first start and keeps ticks for long books', () {
    expect(
      ScrubberGeometry(max: 40, chapterStarts: [0, 10, 25]).visibleTicks(),
      [10, 25],
    );
    final many = List<int>.generate(21, (i) => i * 2);
    expect(
      ScrubberGeometry(max: 100, chapterStarts: many).visibleTicks(),
      many.skip(1).toList(),
    );
  });
}
