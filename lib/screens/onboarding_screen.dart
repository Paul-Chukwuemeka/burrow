import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/book.dart';
import '../theme/burrow_tokens.dart';
import '../theme/expressive_buttons.dart';
import '../theme/motion.dart';
import '../theme/onboarding_palette.dart';
import '../widgets/onboarding/cookie_shape.dart';

import '../services/library_service.dart';
import '../services/onboarding_analytics.dart';
import '../services/import_helper.dart';
import '../services/onboarding_flow_controller.dart';
import '../widgets/onboarding/import_body.dart';
import '../widgets/onboarding/onboarding_stage.dart';
import '../widgets/onboarding/scan_status_bar.dart';
import '../widgets/onboarding/theme_picker.dart';

export '../services/onboarding_flow_controller.dart'
    show PickFilesFn, ScanFn, PermissionFn, ImportPathsFn;

enum _BookSource { device, folder }

/// Vertical gap between controls on the Find books step.
const double kFindBooksControlGap = 10;

/// Spring timing for the Find books segmented toggle.
const Duration kSourceToggleSpringDuration = Duration(milliseconds: 350);

/// Slight overshoot curve for the moving selected segment pill.
const Curve kSourceToggleSpringCurve = Cubic(0.2, 1.3, 0.4, 1.0);

/// First-run welcome flow. Establishes the app's personality, seeds reader
/// preferences (theme + typeface) and gets the user to their first book with
/// as little friction as possible. Every step is completed in order; the whole
/// flow can be finished in a few taps.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.library,
    required this.onDone,
    this.requestPermission,
    this.pickFolder,
    this.scanDevice,
    this.scanFolder,
    this.pickFile,
    this.importPaths,
    this.openSettings,
  });

  final LibraryService library;
  final void Function(BuildContext context, {Book? openBook}) onDone;

  /// Test/injection overrides for the platform-backed pieces.
  final PermissionFn? requestPermission;
  final Future<String?> Function()? pickFolder;
  final ScanFn? scanDevice;
  final ScanFn? scanFolder;
  final PickFilesFn? pickFile;
  final ImportPathsFn? importPaths;

  /// Opens the OS settings screen for the denied storage permission.
  final Future<bool> Function()? openSettings;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen>
    with TickerProviderStateMixin {
  late final OnboardingFlowController _ctrl;
  int _shownPage = 0;
  int _previousPage = 0;
  _BookSource? _bookSource;
  final _analytics = OnboardingAnalytics.instance;
  DateTime? _flowStartedAt;

  /// Long-lived shape controllers. The page AnimatedSwitcher disposes the
  /// welcome page on every step change; holding the motion here keeps the
  /// rotation running and lets a morph resume from its current radii.
  late final CookieMotion _cookieMotion;

  @override
  void initState() {
    super.initState();
    _flowStartedAt = DateTime.now();
    _cookieMotion = CookieMotion(this);
    _ctrl = OnboardingFlowController(
      library: widget.library,
      requestPermission: widget.requestPermission,
      pickFolder: widget.pickFolder,
      scanDevice: widget.scanDevice,
      scanFolder: widget.scanFolder,
      pickFile: widget.pickFile,
      importPaths: widget.importPaths ?? BookImporter.importPaths,
    );
    _ctrl.addListener(_onControllerUpdate);
    _analytics.onboardingStarted();
    _analytics.pageViewed(0, 'welcome');
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onControllerUpdate);
    _ctrl.dispose();
    _cookieMotion.dispose();
    super.dispose();
  }

  void _onControllerUpdate() {
    if (_shownPage != _ctrl.currentPageIndex) {
      _previousPage = _shownPage;
      _shownPage = _ctrl.currentPageIndex;
      _analytics.pageViewed(_shownPage, _pageName(_shownPage));
      final shapes = onboardingShapes();
      _cookieMotion.morphTo(shapes[_shownPage.clamp(0, shapes.length - 1)]);
    }
    if (mounted) setState(() {});
  }

  LibraryService get _lib => widget.library;

  void _finish() => _finishOnce();

  void _finishOnce({Book? openBook}) {
    if (_finished || !mounted) return;
    _finished = true;
    final elapsed = _flowStartedAt != null
        ? DateTime.now().difference(_flowStartedAt!).inMilliseconds
        : 0;
    _analytics.onboardingCompleted(totalDurationMs: elapsed);
    widget.onDone(context, openBook: openBook);
    // Hand over to the reader immediately; never paint the flow again.
    if (mounted) setState(() => _openedBook = openBook);
  }

  /// Set when pick-file handed the user straight to their book: the flow
  /// paints nothing so the reader/library takes over with no summary flash.
  Book? _openedBook;

  bool _finished = false;

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (_openedBook != null) return const SizedBox.shrink();
    final palette = OnboardingPalette.of(context);
    return PopScope(
      // The system back gesture and the Android back button step the flow
      // backwards. They never pop the route, so they cannot close the app or
      // drop the user out of onboarding.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (!_ctrl.isFirstPage) _ctrl.goBack();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: palette.overlay,
        child: Scaffold(
          backgroundColor: palette.surface,
          body: SafeArea(
            // The green action section paints into the bottom safe area; its
            // content adds the inset back so the buttons stay above the bar.
            bottom: false,
            child: Column(
              children: [
                const SizedBox(height: 4),
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    alignment: Alignment.center,
                    children: [
                      KeyedSubtree(
                        key: const Key('onboarding-step-body'),
                        // The welcome page and the step stack swap with a fade.
                        // Inside the step stack the ring stays put while only the
                        // step content changes, so progress never flickers.
                        child: AnimatedSwitcher(
                          duration: motionDuration(
                            context,
                            const Duration(milliseconds: 220),
                          ),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0, 0.02),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: child,
                                ),
                              ),
                          child: KeyedSubtree(
                            key: ValueKey<String>(
                              _ctrl.currentPageIndex == 0 ? 'welcome' : 'steps',
                            ),
                            child: _ctrl.currentPageIndex == 0
                                ? _welcomePage(context)
                                : _stepLayout(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                _scanStatus(context),
                _controls(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _pageName(int i) => switch (i) {
    0 => 'welcome',
    1 => 'permission',
    2 => 'theme',
    3 => 'ready',
    _ => 'unknown',
  };

  // -------------------------------------------------------------------------
  // Page bodies
  // -------------------------------------------------------------------------

  /// First screen: a left-aligned welcome title and a slowly turning cookie
  /// shape in the free space above the sheet.
  Widget _welcomePage(BuildContext context) {
    final palette = OnboardingPalette.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    return ColoredBox(
      color: palette.surface,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          final landscape = width > height;
          final medium = width >= 600;
          final expanded = width >= 840;
          final horizontal = expanded
              ? 48.0
              : medium
              ? 32.0
              : 24.0;
          final scale = textScale.clamp(1.0, 2.0);
          final headlineSize =
              (expanded
                  ? 29.0
                  : medium
                  ? 26.0
                  : 24.0) *
              scale;
          final wordmarkSize =
              (expanded
                  ? 54.0
                  : medium
                  ? 50.0
                  : 43.0) *
              scale;
          final shapeCap = medium ? 320.0 : 264.0;
          final shapeSize = (width * 0.6).clamp(0.0, shapeCap);
          final landscapeWidth = (width * 0.36).clamp(150.0, 280.0);
          final landscapeHeight = (height * 0.75).clamp(150.0, 280.0);
          final artSize = landscape
              ? (landscapeWidth < landscapeHeight
                    ? landscapeWidth
                    : landscapeHeight)
              : shapeSize;
          final title = Semantics(
            header: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Welcome to your',
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: headlineSize,
                    height: 1.12,
                    letterSpacing: -headlineSize * 0.006,
                  ),
                ),
                Text(
                  'burrow',
                  style: TextStyle(
                    fontFamily: 'Fraunces',
                    color: palette.ink,
                    fontSize: wordmarkSize,
                    height: 1.0,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -wordmarkSize * 0.014,
                  ),
                ),
              ],
            ),
          );
          final art = AnimatedShapeMorph(
            radii: onboardingShapes()[0],
            icon: Icon(
              Icons.menu_book_rounded,
              size: (artSize * 0.30).clamp(34.0, 68.0),
            ),
            size: artSize,
            motion: _cookieMotion,
          );
          // Landscape puts the title beside the shape so a short viewport
          // does not squeeze them into a scrollable column. The pair stays
          // centred in a bounded measure instead of hugging the left edge.
          if (landscape) {
            final gap = medium ? 32.0 : 20.0;
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: height),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontal,
                    vertical: 24,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 700),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Flexible(child: title),
                            SizedBox(width: gap),
                            art,
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          // A bounded height lets Expanded centre the group in the free
          // space. Very short screens keep scrolling instead of overflowing.
          final needsScroll = height < 420;
          final bodyInset = medium
              ? ((width - 560).clamp(0.0, width) / 2).clamp(24.0, 160.0)
              : 24.0;
          final body = Padding(
            padding: EdgeInsets.fromLTRB(bodyInset, 20, bodyInset, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                title,
                if (needsScroll) ...[
                  const SizedBox(height: 24),
                  art,
                ] else ...[
                  const Spacer(flex: 3),
                  art,
                  const Spacer(flex: 2),
                ],
              ],
            ),
          );
          return SingleChildScrollView(
            child: SizedBox(
              width: width,
              height: needsScroll ? null : height,
              child: body,
            ),
          );
        },
      ),
    );
  }

  /// The ring is the first item in the step group, so it sits directly above
  /// the headline instead of floating alone at the top of the screen.
  Widget _progressHeader(BuildContext context) {
    final i = _ctrl.currentPageIndex;
    final viewportHeight = MediaQuery.sizeOf(context).height;
    if (i == 0 || viewportHeight < 560) return const SizedBox.shrink();
    final compact = viewportHeight < 700;
    final ringSize = compact ? 120.0 : 168.0;
    return buildStage(
      context,
      progress: _stepProgress(i),
      active: false,
      showCompletion: i == 3 && _ctrl.scanStatus == ScanStatus.done,
      ringSize: ringSize,
      strokeWidth: compact ? 12 : 16,
      stepValue: '$i / 3',
      stepLabel: _stepLabel(i),
    );
  }

  String _stepLabel(int i) => switch (i) {
    1 => 'Find books',
    2 => 'Your style',
    3 => 'Ready',
    _ => '',
  };

  /// Three equal steps; the check waits for the final ready page.
  double _stepProgress(int i) => i / 3;

  Widget _stepLayout(BuildContext context) {
    final i = _ctrl.currentPageIndex;
    final movingForward = i >= _previousPage;
    final showRing = MediaQuery.sizeOf(context).height >= 560;
    final transitionDuration = motionDuration(
      context,
      const Duration(milliseconds: 360),
    );
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  key: const Key('onboarding-step-group'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showRing) _progressHeader(context),
                    if (showRing) const SizedBox(height: 18),
                    if (shouldReduceMotion(context))
                      _stepContent(context, i)
                    else
                      AnimatedSize(
                        duration: transitionDuration,
                        curve: Curves.easeInOutCubicEmphasized,
                        alignment: Alignment.topCenter,
                        clipBehavior: Clip.hardEdge,
                        child: AnimatedSwitcher(
                          duration: transitionDuration,
                          reverseDuration: transitionDuration,
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          layoutBuilder: (currentChild, previousChildren) =>
                              Stack(
                                alignment: Alignment.topCenter,
                                children: [...previousChildren, ?currentChild],
                              ),
                          transitionBuilder: (child, animation) {
                            final isIncoming = child.key == ValueKey<int>(i);
                            final direction = movingForward ? 1.0 : -1.0;
                            final start = isIncoming
                                ? Offset(0, 0.055 * direction)
                                : Offset(0, -0.035 * direction);
                            return FadeTransition(
                              opacity: animation,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: start,
                                  end: Offset.zero,
                                ).animate(animation),
                                child: child,
                              ),
                            );
                          },
                          child: KeyedSubtree(
                            key: ValueKey<int>(i),
                            child: _stepContent(context, i),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stepContent(BuildContext context, int i) {
    return Column(
      key: const Key('onboarding-step-content'),
      mainAxisSize: MainAxisSize.min,
      children: [
        _headline(context, i),
        const SizedBox(height: 12),
        _body(context, i),
        const SizedBox(height: 24),
        if (i == 2) _preferences(context),
        if (i == 3) _importBody(context),
        _secondaryActions(context, i),
      ],
    );
  }

  String _title(int i) => switch (i) {
    0 => 'burrow',
    1 => 'Let Burrow find\nyour books',
    2 => 'Make it yours',
    3 => switch (_ctrl.scanStatus) {
      ScanStatus.running => 'Adding your books…',
      ScanStatus.done => 'Your burrow is ready',
      ScanStatus.error => 'Something went wrong',
      ScanStatus.none => 'Your burrow is waiting',
    },
    _ => '',
  };

  String _subtitle(int i) => switch (i) {
    0 => 'A cozy den for all your books.',
    1 => 'Choose where to look. Nothing leaves your device.',
    2 => 'Set the mood for your pages.',
    3 => switch (_ctrl.scanStatus) {
      ScanStatus.running => 'This will only take a moment.',
      ScanStatus.done => _readySubtitle(),
      ScanStatus.error => 'You can still add books one at a time.',
      ScanStatus.none => 'Add a book to make it yours.',
    },
    _ => '',
  };

  String _readySubtitle() {
    final added = _ctrl.added;
    if (added > 0) {
      return added == 1
          ? '1 book is waiting for you.'
          : '$added books are waiting for you.';
    }
    final total = _lib.books.length;
    if (total == 0) return 'Add a book whenever you like.';
    return total == 1
        ? '1 book is in your library.'
        : '$total books are in your library.';
  }

  Widget _headline(BuildContext context, int i) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Text(
        _title(i),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: 'Fraunces',
          fontSize: 32,
          height: 1.12,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          color: OnboardingPalette.of(context).ink,
        ),
      ),
    );
  }

  Widget _body(BuildContext context, int i) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Text(
        _subtitle(i),
        textAlign: TextAlign.center,
        style: TextStyle(
          color: OnboardingPalette.of(context).muted,
          fontSize: 15,
          height: 1.5,
          letterSpacing: 0.1,
          fontWeight: FontWeight.w400,
        ),
      ),
    );
  }

  Widget _preferences(BuildContext context) {
    return ThemePicker(library: _lib, onChanged: () => setState(() {}));
  }

  Widget _importBody(BuildContext context) {
    final added = _ctrl.addedBooks;
    return ImportBody(
      scanStatus: _ctrl.scanStatus,
      permissionDenied: false,
      onOpenSettings: _openSettings,
      recentBooks: added.length <= 3 ? added : added.sublist(added.length - 3),
      addedCount: _ctrl.added,
      libraryCount: _lib.books.length,
    );
  }

  Future<void> _openSettings() async {
    final opened = await (widget.openSettings ?? openAppSettings)();
    if (!opened && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('could not open settings')));
    }
  }

  // -------------------------------------------------------------------------
  // Controls
  // -------------------------------------------------------------------------

  /// The live scan strip grows and shrinks instead of taking its height in a
  /// single frame, so the centered step content glides rather than jumping.
  Widget _scanStatus(BuildContext context) {
    final bar = _ctrl.isScanRunning
        ? ScanStatusBar(completed: _ctrl.scanProgress, total: _ctrl.scanTotal)
        : const SizedBox.shrink();
    if (shouldReduceMotion(context)) return bar;
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      clipBehavior: Clip.hardEdge,
      child: bar,
    );
  }

  /// Bottom navigation bar in splash green. Welcome shows the full Get started
  /// pill; step pages tighten it into round back and forward arrow buttons.
  Widget _controls(BuildContext context) {
    final primary = _primaryAction();
    return _BottomControls(
      isWelcome: _ctrl.isFirstPage,
      primaryLabel: primary.label,
      onPrimary: primary.onTap,
      onBack: _ctrl.currentPageIndex == 1 ? null : _ctrl.goBack,
    );
  }

  /// The current page's primary action. The bottom bar arrow runs it, and its
  /// label is used for the arrow's tooltip and semantics.
  ({String label, VoidCallback? onTap}) _primaryAction() {
    return switch (_ctrl.currentPageIndex) {
      0 => (
        label: 'Get started',
        onTap: () {
          _ctrl.nextPage();
        },
      ),
      1 => (
        label: switch (_bookSource) {
          _BookSource.device => 'Find my books',
          _BookSource.folder => 'Choose a folder',
          null => 'Choose where to look',
        },
        onTap: _bookSource == null ? null : _startSelectedSource,
      ),
      2 => (
        label: 'Continue',
        onTap: () {
          _ctrl.nextPage();
        },
      ),
      3 => switch (_ctrl.scanStatus) {
        ScanStatus.running => (
          label: 'Browse library',
          onTap: () {
            _ctrl.handOffScanToLibrary();
            // Scan callbacks can concurrently fire _finishOnce(); guard the
            // CTA the same way so onDone navigation never runs twice.
            _finishOnce();
          },
        ),
        ScanStatus.done ||
        ScanStatus.error => (label: 'Open your burrow', onTap: _finish),
        ScanStatus.none => (
          label: 'Add a book',
          onTap: () async {
            // Pick-file is not a scan: import, open the first book and
            // leave onboarding immediately.
            final opened = await _ctrl.pickAndImport();
            if (opened != null) _finishOnce(openBook: opened);
          },
        ),
      },
      _ => (label: 'Open your burrow', onTap: _finish),
    };
  }

  Widget _secondaryActions(BuildContext context, int i) {
    final palette = OnboardingPalette.of(context);
    final actions = switch (i) {
      1 => <Widget>[
        _sourceSelector(context),
        const SizedBox(height: kFindBooksControlGap),
        _openFileButton(context),
        const SizedBox(height: kFindBooksControlGap),
        _bodyTextButton(context, 'Set up later', () {
          // Defer book setup but keep the onboarding flow going: skip only the
          // scan step and continue to the personalization step.
          _ctrl.goTo(2);
        }),
      ],
      3 => switch (_ctrl.scanStatus) {
        ScanStatus.running => <Widget>[_statusNote(palette, 'Scanning…')],
        ScanStatus.none => <Widget>[
          const SizedBox(height: 4),
          _bodyTextButton(context, 'Open your burrow', _finish),
        ],
        _ => <Widget>[],
      },
      _ => <Widget>[],
    };
    if (actions.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(mainAxisSize: MainAxisSize.min, children: actions),
    );
  }

  Widget _statusNote(OnboardingPalette palette, String text) {
    return Text(
      text,
      style: TextStyle(fontSize: 14, color: palette.muted, height: 1.4),
    );
  }

  Widget _bodyTextButton(
    BuildContext context,
    String label,
    VoidCallback? onTap,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size.fromHeight(ExpressiveButtons.smallHeight),
        foregroundColor: scheme.primary,
        textStyle: theme.textTheme.labelLarge?.copyWith(
          fontSize: 15,
          height: 1.25,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
  }

  Widget _sourceSelector(BuildContext context) {
    return _SourceToggle(
      selected: _bookSource,
      onChanged: (source) => setState(() => _bookSource = source),
    );
  }

  Widget _openFileButton(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = scheme.onSecondaryContainer;
    return FilledButton.icon(
      onPressed: _openFile,
      icon: Icon(
        Icons.file_open_outlined,
        size: ExpressiveButtons.iconSize,
        color: foreground,
      ),
      label: const Text(
        'Open file',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(ExpressiveButtons.mediumHeight),
        backgroundColor: scheme.secondaryContainer,
        foregroundColor: foreground,
        shape: const StadiumBorder(),
        textStyle: theme.textTheme.labelLarge?.copyWith(
          fontSize: 15,
          height: 1.2,
          fontWeight: FontWeight.w700,
          color: foreground,
        ),
      ),
    );
  }

  Future<void> _startSelectedSource() async {
    final source = _bookSource;
    if (source == _BookSource.folder) {
      await _ctrl.startFolderScan();
      return;
    }
    if (source != _BookSource.device) return;
    if (!_ctrl.permissionGranted) {
      final granted = await _ctrl.requestStoragePermission();
      if (granted) {
        _analytics.permissionGranted();
      } else {
        _analytics.permissionDenied();
        return;
      }
    }
    final shouldScan = _ctrl.scanStatus == ScanStatus.none;
    _ctrl.nextPage();
    if (shouldScan) unawaited(_ctrl.startDeviceScan());
  }

  Future<void> _openFile() async {
    final opened = await _ctrl.pickAndImport();
    if (opened != null) _finishOnce(openBook: opened);
  }
}

/// Segmented choice for where Burrow looks for books.
///
/// Both segments sit on a secondary-container track; the selected primary pill
/// slides between them with a slight spring overshoot. The icon and label of
/// each segment always share the same role-based foreground colour.
class _SourceToggle extends StatefulWidget {
  const _SourceToggle({required this.selected, required this.onChanged});

  final _BookSource? selected;
  final ValueChanged<_BookSource> onChanged;

  @override
  State<_SourceToggle> createState() => _SourceToggleState();
}

class _SourceToggleState extends State<_SourceToggle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _position = AnimationController(
    vsync: this,
    duration: kSourceToggleSpringDuration,
    value: _target,
  );
  bool _reduceMotion = false;

  double get _target => widget.selected == _BookSource.folder ? 1.0 : 0.0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) _position.value = _target;
  }

  @override
  void didUpdateWidget(covariant _SourceToggle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected == oldWidget.selected) return;
    if (widget.selected == null) {
      _position.stop();
      return;
    }
    if (oldWidget.selected == null || _reduceMotion) {
      _position.value = _target;
    } else {
      _position.animateTo(
        _target,
        duration: kSourceToggleSpringDuration,
        curve: kSourceToggleSpringCurve,
      );
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final labelStyle = theme.textTheme.labelLarge?.copyWith(
      fontSize: 15,
      height: 1.2,
      fontWeight: FontWeight.w700,
    );
    final radius = BorderRadius.circular(ExpressiveButtons.mediumHeight / 2);
    return Semantics(
      container: true,
      label: 'Where to look',
      child: Container(
        height: ExpressiveButtons.mediumHeight,
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: radius,
        ),
        clipBehavior: Clip.antiAlias,
        child: AnimatedBuilder(
          animation: _position,
          builder: (context, _) {
            final position = _position.value;
            final visible = widget.selected != null;
            final deviceWeight = visible ? (1 - position).clamp(0.0, 1.0) : 0.0;
            final folderWeight = visible ? position.clamp(0.0, 1.0) : 0.0;
            final deviceForeground = Color.lerp(
              scheme.onSecondaryContainer,
              scheme.onPrimary,
              deviceWeight,
            )!;
            final folderForeground = Color.lerp(
              scheme.onSecondaryContainer,
              scheme.onPrimary,
              folderWeight,
            )!;
            return LayoutBuilder(
              builder: (context, constraints) {
                final half = constraints.maxWidth / 2;
                return Stack(
                  children: [
                    if (visible)
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: half,
                        child: Transform.translate(
                          offset: Offset(position * half, 0),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: scheme.primary,
                              borderRadius: radius,
                            ),
                          ),
                        ),
                      ),
                    Positioned.fill(
                      child: Material(
                        type: MaterialType.transparency,
                        child: Row(
                          children: [
                            Expanded(
                              child: _segment(
                                source: _BookSource.device,
                                label: 'Full device',
                                icon: Icons.smartphone_rounded,
                                foreground: deviceForeground,
                                labelStyle: labelStyle,
                              ),
                            ),
                            Expanded(
                              child: _segment(
                                source: _BookSource.folder,
                                label: 'Folder',
                                icon: Icons.folder_rounded,
                                foreground: folderForeground,
                                labelStyle: labelStyle,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _segment({
    required _BookSource source,
    required String label,
    required IconData icon,
    required Color foreground,
    required TextStyle? labelStyle,
  }) {
    final selected = widget.selected == source;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: () => widget.onChanged(source),
        customBorder: const StadiumBorder(),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? Icons.check_rounded : icon,
                size: ExpressiveButtons.iconSize,
                color: foreground,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle?.copyWith(color: foreground),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PressPill extends StatefulWidget {
  const _PressPill({
    required this.onTap,
    required this.color,
    required this.child,
  });

  final VoidCallback? onTap;
  final Color color;
  final Widget child;

  @override
  State<_PressPill> createState() => _PressPillState();
}

class _PressPillState extends State<_PressPill> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final duration = motionDuration(context, const Duration(milliseconds: 150));
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: _pressed ? 20 : 28),
      duration: duration,
      curve: Curves.easeOut,
      builder: (context, radius, child) {
        final shape = RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
        );
        return Material(
          color: widget.color,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            onHighlightChanged: (value) {
              if (_pressed == value) return;
              setState(() => _pressed = value);
            },
            customBorder: shape,
            child: Center(child: widget.child),
          ),
        );
      },
    );
  }
}

/// The persistent green bottom bar. On the welcome page it holds the full
/// Get started pill; when onboarding moves to a step, the pill tightens into
/// the round forward arrow on the right while a round back arrow fades in on
/// the left. The sheet also tightens its corner radius and vertical padding.
class _BottomControls extends StatefulWidget {
  const _BottomControls({
    required this.isWelcome,
    required this.primaryLabel,
    required this.onPrimary,
    required this.onBack,
  });

  final bool isWelcome;
  final String primaryLabel;
  final VoidCallback? onPrimary;
  final VoidCallback? onBack;

  @override
  State<_BottomControls> createState() => _BottomControlsState();
}

class _BottomControlsState extends State<_BottomControls>
    with SingleTickerProviderStateMixin {
  late final AnimationController _morph = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    value: widget.isWelcome ? 0 : 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _morph.duration = motionDuration(
      context,
      const Duration(milliseconds: 900),
    );
  }

  @override
  void didUpdateWidget(covariant _BottomControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isWelcome != oldWidget.isWelcome) {
      final target = widget.isWelcome ? 0.0 : 1.0;
      if (_morph.duration == Duration.zero) {
        _morph.value = target;
      } else {
        _morph.animateTo(target, curve: Curves.easeInOutCubic);
      }
    }
  }

  @override
  void dispose() {
    _morph.dispose();
    super.dispose();
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  @override
  Widget build(BuildContext context) {
    final palette = OnboardingPalette.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return AnimatedBuilder(
      animation: _morph,
      builder: (context, _) {
        final t = Curves.easeInOutCubic.transform(_morph.value);
        final vertical = _lerp(24, 16, t);
        final radius = _lerp(40, Burrow.shapeXl, t);
        final labelFactor = (1 - (t / 0.65)).clamp(0.0, 1.0);
        final backProgress = ((t - 0.2) / 0.8).clamp(0.0, 1.0);
        final backOpacity = Curves.easeOut.transform(backProgress);
        return ClipRRect(
          key: const Key('onboarding-cta-panel'),
          borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
          child: ColoredBox(
            color: palette.panel,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                vertical,
                24,
                vertical + bottomInset,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      const diameter = 56.0;
                      final pillWidth = _lerp(
                        constraints.maxWidth,
                        diameter,
                        t,
                      );
                      final enabled = widget.onPrimary != null;
                      final pillColor = enabled
                          ? palette.filledCta
                          : Color.lerp(
                              palette.filledCta,
                              palette.disabledCta,
                              t,
                            )!;
                      final pillInk = enabled
                          ? palette.filledCtaInk
                          : Color.lerp(
                              palette.filledCtaInk,
                              palette.disabledCtaInk,
                              t,
                            )!;
                      final forward = _PressPill(
                        onTap: widget.onPrimary,
                        color: pillColor,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (labelFactor > 0)
                              ClipRect(
                                child: Align(
                                  widthFactor: labelFactor,
                                  child: Opacity(
                                    opacity: labelFactor,
                                    child: Text(
                                      'Get started',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: pillInk,
                                        fontSize: 16,
                                        height: 1.2,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (labelFactor > 0)
                              SizedBox(width: 8 * labelFactor),
                            Icon(
                              Icons.arrow_forward_rounded,
                              color: pillInk,
                              size: 20,
                            ),
                          ],
                        ),
                      );
                      return SizedBox(
                        height: diameter,
                        child: Stack(
                          children: [
                            if (t > 0.001)
                              Positioned(
                                key: const ValueKey<String>('onboarding-back'),
                                left: 0,
                                top: 0,
                                width: diameter,
                                height: diameter,
                                child: IgnorePointer(
                                  ignoring: t < 0.5 || widget.onBack == null,
                                  child: Opacity(
                                    opacity:
                                        backOpacity *
                                        (widget.onBack == null ? 0.38 : 1.0),
                                    child: Transform.scale(
                                      scale: _lerp(0.85, 1, backOpacity),
                                      child: Semantics(
                                        button: true,
                                        enabled: widget.onBack != null,
                                        label: 'Back',
                                        child: Tooltip(
                                          message: 'Back',
                                          excludeFromSemantics: true,
                                          child: _PressPill(
                                            onTap: widget.onBack,
                                            color: palette.filledCta,
                                            child: Icon(
                                              Icons.arrow_back_rounded,
                                              color: palette.filledCtaInk,
                                              size: 22,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            Positioned(
                              key: const ValueKey<String>('onboarding-forward'),
                              right: 0,
                              top: 0,
                              width: pillWidth,
                              height: diameter,
                              child: IgnorePointer(
                                ignoring: _morph.isAnimating || !enabled,
                                child: Semantics(
                                  button: true,
                                  enabled: enabled,
                                  label: widget.primaryLabel,
                                  child: Tooltip(
                                    message: widget.primaryLabel,
                                    excludeFromSemantics: true,
                                    child: forward,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
