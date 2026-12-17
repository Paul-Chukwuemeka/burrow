import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';

import '../theme/motion.dart';

/// Material 3 Expressive linear progress indicator.
///
/// Flutter ships the flat 2024 indicator but not the expressive wavy shape,
/// so this widget implements the documented geometry: a 4 dp active and track
/// stroke with round caps, a 4 dp gap between the active indicator and the
/// track, a 4 dp stop indicator at the end of the track, and a sine-like wave
/// with a 40 dp determinate wavelength (20 dp while indeterminate). The wave
/// amplitude follows the official rule: flat at the very start and end, full
/// amplitude from 10% to 95%.
///
/// The track height is the component height. At 10 dp the wave has a
/// pronounced 6.75 dp amplitude. At 6 dp it still ripples subtly. At 4 dp or
/// less there is no room for a wave, so the indicator falls back to the flat
/// M3 Expressive shape with the same gap and stop indicator.
///
/// Determinate waves are static by default so a grid of book cards does not
/// run one animation per card. Indeterminate indicators animate the wave and
/// the travelling segments. Reduced motion freezes both and keeps the
/// semantic progress state.
class BurrowLinearProgressIndicator extends StatefulWidget {
  const BurrowLinearProgressIndicator({
    super.key,
    this.value,
    this.height = 10,
    this.color,
    this.trackColor,
    this.stopColor,
    this.gap = 4,
    this.stopSize = 4,
    this.wavelength,
    this.waveAmplitude,
    this.strokeWidth,
    this.ensureMinWave = false,
    this.animate = true,
    this.semanticsLabel,
    this.semanticsValue,
  });

  /// 0..1 progress. Null shows an indeterminate indicator.
  final double? value;

  /// Height of the indicator container. 10 dp is the wavy M3E size; 4 dp is
  /// the flat size. The stroke is capped at 4 dp.
  final double height;

  /// Active indicator and stop color. Defaults to [ColorScheme.primary].
  final Color? color;

  /// Track color. Defaults to the ambient progress indicator track color,
  /// then [ColorScheme.primaryContainer].
  final Color? trackColor;

  /// Stop indicator color. Defaults to [color].
  final Color? stopColor;

  /// Gap between the active indicator and the track, in logical pixels.
  /// Negative values overlap the track under the active end cap.
  final double gap;

  /// Diameter of the stop indicator, in logical pixels. Clamped to the
  /// track stroke and to [height].
  final double stopSize;

  /// Wave length in logical pixels. Defaults to 32 dp determinate and
  /// 16 dp indeterminate.
  final double? wavelength;

  /// Peak wave offset from the centre line. Defaults to 1.125 times the
  /// space left by the 4 dp base stroke, which is 6.75 dp at the 10 dp M3E
  /// size.
  final double? waveAmplitude;

  /// Explicit active and track stroke. Defaults to the M3 cap plus 30%, or
  /// [height] when the indicator is shorter.
  final double? strokeWidth;

  /// Keeps at least one full wavelength of active wave visible at very low
  /// progress, so a 3% bar reads as a wave rather than a single dot.
  final bool ensureMinWave;

  /// Whether the value tween runs. Set false inside a parent that is already
  /// animating, or when progress updates arrive every frame.
  final bool animate;

  /// Accessible name. For example, "Dictionary download".
  final String? semanticsLabel;

  /// Accessible value. Defaults to a rounded percentage for determinate
  /// indicators. A numeric override replaces that percentage; any other text
  /// is appended to [semanticsLabel] instead because a progress bar needs a
  /// numeric value.
  final String? semanticsValue;

  @override
  State<BurrowLinearProgressIndicator> createState() =>
      _BurrowLinearProgressIndicatorState();
}

class _BurrowLinearProgressIndicatorState
    extends State<BurrowLinearProgressIndicator>
    with SingleTickerProviderStateMixin {
  static const Duration _valueDuration = Duration(milliseconds: 600);
  static const Duration _indeterminateDuration = Duration(milliseconds: 1750);

  late final AnimationController _indeterminate = AnimationController(
    vsync: this,
    duration: _indeterminateDuration,
  );

  bool get _isIndeterminate => widget.value == null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncIndeterminate();
  }

  @override
  void didUpdateWidget(BurrowLinearProgressIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncIndeterminate();
  }

  void _syncIndeterminate() {
    final shouldRun = _isIndeterminate && !shouldReduceMotion(context);
    if (shouldRun) {
      if (!_indeterminate.isAnimating) {
        _indeterminate.repeat();
      }
    } else if (_indeterminate.isAnimating) {
      _indeterminate.stop();
    }
  }

  @override
  void dispose() {
    _indeterminate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final indicatorTheme = Theme.of(context).progressIndicatorTheme;
    final reduceMotion = shouldReduceMotion(context);

    final color = widget.color ?? scheme.primary;
    final trackColor =
        widget.trackColor ??
        indicatorTheme.linearTrackColor ??
        scheme.primaryContainer;
    final stopColor = widget.stopColor ?? color;
    final height = widget.height;
    final baseStroke = math.min(widget.strokeWidth ?? 4.0, height);
    final stroke = math.min(widget.strokeWidth ?? 5.2, height);
    final amplitude =
        widget.waveAmplitude ?? math.max(0.0, (height - baseStroke) * 1.125);
    final wavelength = widget.wavelength ?? (_isIndeterminate ? 16.0 : 32.0);

    // A progress bar role requires a numeric value. Allow a numeric override,
    // but keep a textual override as context instead of feeding it to the
    // semantics node as the percentage.
    final override = widget.semanticsValue;
    final numericOverride =
        override != null && double.tryParse(override) != null;
    final percent = '${((widget.value ?? 0).clamp(0.0, 1.0) * 100).round()}';
    final semanticsValue = _isIndeterminate
        ? override
        : numericOverride
        ? override
        : percent;
    final semanticsLabel =
        !_isIndeterminate && override != null && !numericOverride
        ? [
            widget.semanticsLabel,
            override,
          ].where((part) => part != null && part.isNotEmpty).join('. ')
        : widget.semanticsLabel;

    Widget paint(double value) {
      return CustomPaint(
        size: Size.fromHeight(height),
        painter: _WavyLinearProgressPainter(
          value: value,
          indeterminate: _isIndeterminate,
          indeterminateValue: _indeterminate.value,
          color: color,
          trackColor: trackColor,
          stopColor: stopColor,
          height: height,
          stroke: stroke,
          gap: widget.gap,
          stopSize: math.min(widget.stopSize, height),
          wavelength: wavelength,
          amplitude: amplitude,
          ensureMinWave: widget.ensureMinWave,
          textDirection: Directionality.of(context),
        ),
      );
    }

    final Widget indicator = _isIndeterminate
        ? AnimatedBuilder(
            animation: _indeterminate,
            builder: (context, _) => paint(0),
          )
        : TweenAnimationBuilder<double>(
            tween: Tween<double>(
              begin: 0,
              end: (widget.value ?? 0).clamp(0.0, 1.0),
            ),
            duration: widget.animate && !reduceMotion
                ? motionDuration(context, _valueDuration)
                : Duration.zero,
            curve: Easing.emphasizedDecelerate,
            builder: (context, animated, _) => paint(animated),
          );

    return Semantics(
      label: semanticsLabel,
      role: _isIndeterminate
          ? SemanticsRole.loadingSpinner
          : SemanticsRole.progressBar,
      minValue: _isIndeterminate ? null : '0',
      maxValue: _isIndeterminate ? null : '100',
      value: semanticsValue,
      child: SizedBox(height: height, width: double.infinity, child: indicator),
    );
  }
}

class _WavyLinearProgressPainter extends CustomPainter {
  const _WavyLinearProgressPainter({
    required this.value,
    required this.indeterminate,
    required this.indeterminateValue,
    required this.color,
    required this.trackColor,
    required this.stopColor,
    required this.height,
    required this.stroke,
    required this.gap,
    required this.stopSize,
    required this.wavelength,
    required this.amplitude,
    required this.ensureMinWave,
    required this.textDirection,
  });

  final double value;
  final bool indeterminate;
  final double indeterminateValue;
  final Color color;
  final Color trackColor;
  final Color stopColor;
  final double height;
  final double stroke;
  final double gap;
  final double stopSize;
  final double wavelength;
  final double amplitude;
  final bool ensureMinWave;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) {
      return;
    }

    final width = size.width;
    final centerY = size.height / 2;
    final radius = stroke / 2;
    final rtl = textDirection == TextDirection.rtl;

    canvas.save();
    if (rtl) {
      canvas.translate(width, 0);
      canvas.scale(-1, 1);
    }

    if (indeterminate) {
      _paintIndeterminate(canvas, width, centerY, radius);
    } else {
      _paintDeterminate(canvas, width, centerY, radius);
    }

    canvas.restore();
  }

  void _paintDeterminate(
    Canvas canvas,
    double width,
    double centerY,
    double radius,
  ) {
    final clamped = value.clamp(0.0, 1.0);
    var barHead = (clamped * width).clamp(radius, width - radius);
    // At very low progress the active segment is shorter than one wave, so
    // the sine curve collapses into a dot. Extend the visible wave to one
    // full cycle while keeping the reported value unchanged.
    if (ensureMinWave && clamped > 0 && clamped < 0.08) {
      barHead = math.max(
        barHead,
        math.min(width - radius, radius + wavelength),
      );
    }
    final trackStart = _trackStart(clamped, barHead, width, radius);

    if (trackStart < width - radius) {
      _drawLine(canvas, trackStart, width - radius, centerY, trackColor);
    }
    _drawStop(canvas, clamped, width, centerY, radius);

    if (barHead > radius) {
      final wave = _amplitudeFor(clamped);
      // Anchor the waveform to the start of the track so existing crests stay
      // put as progress grows. Only the leading edge changes, which makes the
      // wave read as advancing from the front instead of wiggling in place.
      final phase = 2 * math.pi * radius / wavelength;
      final taper = math.min(wavelength / 2, (barHead - radius) / 2);
      _drawWave(
        canvas,
        radius,
        barHead,
        centerY,
        wave,
        phase,
        endFade: taper,
      );
    }
  }

  void _paintIndeterminate(
    Canvas canvas,
    double width,
    double centerY,
    double radius,
  ) {
    // Two travelling segments with the M3 timing: 1750 ms cycle, 1000 ms
    // first line, 850 ms second line, offset by 250/650/900 ms.
    final t = indeterminateValue;
    final firstHead = _segment(t, 0, 1000);
    final firstTail = _segment(t, 250, 1000);
    final secondHead = _segment(t, 650, 850);
    final secondTail = _segment(t, 900, 850);

    final gapFraction = width <= 0 ? 0.0 : (gap + stroke) / width;

    if (firstHead < 1 - gapFraction) {
      final start = firstHead > 0 ? firstHead * width + gap + stroke : 0.0;
      if (start < width - radius) {
        _drawLine(
          canvas,
          math.max(radius, start),
          width - radius,
          centerY,
          trackColor,
        );
      }
    }

    if (firstTail > gapFraction) {
      final start = secondHead > 0 ? secondHead * width + gap + stroke : 0.0;
      final end = firstTail < 1 ? firstTail * width - gap - stroke : width;
      if (end > start) {
        _drawLine(
          canvas,
          math.max(radius, start),
          math.min(width - radius, end),
          centerY,
          trackColor,
        );
      }
    }

    if (secondTail > gapFraction) {
      final end = secondTail < 1 ? secondTail * width - gap - stroke : width;
      if (end > radius) {
        _drawLine(
          canvas,
          radius,
          math.min(width - radius, end),
          centerY,
          trackColor,
        );
      }
    }

    final phase = t * 2 * math.pi * 1.75;
    _drawSegment(canvas, firstTail, firstHead, width, centerY, radius, phase);
    _drawSegment(canvas, secondTail, secondHead, width, centerY, radius, phase);
  }

  void _drawSegment(
    Canvas canvas,
    double tail,
    double head,
    double width,
    double centerY,
    double radius,
    double phase,
  ) {
    if (head <= tail) {
      return;
    }
    final start = (tail * width).clamp(radius, width - radius);
    final end = (head * width).clamp(radius, width - radius);
    if (end > start) {
      _drawWave(canvas, start, end, centerY, amplitude, phase);
    }
  }

  double _trackStart(
    double clamped,
    double barHead,
    double width,
    double radius,
  ) {
    final rawHead = clamped * width;
    // When the active indicator is still only its start cap, the gap is not
    // taken out of the track yet.
    final effectiveGap = rawHead < radius ? 0.0 : gap;
    return (barHead + effectiveGap + stroke).clamp(radius, width - radius);
  }

  double _amplitudeFor(double progress) {
    if (amplitude <= 0) {
      return 0;
    }
    final shrink = ((1 - progress) / 0.05).clamp(0.0, 1.0);
    if (ensureMinWave) {
      // Keep the low-progress wave at full height so the first few percent
      // still read as a wave instead of a flat line.
      return amplitude * shrink;
    }
    final grow = (progress / 0.10).clamp(0.0, 1.0);
    return amplitude * math.min(grow, shrink);
  }

  void _drawLine(
    Canvas canvas,
    double start,
    double end,
    double centerY,
    Color color,
  ) {
    if (end <= start) {
      return;
    }
    final paint = Paint()
      ..color = color
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(start, centerY), Offset(end, centerY), paint);
  }

  void _drawWave(
    Canvas canvas,
    double start,
    double end,
    double centerY,
    double waveAmplitude,
    double phase, {
    double endFade = 0,
  }) {
    if (end <= start) {
      return;
    }
    final paint = Paint()
      ..color = color
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    if (waveAmplitude <= 0 || wavelength <= 0) {
      canvas.drawLine(Offset(start, centerY), Offset(end, centerY), paint);
      return;
    }

    double offsetAt(double x) {
      var amplitudeAtX = waveAmplitude;
      if (endFade > 0 && x > end - endFade) {
        final fromEnd = ((end - x) / endFade).clamp(0.0, 1.0);
        final blend = fromEnd * fromEnd * (3 - 2 * fromEnd);
        amplitudeAtX *= blend;
      }
      return amplitudeAtX * math.sin(_waveAngle(x, phase));
    }

    final path = Path();
    final step = math.max(1.0, wavelength / 16);
    var x = start;
    path.moveTo(x, centerY + offsetAt(x));
    x += step;
    while (x < end) {
      path.lineTo(x, centerY + offsetAt(x));
      x += step;
    }
    path.lineTo(end, centerY + offsetAt(end));
    canvas.drawPath(path, paint);
  }

  double _waveAngle(double x, double phase) =>
      2 * math.pi * x / wavelength - phase;

  void _drawStop(
    Canvas canvas,
    double progress,
    double width,
    double centerY,
    double radius,
  ) {
    if (stopSize <= 0) {
      return;
    }

    var size = math.min(stopSize, stroke);
    var left = width - radius - size / 2;
    final progressX = progress * width + radius;
    if (left <= progressX) {
      size = math.max(0.0, size - (progressX - left));
      left = progressX;
    }
    if (size > 0) {
      canvas.drawCircle(
        Offset(left + size / 2, centerY),
        size / 2,
        Paint()..color = stopColor,
      );
    }
  }

  /// Emphasized accelerate keyframe, matching the Compose indeterminate
  /// linear indicator timing.
  static double _segment(double t, double delayMs, double durationMs) {
    final elapsed = t * 1750 - delayMs;
    final fraction = (elapsed / durationMs).clamp(0.0, 1.0);
    return const Cubic(0.3, 0.0, 0.8, 0.15).transform(fraction);
  }

  @override
  bool shouldRepaint(_WavyLinearProgressPainter oldDelegate) {
    return oldDelegate.value != value ||
        oldDelegate.indeterminate != indeterminate ||
        oldDelegate.indeterminateValue != indeterminateValue ||
        oldDelegate.color != color ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.stopColor != stopColor ||
        oldDelegate.height != height ||
        oldDelegate.stroke != stroke ||
        oldDelegate.gap != gap ||
        oldDelegate.stopSize != stopSize ||
        oldDelegate.wavelength != wavelength ||
        oldDelegate.amplitude != amplitude ||
        oldDelegate.ensureMinWave != ensureMinWave ||
        oldDelegate.textDirection != textDirection;
  }
}
