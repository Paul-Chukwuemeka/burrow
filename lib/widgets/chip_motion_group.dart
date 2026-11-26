import 'package:flutter/material.dart';

import '../theme/motion.dart';

/// A chip row whose selection sends a small bounce through nearby chips.
///
/// The tapped chip answers immediately. Its neighbours settle with a short
/// stagger, so the change reads as a local wave instead of an isolated state
/// flip. This is a Burrow adaptation of M3 Expressive spatial motion: the
/// M3 easing tokens are bounded, while this uses a deliberately small
/// overshoot on a transform only. Labels and hit boxes never move.
class ChipMotionGroup extends StatefulWidget {
  const ChipMotionGroup({
    super.key,
    required this.children,
    this.spacing = 8,
    this.runSpacing = 8,
  });

  final List<Widget> children;
  final double spacing;
  final double runSpacing;

  @override
  State<ChipMotionGroup> createState() => _ChipMotionGroupState();
}

class _ChipMotionGroupState extends State<ChipMotionGroup> {
  static const _staggerStep = Duration(milliseconds: 35);
  static const _maxNeighbours = 3;

  int _tick = 0;
  int _origin = -1;

  void _pulse(int index) {
    setState(() {
      _origin = index;
      _tick++;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: widget.spacing,
      runSpacing: widget.runSpacing,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          Listener(
            key: ValueKey('chip-motion-$i'),
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _pulse(i),
            child: _ChipPulse(
              tick: _tick,
              delay: _tick == 0
                  ? Duration.zero
                  : _staggerStep * (i - _origin).abs().clamp(0, _maxNeighbours),
              child: widget.children[i],
            ),
          ),
      ],
    );
  }
}

class _ChipPulse extends StatelessWidget {
  const _ChipPulse({
    required this.tick,
    required this.delay,
    required this.child,
  });

  final int tick;
  final Duration delay;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (tick == 0) return child;

    final total = MotionTokens.spatialDefault + delay;
    final start = delay.inMilliseconds / total.inMilliseconds;
    return TweenAnimationBuilder<double>(
      // A new key replays the tween on every tap, including a repeated tap on
      // the same chip.
      key: ValueKey(tick),
      tween: Tween<double>(begin: 1.06, end: 1),
      duration: motionDuration(context, total),
      curve: Interval(start, 1, curve: Curves.easeOutBack),
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: child,
    );
  }
}
