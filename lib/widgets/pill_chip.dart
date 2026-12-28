import 'package:flutter/material.dart';

import '../theme/component_tokens.dart';
import '../theme/motion.dart';
import 'press_morph.dart';

/// A compact filter chip built as an M3-style custom surface.
///
/// The native chip sizes its label intrinsically and cannot distribute a check
/// and title across a fixed face. This keeps the same semantics and native ink
/// feedback, while reserving the selected layout's width in both states.
///
/// A filter chip without an [icon] is deliberately text-only while
/// unselected. When selected, its check and label use space-around alignment
/// without changing the chip's width.
class PillChip extends StatelessWidget {
  const PillChip({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.active = false,
    this.icon,
  });

  final String label;
  final VoidCallback onTap;
  final bool selected;

  /// Whether the chip's popup or sheet is open. Keeps the morph shape while
  /// the surface it opened stays visible.
  final bool active;

  /// Optional leading glyph shown while unselected, for sort and layout
  /// chips. It is replaced by the check when selected.
  final IconData? icon;

  static const double _slot = 18;
  static const double _gap = 4;
  static const double _minLabelWidth = 48;
  static const double _maxLabelWidth = 288;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = selected
        ? scheme.secondaryContainer
        : scheme.surfaceContainerHighest;
    final foreground = selected
        ? scheme.onSecondaryContainer
        : scheme.onSurfaceVariant;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: PressMorphSurface(
        onTap: onTap,
        active: selected || active,
        restShape: BurrowComponents.chipShape,
        builder: (context, shape, pressed) => AnimatedContainer(
          duration: motionDuration(context, MotionTokens.effectsFast),
          curve: MotionTokens.effectsCurve,
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: background),
          // This explicit measurement locks the selected and unselected
          // faces to the same width without adding a second label widget to
          // the tree just to establish intrinsic size.
          child: SizedBox(
            width: _slot + _gap + _labelWidth(context),
            child: selected
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Icon(Icons.check, size: 14, color: foreground),
                      _label(foreground),
                    ],
                  )
                : icon != null
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Icon(icon, size: 16, color: foreground),
                      _label(foreground),
                    ],
                  )
                : Center(child: _label(foreground)),
          ),
        ),
      ),
    );
  }

  double _labelWidth(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(
        // Measure with the same inherited style the rendered Text uses.
        // A bare TextStyle measures in the default font, which differs from
        // the app font on device and under-reports the label width.
        style: DefaultTextStyle.of(
          context,
        ).style.merge(_labelStyle(Colors.black)),
        text: label,
      ),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      maxLines: 1,
      ellipsis: '\u2026',
    )..layout(maxWidth: _maxLabelWidth);
    return painter.width.clamp(_minLabelWidth, _maxLabelWidth).toDouble();
  }

  Widget _label(Color foreground) => ConstrainedBox(
    constraints: const BoxConstraints(
      minWidth: _minLabelWidth,
      maxWidth: _maxLabelWidth,
    ),
    child: Text(
      label,
      textAlign: TextAlign.center,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _labelStyle(foreground),
    ),
  );

  TextStyle _labelStyle(Color foreground) => TextStyle(
    fontWeight: FontWeight.w700,
    fontSize: 13,
    letterSpacing: 0.15,
    color: foreground,
  );
}
