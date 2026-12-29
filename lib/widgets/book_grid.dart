import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../theme/burrow_tokens.dart';

const double kBookGridMaxTileExtent = 200.0;
const double kBookGridCrossSpacing = 8.0;
const double kBookGridMainSpacing = 14.0;
const double kBookGridPadding = 20.0;

/// Caption type sizes shared with [BookCard] so the grid extent and the drawn
/// text cannot drift apart.
const double kBookCardTitleSize = 12.5;
const double kBookCardMetaSize = 11.0;

/// Height reserved below a cover for the title, author, and meta lines.
///
/// The title always reserves two lines and the author always reserves one, so
/// a missing author or a short title does not shift the next row. The value
/// follows the system and in-app text scale.
double bookCaptionExtent(TextScaler textScaler) {
  final title = textScaler.scale(kBookCardTitleSize);
  final meta = textScaler.scale(kBookCardMetaSize);
  // Text lays each line out at a whole logical pixel height, so reserve the
  // rounded-up line boxes instead of the raw font-size multiples. Otherwise
  // scales such as 97% overflow the grid tile by a fraction of a pixel.
  double lineBox(double fontSize, double height) =>
      (fontSize * height - 0.001).ceilToDouble();
  final titleLine = lineBox(title, 1.28);
  final authorLine = lineBox(meta, 1.36);
  final metaLine = lineBox(meta, 1.3);
  return 7 + titleLine * 2 + 3 + authorLine + 3 + metaLine + 9;
}

/// Computes [SliverGridDelegate] for a book cover grid that fits [width] pixels,
/// with columns sized so each tile is at most [kBookGridMaxTileExtent] wide.
///
/// [textScaler] must be the ambient scaler so the reserved caption height
/// matches the rendered caption at large text sizes.
SliverGridDelegate bookGridDelegate(
  double width, {
  TextScaler textScaler = TextScaler.noScaling,
}) {
  final columns = math.max(1, (width / kBookGridMaxTileExtent).ceil());
  final tileWidth = (width - kBookGridCrossSpacing * (columns - 1)) / columns;
  final mainAxisExtent =
      tileWidth / Burrow.coverAspectRatio + bookCaptionExtent(textScaler);

  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: columns,
    crossAxisSpacing: kBookGridCrossSpacing,
    mainAxisSpacing: kBookGridMainSpacing,
    mainAxisExtent: mainAxisExtent,
  );
}
