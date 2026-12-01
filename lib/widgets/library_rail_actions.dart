import 'package:flutter/material.dart';

import '../theme/breakpoints.dart';

/// Library actions pinned to the bottom of the navigation rail. They mirror
/// the compact header menu so archive, missing cleanup and settings stay
/// reachable without leaving the sidebar.
class LibraryRailActions extends StatelessWidget {
  const LibraryRailActions({
    super.key,
    required this.extended,
    this.onArchive,
    this.onRemoveAllMissing,
    this.onSettings,
    this.archiveCount = 0,
    this.missingCount = 0,
  });

  final bool extended;
  final VoidCallback? onArchive;
  final VoidCallback? onRemoveAllMissing;
  final VoidCallback? onSettings;
  final int archiveCount;
  final int missingCount;

  @override
  Widget build(BuildContext context) {
    final actions = <Widget>[
      if (onArchive != null)
        _action(
          icon: Icons.archive_outlined,
          label: archiveCount > 0 ? 'Archive ($archiveCount)' : 'Archive',
          onTap: onArchive!,
        ),
      if (onRemoveAllMissing != null && missingCount > 0)
        _action(
          icon: Icons.delete_sweep_outlined,
          label: 'Remove all missing ($missingCount)',
          onTap: onRemoveAllMissing!,
        ),
      if (onSettings != null)
        _action(
          icon: Icons.settings_outlined,
          label: 'Settings',
          onTap: onSettings!,
        ),
    ];

    if (actions.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      width: extended ? kExtendedRailWidth : kRailWidth,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: actions),
      ),
    );
  }

  Widget _action({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    if (!extended) {
      return IconButton(icon: Icon(icon), tooltip: label, onPressed: onTap);
    }
    return ListTile(
      leading: Icon(icon),
      title: Text(label),
      onTap: onTap,
      dense: true,
    );
  }
}
