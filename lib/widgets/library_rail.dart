import 'package:flutter/material.dart';

import '../models/library_enums.dart';
import '../theme/breakpoints.dart';
import 'library_rail_actions.dart';

/// The library sidebar: primary destinations plus the archive, missing-cleanup
/// and settings actions pinned to the bottom.
class LibraryRail extends StatelessWidget {
  const LibraryRail({
    super.key,
    required this.extended,
    required this.selectedTab,
    required this.onTabSelected,
    this.onArchive,
    this.onRemoveAllMissing,
    this.onSettings,
    this.archiveCount = 0,
    this.missingCount = 0,
  });

  final bool extended;
  final LibraryTab selectedTab;
  final ValueChanged<LibraryTab> onTabSelected;
  final VoidCallback? onArchive;
  final VoidCallback? onRemoveAllMissing;
  final VoidCallback? onSettings;
  final int archiveCount;
  final int missingCount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      // Keep the selected background off the window edge while still letting
      // it span the full width of the rail.
      padding: EdgeInsetsDirectional.only(start: extended ? 8 : 0),
      child: NavigationRail(
        selectedIndex: selectedTab.index,
        onDestinationSelected: (i) => onTabSelected(LibraryTab.values[i]),
        extended: extended,
        labelType: extended
            ? NavigationRailLabelType.none
            : NavigationRailLabelType.all,
        minWidth: extended ? kExtendedRailWidth - 8 : kRailWidth,
        minExtendedWidth: kExtendedRailWidth,
        // The extended rail paints its own full-width selected background.
        useIndicator: !extended,
        leading: const SizedBox(height: 12),
        trailingAtBottom: true,
        trailing: LibraryRailActions(
          extended: extended,
          archiveCount: archiveCount,
          missingCount: missingCount,
          onArchive: onArchive,
          onRemoveAllMissing: onRemoveAllMissing,
          onSettings: onSettings,
        ),
        destinations: extended
            ? [
                _destination(
                  index: LibraryTab.books.index,
                  icon: Icons.menu_book_outlined,
                  selectedIcon: Icons.menu_book_rounded,
                  label: 'Books',
                ),
                _destination(
                  index: LibraryTab.authors.index,
                  icon: Icons.people_outline_rounded,
                  selectedIcon: Icons.people_rounded,
                  label: 'Authors',
                ),
                _destination(
                  index: LibraryTab.collections.index,
                  icon: Icons.collections_bookmark_outlined,
                  selectedIcon: Icons.collections_bookmark_rounded,
                  label: 'Collections',
                ),
              ]
            : const [
                NavigationRailDestination(
                  icon: Icon(Icons.menu_book_outlined),
                  selectedIcon: Icon(Icons.menu_book_rounded),
                  label: Text('Books'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.people_outline_rounded),
                  selectedIcon: Icon(Icons.people_rounded),
                  label: Text('Authors'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.collections_bookmark_outlined),
                  selectedIcon: Icon(Icons.collections_bookmark_rounded),
                  label: Text('Collections'),
                ),
              ],
      ),
    );
  }

  NavigationRailDestination _destination({
    required int index,
    required IconData icon,
    required IconData selectedIcon,
    required String label,
  }) {
    final selected = selectedTab.index == index;
    return NavigationRailDestination(
      icon: _ExtendedDestination(
        selected: selected,
        icon: Icon(icon),
        label: label,
      ),
      selectedIcon: _ExtendedDestination(
        selected: selected,
        icon: Icon(selectedIcon),
        label: label,
      ),
      label: const SizedBox.shrink(),
    );
  }
}

/// One extended rail row. The selected background spans the whole row instead
/// of hugging the icon, matching the rest of the app's full-width selections.
class _ExtendedDestination extends StatelessWidget {
  const _ExtendedDestination({
    required this.selected,
    required this.icon,
    required this.label,
  });

  final bool selected;
  final Widget icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = selected
        ? scheme.onSecondaryContainer
        : scheme.onSurfaceVariant;
    return Container(
      width: double.infinity,
      height: 40,
      padding: const EdgeInsetsDirectional.only(start: 12, end: 12),
      decoration: ShapeDecoration(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        shape: const StadiumBorder(),
      ),
      child: Row(
        children: [
          IconTheme.merge(
            data: IconThemeData(color: foreground, size: 24),
            child: icon,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: foreground,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
