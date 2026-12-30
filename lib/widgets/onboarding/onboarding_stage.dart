import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/onboarding_palette.dart';
import 'cookie_shape.dart' show outerScale;
import 'shape_radii.dart';

/// Tunable onboarding ring values. Every step shares the same stroke and wave
/// so only the arc sweep changes between 1/3, 2/3 and full.
const double onboardingRingStrokeWidth = 16;

/// Peak deviation of the wavy ring from a circle, in logical pixels.
const double onboardingRingWaveAmplitude = 6;

/// Angular distance between wave crests around the ring, in radians.
const double onboardingRingWaveWavelength = math.pi / 4;

/// Spring duration for the sweep between step values.
const Duration onboardingRingSpringDuration = Duration(milliseconds: 650);

/// Spring duration for morphing the full ring into the welcome cookie.
const Duration onboardingRingMorphDuration = Duration(milliseconds: 560);

/// Duration of the check icon fade/scale once the cookie has landed.
const Duration onboardingRingCheckDuration = Duration(milliseconds: 360);

const _RingSpringCurve _ringSpring = _RingSpringCurve();

/// Damped harmonic curve used as a spring. It starts at 0, ends at exactly 1,
/// and settles with a small overshoot so motion feels alive but bounded.
class _RingSpringCurve extends Curve {
  const _RingSpringCurve();

  static const double _damping = 0.82;
  static const double _cycles = 1.35;

  double _raw(double t, double omega, double damped, double z) =>
      1 -
      math.exp(-z * omega * t) *
          (math.cos(damped * t) +
              (z / math.sqrt(1 - z * z)) * math.sin(damped * t));

  @override
  double transformInternal(double t) {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    final z = _damping.clamp(0.0, 0.999);
    final omega = 2 * math.pi * _cycles;
    final damped = omega * math.sqrt(1 - z * z);
    final end = _raw(1, omega, damped, z);
    if (end.abs() < 1e-6) return 1;
    return _raw(t, omega, damped, z) / end;
  }
}

/// The onboarding progress visual: a large ring that fills between steps and
/// turns into an indeterminate sweep while a scan runs. On the final step the
/// full ring morphs into the welcome cookie and the check pops in.
Widget buildStage(
  BuildContext context, {
  double? progress,
  bool active = false,
  bool showCompletion = false,
  bool isFinal = false,
  double ringSize = 144,
  double strokeWidth = onboardingRingStrokeWidth,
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
  return _ProgressRing(
    progress: progress ?? 0,
    showCompletion: showCompletion,
    isFinal: isFinal,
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

class _ProgressRing extends StatefulWidget {
  const _ProgressRing({
    required this.progress,
    required this.showCompletion,
    required this.isFinal,
    required this.ringSize,
    required this.strokeWidth,
    required this.stepValue,
    required this.stepLabel,
  });

  final double progress;
  final bool showCompletion;
  final bool isFinal;
  final double ringSize;
  final double strokeWidth;
  final String? stepValue;
  final String? stepLabel;

  @override
  State<_ProgressRing> createState() => _ProgressRingState();
}

class _ProgressRingState extends State<_ProgressRing>
    with TickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: onboardingRingSpringDuration,
  );
  late final AnimationController _morph = AnimationController(
    vsync: this,
    duration: onboardingRingMorphDuration,
  );
  late final AnimationController _check = AnimationController(
    vsync: this,
    duration: onboardingRingCheckDuration,
  );

  late double _fromProgress = 0;
  late double _toProgress = widget.progress.clamp(0.0, 1.0);
  bool _reduceMotion = false;
  bool _initialized = false;
  bool _finalStarted = false;
  bool _checkStarted = false;

  bool get _wantsFinal => widget.isFinal || widget.showCompletion;

  double get _displayedProgress {
    final t = _ringSpring.transform(_sweep.value);
    return (_fromProgress + (_toProgress - _fromProgress) * t).clamp(0.0, 1.0);
  }

  @override
  void initState() {
    super.initState();
    _sweep.addStatusListener(_onSweepStatus);
    _morph.addStatusListener(_onMorphStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (_initialized && reduce == _reduceMotion) return;
    final first = !_initialized;
    _reduceMotion = reduce;
    _initialized = true;

    if (reduce) {
      _fromProgress = _toProgress;
      _sweep.value = 1;
      _morph.value = _wantsFinal ? 1 : 0;
      _check.value = _wantsFinal ? 1 : 0;
      _finalStarted = _wantsFinal;
      _checkStarted = _wantsFinal;
      return;
    }

    if (first) {
      if (_toProgress > 0) {
        _sweep.forward(from: 0);
      } else {
        _sweep.value = 1;
      }
      if (_wantsFinal && _toProgress >= 1) {
        _sweep.value = 1;
        _startFinalMorph();
      }
    } else {
      // Reduced motion was turned off mid-flow; land on the current state.
      _sweep.value = 1;
      _fromProgress = _toProgress;
      if (_wantsFinal && !_finalStarted) _startFinalMorph();
    }
  }

  @override
  void didUpdateWidget(covariant _ProgressRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.progress.clamp(0.0, 1.0);
    if (next != _toProgress) {
      _fromProgress = _displayedProgress;
      _toProgress = next;
      if (_reduceMotion) {
        _sweep.value = 1;
      } else {
        _sweep.forward(from: 0);
      }
    }

    final wasFinal = oldWidget.isFinal || oldWidget.showCompletion;
    if (_wantsFinal && !wasFinal) {
      _finalStarted = false;
      _checkStarted = false;
      _morph.value = 0;
      _check.value = 0;
      if (_reduceMotion) {
        _morph.value = 1;
        _check.value = 1;
        _finalStarted = true;
        _checkStarted = true;
      } else if (_sweep.isCompleted) {
        _startFinalMorph();
      }
    } else if (!_wantsFinal && wasFinal) {
      _finalStarted = false;
      _checkStarted = false;
      _morph.value = 0;
      _check.value = 0;
    }
  }

  void _onSweepStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _wantsFinal && !_finalStarted) {
      _startFinalMorph();
    }
  }

  void _startFinalMorph() {
    _finalStarted = true;
    if (_reduceMotion) {
      _morph.value = 1;
      _check.value = 1;
      _checkStarted = true;
      return;
    }
    _morph.forward(from: 0);
  }

  void _onMorphStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _wantsFinal && !_checkStarted) {
      _checkStarted = true;
      if (_reduceMotion) {
        _check.value = 1;
      } else {
        _check.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    _morph.dispose();
    _check.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = OnboardingPalette.of(context);
    final outerColor = Theme.of(context).colorScheme.primaryContainer;
    return AnimatedBuilder(
      animation: Listenable.merge([_sweep, _morph, _check]),
      builder: (context, _) {
        final progress = _displayedProgress;
        final percent = (progress * 100).round();
        final morphRaw = _ringSpring.transform(_morph.value).clamp(0.0, 1.0);
        final morph = _wantsFinal ? morphRaw : 0.0;
        final checkT = _check.value;
        final checkScale = Curves.easeOutBack.transform(checkT);
        final badgeOpacity = (1 - morph * 2).clamp(0.0, 1.0);
        final valueText = widget.stepValue == null
            ? '$percent percent'
            : [widget.stepValue, ?widget.stepLabel].join(', ');
        return Semantics(
          label: _wantsFinal ? 'Onboarding complete' : 'Onboarding progress',
          value: valueText,
          child: RepaintBoundary(
            child: SizedBox(
              key: const Key('onboarding-progress'),
              width: widget.ringSize,
              height: widget.ringSize,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _RingMorphPainter(
                        progress: progress,
                        morph: morph,
                        strokeWidth: widget.strokeWidth,
                        color: palette.accent,
                        track: palette.track,
                        outerColor: outerColor,
                      ),
                    ),
                  ),
                  // Kept in the tree for existing progress semantics/tests; the
                  // visible ring is painted by _RingMorphPainter.
                  Opacity(
                    opacity: 0,
                    child: CircularProgressIndicator(
                      key: const Key('onboarding-progress-arc'),
                      value: progress,
                      strokeWidth: widget.strokeWidth,
                      strokeCap: StrokeCap.round,
                      color: palette.accent,
                      backgroundColor: palette.track,
                    ),
                  ),
                  if (!_wantsFinal || morph < 0.01)
                    Opacity(
                      opacity: _wantsFinal ? badgeOpacity : 1,
                      child: _stepBadge(
                        context,
                        widget.ringSize,
                        stepValue: widget.stepValue,
                        stepLabel: widget.stepLabel,
                      ),
                    ),
                  if (_wantsFinal)
                    Opacity(
                      opacity: checkT.clamp(0.0, 1.0),
                      child: Transform.scale(
                        scale: 0.55 + 0.45 * checkScale,
                        child: SizedBox(
                          key: const Key('onboarding-complete-check'),
                          width: widget.ringSize - 12,
                          height: widget.ringSize - 12,
                          child: Center(
                            child: Icon(
                              Icons.check_rounded,
                              size: widget.ringSize * 0.32,
                              color: palette.onAccent,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Paints the wavy progress arc and morphs the completed ring into the same
/// nine-lobed cookie used on the welcome screen.
class _RingMorphPainter extends CustomPainter {
  const _RingMorphPainter({
    required this.progress,
    required this.morph,
    required this.strokeWidth,
    required this.color,
    required this.track,
    required this.outerColor,
  });

  final double progress;
  final double morph;
  final double strokeWidth;
  final Color color;
  final Color track;
  final Color outerColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final side = size.shortestSide;
    final amplitude = onboardingRingWaveAmplitude;
    final radius = side / 2 - strokeWidth / 2 - amplitude;

    if (morph <= 0) {
      _paintTrack(canvas, center, radius);
      _paintArc(canvas, center, radius);
      return;
    }

    final cookie = cookieRadii();
    final maxCookie = cookie.reduce(math.max);
    final outerBase = (side / 2) / maxCookie;
    _paintCookie(
      canvas,
      center,
      cookie,
      outerBase,
      outerColor.withValues(alpha: outerColor.a * morph),
    );

    if (morph >= 0.999) {
      // Exact resting cookie shape, never a leftover interpolated blob.
      final innerBase = (side / 2 / outerScale) / maxCookie;
      _paintCookie(canvas, center, cookie, innerBase, color);
      return;
    }

    final innerCookieRadius = (side / 2) / outerScale;
    final cookieBase = innerCookieRadius / maxCookie;
    final base = radius + (cookieBase - radius) * morph;
    final ringAmpNorm = radius <= 0 ? 0.0 : amplitude / radius;
    const samples = 360;
    final path = Path();
    for (var i = 0; i <= samples; i++) {
      final idx = i % kCookieSamples;
      final angle = (i / samples) * math.pi * 2;
      final ringProfile =
          1 +
          ringAmpNorm *
              math.sin(
                (angle + math.pi / 2) *
                    (2 * math.pi / onboardingRingWaveWavelength),
              );
      final profile = ringProfile + (cookie[idx] - ringProfile) * morph;
      final r = base * profile;
      final point = center + Offset(math.cos(angle), math.sin(angle)) * r;
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();

    if (morph > 0) {
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: color.a * morph)
          ..style = PaintingStyle.fill,
      );
    }
    if (progress > 0 && morph < 1) {
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: color.a * (1 - morph))
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * (1 - morph)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  void _paintTrack(Canvas canvas, Offset center, double radius) {
    if (progress >= 1) return;
    final gap = strokeWidth / radius;
    final start = -math.pi / 2 + 2 * math.pi * progress + gap;
    final sweep = math.max(0.0, 2 * math.pi * (1 - progress) - 2 * gap);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      start,
      sweep,
      false,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round,
    );
  }

  void _paintArc(Canvas canvas, Offset center, double radius) {
    if (progress <= 0) return;
    final amplitude = onboardingRingWaveAmplitude;
    final full = progress >= 1;
    final steps = full ? 360 : math.max(1, (progress * 180).ceil());
    final path = Path();
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final angle = -math.pi / 2 + 2 * math.pi * progress * t;
      final wave =
          amplitude *
          math.sin(
            (angle + math.pi / 2) *
                (2 * math.pi / onboardingRingWaveWavelength),
          );
      final point =
          center + Offset(math.cos(angle), math.sin(angle)) * (radius + wave);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    if (full) path.close();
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

  void _paintCookie(
    Canvas canvas,
    Offset center,
    ShapeRadii radii,
    double base,
    Color paintColor,
  ) {
    final path = Path();
    for (var i = 0; i < kCookieSamples; i++) {
      final angle = (i / kCookieSamples) * math.pi * 2;
      final r = base * radii[i];
      final point = center + Offset(math.cos(angle) * r, math.sin(angle) * r);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = paintColor);
  }

  @override
  bool shouldRepaint(_RingMorphPainter oldDelegate) =>
      progress != oldDelegate.progress ||
      morph != oldDelegate.morph ||
      strokeWidth != oldDelegate.strokeWidth ||
      color != oldDelegate.color ||
      track != oldDelegate.track ||
      outerColor != oldDelegate.outerColor;
}
