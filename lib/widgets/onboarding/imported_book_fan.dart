import 'package:flutter/material.dart';

import '../../models/book.dart';
import '../book_cover.dart';

/// A small fan of the newest imported covers. Gives the finished scan a
/// visual payoff instead of a bare count, using the same covers the library
/// shows.
class ImportedBookFan extends StatelessWidget {
  const ImportedBookFan({
    super.key,
    required this.books,
    this.totalCount,
    this.coverWidth = 56,
  });

  final List<Book> books;

  /// The true number of books added. The fan shows at most three covers, but
  /// the screen reader must hear the full count.
  final int? totalCount;
  final double coverWidth;

  @override
  Widget build(BuildContext context) {
    if (books.isEmpty) return const SizedBox.shrink();
    final shown = books.take(3).toList();
    final spread = switch (shown.length) {
      1 => const [0.0],
      2 => const [-0.35, 0.35],
      _ => const [-0.7, 0.0, 0.7],
    };
    final angles = switch (shown.length) {
      1 => const [0.0],
      2 => const [-0.05, 0.05],
      _ => const [-0.07, 0.0, 0.07],
    };
    final count = totalCount ?? books.length;

    return Semantics(
      label: count == 1
          ? '1 book added to your library'
          : '$count books added to your library',
      child: SizedBox(
        height: coverWidth * 1.5 + 20,
        width: 220,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            for (var i = 0; i < shown.length; i++)
              Transform.translate(
                offset: Offset(spread[i] * coverWidth, 0),
                child: Transform.rotate(
                  angle: angles[i],
                  child: SizedBox(
                    width: coverWidth,
                    child: BookCover(
                      book: shown[i],
                      borderRadius: 8,
                      spine: false,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
