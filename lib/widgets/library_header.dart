import 'package:flutter/material.dart';

import '../models/library_enums.dart';
import '../theme/motion.dart';

class BurrowHeader extends StatelessWidget {
  const BurrowHeader({
    super.key,
    required this.tab,
    required this.onTabChanged,
    this.onStats,
    this.onRemoveAllMissing,
    this.missingCount = 0,
    this.onSettings,
    this.onSearch,
    this.onArchive,
    this.archiveCount = 0,
    this.showTabs = true,
    this.showMenu = true,
  });

  final LibraryTab tab;
  final ValueChanged<LibraryTab> onTabChanged;
  final VoidCallback? onStats;
  final VoidCallback? onRemoveAllMissing;
  final int missingCount;
  final VoidCallback? onSettings;
  final VoidCallback? onSearch;
  final VoidCallback? onArchive;
  final int archiveCount;

  /// Whether the header owns the Books/Authors/Collections tabs. Adaptive
  /// rail layouts turn this off and put the destinations in a navigation
  /// rail instead.
  final bool showTabs;

  /// Whether the overflow menu is shown. Adaptive layouts move these actions
  /// to the bottom of the navigation rail instead.
  final bool showMenu;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SliverAppBar(
      pinned: true,
      title: Text(
        'burrow',
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
          fontFamily: 'Fraunces',
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
          color: scheme.onSurface,
        ),
      ),
      actions: [
        if (onSearch != null)
          IconButton(
            icon: Icon(Icons.search_rounded, color: scheme.onSurface),
            onPressed: onSearch,
            tooltip: 'Search',
          ),
        if (onStats != null)
          IconButton(
            icon: Icon(Icons.bar_chart_rounded, color: scheme.onSurface),
            onPressed: onStats,
            tooltip: 'Reading stats',
          ),
        if (showMenu &&
            (onArchive != null ||
                onRemoveAllMissing != null ||
                onSettings != null))
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert_rounded, color: scheme.onSurface),
            tooltip: 'More options',
            onSelected: (key) {
              if (key == 'archive') onArchive?.call();
              if (key == 'remove-missing' && missingCount > 0) {
                onRemoveAllMissing?.call();
              }
              if (key == 'settings') onSettings?.call();
            },
            itemBuilder: (_) => [
              if (onArchive != null)
                PopupMenuItem(
                  value: 'archive',
                  child: ListTile(
                    leading: const Icon(Icons.archive_outlined),
                    title: Text(
                      archiveCount > 0 ? 'Archive ($archiveCount)' : 'Archive',
                    ),
                  ),
                ),
              if (onRemoveAllMissing != null && missingCount > 0)
                PopupMenuItem(
                  value: 'remove-missing',
                  child: ListTile(
                    leading: const Icon(Icons.delete_sweep_outlined),
                    title: Text('Remove all missing ($missingCount)'),
                  ),
                ),
              if (onSettings != null)
                const PopupMenuItem(
                  value: 'settings',
                  child: ListTile(
                    leading: Icon(Icons.settings_outlined),
                    title: Text('Settings'),
                  ),
                ),
            ],
          ),
      ],
      bottom: showTabs
          ? TabBar(
              onTap: (i) => onTabChanged(LibraryTab.values[i]),
              tabs: const [
                Tab(child: _AdaptiveTabLabel('Books')),
                Tab(child: _AdaptiveTabLabel('Authors')),
                Tab(child: _AdaptiveTabLabel('Collections')),
              ],
              labelColor: scheme.primary,
              unselectedLabelColor: scheme.onSurfaceVariant,
              indicatorColor: scheme.primary,
              indicatorSize: TabBarIndicatorSize.label,
              labelStyle: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                letterSpacing: 0.2,
              ),
              unselectedLabelStyle: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            )
          : null,
    );
  }
}

class FabMenuItem extends StatelessWidget {
  const FabMenuItem({
    super.key,
    required this.icon,
    required this.label,
    required this.scheme,
    required this.delay,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final ColorScheme scheme;
  final double delay;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motionDuration(context, const Duration(milliseconds: 380)),
      curve: Interval(delay, 1, curve: Easing.emphasizedDecelerate),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 40 * (1 - t)),
          child: Transform.scale(scale: 0.6 + 0.4 * t, child: child),
        ),
      ),
      // An extended FAB keeps the icon and label in one obvious, accessible
      // action instead of pairing a detached label with a second icon button.
      child: FloatingActionButton.extended(
        heroTag: null,
        onPressed: onTap,
        icon: Icon(icon, size: 20),
        label: Text(label),
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
        extendedPadding: const EdgeInsetsDirectional.only(start: 18, end: 20),
        shape: const StadiumBorder(),
      ),
    );
  }
}

/// A tab label that keeps every character visible at large text scales.
///
/// The three library tabs split the bar into equal thirds. At a 2.0 text
/// scale "Collections" is wider than its third, so the bar faded the last
/// letters. Shrinking to fit only kicks in when the label would overflow, so
/// normal scales keep the full size.
class _AdaptiveTabLabel extends StatelessWidget {
  const _AdaptiveTabLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(label, maxLines: 1, softWrap: false),
    );
  }
}
