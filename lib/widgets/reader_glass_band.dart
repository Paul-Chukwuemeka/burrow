import 'package:flutter/material.dart';

import '../theme/motion.dart';
import 'progressive_blur.dart';

/// A frosted reading-chrome band.
///
/// The band blurs the page behind it and tints the result with the reader's
/// page background so text underneath softens into glass instead of turning
/// into noise. It only builds the backdrop layer while it is visible (or
/// fading out), because a backdrop filter is expensive.
class ReaderGlassBand extends StatefulWidget {
  const ReaderGlassBand({
    super.key,
    required this.visible,
    required this.height,
    required this.background,
    required this.direction,
  });

  /// Whether the reader chrome is shown.
  final bool visible;

  /// Height including the relevant system-bar inset.
  final double height;

  /// Reader page background colour, used for the frost tint.
  final Color background;

  /// Which edge stays blurriest.
  final ProgressiveBlurDirection direction;

  @override
  State<ReaderGlassBand> createState() => _ReaderGlassBandState();
}

class _ReaderGlassBandState extends State<ReaderGlassBand>
    with SingleTickerProviderStateMixin {
  static const Duration _fade = Duration(milliseconds: 180);
  static const double _strongSigma = 16;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _fade,
    value: widget.visible ? 1 : 0,
  );
  late bool _active = widget.visible;

  @override
  void didUpdateWidget(covariant ReaderGlassBand oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible == oldWidget.visible) return;
    if (widget.visible) {
      setState(() => _active = true);
      _controller.forward();
    } else {
      _controller.reverse().whenComplete(() {
        if (mounted) setState(() => _active = false);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = shouldReduceMotion(context);
    _controller.duration = reduced ? Duration.zero : _fade;
    if (reduced && widget.visible) _controller.value = 1;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final height = widget.height;
    if (!_active) return SizedBox(height: height);
    final topToBottom =
        widget.direction == ProgressiveBlurDirection.topToBottom;
    return FadeTransition(
      opacity: CurvedAnimation(
        parent: _controller,
        curve: shouldReduceMotion(context) ? Curves.linear : Curves.easeOut,
      ),
      child: RepaintBoundary(
        child: IgnorePointer(
          child: SizedBox(
            height: height,
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ProgressiveBlur(
                    maxSigma: _strongSigma,
                    direction: widget.direction,
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: topToBottom
                            ? Alignment.topCenter
                            : Alignment.bottomCenter,
                        end: topToBottom
                            ? Alignment.bottomCenter
                            : Alignment.topCenter,
                        colors: [
                          widget.background.withValues(alpha: 0.80),
                          widget.background.withValues(alpha: 0.35),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
