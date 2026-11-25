import 'package:flutter/material.dart';

import '../../theme/expressive_buttons.dart';
import '../../theme/motion.dart';
import '../../theme/onboarding_palette.dart';

enum CtaVariant { filled, outlined, text, disabled }

/// Press feedback for the primary CTA: the squircle squashes wider and
/// flatter under the finger, then springs back — like a pillow being sat on.
class Squishy extends StatefulWidget {
  const Squishy({super.key, required this.onTap, required this.child});

  final VoidCallback? onTap;
  final Widget child;

  @override
  State<Squishy> createState() => SquishyState();
}

class SquishyState extends State<Squishy> with SingleTickerProviderStateMixin {
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _press.duration = motionDuration(context, const Duration(milliseconds: 160));
  }

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _press.forward(),
      onPointerUp: (_) => _press.reverse(),
      onPointerCancel: (_) => _press.reverse(),
      child: AnimatedBuilder(
        animation: _press,
        builder: (context, child) {
          final t = Curves.easeOutBack.transform(_press.value);
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(0, 0, 1 + 0.045 * t)
              ..setEntry(1, 1, 1 - 0.09 * t),
            child: child,
          );
        },
        child: widget.child,
      ),
    );
  }
}

Widget buildCta(
  BuildContext context,
  String label,
  VoidCallback? onTap, {
  CtaVariant variant = CtaVariant.filled,
}) {
  const minSize = Size.fromHeight(ExpressiveButtons.mediumHeight);
  final palette = OnboardingPalette.of(context);

  final style = switch (variant) {
    CtaVariant.filled => FilledButton.styleFrom(
      minimumSize: minSize,
      backgroundColor: palette.filledCta,
      foregroundColor: palette.filledCtaInk,
      shape: const StadiumBorder(),
      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
    ),
    CtaVariant.outlined => OutlinedButton.styleFrom(
      minimumSize: minSize,
      foregroundColor: palette.panelInk,
      side: BorderSide(color: palette.panelInk.withValues(alpha: 0.5)),
      shape: const StadiumBorder(),
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    ),
    CtaVariant.text => TextButton.styleFrom(
      minimumSize: const Size.fromHeight(ExpressiveButtons.smallHeight),
      foregroundColor: palette.textCta,
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    ),
    CtaVariant.disabled => FilledButton.styleFrom(
      minimumSize: minSize,
      shape: const StadiumBorder(),
      disabledBackgroundColor: palette.disabledCta,
      disabledForegroundColor: palette.disabledCtaInk,
      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
    ),
  };

  // One line keeps a grouped pair the same height. The ellipsis is a safety
  // net for very narrow screens, not the normal rendering.
  final text = Text(
    label,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    textAlign: TextAlign.center,
  );

  final button = switch (variant) {
    CtaVariant.filled => FilledButton(
      onPressed: onTap,
      style: style,
      child: text,
    ),
    CtaVariant.outlined => OutlinedButton(
      onPressed: onTap,
      style: style,
      child: text,
    ),
    CtaVariant.text => TextButton(
      onPressed: onTap,
      style: style,
      child: text,
    ),
    CtaVariant.disabled => FilledButton(
      onPressed: null,
      style: style,
      child: text,
    ),
  };

  if (variant == CtaVariant.filled || variant == CtaVariant.disabled) {
    return Squishy(onTap: onTap, child: button);
  }
  return button;
}
