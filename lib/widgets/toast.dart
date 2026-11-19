import 'dart:async';

import 'package:flutter/material.dart';
import '../theme/motion.dart';

import '../theme/burrow_tokens.dart';

/// App-wide pill toast.
///
/// Sits directly on top of the FAB spot (bottom-right) instead of Material's
/// full-width lifted snackbar, so toasts feel stacked with the FAB rather
/// than hovering over the layout. Framework SnackBars are intentionally not
/// used anywhere in the app — route messages through [BurrowToast.show].
abstract final class BurrowToast {
  /// How long a pill stays on screen before sliding away.
  static const Duration defaultDuration = Duration(seconds: 3);

  static const Duration _enterDuration = Duration(milliseconds: 250);
  static const Duration _exitDuration = Duration(milliseconds: 200);

  static OverlayEntry? _entry;

  /// Shows (or replaces) the pill toast.
  ///
  /// Uses the root overlay so the pill is pinned above navigation, at the
  /// same spot on every screen — with or without a FAB.
  ///
  /// Pass [actionLabel] together with [onAction] to offer a single inline
  /// action ("Undo"). The pill dismisses itself when the action is tapped,
  /// before [onAction] runs.
  ///
  /// Set [centered] for full-screen contexts without a FAB — the reader, for
  /// example — where a right-aligned pill would look stranded.
  static void show(
    BuildContext context,
    String message, {
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
    bool centered = false,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final entry = _entry;
    if (entry != null && entry.mounted) entry.remove();
    _entry = OverlayEntry(
      builder: (_) => _ToastPill(
        message: message,
        duration: duration ?? defaultDuration,
        actionLabel: actionLabel,
        onAction: onAction,
        centered: centered,
      ),
    );
    overlay.insert(_entry!);
  }

  /// Removes the pill immediately, if one is showing.
  static void dismiss() {
    final entry = _entry;
    if (entry != null && entry.mounted) entry.remove();
    _entry = null;
  }

  static void _onExitEnd() => dismiss();
}

class _ToastPill extends StatefulWidget {
  const _ToastPill({
    required this.message,
    required this.duration,
    this.actionLabel,
    this.onAction,
    this.centered = false,
  });

  final String message;
  final Duration duration;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool centered;

  @override
  State<_ToastPill> createState() => _ToastPillState();
}

class _ToastPillState extends State<_ToastPill> {
  Timer? _timer;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _shown = true);
    });
    _timer = Timer(widget.duration, () {
      if (mounted) setState(() => _shown = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _hide() {
    if (mounted) setState(() => _shown = false);
  }

  void _onActionPressed() {
    _hide();
    widget.onAction?.call();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final pill = GestureDetector(
      onTap: _hide,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width - Burrow.fabMargin * 2,
        ),
        child: AnimatedSlide(
          offset: _shown ? Offset.zero : const Offset(0, 0.6),
          duration: motionDuration(
            context,
            _shown ? BurrowToast._enterDuration : BurrowToast._exitDuration,
          ),
          curve: Curves.easeOutCubic,
          child: AnimatedOpacity(
            opacity: _shown ? 1 : 0,
            duration: motionDuration(
              context,
              _shown ? BurrowToast._enterDuration : BurrowToast._exitDuration,
            ),
            onEnd: () {
              if (!_shown) BurrowToast._onExitEnd();
            },
            child: Material(
              color: scheme.inverseSurface,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: Burrow.r(Burrow.shapeSm + 4),
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  13,
                  widget.actionLabel == null ? 16 : 6,
                  13,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Semantics(
                        key: const Key('toast-live-region'),
                        liveRegion: true,
                        container: true,
                        excludeSemantics: true,
                        label: 'Announcement: ${widget.message}',
                        child: Text(
                          widget.message,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: scheme.onInverseSurface),
                        ),
                      ),
                    ),
                    if (widget.actionLabel != null) ...[
                      const SizedBox(width: 4),
                      TextButton(
                        onPressed: _onActionPressed,
                        style: TextButton.styleFrom(
                          foregroundColor: scheme.inversePrimary,
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          tapTargetSize: MaterialTapTargetSize.padded,
                        ),
                        child: Text(widget.actionLabel!),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Positioned(
      left: widget.centered ? Burrow.fabMargin : null,
      right: Burrow.fabMargin,
      bottom:
          safeBottom + Burrow.fabMargin + Burrow.fabHeight + Burrow.toastGap,
      child: widget.centered ? Center(child: pill) : pill,
    );
  }
}
