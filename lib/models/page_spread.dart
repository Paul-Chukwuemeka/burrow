import 'dart:ui';

/// Mapping between physical page indices and two-page spreads.
///
/// The first page (the cover) always stands alone. After it, pages pair as
/// `1-2`, `3-4`, and so on. A trailing odd page also stands alone. All indices
/// are zero-based physical page indices except where a spread index is named.
abstract final class PageSpreads {
  /// Number of spreads needed to show [pageCount] pages.
  static int spreadCount(int pageCount) {
    if (pageCount <= 0) return 0;
    return 1 + ((pageCount - 1) / 2).ceil();
  }

  /// Spread that contains physical [page].
  static int spreadIndexForPage(int page) {
    if (page <= 0) return 0;
    return (page + 1) ~/ 2;
  }

  /// First physical page shown in [spread].
  static int firstPageOfSpread(int spread, int pageCount) {
    if (pageCount <= 0) return 0;
    final page = spread <= 0 ? 0 : spread * 2 - 1;
    return page.clamp(0, pageCount - 1);
  }

  /// Physical pages shown in [spread], in reading order. Covers and trailing
  /// odd pages have one entry; settled spreads have two.
  static List<int> pagesOfSpread(int spread, int pageCount) {
    if (pageCount <= 0 || spread < 0 || spread >= spreadCount(pageCount)) {
      return const [];
    }
    if (spread == 0) return const [0];
    final first = spread * 2 - 1;
    if (first + 1 < pageCount) return [first, first + 1];
    return [first];
  }
}

/// Rectangles for pages arranged as spreads inside a PDF viewer document.
class PageSpreadGeometry {
  const PageSpreadGeometry({
    required this.pageRects,
    required this.documentSize,
  });

  final List<Rect> pageRects;
  final Size documentSize;
}

/// Lays out [pageSizes] as spreads separated by [margin].
///
/// [horizontal] stacks spreads left to right instead of top to bottom. When
/// [rtl] is true, the whole document mirrors horizontally so the first page of
/// each spread sits on the right and horizontal spreads run right to left.
PageSpreadGeometry layoutPageSpreads({
  required List<Size> pageSizes,
  required double margin,
  bool rtl = false,
  bool horizontal = false,
}) {
  final count = pageSizes.length;
  if (count == 0) {
    return PageSpreadGeometry(
      pageRects: const [],
      documentSize: Size(margin * 2, margin * 2),
    );
  }

  final spreads = PageSpreads.spreadCount(count);
  final rows = <_SpreadRow>[];
  var slabWidth = 0.0;
  var maxRowHeight = 0.0;
  for (var s = 0; s < spreads; s++) {
    final pages = PageSpreads.pagesOfSpread(s, count);
    final widths = [for (final p in pages) pageSizes[p].width];
    final heights = [for (final p in pages) pageSizes[p].height];
    final rowWidth =
        widths.fold(0.0, (a, b) => a + b) +
        margin * (pages.length - 1).clamp(0, 1);
    final rowHeight = heights.fold(0.0, (a, b) => a > b ? a : b);
    slabWidth = slabWidth > rowWidth ? slabWidth : rowWidth;
    maxRowHeight = maxRowHeight > rowHeight ? maxRowHeight : rowHeight;
    rows.add(_SpreadRow(pages: pages, width: rowWidth, height: rowHeight));
  }

  final gap = rows.length > 1 ? margin * (rows.length - 1) : 0.0;
  double docWidth;
  double docHeight;
  if (horizontal) {
    docWidth = margin * 2 + slabWidth * rows.length + gap;
    docHeight = margin * 2 + maxRowHeight;
  } else {
    docWidth = margin * 2 + slabWidth;
    final totalHeight = rows.fold(0.0, (a, r) => a + r.height);
    docHeight = margin * 2 + totalHeight + gap;
  }

  final rects = <Rect>[];
  var mainCursor = margin;
  for (final row in rows) {
    final rowLeft = horizontal
        ? mainCursor + (slabWidth - row.width) / 2
        : margin + (slabWidth - row.width) / 2;
    final rowTop = horizontal
        ? margin + (maxRowHeight - row.height) / 2
        : mainCursor;
    var x = rowLeft;
    for (final index in row.pages) {
      final size = pageSizes[index];
      rects.add(
        Rect.fromLTWH(
          x,
          rowTop + (row.height - size.height) / 2,
          size.width,
          size.height,
        ),
      );
      x += size.width + margin;
    }
    mainCursor += (horizontal ? slabWidth : row.height) + margin;
  }

  if (rtl) {
    for (var i = 0; i < rects.length; i++) {
      final r = rects[i];
      rects[i] = Rect.fromLTWH(docWidth - r.right, r.top, r.width, r.height);
    }
  }

  return PageSpreadGeometry(
    pageRects: rects,
    documentSize: Size(docWidth, docHeight),
  );
}

class _SpreadRow {
  const _SpreadRow({
    required this.pages,
    required this.width,
    required this.height,
  });

  final List<int> pages;
  final double width;
  final double height;
}
