import 'package:flutter/services.dart';

/// Emits haptic ticks while a scrubber is dragged.
///
/// A drag can cross dozens of steps per second, and one tick per step turns
/// into a buzz. [tick] therefore fires at most once per [interval]; [boundary]
/// marks a landmark such as a chapter change and is never throttled.
class ScrubberHaptics {
  ScrubberHaptics({this.interval = const Duration(milliseconds: 50)});

  /// Minimum gap between two [tick] calls.
  final Duration interval;

  DateTime? _lastTick;

  /// Clear the throttle so the next tick lands immediately. Call when a new
  /// gesture starts.
  void reset() => _lastTick = null;

  /// A light tick for one step of the scrubber.
  void tick() {
    final now = DateTime.now();
    final last = _lastTick;
    if (last != null && now.difference(last) < interval) return;
    _lastTick = now;
    HapticFeedback.selectionClick();
  }

  /// A firmer pulse for crossing a landmark, such as a chapter start.
  void boundary() {
    _lastTick = DateTime.now();
    HapticFeedback.lightImpact();
  }
}
