import 'package:flutter/material.dart';
import '../../theme/burrow_tokens.dart';
import '../../theme/motion.dart';

class StageSpec {
  const StageSpec({
    required this.w,
    required this.h,
    required this.radius,
    required this.bg,
  });

  final double w;
  final double h;
  final double radius;
  final Color bg;
}

/// One sage container tint frames each step. These are the design's light and
/// dark secondary-container roles, so the stage stays calm in both themes.
Color stageTint(ColorScheme scheme) => switch (scheme.brightness) {
  Brightness.light => const Color(0xFFD2E8D5),
  Brightness.dark => const Color(0xFF384B3D),
};

StageSpec specFor(ColorScheme s, int i) => switch (i) {
  0 => StageSpec(w: 210, h: 210, radius: 74, bg: stageTint(s)),
  1 => StageSpec(w: 168, h: 134, radius: 32, bg: stageTint(s)),
  2 => StageSpec(w: 152, h: 152, radius: 28, bg: stageTint(s)),
  3 => StageSpec(w: 152, h: 152, radius: 28, bg: stageTint(s)),
  _ => StageSpec(w: 174, h: 152, radius: 30, bg: stageTint(s)),
};

/// One container that morphs its size and shape between pages. On page 2 and
/// later it carries a progress ring instead of the welcome artwork.
Widget buildStage(
  BuildContext context,
  int i, {
  double? progress,
}) {
  final scheme = Theme.of(context).colorScheme;
  final s = specFor(scheme, i);

  Widget stage;
  if (progress != null) {
    // No container behind the ring: the progress itself is the visual.
    stage = _progressCircle(context, progress);
  } else {
    stage = AnimatedContainer(
      duration: motionDuration(context, const Duration(milliseconds: 540)),
      curve: Easing.emphasizedDecelerate,
      width: s.w,
      height: s.h,
      decoration: ShapeDecoration(
        color: s.bg,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(s.radius),
        ),
      ),
      child: Image.asset(
        'assets/onboarding_books.png',
        key: const Key('onboarding-stage-art'),
        width: 150,
        fit: BoxFit.contain,
      ),
    );
  }

  return stage;
}

Widget _progressCircle(
  BuildContext context,
  double progress,
) {
  final value = progress.clamp(0.0, 1.0);
  final percent = (value * 100).round();
  return Semantics(
    label: 'Onboarding progress',
    value: '$percent percent',
    child: TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value),
      duration: motionDuration(context, const Duration(milliseconds: 700)),
      // A symmetric single cubic starts and ends gently with no mid-curve
      // kink, so the arc accelerates and settles smoothly between steps.
      curve: Curves.easeInOut,
      builder: (context, animated, _) => RepaintBoundary(
        child: SizedBox(
          key: const Key('onboarding-progress'),
          width: _ringSize,
          height: _ringSize,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Positioned.fill makes the ring take the full 144dp. Without it
              // the indicator falls back to its 36dp minimum.
              Positioned.fill(
                child: CircularProgressIndicator(
                  key: const Key('onboarding-progress-arc'),
                  value: animated,
                  strokeWidth: 16,
                  strokeCap: StrokeCap.round,
                  color: Burrow.brandGreen,
                  backgroundColor: Burrow.brandGreen.withValues(alpha: 0.2),
                ),
              ),
              // The check lands only once the arc has closed the full circle.
              if (animated >= 0.999) _completionCheck(context),
            ],
          ),
        ),
      ),
    ),
  );
}

const double _ringSize = 144;

/// Fills the circle and pops a check into its centre when the arc completes.
Widget _completionCheck(BuildContext context) {
  return TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: 0, end: 1),
    duration: motionDuration(context, const Duration(milliseconds: 420)),
    curve: Curves.easeOutBack,
    builder: (context, t, child) => Transform.scale(
      scale: 0.55 + 0.45 * t,
      child: Opacity(opacity: t.clamp(0.0, 1.0), child: child),
    ),
    child: Container(
      key: const Key('onboarding-complete-check'),
      // Overlap the stroke's inner edge so the fill and ring read as one disc.
      width: _ringSize - 12,
      height: _ringSize - 12,
      decoration: BoxDecoration(
        color: Burrow.brandGreen,
        shape: BoxShape.circle,
      ),
      child: const Icon(Icons.check_rounded, size: 56, color: Colors.white),
    ),
  );
}
