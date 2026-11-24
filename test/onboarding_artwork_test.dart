import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('welcome artwork has a transparent background', () {
    final bytes = File('assets/onboarding_books.png').readAsBytesSync();
    final art = img.decodeImage(bytes)!;

    expect(art.hasAlpha, isTrue, reason: 'the PNG needs an alpha channel');

    final edge = <(int, int)>[
      (0, 0),
      (art.width - 1, 0),
      (0, art.height - 1),
      (art.width - 1, art.height - 1),
      (art.width ~/ 2, 0),
      (0, art.height ~/ 2),
    ];
    for (final (x, y) in edge) {
      expect(art.getPixel(x, y).a, 0, reason: 'background pixel at ($x, $y)');
    }

    // The books themselves must survive the transparency pass.
    final centre = art.getPixel(art.width ~/ 2, art.height ~/ 2);
    expect(centre.a, 255);
  });
}
