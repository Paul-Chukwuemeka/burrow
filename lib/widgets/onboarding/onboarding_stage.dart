import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../theme/motion.dart';
import '../../theme/onboarding_palette.dart';

/// Wave amplitude as a fraction of the ring's shortest side.
/// Lower values make the ring calmer.
const double kProgressWaveAmplitude = 0.021;

/// Number of wave crests around a full circle.
/// Lower values lengthen the wavelength.
const double kProgressWaveFrequency = 7;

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
  String? stepValue,
  String? stepLabel,
}) {
  if (active) {
    return _activeCircle(
      context,
      ringSize: ringSize,
      strokeWidth: strokeWidth,
      stepValue: stepValue,
      stepLabel: stepLabel,
    );
  }
  return _progressCircle(
    context,
    progress ?? 0,
    showCompletion: showCompletion,
    ringSize: ringSize,
    strokeWidth: strokeWidth,
    stepValue: stepValue,
    stepLabel: stepLabel,
  );
}

Widget _stepBadge(
  BuildContext context,
  double ringSize, {
  String? stepValue,
  String? stepLabel,
}) {
  if (stepValue == null && stepLabel == null) return const SizedBox.shrink();
  final palette = OnboardingPalette.of(context);
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (stepValue != null)
        Text(
          stepValue,
          style: TextStyle(
            fontSize: math.max(16.0, ringSize * 0.15),
            fontWeight: FontWeight.w700,
            height: 1,
            color: palette.ink,
          ),
        ),
      if (stepLabel != null) ...[
        const SizedBox(height: 4),
        Text(
          stepLabel,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: math.max(10.0, ringSize * 0.075),
            height: 1.15,
            color: palette.muted,
          ),
        ),
      ],
    ],
  );
}

Widget _activeCircle(
  BuildContext context, {
  required double ringSize,
  required double strokeWidth,
  String? stepValue,
  String? stepLabel,
}) {
  final palette = OnboardingPalette.of(context);
  return Semantics(
    label: 'Scan in progress',
    value: stepValue,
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
                color: palette.accent,
                backgroundColor: palette.track,
              ),
            ),
            _stepBadge(
              context,
              ringSize,
              stepValue: stepValue,
              stepLabel: stepLabel,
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
  String? stepValue,
  String? stepLabel,
}) {
  final value = progress.clamp(0.0, 1.0);
  final percent = (value * 100).round();
  final palette = OnboardingPalette.of(context);
  return Semantics(
    label: 'Onboarding progress',
    value: stepValue == null
        ? '$percent percent'
        : [stepValue, ?stepLabel].join(', '),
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
                child: CustomPaint(
                  foregroundPainter: _ExpressiveArcPainter(
                    progress: animated,
                    strokeWidth: strokeWidth,
                    color: palette.accent,
                    track: palette.track,
                  ),
                  child: Opacity(
                    opacity: 0,
                    child: CircularProgressIndicator(
                      key: const Key('onboarding-progress-arc'),
                      value: animated,
                      strokeWidth: strokeWidth,
                      strokeCap: StrokeCap.round,
                      color: palette.accent,
                      backgroundColor: palette.track,
                    ),
                  ),
                ),
              ),
              // The check lands once the arc closes and the caller confirms the
              // flow completed; before that the centre explains the step.
              if (showCompletion && animated >= 0.999)
                _completionCheck(context, ringSize)
              else
                _stepBadge(
                  context,
                  ringSize,
                  stepValue: stepValue,
                  stepLabel: stepLabel,
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A gently undulating arc gives the onboarding progress an expressive shape.
class _ExpressiveArcPainter extends CustomPainter {
  const _ExpressiveArcPainter({
    required this.progress,
    required this.strokeWidth,
    required this.color,
    required this.track,
  });
  final double progress;
  final double strokeWidth;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final amplitude = size.shortestSide * kProgressWaveAmplitude;
    final radius = size.shortestSide / 2 - strokeWidth / 2 - amplitude;
    final trackPaint = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    if (progress < 1) {
      final gap = strokeWidth / radius;
      final start = -math.pi / 2 + 2 * math.pi * progress + gap;
      final sweep = math.max(0.0, 2 * math.pi * (1 - progress) - 2 * gap);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        sweep,
        false,
        trackPaint,
      );
    }
    if (progress <= 0) return;
    final path = Path();
    final steps = (progress * 180).ceil();
    for (var i = 0; i <= steps; i++) {
      final angle = -math.pi / 2 + 2 * math.pi * progress * i / steps;
      final wave =
          amplitude * math.sin((angle + math.pi / 2) * kProgressWaveFrequency);
      final point =
          center + Offset(math.cos(angle), math.sin(angle)) * (radius + wave);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_ExpressiveArcPainter oldDelegate) =>
      progress != oldDelegate.progress ||
      strokeWidth != oldDelegate.strokeWidth ||
      color != oldDelegate.color ||
      track != oldDelegate.track;
}

/// Fills the circle and pops a check into its centre when the arc completes.
Widget _completionCheck(BuildContext context, double ringSize) {
  final palette = OnboardingPalette.of(context);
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
      decoration: BoxDecoration(color: palette.accent, shape: BoxShape.circle),
      child: Icon(
        Icons.check_rounded,
        size: ringSize * 0.39,
        color: palette.onAccent,
      ),
    ),
  );
}
