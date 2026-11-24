import 'package:flutter/material.dart';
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
///
/// When [animateEntrance] is true, the stage fades in and scales from 0.9 to
/// 1.0 on first build.
Widget buildStage(
  BuildContext context,
  int i, {
  double? progress,
  bool showPermissionCheck = false,
  bool showScanCheck = false,
  bool animateEntrance = false,
}) {
  final scheme = Theme.of(context).colorScheme;
  final s = specFor(scheme, i);

  final showCheck = showScanCheck || showPermissionCheck;
  Widget stage;
  if (progress != null) {
    // No container behind the ring: the progress itself is the visual.
    stage = _progressCircle(context, scheme, progress, showCheck: showCheck);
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
      child: Stack(
        alignment: Alignment.center,
        children: [
          Image.asset(
            'assets/onboarding_books.png',
            key: const Key('onboarding-stage-art'),
            width: 150,
            fit: BoxFit.contain,
          ),
          if (showCheck) _checkBadge(scheme),
        ],
      ),
    );
  }

  if (animateEntrance) {
    stage = _EntranceAnimation(child: stage);
  }

  return stage;
}

Widget _progressCircle(
  BuildContext context,
  ColorScheme scheme,
  double progress, {
  bool showCheck = false,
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
          width: 144,
          height: 144,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Positioned.fill makes the ring take the full 144dp. Without it
              // the indicator falls back to its 36dp minimum.
              Positioned.fill(
                child: CircularProgressIndicator(
                  value: animated,
                  strokeWidth: 16,
                  strokeCap: StrokeCap.round,
                  color: scheme.primary,
                  backgroundColor: scheme.primary.withValues(alpha: 0.2),
                ),
              ),
              if (showCheck) _checkBadge(scheme),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _checkBadge(ColorScheme scheme) {
  return Positioned(
    right: 6,
    bottom: 6,
    child: Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: scheme.primary,
        shape: BoxShape.circle,
        border: Border.all(color: scheme.surface, width: 3),
      ),
      child: Icon(Icons.check_rounded, size: 20, color: scheme.onPrimary),
    ),
  );
}

/// Fades in and scales from 0.9→1.0 on first build.
class _EntranceAnimation extends StatefulWidget {
  const _EntranceAnimation({required this.child});

  final Widget child;

  @override
  State<_EntranceAnimation> createState() => _EntranceAnimationState();
}

class _EntranceAnimationState extends State<_EntranceAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _fade;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _fade = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0, 0.6, curve: Easing.emphasizedDecelerate),
    );
    _scale = Tween<double>(begin: 0.9, end: 1).animate(
      CurvedAnimation(
        parent: _ctrl,
        curve: const Interval(0.1, 0.8, curve: Curves.easeOutBack),
      ),
    );
    _ctrl.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!shouldReduceMotion(context)) return;
    // Restart so the zero duration replaces the simulation created in
    // initState with the full duration.
    _ctrl.duration = Duration.zero;
    _ctrl.forward(from: 0);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        return Opacity(
          opacity: _fade.value,
          child: Transform.scale(scale: _scale.value, child: child),
        );
      },
      child: widget.child,
    );
  }
}
