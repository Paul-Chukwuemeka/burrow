import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../models/reader_settings.dart';
import '../services/dictionary_router.dart';
import '../services/library_service.dart';
import '../widgets/selection_toolbar.dart';
import '../widgets/toast.dart';

/// Floating toolbar shown for a word or text selection.
///
/// Define is only relevant for a single word; Copy and Share operate on the
/// full [text] passed to [show].
class SelectionToolbarOverlay {
  SelectionToolbarOverlay({
    required BuildContext context,
    required this.theme,
    required this.library,
    this.modalBarrier = true,
  }) : _context = context;

  final BuildContext _context;
  final ReaderTheme theme;
  final LibraryService library;

  /// Whether to install a full-screen tap barrier under the toolbar.
  ///
  /// The PDF reader has no page-level gesture layer of its own for the
  /// overlay to fall through to, so it keeps the barrier (tap-outside
  /// dismisses). The reflowable reader passes `false`: taps outside the
  /// toolbar must reach `_PageContent`, whose `onTapUp` decides link vs. page
  /// flip vs. centre tap.
  final bool modalBarrier;

  OverlayEntry? _toolbarEntry;
  GlobalKey<_SelectionToolbarOverlayHostState>? _hostKey;
  String _text = '';

  void show(
    Offset globalPosition, {
    SelectionToolbarAnchor? anchor,
    required bool singleWord,
    required String word,
    required String text,
    required VoidCallback onHighlight,
    required VoidCallback onNote,
    VoidCallback? onReadFromHere,
    VoidCallback? onReadSelection,
    ValueChanged<int>? onHighlightColor,
    VoidCallback? onUnderline,
    VoidCallback? onRemoveHighlight,
    int currentHighlightColor = 0,
    bool hasHighlight = false,
    bool isUnderlineHighlight = false,
  }) {
    _removeEntry();
    _text = text;

    final effectiveAnchor =
        anchor ??
        SelectionToolbarAnchor(
          selectionRect: Rect.fromLTWH(
            globalPosition.dx,
            globalPosition.dy,
            1,
            1,
          ),
          top: globalPosition.dy,
          bottom: globalPosition.dy + 20,
          anchorPoint: globalPosition,
        );

    final hostKey = GlobalKey<_SelectionToolbarOverlayHostState>();
    final entry = OverlayEntry(
      builder: (context) {
        final scheme = readerColorScheme(theme);
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: scheme,
            textSelectionTheme: TextSelectionThemeData(
              cursorColor: scheme.primary,
              selectionColor: scheme.primary.withValues(alpha: 0.3),
              selectionHandleColor: scheme.primary,
            ),
          ),
          child: Stack(
            children: [
              if (modalBarrier)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: dismiss,
                  ),
                ),
              Positioned.fill(
                child: _SelectionToolbarOverlayHost(
                  key: hostKey,
                  anchor: effectiveAnchor,
                  toolbar: SelectionToolbar(
                    singleWord: singleWord,
                    onDefine: () {
                      dismiss();
                      openDictionarySheet(word);
                    },
                    onCopy: () {
                      dismiss();
                      Clipboard.setData(ClipboardData(text: _text));
                      BurrowToast.show(
                        context,
                        'Copied',
                        duration: const Duration(seconds: 1),
                        centered: true,
                      );
                    },
                    onShare: () {
                      dismiss();
                      SharePlus.instance.share(ShareParams(text: _text));
                    },
                    onReadFromHere: onReadFromHere == null
                        ? null
                        : () {
                            dismiss();
                            onReadFromHere();
                          },
                    onReadSelection: onReadSelection == null
                        ? null
                        : () {
                            dismiss();
                            onReadSelection();
                          },
                    onHighlight: () {
                      dismiss();
                      onHighlight();
                    },
                    onHighlightColor: (index) {
                      dismiss();
                      if (onHighlightColor != null) {
                        onHighlightColor(index);
                      } else {
                        onHighlight();
                      }
                    },
                    onUnderline: () {
                      dismiss();
                      if (onUnderline != null) {
                        onUnderline();
                      } else if (onHighlightColor != null) {
                        onHighlightColor(currentHighlightColor);
                      } else {
                        onHighlight();
                      }
                    },
                    onRemoveHighlight: onRemoveHighlight == null
                        ? null
                        : () {
                            dismiss();
                            onRemoveHighlight();
                          },
                    onNote: () {
                      dismiss();
                      onNote();
                    },
                    currentHighlightColor: currentHighlightColor,
                    hasHighlight: hasHighlight,
                    isUnderlineHighlight: isUnderlineHighlight,
                  ),
                  onDismissed: () {
                    if (_hostKey != hostKey) return;
                    _removeEntry();
                  },
                ),
              ),
            ],
          ),
        );
      },
    );

    if (!_context.mounted) {
      // The entry was never inserted; forget it so a later dismiss() cannot
      // try to remove an uninserted overlay.
      return;
    }
    _hostKey = hostKey;
    _toolbarEntry = entry;
    Overlay.of(_context).insert(entry);
  }

  void _removeEntry() {
    final entry = _toolbarEntry;
    if (entry == null) return;
    try {
      entry.remove();
    } catch (e) {
      debugPrint('Failed to remove selection toolbar overlay: $e');
    }
    if (identical(_toolbarEntry, entry)) {
      _toolbarEntry = null;
      _hostKey = null;
    }
  }

  void dismiss() {
    final entry = _toolbarEntry;
    if (entry == null) return;
    final state = _hostKey?.currentState;
    if (state == null || !state.mounted) {
      // A just-inserted entry has not built its host yet. Wait for the frame
      // so an immediate dismiss does not delete a freshly shown toolbar.
      if (!_context.mounted) {
        _removeEntry();
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (identical(_toolbarEntry, entry)) dismiss();
      });
      return;
    }
    unawaited(state.hide());
  }

  void openDictionarySheet(String word) {
    if (!_context.mounted) return;
    unawaited(
      DictionaryRouter.resolve(
        _context,
        library: library,
        theme: theme,
        word: word,
      ),
    );
  }

  void showDownloadDialog(String word) {
    if (!_context.mounted) return;
    DictionaryRouter.openLocal(
      _context,
      library: library,
      theme: theme,
      word: word,
    );
  }
}

class _SelectionToolbarOverlayHost extends StatefulWidget {
  const _SelectionToolbarOverlayHost({
    super.key,
    required this.anchor,
    required this.toolbar,
    required this.onDismissed,
  });

  final SelectionToolbarAnchor anchor;
  final Widget toolbar;
  final VoidCallback onDismissed;

  @override
  State<_SelectionToolbarOverlayHost> createState() =>
      _SelectionToolbarOverlayHostState();
}

class _SelectionToolbarOverlayHostState
    extends State<_SelectionToolbarOverlayHost>
    with SingleTickerProviderStateMixin {
  static const _appearDuration = Duration(milliseconds: 160);
  static const _disappearDuration = Duration(milliseconds: 100);

  late final AnimationController _controller;
  late final Animation<double> _curve;
  final GlobalKey _toolbarKey = GlobalKey();
  Alignment _alignment = Alignment.bottomCenter;
  bool _dismissing = false;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _appearDuration,
      reverseDuration: _disappearDuration,
    );
    _curve = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.linear,
    );
    _controller.forward();
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateAlignment());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> hide() async {
    if (_dismissing || _dismissed) return;
    setState(() => _dismissing = true);
    try {
      await _controller.animateBack(
        0,
        duration: _disappearDuration,
        curve: Curves.linear,
      );
    } catch (_) {
      return;
    }
    if (!mounted) return;
    _dismissed = true;
    widget.onDismissed();
  }

  SelectionToolbarAnchor _localizeAnchor(
    BuildContext context,
    SelectionToolbarAnchor global,
  ) {
    final overlayBox = Overlay.maybeOf(context)?.context.findRenderObject();
    if (overlayBox is! RenderBox || !overlayBox.hasSize) return global;
    final topLeft = overlayBox.globalToLocal(global.selectionRect.topLeft);
    final bottomRight = overlayBox.globalToLocal(
      global.selectionRect.bottomRight,
    );
    final cx = global.selectionRect.center.dx;
    final topPoint = overlayBox.globalToLocal(Offset(cx, global.top));
    final bottomPoint = overlayBox.globalToLocal(Offset(cx, global.bottom));
    final anchorPoint = overlayBox.globalToLocal(global.anchorPoint);
    return SelectionToolbarAnchor(
      selectionRect: Rect.fromPoints(topLeft, bottomRight),
      top: topPoint.dy,
      bottom: bottomPoint.dy,
      anchorPoint: anchorPoint,
    );
  }

  void _updateAlignment() {
    if (!mounted) return;
    final renderObject = _toolbarKey.currentContext?.findRenderObject();
    final media = MediaQuery.maybeOf(context);
    if (renderObject is! RenderBox || !renderObject.hasSize || media == null) {
      return;
    }
    final anchor = _localizeAnchor(context, widget.anchor);
    final topLeft = _toolbarPosition(
      anchor: anchor,
      screenSize: media.size,
      childSize: renderObject.size,
      safePadding: media.padding,
    );
    final width = renderObject.size.width;
    final height = renderObject.size.height;
    if (width <= 0 || height <= 0) return;
    final dx = ((anchor.anchorPoint.dx - topLeft.dx) / width) * 2 - 1;
    final dy = ((anchor.anchorPoint.dy - topLeft.dy) / height) * 2 - 1;
    final next = Alignment(dx.clamp(-1.0, 1.0), dy.clamp(-1.0, 1.0));
    if (next != _alignment) {
      setState(() => _alignment = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final media =
        MediaQuery.maybeOf(context) ??
        MediaQueryData.fromView(View.of(context));
    final anchor = _localizeAnchor(context, widget.anchor);
    return CustomSingleChildLayout(
      delegate: _SelectionToolbarPositionDelegate(
        anchor: anchor,
        safePadding: media.padding,
      ),
      child: AnimatedBuilder(
        animation: _curve,
        child: KeyedSubtree(key: _toolbarKey, child: widget.toolbar),
        builder: (context, child) {
          final curved = _curve.value.clamp(0.0, 1.0).toDouble();
          final opacity = _dismissing
              ? _controller.value.clamp(0.0, 1.0).toDouble()
              : curved;
          final scale = _dismissing ? 1.0 : 0.92 + 0.08 * curved;
          return Opacity(
            opacity: opacity,
            child: Transform.scale(
              scale: scale,
              alignment: _alignment,
              child: child,
            ),
          );
        },
      ),
    );
  }
}

class _SelectionToolbarPositionDelegate extends SingleChildLayoutDelegate {
  const _SelectionToolbarPositionDelegate({
    required this.anchor,
    required this.safePadding,
  });

  final SelectionToolbarAnchor anchor;
  final EdgeInsets safePadding;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final maxWidth = math.max(0.0, constraints.maxWidth - 32);
    return BoxConstraints(maxWidth: maxWidth);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    return _toolbarPosition(
      anchor: anchor,
      screenSize: size,
      childSize: childSize,
      safePadding: safePadding,
    );
  }

  @override
  bool shouldRelayout(_SelectionToolbarPositionDelegate oldDelegate) {
    return oldDelegate.anchor.selectionRect != anchor.selectionRect ||
        oldDelegate.anchor.top != anchor.top ||
        oldDelegate.anchor.bottom != anchor.bottom ||
        oldDelegate.anchor.anchorPoint != anchor.anchorPoint ||
        oldDelegate.safePadding != safePadding;
  }
}

/// Positions the toolbar above the selection, or below it when the top is too
/// tight, always clamped 16dp from the horizontal screen edges.
Offset _toolbarPosition({
  required SelectionToolbarAnchor anchor,
  required Size screenSize,
  required Size childSize,
  required EdgeInsets safePadding,
}) {
  const gap = 12.0;
  const horizontalMargin = 16.0;

  final maxLeft = math.max(
    horizontalMargin,
    screenSize.width - horizontalMargin - childSize.width,
  );
  final left = (anchor.centerX - childSize.width / 2)
      .clamp(horizontalMargin, maxLeft)
      .toDouble();

  final topLimit = safePadding.top + 56.0;
  final bottomEdge = screenSize.height - safePadding.bottom;
  final aboveTop = anchor.top - gap - childSize.height;
  final belowTop = anchor.bottom + gap;

  final double top;
  if (aboveTop >= topLimit) {
    top = aboveTop;
  } else if (belowTop + childSize.height <= bottomEdge) {
    top = belowTop;
  } else if (aboveTop >= safePadding.top) {
    top = aboveTop;
  } else {
    final minTop = safePadding.top + 8;
    final maxTop = math.max(minTop, bottomEdge - 8 - childSize.height);
    final roomAbove = anchor.top - gap - safePadding.top;
    final roomBelow = bottomEdge - anchor.bottom - gap;
    final desired = roomBelow >= roomAbove ? belowTop : aboveTop;
    top = desired.clamp(minTop, maxTop).toDouble();
  }

  return Offset(left, top);
}
