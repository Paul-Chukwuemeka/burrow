import 'package:flutter/material.dart';
import '../../theme/burrow_tokens.dart';
import '../../theme/motion.dart';

/// The onboarding progress visual: a large ring that fills between steps and
/// turns into an indeterminate sweep while a scan runs. The completed check
/// only lands when the caller confirms the scan finished.
Widget buildStage(
  BuildContext context, {
  double? progress,
  bool active = false,
  bool showCompletion = false,
  double ringSize = 144,
  double strokeWidth = 16,
}) {
  if (active) {
    return _activeCircle(context, ringSize: ringSize, strokeWidth: strokeWidth);
  }
  return _progressCircle(
    context,
    progress ?? 0,
    showCompletion: showCompletion,
    ringSize: ringSize,
    strokeWidth: strokeWidth,
  );
}

Widget _activeCircle(
  BuildContext context, {
  required double ringSize,
  required double strokeWidth,
}) {
  return Semantics(
    label: 'Scan in progress',
    child: RepaintBoundary(
      child: SizedBox(
        key: const Key('onboarding-progress'),
        width: ringSize,
        height: ringSize,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: CircularProgressIndicator(
                key: const Key('onboarding-progress-arc'),
                strokeWidth: strokeWidth,
                strokeCap: StrokeCap.round,
                color: Burrow.brandGreen,
                backgroundColor: const Color(0x332E6E4E),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _progressCircle(
  BuildContext context,
  double progress, {
  required bool showCompletion,
  required double ringSize,
  required double strokeWidth,
}) {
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
          width: ringSize,
          height: ringSize,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Positioned.fill makes the ring take the full size. Without it
              // the indicator falls back to its 36dp minimum.
              Positioned.fill(
                child: CircularProgressIndicator(
                  key: const Key('onboarding-progress-arc'),
                  value: animated,
                  strokeWidth: strokeWidth,
                  strokeCap: StrokeCap.round,
                  color: Burrow.brandGreen,
                  backgroundColor: Burrow.brandGreen.withValues(alpha: 0.2),
                ),
              ),
              // The check lands only once the arc has closed the full circle
              // and the caller confirms the flow actually completed.
              if (showCompletion && animated >= 0.999)
                _completionCheck(context, ringSize),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Fills the circle and pops a check into its centre when the arc completes.
Widget _completionCheck(BuildContext context, double ringSize) {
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
      width: ringSize - 12,
      height: ringSize - 12,
      decoration: const BoxDecoration(
        color: Burrow.brandGreen,
        shape: BoxShape.circle,
      ),
      child: Icon(
        Icons.check_rounded,
        size: ringSize * 0.39,
        color: Colors.white,
      ),
    ),
  );
}
