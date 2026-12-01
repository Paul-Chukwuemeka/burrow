import 'package:flutter/material.dart';

import '../controllers/library_tab_controller.dart';
import '../models/book.dart';
import '../models/library_enums.dart';
import '../services/library_service.dart';
import '../theme/breakpoints.dart';
import '../widgets/library_rail.dart';
import '../widgets/toast.dart';
import 'archive_screen.dart';
import 'library_screen.dart';
import 'settings_screen.dart';

/// Persistent app chrome for everything except the reader.
///
/// A nested [Navigator] keeps the library, settings, stats and detail screens
/// inside the sidebar. The reader is pushed on the root navigator so it can
/// still take the whole window.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.library,
    this.autoScanOnOpen = false,
    this.openOnLaunch,
    this.onReturnToOnboarding,
  });

  final LibraryService library;
  final bool autoScanOnOpen;

  /// Book to open straight into the reader on top of the shell.
  final Book? openOnLaunch;

  /// Used by the temporary onboarding-test block to restart the flow.
  final void Function(BuildContext)? onReturnToOnboarding;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _tabs = LibraryTabController();

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_onTabChanged);
    widget.library.addListener(_onLibraryChanged);
  }

  @override
  void dispose() {
    widget.library.removeListener(_onLibraryChanged);
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (mounted) setState(() {});
  }

  void _onLibraryChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final sizeClass = windowSizeClass(context);
    final showRail = sizeClass != WindowSizeClass.compact;

    return Scaffold(
      body: Row(
        children: [
          if (showRail) ...[
            SafeArea(
              child: LibraryRail(
                extended: sizeClass == WindowSizeClass.expanded,
                selectedTab: _tabs.tab,
                onTabSelected: _selectTab,
                archiveCount: widget.library.archivedBooks.length,
                missingCount: widget.library.missingActiveIds.length,
                onArchive: _openArchive,
                onRemoveAllMissing: _removeAllMissing,
                onSettings: _openSettings,
              ),
            ),
            const VerticalDivider(width: 1, thickness: 1),
          ],
          Expanded(
            child: NavigatorPopHandler<void>(
              onPopWithResult: (_) => _navigatorKey.currentState?.maybePop(),
              child: Navigator(
                key: _navigatorKey,
                onGenerateRoute: (settings) => MaterialPageRoute<void>(
                  settings: settings,
                  builder: (_) => LibraryScreen(
                    library: widget.library,
                    autoScanOnOpen: widget.autoScanOnOpen,
                    openOnLaunch: widget.openOnLaunch,
                    onReturnToOnboarding: widget.onReturnToOnboarding,
                    tabController: _tabs,
                    sizeClassOverride: sizeClass,
                    showRail: false,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _selectTab(LibraryTab tab) {
    _tabs.select(tab);
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
  }

  void _openArchive() {
    _navigatorKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => ArchiveScreen(library: widget.library),
      ),
    );
  }

  void _openSettings() {
    _navigatorKey.currentState?.push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => SettingsScreen(library: widget.library),
      ),
    );
  }

  Future<void> _removeAllMissing() async {
    final count = await widget.library.removeAllMissing();
    if (!mounted) return;
    BurrowToast.show(
      context,
      'Removed $count missing book${count == 1 ? '' : 's'}',
    );
  }
}
