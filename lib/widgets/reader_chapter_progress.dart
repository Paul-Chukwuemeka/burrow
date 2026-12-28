import 'package:flutter/material.dart';

import 'press_morph.dart';

/// The chapter chip and the page count on the reader's second chrome row.
///
/// The chip sits at the start and truncates with an ellipsis. The page count is
/// pinned to the end of the row, never shrinks, and uses tabular digits so the
/// number does not jitter while paging. Screen readers still hear the percent.
class ReaderChapterProgress extends StatelessWidget {
  const ReaderChapterProgress({
    super.key,
    required this.label,
    required this.scheme,
    required this.page,
    required this.total,
    required this.onTap,
    required this.semanticLabel,
    this.active = false,
  });

  final String label;
  final ColorScheme scheme;
  final int? page;
  final int? total;

  /// Null when the chip has nowhere to go; the chip is then plain text.
  final VoidCallback? onTap;

  /// Action announced for the chip, matching what a tap actually opens.
  final String semanticLabel;

  /// Whether the sheet opened by this chip is still visible.
  final bool active;

  static const TextStyle _chipStyle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
  );

  static const TextStyle _pageStyle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  @override
  Widget build(BuildContext context) {
    final heldPage = page;
    final heldTotal = total;
    final hasPages = heldPage != null && heldTotal != null && heldTotal > 0;
    final clampedPage = hasPages ? heldPage.clamp(1, heldTotal) : 0;
    final percent = hasPages
        ? ((clampedPage / heldTotal) * 100).round().clamp(0, 100)
        : 0;
    final chipStyle = _chipStyle.copyWith(color: scheme.onSecondaryContainer);
    final pageStyle = _pageStyle.copyWith(color: scheme.onSurfaceVariant);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Semantics(
            button: onTap != null,
            label: semanticLabel,
            excludeSemantics: true,
            child: PressMorphSurface(
              onTap: onTap,
              active: active,
              color: scheme.secondaryContainer.withValues(alpha: 0.85),
              restShape: StadiumBorder(
                side: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              builder: (context, shape, pressed) => Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: chipStyle,
                  ),
                ),
              ),
            ),
          ),
        ),
        if (hasPages) ...[
          const SizedBox(width: 12),
          Semantics(
            label: 'Page $clampedPage of $heldTotal, $percent percent',
            child: ExcludeSemantics(
              child: Text(
                '$clampedPage / $heldTotal',
                maxLines: 1,
                softWrap: false,
                style: pageStyle,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
