import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/motion.dart';
import 'progressive_blur.dart';

/// One row in the sort popup.
///
/// Keep the list data-driven so a new sort field only needs an enum value and
/// an entry here.
class SortOption<T> {
  const SortOption({
    required this.value,
    required this.label,
    required this.icon,
  });

  final T value;
  final String label;
  final IconData icon;
}

/// Opens the anchored sort popup below [anchorKey].
///
/// The popup is a floating surface rather than a sheet or dialog. Its top-right
/// corner lines up with the anchor, it is clamped to the window, and the order
/// toggle stays open while the sort options close it.
Future<void> showSortPopup<T>({
  required BuildContext context,
  required GlobalKey anchorKey,
  required T selected,
  required bool descending,
  required List<SortOption<T>> options,
  required ValueChanged<T> onSelected,
  required ValueChanged<bool> onDescendingChanged,
}) async {
  final box = anchorKey.currentContext?.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return;
  final anchorRect = box.localToGlobal(Offset.zero) & box.size;
  final reduceMotion = shouldReduceMotion(context);

  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss sort menu',
    // The FAB backdrop is a shader-driven progressive blur, not a flat scrim.
    // Keep the barrier transparent and paint the same blur behind the popup.
    barrierColor: Colors.transparent,
    transitionDuration: reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 200),
    pageBuilder: (context, animation, secondaryAnimation) => _SortPopupPage<T>(
      anchorRect: anchorRect,
      selected: selected,
      descending: descending,
      options: options,
      onSelected: onSelected,
      onDescendingChanged: onDescendingChanged,
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) => child,
  );
}

class _SortPopupPage<T> extends StatelessWidget {
  const _SortPopupPage({
    required this.anchorRect,
    required this.selected,
    required this.descending,
    required this.options,
    required this.onSelected,
    required this.onDescendingChanged,
  });

  final Rect anchorRect;
  final T selected;
  final bool descending;
  final List<SortOption<T>> options;
  final ValueChanged<T> onSelected;
  final ValueChanged<bool> onDescendingChanged;

  static const double _width = 240;
  static const double _margin = 12;

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    final animation = route?.animation ?? const AlwaysStoppedAnimation(1.0);
    final size = MediaQuery.sizeOf(context);
    final left = (anchorRect.right - _width)
        .clamp(_margin, math.max(_margin, size.width - _width - _margin))
        .toDouble();
    final top = (anchorRect.bottom + 8)
        .clamp(_margin, math.max(_margin, size.height - _margin - 220))
        .toDouble();
    final maxHeight = math.max(220.0, size.height - top - _margin).toDouble();

    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(animation.value);
        return Stack(
          children: [
            // Mirror the FAB frost: strongest behind the menu at the top and
            // easing to sharp lower down. It ignores pointers so the
            // transparent modal barrier still dismisses on an outside tap.
            Positioned.fill(
              child: IgnorePointer(
                child: ProgressiveBlur(
                  maxSigma: 22 * t,
                  direction: ProgressiveBlurDirection.topToBottom,
                ),
              ),
            ),
            Positioned(
              left: left,
              top: top,
              width: _width,
              child: Opacity(
                opacity: t,
                child: Transform.scale(
                  scale: 0.92 + 0.08 * t,
                  alignment: Alignment.topRight,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxHeight),
                    child: SingleChildScrollView(
                      child: _SortPopup<T>(
                        selected: selected,
                        descending: descending,
                        options: options,
                        onSelected: onSelected,
                        onDescendingChanged: onDescendingChanged,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SortPopup<T> extends StatefulWidget {
  const _SortPopup({
    required this.selected,
    required this.descending,
    required this.options,
    required this.onSelected,
    required this.onDescendingChanged,
  });

  final T selected;
  final bool descending;
  final List<SortOption<T>> options;
  final ValueChanged<T> onSelected;
  final ValueChanged<bool> onDescendingChanged;

  @override
  State<_SortPopup<T>> createState() => _SortPopupState<T>();
}

class _SortPopupState<T> extends State<_SortPopup<T>> {
  late bool _descending = widget.descending;

  void _toggleOrder() {
    setState(() => _descending = !_descending);
    widget.onDescendingChanged(_descending);
  }

  void _select(T value) {
    widget.onSelected(value);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Material(
      key: const Key('sort-popup'),
      color: scheme.surfaceContainer,
      elevation: 3,
      shadowColor: scheme.shadow,
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: RadioGroup<T>(
          groupValue: widget.selected,
          onChanged: (value) {
            if (value != null) _select(value);
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 5,
            children: [
              _OrderCard(
                key: const Key('sort-order-toggle'),
                descending: _descending,
                onTap: _toggleOrder,
              ),
              for (final option in widget.options)
                _SortOptionCard<T>(
                  key: Key(
                    'sort-option-${option.value is Enum ? (option.value as Enum).name : option.value}',
                  ),
                  option: option,
                  selected: option.value == widget.selected,
                  onTap: () => _select(option.value),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({super.key, required this.descending, required this.onTap});

  final bool descending;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = scheme.onSecondaryContainer;
    final label = descending ? 'Descending' : 'Ascending';

    return Semantics(
      button: true,
      toggled: descending,
      label: 'Order, $label',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Ink(
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(22),
            ),
            child: SizedBox(
              height: 64,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    SizedBox(
                      width: 40,
                      height: 40,
                      child: ClipPath(
                        clipper: const _ScallopClipper(lobes: 10),
                        child: ColoredBox(
                          color: scheme.secondary.withValues(alpha: 0.30),
                          child: Center(
                            child: AnimatedRotation(
                              turns: descending ? 0 : 0.5,
                              duration: motionDuration(
                                context,
                                MotionTokens.standard,
                              ),
                              curve: MotionTokens.effectsCurve,
                              child: Icon(
                                Icons.arrow_downward_rounded,
                                size: 20,
                                color: foreground,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Order',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: foreground.withValues(alpha: 0.70),
                                  fontWeight: FontWeight.w400,
                                ),
                          ),
                          Text(
                            label,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: foreground,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SortOptionCard<T> extends StatelessWidget {
  const _SortOptionCard({
    super.key,
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final SortOption<T> option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = selected
        ? scheme.onSecondaryContainer
        : scheme.onSurface;

    return Semantics(
      button: true,
      selected: selected,
      label: option.label,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: motionDuration(
              context,
              const Duration(milliseconds: 150),
            ),
            curve: MotionTokens.effectsCurve,
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: selected
                  ? scheme.secondaryContainer
                  : scheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  option.icon,
                  size: 18,
                  color: selected
                      ? scheme.onSecondaryContainer
                      : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    option.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                IgnorePointer(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: FittedBox(
                      fit: BoxFit.contain,
                      child: RadioTheme(
                        data: RadioThemeData(
                          fillColor: WidgetStateProperty.resolveWith((states) {
                            if (states.contains(WidgetState.selected)) {
                              return scheme.onSecondaryContainer;
                            }
                            return scheme.onSurfaceVariant;
                          }),
                        ),
                        child: Radio<T>(
                          value: option.value,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A cookie-shaped clip used behind the order arrow.
///
/// Ten soft lobes read as a scalloped badge without needing an image asset.
class _ScallopClipper extends CustomClipper<Path> {
  const _ScallopClipper({this.lobes = 10});

  final int lobes;

  @override
  Path getClip(Size size) {
    final center = size.center(Offset.zero);
    final outer = size.shortestSide / 2;
    final inner = outer * 0.86;
    final steps = lobes * 2;
    final path = Path();
    for (var i = 0; i < steps; i++) {
      final angle = (i / steps) * math.pi * 2 - math.pi / 2;
      final radius = i.isEven ? outer : inner;
      final point =
          center + Offset(math.cos(angle) * radius, math.sin(angle) * radius);
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant _ScallopClipper oldClipper) =>
      oldClipper.lobes != lobes;
}
