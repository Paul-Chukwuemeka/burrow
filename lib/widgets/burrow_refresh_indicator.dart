import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/motion.dart';
import 'm3_loading_indicator.dart';

/// Pull-to-refresh that shows the Material 3 loading indicator.
///
/// Flutter's [RefreshIndicator] draws the 2023 arrow spinner and gives no
/// public hook to replace it. Gesture handling, the arm threshold and the
/// refresh lifecycle still belong to it, so this widget delegates those to
/// [RefreshIndicator.noSpinner] and draws the 2024 M3 loading indicator on
/// top.
///
/// The indicator follows the pull: it slides in and grows as the user drags
/// down, slides back and fades when the drag is released or returns to the
/// top, and rests at its settled position while the refresh runs.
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
  /// Where the indicator rests while armed or refreshing.
  static const double _settledOffset = 60;

  /// Where the indicator starts before the pull brings it down.
  static const double _hiddenOffset = 24;

  /// Side length of the loading indicator.
  static const double _indicatorSize = 40;

  /// The same drag constants the framework RefreshIndicator uses, so the
  /// indicator reaches its resting place at the arm threshold.
  static const double _dragContainerExtentPercentage = 0.25;
  static const double _dragSizeFactorLimit = 1.5;

  RefreshIndicatorStatus? _status;
  double _dragOffset = 0;
  double _viewportExtent = 1;
  Timer? _leaveTimer;

  bool get _dragging =>
      _status == RefreshIndicatorStatus.drag ||
      _status == RefreshIndicatorStatus.armed;

  bool get _leaving =>
      _status == RefreshIndicatorStatus.done ||
      _status == RefreshIndicatorStatus.canceled;

  bool get _showIndicator {
    if (_status == null) return false;
    // Keep the shape one fade-out after the pull ends.
    if (_leaving) return true;
    return _progress > 0.001;
  }

  double get _normalizedPull {
    final extent = _viewportExtent * _dragContainerExtentPercentage;
    return _dragOffset / math.max(1.0, extent);
  }

  /// Pull progress from 0 to 1.15. The extra 0.15 lets the shape follow the
  /// finger past the arm threshold before it snaps back.
  double get _progress {
    if (_status == null || _leaving) return 0;
    if (_dragging) {
      final armedAt = 1 / _dragSizeFactorLimit;
      return (_normalizedPull / armedAt).clamp(0.0, 1.15);
    }
    return 1;
  }

  double get _top =>
      _hiddenOffset + _progress * (_settledOffset - _hiddenOffset);

  Duration get _animationDuration =>
      _dragging ? Duration.zero : motionDuration(context, MotionTokens.fast);

  void _onStatusChange(RefreshIndicatorStatus? status) {
    _leaveTimer?.cancel();
    if (status == RefreshIndicatorStatus.done ||
        status == RefreshIndicatorStatus.canceled) {
      if (_status == status) return;
      setState(() => _status = status);
      _leaveTimer = Timer(_animationDuration, () {
        if (!mounted) return;
        setState(() {
          _status = null;
          _dragOffset = 0;
        });
      });
      return;
    }
    if (status == _status) return;
    setState(() => _status = status);
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (!defaultScrollNotificationPredicate(notification)) return false;
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;

    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      if (_status == null || _dragging) {
        setState(() {
          _dragOffset = 0;
          _viewportExtent = metrics.viewportDimension;
        });
      }
      return false;
    }

    if (!_dragging) return false;

    double? next;
    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta;
      if (delta == null) return false;
      next = metrics.axisDirection == AxisDirection.up
          ? _dragOffset + delta
          : _dragOffset - delta;
    } else if (notification is OverscrollNotification) {
      next = metrics.axisDirection == AxisDirection.up
          ? _dragOffset + notification.overscroll
          : _dragOffset - notification.overscroll;
    }
    if (next == null) return false;

    final clamped = math.max(0.0, next);
    if (clamped == _dragOffset) return false;
    setState(() {
      _dragOffset = clamped;
      _viewportExtent = metrics.viewportDimension;
    });
    return false;
  }

  @override
  void dispose() {
    _leaveTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label =
        widget.semanticsLabel ??
        MaterialLocalizations.of(context).refreshIndicatorSemanticLabel;
    final opacity = _progress.clamp(0.0, 1.0);

    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _onScrollNotification,
          child: RefreshIndicator.noSpinner(
            onRefresh: widget.onRefresh,
            onStatusChange: _onStatusChange,
            child: widget.child,
          ),
        ),
        AnimatedPositioned(
          top: _top,
          left: 0,
          right: 0,
          duration: _animationDuration,
          curve: MotionTokens.spatialCurve,
          // The indicator must never steal the drag that drives the refresh.
          child: IgnorePointer(
            child: Center(
              child: AnimatedOpacity(
                opacity: opacity,
                duration: _animationDuration,
                curve: MotionTokens.effectsCurve,
                child: AnimatedScale(
                  scale: 0.8 + 0.2 * opacity,
                  duration: _animationDuration,
                  curve: MotionTokens.spatialCurve,
                  child: _showIndicator
                      ? M3LoadingIndicator(
                          size: _indicatorSize,
                          color: scheme.primary,
                          semanticsLabel: label,
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
