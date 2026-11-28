import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../theme/chip_springs.dart';

/// A chip row with spring-driven press feedback.
///
/// The pressed chip contracts quickly, neighbours nudge slightly, and release
/// uses a bouncy spatial spring that carries the current velocity, so rapid
/// taps continue smoothly instead of snapping. This is a Burrow adaptation of
/// M3 Expressive spring motion, not an official chip specification.
///
/// Press tracking is pointer based and intentionally strict: one primary
/// pointer at a time, cancelled on scroll, ignored for secondary buttons.
/// Keyboard and screen-reader activation still changes the native chip
/// selection; it does not drive this pointer press animation.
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
  static const _pressedScale = 0.94;
  static const _neighbourScale = 0.015;
  static const _maxNeighbours = 3;

  int? _pointer;
  int? _pressed;
  Offset? _pressOrigin;

  void _down(PointerDownEvent event, int index) {
    if (_pointer != null) return; // One pointer owns the press.
    if (event.kind == PointerDeviceKind.mouse &&
        event.buttons != kPrimaryButton) {
      return;
    }
    setState(() {
      _pointer = event.pointer;
      _pressed = index;
      _pressOrigin = event.position;
    });
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer || _pressOrigin == null) return;
    // A drag belongs to the scroll view, not to a press.
    if ((event.position - _pressOrigin!).distance > kTouchSlop) {
      _release(event.pointer);
    }
  }

  void _up(PointerEvent event) {
    if (event.pointer == _pointer) _release(event.pointer);
  }

  void _release(int pointer) {
    setState(() {
      _pointer = null;
      _pressed = null;
      _pressOrigin = null;
    });
  }

  double _targetFor(int index) {
    final pressed = _pressed;
    if (pressed == null) return 1;
    final distance = (index - pressed).abs();
    if (distance == 0) return _pressedScale;
    if (distance <= _maxNeighbours) {
      return 1 - _neighbourScale / distance;
    }
    return 1;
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
            onPointerDown: (event) => _down(event, i),
            onPointerMove: _move,
            onPointerUp: _up,
            onPointerCancel: _up,
            child: ChipSpringScale(
              target: _targetFor(i),
              child: widget.children[i],
            ),
          ),
      ],
    );
  }
}

/// Spring scale for one chip. The controller lives as long as the chip, so a
/// rebuild during a pointer sequence never replaces the child subtree.
class ChipSpringScale extends StatefulWidget {
  const ChipSpringScale({
    super.key,
    required this.target,
    required this.child,
  });

  final double target;
  final Widget child;

  @override
  State<ChipSpringScale> createState() => _ChipSpringScaleState();
}

class _ChipSpringScaleState extends State<ChipSpringScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );

  @override
  void didUpdateWidget(covariant ChipSpringScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.target == oldWidget.target) return;

    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = widget.target;
      return;
    }

    final spring = widget.target < oldWidget.target
        ? ChipSprings.pressIn
        : ChipSprings.release;
    _controller.animateWith(
      SpringSimulation(
        spring,
        _controller.value,
        widget.target,
        _controller.velocity,
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) =>
          Transform.scale(scale: _controller.value, child: child),
      child: widget.child,
    );
  }
}
