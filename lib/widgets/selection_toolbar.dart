import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/highlight_palette.dart';
import '../models/reader_settings.dart';
import '../theme/expressive_buttons.dart';
import '../theme/motion.dart';
import 'press_morph.dart';

/// One action in the selection toolbar's labelled action row or overflow menu.
///
/// The toolbar builds its primary row and `More` overflow from this list, so a
/// new selection action only needs an enum value, an availability check and a
/// handler.
enum SelectionAction {
  define(
    label: 'Define',
    icon: Icons.menu_book_outlined,
    isPrimary: true,
    singleWordOnly: true,
  ),
  copy(label: 'Copy', icon: Icons.copy_rounded, isPrimary: true),
  note(label: 'Note', icon: Icons.sticky_note_2_outlined, isPrimary: true),
  share(label: 'Share', icon: Icons.share_rounded, isPrimary: true),
  readFromHere(
    label: 'Listen from here',
    icon: Icons.play_arrow_rounded,
    isPrimary: false,
  ),
  readSelection(
    label: 'Read aloud',
    icon: Icons.record_voice_over_outlined,
    isPrimary: false,
  );

  const SelectionAction({
    required this.label,
    required this.icon,
    required this.isPrimary,
    this.singleWordOnly = false,
  });

  final String label;
  final IconData icon;
  final bool isPrimary;
  final bool singleWordOnly;
}

/// Global geometry used to place the floating toolbar around a live selection.
class SelectionToolbarAnchor {
  const SelectionToolbarAnchor({
    required this.selectionRect,
    required this.top,
    required this.bottom,
    required this.anchorPoint,
  });

  /// Global rectangle enclosing the selected text on the current page.
  final Rect selectionRect;

  /// Global top extent of the selection, including any handle above it.
  final double top;

  /// Global bottom extent of the selection, including the lowest handle.
  final double bottom;

  /// Global point the reveal scale should grow from.
  final Offset anchorPoint;

  double get centerX => selectionRect.center.dx;
}

/// Floating card shown for a word or text selection.
///
/// Row 1 chooses a highlight colour (or underline) and can remove an existing
/// highlight. Row 2 holds the labelled primary actions and a `More` menu for
/// secondary actions. Colours come only from the ambient [ColorScheme], except
/// for the product highlight palette.
class SelectionToolbar extends StatelessWidget {
  const SelectionToolbar({
    super.key,
    required this.singleWord,
    this.theme,
    this.onDefine,
    this.onCopy,
    this.onNote,
    this.onShare,
    this.onHighlight,
    this.onHighlightColor,
    this.onUnderline,
    this.onRemoveHighlight,
    this.onReadFromHere,
    this.onReadSelection,
    this.currentHighlightColor = 0,
    this.hasHighlight = false,
    this.isUnderlineHighlight = false,
  });

  /// Whether the selection is exactly one word, enabling Define.
  final bool singleWord;

  /// Kept for callers that still pass the reader theme. The toolbar itself
  /// resolves every colour from `Theme.of(context).colorScheme`.
  final ReaderTheme? theme;

  final VoidCallback? onDefine;
  final VoidCallback? onCopy;
  final VoidCallback? onNote;
  final VoidCallback? onShare;

  /// Legacy single-tap highlight handler, used as a fallback when no
  /// per-colour callback is supplied.
  final VoidCallback? onHighlight;

  /// Applies [kHighlightColors] at the tapped index.
  final ValueChanged<int>? onHighlightColor;

  /// Applies the underline highlight style.
  final VoidCallback? onUnderline;

  /// Removes the highlight matching the current selection, when one exists.
  final VoidCallback? onRemoveHighlight;

  final VoidCallback? onReadFromHere;
  final VoidCallback? onReadSelection;

  /// Current palette index marked with a ring and check mark.
  final int currentHighlightColor;

  /// Whether the current selection is already highlighted.
  final bool hasHighlight;

  /// Whether the current highlight uses the underline style.
  final bool isUnderlineHighlight;

  bool _isAvailable(SelectionAction action) => switch (action) {
    SelectionAction.define => singleWord && onDefine != null,
    SelectionAction.copy => onCopy != null,
    SelectionAction.note => onNote != null,
    SelectionAction.share => onShare != null,
    SelectionAction.readFromHere => onReadFromHere != null,
    SelectionAction.readSelection => onReadSelection != null,
  };

  VoidCallback? _handlerFor(SelectionAction action) => switch (action) {
    SelectionAction.define => onDefine,
    SelectionAction.copy => onCopy,
    SelectionAction.note => onNote,
    SelectionAction.share => onShare,
    SelectionAction.readFromHere => onReadFromHere,
    SelectionAction.readSelection => onReadSelection,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final screenWidth = MediaQuery.maybeSizeOf(context)?.width ?? 0;
    final maxWidth = screenWidth > 32 ? screenWidth - 32 : double.infinity;

    final primaryCandidates = SelectionAction.values
        .where(
          (action) =>
              action.isPrimary &&
              (!action.singleWordOnly || singleWord) &&
              _isAvailable(action),
        )
        .toList();
    final primary = primaryCandidates.take(4).toList();
    final overflow = <SelectionAction>[
      ...SelectionAction.values.where(
        (action) => !action.isPrimary && _isAvailable(action),
      ),
      ...primaryCandidates.skip(4),
    ];

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Material(
        color: scheme.surfaceContainerHigh,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(color: scheme.outlineVariant, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _buildHighlightRow(context, scheme),
              const SizedBox(height: 8),
              _buildActionRow(context, scheme, textTheme, primary, overflow),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHighlightRow(BuildContext context, ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    final leading = <Widget>[
      for (var i = 0; i < kHighlightColorCount; i++)
        _SwatchButton(
          key: ValueKey('selection-swatch-$i'),
          name: kHighlightColorNames[i],
          fill: highlightBackground(i, dark: dark),
          selected: !isUnderlineHighlight && currentHighlightColor == i,
          onTap: () {
            HapticFeedback.selectionClick();
            if (onHighlightColor != null) {
              onHighlightColor!(i);
            } else {
              onHighlight?.call();
            }
          },
        ),
      _UnderlineButton(
        selected: isUnderlineHighlight,
        onTap: () {
          HapticFeedback.selectionClick();
          if (onUnderline != null) {
            onUnderline!();
          } else if (onHighlightColor != null) {
            onHighlightColor!(currentHighlightColor);
          } else {
            onHighlight?.call();
          }
        },
      ),
    ];
    final removeButton = hasHighlight && onRemoveHighlight != null
        ? _RemoveHighlightButton(onTap: onRemoveHighlight!)
        : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final row = Row(mainAxisSize: MainAxisSize.min, children: leading);
        final leadingWidth = leading.length * 48.0;
        final available = constraints.maxWidth;
        final needsScroll = available.isFinite && leadingWidth > available;
        if (removeButton == null) {
          if (!needsScroll) return row;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: row,
          );
        }
        if (!needsScroll && leadingWidth + 48 <= available) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [row, removeButton],
          );
        }
        final scrollWidth = math.max(0.0, available - 48);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: scrollWidth.isFinite ? scrollWidth : leadingWidth,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: row,
              ),
            ),
            removeButton,
          ],
        );
      },
    );
  }

  Widget _buildActionRow(
    BuildContext context,
    ColorScheme scheme,
    TextTheme textTheme,
    List<SelectionAction> primary,
    List<SelectionAction> overflow,
  ) {
    final showMore = overflow.isNotEmpty;
    final count = primary.length + (showMore ? 1 : 0);
    if (count == 0) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : count * 64.0;
        final maxNeeded = count * 64.0;
        final minNeeded = count * 48.0;
        double slotWidth;
        var scroll = false;
        if (available >= maxNeeded) {
          slotWidth = 64;
        } else if (available >= minNeeded) {
          slotWidth = available / count;
        } else {
          slotWidth = 48;
          scroll = true;
        }

        final row = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final action in primary)
              _ActionButton(
                key: ValueKey('selection-action-${action.name}'),
                icon: action.icon,
                label: action.label,
                width: slotWidth,
                height: 56,
                onTap: _handlerFor(action),
              ),
            if (showMore)
              _MoreMenu(
                width: slotWidth,
                height: 56,
                overflow: overflow,
                handlerFor: _handlerFor,
              ),
          ],
        );

        if (!scroll) return row;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: row,
        );
      },
    );
  }
}

class _SemanticTapTarget extends StatelessWidget {
  const _SemanticTapTarget({
    required this.label,
    required this.onTap,
    required this.child,
    this.tooltip,
    this.selected,
  });

  final String label;
  final String? tooltip;
  final VoidCallback? onTap;
  final Widget child;
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      selected: selected,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Tooltip(
          message: tooltip ?? label,
          excludeFromSemantics: true,
          child: child,
        ),
      ),
    );
  }
}

class _SwatchButton extends StatelessWidget {
  const _SwatchButton({
    super.key,
    required this.name,
    required this.fill,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final Color fill;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _SemanticTapTarget(
      label: 'Highlight $name',
      selected: selected,
      onTap: onTap,
      child: SizedBox(
        width: 48,
        height: 48,
        child: PressMorphSurface(
          onTap: onTap,
          active: selected,
          color: Colors.transparent,
          restShape: const CircleBorder(),
          builder: (context, shape, pressed) => Center(
            child: AnimatedContainer(
              duration: motionDuration(context, MotionTokens.spatialFast),
              curve: Curves.fastOutSlowIn,
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(
                  pressed ? ExpressiveButtons.pressedRadius : 16,
                ),
                border: Border.all(
                  color: selected ? scheme.onSurface : scheme.outlineVariant,
                  width: selected ? 2 : 1,
                ),
              ),
              child: selected
                  ? Icon(Icons.check_rounded, size: 18, color: scheme.onSurface)
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _UnderlineButton extends StatelessWidget {
  const _UnderlineButton({required this.selected, required this.onTap});

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _SemanticTapTarget(
      label: 'Underline',
      selected: selected,
      onTap: onTap,
      child: SizedBox(
        width: 48,
        height: 48,
        child: PressMorphSurface(
          onTap: onTap,
          active: selected,
          color: Colors.transparent,
          restShape: const CircleBorder(),
          builder: (context, shape, pressed) => Center(
            child: AnimatedContainer(
              duration: motionDuration(context, MotionTokens.spatialFast),
              curve: Curves.fastOutSlowIn,
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(
                  pressed ? ExpressiveButtons.pressedRadius : 16,
                ),
                border: Border.all(
                  color: selected ? scheme.onSurface : scheme.outlineVariant,
                  width: selected ? 2 : 1,
                ),
              ),
              child: Icon(
                Icons.format_underlined_rounded,
                size: 20,
                color: scheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RemoveHighlightButton extends StatelessWidget {
  const _RemoveHighlightButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _SemanticTapTarget(
      label: 'Remove highlight',
      onTap: onTap,
      child: SizedBox(
        width: 48,
        height: 48,
        child: PressMorphSurface(
          onTap: onTap,
          restShape: const CircleBorder(),
          builder: (context, shape, pressed) => Center(
            child: Icon(
              Icons.highlight_off_rounded,
              size: 22,
              color: scheme.error,
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.semanticsLabel,
    this.width = 64,
    this.height = 56,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final String? semanticsLabel;
  final VoidCallback? onTap;
  final double width;
  final double height;

  /// Whether the menu opened by this action is visible.
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final enabled = onTap != null;
    return _SemanticTapTarget(
      label: semanticsLabel ?? label,
      tooltip: label,
      onTap: onTap,
      child: SizedBox(
        width: width,
        height: height,
        child: PressMorphSurface(
          onTap: onTap,
          active: active,
          restShape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          builder: (context, shape, pressed) => Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 22,
                color: enabled
                    ? scheme.onSurface
                    : scheme.onSurface.withValues(alpha: 0.38),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: (textTheme.labelSmall ?? const TextStyle(fontSize: 11))
                    .copyWith(
                      color: enabled
                          ? scheme.onSurfaceVariant
                          : scheme.onSurfaceVariant.withValues(alpha: 0.38),
                      height: 1.1,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MoreMenu extends StatefulWidget {
  const _MoreMenu({
    required this.width,
    this.height = 56,
    required this.overflow,
    required this.handlerFor,
  });

  final double width;
  final double height;
  final List<SelectionAction> overflow;
  final VoidCallback? Function(SelectionAction action) handlerFor;

  @override
  State<_MoreMenu> createState() => _MoreMenuState();
}

class _MoreMenuState extends State<_MoreMenu> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MenuAnchor(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerHigh),
        elevation: const WidgetStatePropertyAll(3),
      ),
      alignmentOffset: const Offset(0, 4),
      onOpen: () => setState(() => _open = true),
      onClose: () => setState(() => _open = false),
      builder: (context, controller, child) => _ActionButton(
        key: const ValueKey('selection-action-more'),
        icon: Icons.more_horiz_rounded,
        label: 'More',
        semanticsLabel: 'More actions',
        width: widget.width,
        height: widget.height,
        active: _open,
        onTap: () {
          if (controller.isOpen) {
            controller.close();
          } else {
            controller.open();
          }
        },
      ),
      menuChildren: [
        for (final action in widget.overflow)
          MenuItemButton(
            leadingIcon: Icon(action.icon, size: 20),
            onPressed: widget.handlerFor(action),
            child: Text(
              action.label,
              style: TextStyle(color: scheme.onSurface),
            ),
          ),
      ],
    );
  }
}
