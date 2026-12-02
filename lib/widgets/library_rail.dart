import 'package:flutter/material.dart';

import '../models/library_enums.dart';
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
      // The extended rail's destination rows have no side padding of their
      // own, so the selected pill would sit flush against the window edge.
      padding: EdgeInsetsDirectional.only(start: extended ? 8 : 0),
      child: NavigationRail(
        selectedIndex: selectedTab.index,
        onDestinationSelected: (i) => onTabSelected(LibraryTab.values[i]),
        extended: extended,
        labelType: extended
            ? NavigationRailLabelType.none
            : NavigationRailLabelType.all,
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
        destinations: const [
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
}
