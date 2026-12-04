import 'package:flutter/material.dart';

import '../theme/motion.dart';
import 'm3_loading_indicator.dart';

/// Pull-to-refresh that shows the Material 3 loading indicator.
///
/// Flutter's [RefreshIndicator] draws the 2023 arrow spinner and gives no
/// public hook to replace it. Gesture handling, the arm threshold and the
/// refresh lifecycle still belong to it, so this widget delegates those to
/// [RefreshIndicator.noSpinner] and draws the 2024 M3 loading indicator on
/// top. The indicator fades and scales in as the pull begins and spins for as
/// long as the refresh runs.
///
/// The indicator is only built while a pull is in progress, so an idle
/// library does not keep an animation running.
class BurrowRefreshIndicator extends StatefulWidget {
  const BurrowRefreshIndicator({
    super.key,
    required this.onRefresh,
    required this.child,
    this.semanticsLabel,
  });

  /// Runs when the pull passes the arm threshold. Completing the returned
  /// future dismisses the indicator.
  final RefreshCallback onRefresh;

  /// The scrollable that the pull gesture applies to.
  final Widget child;

  /// Accessible name for the loading indicator. Defaults to the platform
  /// pull-to-refresh label.
  final String? semanticsLabel;

  @override
  State<BurrowRefreshIndicator> createState() => _BurrowRefreshIndicatorState();
}

class _BurrowRefreshIndicatorState extends State<BurrowRefreshIndicator> {
  RefreshIndicatorStatus? _status;

  /// Gap between the top of the scroll area and the indicator.
  ///
  /// The previous placement was 42 dp. This adds another 30% of the former
  /// 60 dp contained footprint (18 dp) so the shape sits well inside the
  /// header instead of at its top edge.
  static const double _topOffset = 60;

  /// Side length of the loading indicator.
  static const double _indicatorSize = 40;

  bool get _showIndicator => _status != null;

  void _onStatusChange(RefreshIndicatorStatus? status) {
    // RefreshIndicator does not emit a null status when it finally tears down;
    // it stops at done or canceled. Treat both as the end of the pull so the
    // indicator can fade out instead of spinning forever.
    final next = switch (status) {
      RefreshIndicatorStatus.done || RefreshIndicatorStatus.canceled => null,
      _ => status,
    };
    if (next == _status) return;
    setState(() => _status = next);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label =
        widget.semanticsLabel ??
        MaterialLocalizations.of(context).refreshIndicatorSemanticLabel;

    return Stack(
      children: [
        RefreshIndicator.noSpinner(
          onRefresh: widget.onRefresh,
          onStatusChange: _onStatusChange,
          child: widget.child,
        ),
        Positioned(
          top: _topOffset,
          left: 0,
          right: 0,
          // The indicator must never steal the drag that drives the refresh.
          child: IgnorePointer(
            child: Center(
              child: AnimatedSwitcher(
                duration: motionDuration(context, MotionTokens.fast),
                switchInCurve: MotionTokens.spatialCurve,
                switchOutCurve: MotionTokens.spatialCurve,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.7, end: 1).animate(animation),
                    child: child,
                  ),
                ),
                child: _showIndicator
                    ? M3LoadingIndicator(
                        key: const ValueKey('m3-refresh-indicator'),
                        size: _indicatorSize,
                        color: scheme.primary,
                        semanticsLabel: label,
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
