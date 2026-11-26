import 'dart:async';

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
    // The rebuild must keep each child element alive: a pointer-down starts a
    // gesture sequence, and disposing the child here would leave a pointer-up
    // routed to a dead listener.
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
            child: ChipPulse(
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

/// Stable pulse wrapper for one chip in a [ChipMotionGroup].
///
/// The controller lives for as long as the chip does, so a rebuild during a
/// pointer sequence never replaces the child with a new stateful subtree.
class ChipPulse extends StatefulWidget {
  const ChipPulse({
    super.key,
    required this.tick,
    required this.delay,
    required this.child,
  });

  final int tick;
  final Duration delay;
  final Widget child;

  @override
  State<ChipPulse> createState() => _ChipPulseState();
}

class _ChipPulseState extends State<ChipPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curve;
  late final Animation<double> _scale;
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Duration.zero,
      value: 1,
    );
    _curve = CurvedAnimation(parent: _controller, curve: Curves.easeOutBack);
    _scale = Tween<double>(begin: 1.06, end: 1).animate(_curve);
  }

  @override
  void didUpdateWidget(covariant ChipPulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tick == oldWidget.tick || widget.tick == 0) return;

    _delayTimer?.cancel();
    final duration = motionDuration(context, MotionTokens.spatialDefault);
    _controller.duration = duration;
    if (widget.delay > Duration.zero && duration > Duration.zero) {
      _delayTimer = Timer(widget.delay, () {
        if (mounted) _controller.forward(from: 0);
      });
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) =>
          Transform.scale(scale: _scale.value, child: child),
      child: widget.child,
    );
  }
}
