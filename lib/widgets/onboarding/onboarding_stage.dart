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

/// One sage container tint keeps the shared botanical artwork at home on
/// every step. These are the design's light and dark secondary-container
/// roles, so the green books sit on a calm sibling colour in both themes.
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

/// The shared-element "den": one container that morphs its size, shape and
/// fill between pages so the flow reads as a single object travelling
/// through (den → folder → book → pages → shelf).
///
/// When [animateEntrance] is true (default for page 0), the stage fades in
/// and scales from 0.9 to 1.0 on first build.
Widget buildStage(
  BuildContext context,
  int i, {
  bool showPermissionCheck = false,
  bool showScanCheck = false,
  bool animateEntrance = false,
}) {
  final scheme = Theme.of(context).colorScheme;
  final s = specFor(scheme, i);

  Widget stage = AnimatedContainer(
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
        // The same botanical artwork carries through every step, so the flow
        // reads as one continuing story instead of switching icon styles.
        Image.asset(
          'assets/onboarding_books.png',
          key: const Key('onboarding-stage-art'),
          width: 150,
          fit: BoxFit.contain,
        ),
        if (showScanCheck || showPermissionCheck) _checkBadge(scheme),
      ],
    ),
  );

  if (animateEntrance) {
    stage = _EntranceAnimation(child: stage);
  }

  return stage;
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
