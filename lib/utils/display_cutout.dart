import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Space a full-screen surface must leave free so no content lands under a
/// camera cutout, notch, or punch-hole.
///
/// [MediaQueryData.displayFeatures] reports each cutout's bounds in logical
/// pixels. A cutout is treated as an inset on the edge it touches: a camera
/// hole on the top edge reserves height, a hole on a side reserves width. This
/// avoids reserving width for a top-corner notch that a top inset already
/// clears. A cutout fully inside the view (rare) is treated as the top edge.
///
/// Fold hinges are deliberately ignored: content may cross them.
EdgeInsets displayCutoutInsets(MediaQueryData media) {
  if (media.displayFeatures.isEmpty) return EdgeInsets.zero;

  final size = media.size;
  var top = 0.0;
  var right = 0.0;
  var bottom = 0.0;
  var left = 0.0;

  for (final feature in media.displayFeatures) {
    if (feature.type != ui.DisplayFeatureType.cutout) continue;
    final bounds = feature.bounds;
    if (bounds.isEmpty) continue;

    const edgeTolerance = 1.0;
    if (bounds.top <= edgeTolerance) {
      top = math.max(top, bounds.bottom);
    } else if (size.height - bounds.bottom <= edgeTolerance) {
      bottom = math.max(bottom, size.height - bounds.top);
    } else if (bounds.left <= edgeTolerance) {
      left = math.max(left, bounds.right);
    } else if (size.width - bounds.right <= edgeTolerance) {
      right = math.max(right, size.width - bounds.left);
    } else {
      top = math.max(top, bounds.bottom);
    }
  }

  return EdgeInsets.fromLTRB(left, top, right, bottom);
}
