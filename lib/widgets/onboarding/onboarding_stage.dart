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
}) {
  if (active) return _activeCircle(context);
  return _progressCircle(
    context,
    progress ?? 0,
    showCompletion: showCompletion,
  );
}

Widget _activeCircle(BuildContext context) {
  return Semantics(
    label: 'Scan in progress',
    child: RepaintBoundary(
      child: SizedBox(
        key: const Key('onboarding-progress'),
        width: _ringSize,
        height: _ringSize,
        child: const Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: CircularProgressIndicator(
                key: Key('onboarding-progress-arc'),
                strokeWidth: 16,
                strokeCap: StrokeCap.round,
                color: Burrow.brandGreen,
                backgroundColor: Color(0x332E6E4E),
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
              // The check lands only once the arc has closed the full circle
              // and the caller confirms the flow actually completed.
              if (showCompletion && animated >= 0.999)
                _completionCheck(context),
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
      decoration: const BoxDecoration(
        color: Burrow.brandGreen,
        shape: BoxShape.circle,
      ),
      child: const Icon(Icons.check_rounded, size: 56, color: Colors.white),
    ),
  );
}
