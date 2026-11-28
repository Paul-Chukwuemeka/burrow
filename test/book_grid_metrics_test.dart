import 'package:burrow/widgets/book_grid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('grid tiles are capped at 200dp', () {
    expect(kBookGridMaxTileExtent, 200);

    final delegate =
        bookGridDelegate(372) as SliverGridDelegateWithFixedCrossAxisCount;
    expect(delegate.crossAxisCount, 2);
    expect(delegate.crossAxisSpacing, 8);
    expect(delegate.mainAxisSpacing, 14);

    // (372 - 8) / 2 = 182 wide tiles, each with a 2:3 cover.
    expect(delegate.mainAxisExtent, closeTo(182 / (2 / 3), 0.01));
  });
}
