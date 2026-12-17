import 'package:flutter/material.dart';

import '../theme/component_tokens.dart';
import 'reader_circle_button.dart';

/// One choice in a [ReaderMenuButton]'s popup menu.
class ReaderMenuOption<T> {
  const ReaderMenuOption({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// A reader circle button that opens a themed choice menu.
///
/// The button stays in the compact reader pill while the options appear in a
/// popup above it. When [selectedValue] is non-null, the matching option gets
/// a check mark.
class ReaderMenuButton<T> extends StatelessWidget {
  const ReaderMenuButton({
    super.key,
    required this.icon,
    required this.label,
    required this.options,
    required this.onSelected,
    this.selectedValue,
  });

  final IconData icon;
  final String label;
  final List<ReaderMenuOption<T>> options;
  final ValueChanged<T> onSelected;
  final T? selectedValue;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MenuAnchor(
      alignmentOffset: const Offset(0, -8),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerHigh),
        elevation: const WidgetStatePropertyAll(3),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(BurrowComponents.menu),
          ),
        ),
      ),
      menuChildren: [
        for (final option in options)
          MenuItemButton(
            leadingIcon: option.icon == null
                ? null
                : Icon(option.icon, size: 20),
            trailingIcon: selectedValue != null &&
                    option.value == selectedValue
                ? const Icon(Icons.check_rounded, size: 18)
                : null,
            onPressed: () => onSelected(option.value),
            child: Text(
              option.label,
              style: TextStyle(color: scheme.onSurface),
            ),
          ),
      ],
      builder: (context, controller, child) => ReaderCircleButton(
        icon: Icon(icon),
        label: label,
        onPressed: () {
          if (controller.isOpen) {
            controller.close();
          } else {
            controller.open();
          }
        },
      ),
    );
  }
}
