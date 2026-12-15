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
import '../widgets/onboarding/squishy_button.dart';
import '../widgets/onboarding/theme_picker.dart';

export '../services/onboarding_flow_controller.dart'
    show PickFilesFn, ScanFn, PermissionFn, ImportPathsFn;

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
                _topBar(context),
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
    2 => 'scan',
    3 => 'theme',
    4 => 'ready',
    _ => 'unknown',
  };

  Widget _topBar(BuildContext context) {
    final ink = OnboardingPalette.of(context).ink;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 12, 0),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            height: 48,
            child: !_ctrl.isFirstPage
                ? IconButton(
                    icon: const Icon(Icons.arrow_back_rounded),
                    tooltip: 'Back',
                    color: ink,
                    onPressed: () {
                      _ctrl.goBack();
                    },
                  )
                : null,
          ),
          const Spacer(),
          // Balances the back button so it stays in the same place on every
          // page. There is no skip action: each step is completed in order.
          const SizedBox(width: 72),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Page bodies
  // -------------------------------------------------------------------------

  /// First screen: a left-aligned welcome title, a slowly turning cookie
  /// shape in the free space, and the tagline just above the sheet.
  Widget _welcomePage(BuildContext context) {
    final palette = OnboardingPalette.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    return ColoredBox(
      color: palette.surface,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final landscape = constraints.maxWidth > constraints.maxHeight;
          final shapeSize = (constraints.maxWidth * 0.6).clamp(0.0, 264.0);
          final scaledSize = landscape ? shapeSize * 0.72 : shapeSize;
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
                    fontSize: 30 * textScale.clamp(1.0, 2.0),
                    height: 1.12,
                  ),
                ),
                Text(
                  'burrow',
                  style: TextStyle(
                    fontFamily: 'Fraunces',
                    color: palette.ink,
                    fontSize: 54 * textScale.clamp(1.0, 2.0),
                    height: 1.0,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                  ),
                ),
              ],
            ),
          );
          final art = AnimatedShapeMorph(
            radii: onboardingShapes()[0],
            icon: Icon(
              Icons.menu_book_rounded,
              size: (scaledSize * 0.30).clamp(34.0, 68.0),
            ),
            size: scaledSize,
            motion: _cookieMotion,
          );
          final tagline = Text(
            _subtitle(0),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: palette.muted,
              fontSize: 14,
              height: 1.4,
              letterSpacing: -0.1,
            ),
          );

          // Landscape puts the title beside the shape so a short viewport
          // does not squeeze them into a scrollable column.
          if (landscape) {
            return SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
                child: Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Flexible(child: title),
                        const SizedBox(width: 12),
                        art,
                      ],
                    ),
                    const SizedBox(height: 16),
                    tagline,
                  ],
                ),
              ),
            );
          }

          // A bounded height lets Expanded centre the group in the free
          // space. Very short screens keep scrolling instead of overflowing.
          final needsScroll = constraints.maxHeight < 420;
          final illustration = Column(
            mainAxisSize: MainAxisSize.min,
            children: [art, const SizedBox(height: 36), tagline],
          );
          final body = Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                title,
                if (needsScroll) ...[
                  const SizedBox(height: 24),
                  illustration,
                ] else ...[
                  const Spacer(flex: 3),
                  illustration,
                  const Spacer(flex: 2),
                ],
              ],
            ),
          );
          return SingleChildScrollView(
            child: SizedBox(
              width: constraints.maxWidth,
              height: needsScroll ? null : constraints.maxHeight,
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
      active: _ctrl.isScanRunning && i == 2,
      showCompletion: i == 4 && _ctrl.scanStatus == ScanStatus.done,
      ringSize: ringSize,
      strokeWidth: compact ? 12 : 16,
      stepValue: '$i / 4',
      stepLabel: _stepLabel(i),
    );
  }

  String _stepLabel(int i) => switch (i) {
    1 => 'find books',
    2 => 'scan books',
    3 => 'your style',
    4 => 'ready',
    _ => '',
  };

  /// Four equal steps; the check waits for the final ready page.
  double _stepProgress(int i) => i / 4;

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
            key: const Key('onboarding-step-group'),
            mainAxisAlignment: MainAxisAlignment.center,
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
                    layoutBuilder: (currentChild, previousChildren) => Stack(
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
        const SizedBox(height: 28),
        if (i == 1 && _ctrl.permissionDenied) _deniedHint(context),
        if (i == 3) _preferences(context),
        if (i == 4) _importBody(context),
      ],
    );
  }

  String _title(int i) => switch (i) {
    0 => 'burrow',
    1 => 'let burrow find\nyour books',
    2 => switch (_ctrl.scanStatus) {
      ScanStatus.running => 'scanning your documents…',
      ScanStatus.done =>
        _ctrl.scanPaths.isEmpty
            ? 'no new documents found'
            : _count(_ctrl.scanPaths.length, 'document', 'documents'),
      ScanStatus.error => 'scan interrupted',
      ScanStatus.none => 'find your documents',
    },
    3 => 'make it yours',
    4 => switch (_ctrl.scanStatus) {
      ScanStatus.running => 'settling in…',
      ScanStatus.done => 'your burrow is ready',
      ScanStatus.error => 'something went wrong',
      ScanStatus.none => 'your den is waiting',
    },
    _ => '',
  };

  String _count(int n, String singular, String plural) =>
      n == 1 ? 'found 1 $singular' : 'found $n $plural';

  String _subtitle(int i) => switch (i) {
    0 => 'a cozy den for all your books.',
    1 => 'we only look for your books — nothing leaves your device.',
    2 => switch (_ctrl.scanStatus) {
      ScanStatus.running => 'stay right here until the scan finishes.',
      ScanStatus.done =>
        '${_ctrl.added} added${_ctrl.failed > 0 ? ' · ${_ctrl.failed} unreadable' : ''}.',
      ScanStatus.error => 'you can still add books one at a time.',
      ScanStatus.none => 'we will look through your device for documents.',
    },
    3 => 'what feels like reading?',
    4 => switch (_ctrl.scanStatus) {
      ScanStatus.running => 'scanning your device…',
      ScanStatus.done => _readySubtitle(),
      ScanStatus.error => 'you can still add books one at a time.',
      ScanStatus.none => 'add one book and make it yours.',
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
    if (total == 0) return 'add a book whenever you like.';
    return total == 1
        ? '1 book is in your library.'
        : '$total books are in your library.';
  }

  Widget _deniedHint(BuildContext context) {
    return ImportBody(
      scanStatus: ScanStatus.none,
      permissionDenied: true,
      onOpenSettings: _openSettings,
    );
  }

  Widget _headline(BuildContext context, int i) {
    return Text(
      _title(i),
      textAlign: TextAlign.center,
      style: TextStyle(
        fontFamily: 'Fraunces',
        fontSize: 32,
        height: 1.15,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: OnboardingPalette.of(context).ink,
      ),
    );
  }

  Widget _body(BuildContext context, int i) {
    return Text(
      _subtitle(i),
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: OnboardingPalette.of(context).muted,
        fontSize: 15,
        height: 1.45,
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
      permissionDenied: _ctrl.permissionDenied,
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

  /// Bottom action section in splash green, sized to its content so one CTA
  /// does not sit in a third of the screen of empty green. Its height animates
  /// when the action list changes, so the body above glides instead of jumping.
  Widget _controls(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final palette = OnboardingPalette.of(context);
    final content = Padding(
      padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + bottomInset),
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: _ctas(context)),
      ),
    );
    return _AnimatedPanelHeight(
      duration: motionDuration(context, const Duration(milliseconds: 280)),
      panelKey: const Key('onboarding-cta-panel'),
      color: palette.panel,
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(_ctrl.isFirstPage ? 40 : Burrow.shapeXl),
      ),
      child: content,
    );
  }

  /// A single white pill with a label and forward arrow. The whole pill is
  /// tappable; its radius shortens briefly while pressed.
  Widget _getStartedButton(BuildContext context, VoidCallback onTap) {
    final palette = OnboardingPalette.of(context);
    return Semantics(
      button: true,
      label: 'Get started',
      child: Tooltip(
        message: 'Get started',
        excludeFromSemantics: true,
        child: SizedBox(
          height: 56,
          child: _PressPill(
            onTap: onTap,
            color: palette.filledCta,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    'Get Started',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.filledCtaInk,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Icon(
                  Icons.arrow_forward,
                  color: palette.filledCtaInk,
                  size: 22,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Actions span the panel gutters. Kept as named wrappers so the CTA list
  /// stays readable; both are identity today.
  Widget _single(Widget cta) => cta;

  /// A connected button group uses the same full width as a lone action.
  Widget _group(Widget cta) => cta;

  Future<void> _openFile() async {
    final opened = await _ctrl.pickAndImport();
    if (opened != null) _finishOnce(openBook: opened);
  }

  /// Connected M3 Expressive group: a filled leading segment and a tonal
  /// sibling, 2dp apart. Outer corners stay pill-round, inner corners 8dp.
  Widget _fileFolderGroup(BuildContext context) {
    final palette = OnboardingPalette.of(context);
    OutlinedBorder segment({required double left, required double right}) {
      return RoundedSuperellipseBorder(
        borderRadius: BorderRadius.horizontal(
          left: Radius.circular(left),
          right: Radius.circular(right),
        ),
      );
    }

    const outer = Burrow.shapeLg;
    const inner = 8.0;
    const labelStyle = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);

    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: _openFile,
            icon: const Icon(Icons.file_open_outlined, size: 20),
            label: const Text(
              'Open file',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            style:
                FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(
                    ExpressiveButtons.mediumHeight,
                  ),
                  backgroundColor: palette.filledCta,
                  foregroundColor: palette.filledCtaInk,
                  textStyle: labelStyle,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ).copyWith(
                  shape: WidgetStateProperty.resolveWith<OutlinedBorder>(
                    (states) => segment(
                      left: states.contains(WidgetState.pressed) ? 16 : outer,
                      right: inner,
                    ),
                  ),
                ),
          ),
        ),
        const SizedBox(width: 2),
        Expanded(
          child: FilledButton.icon(
            onPressed: _ctrl.startFolderScan,
            icon: const Icon(Icons.folder_open_rounded, size: 20),
            label: const Text(
              'Choose a folder',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            style:
                FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(
                    ExpressiveButtons.mediumHeight,
                  ),
                  backgroundColor: palette.tonalCta,
                  foregroundColor: palette.tonalCtaInk,
                  textStyle: labelStyle,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ).copyWith(
                  shape: WidgetStateProperty.resolveWith<OutlinedBorder>(
                    (states) => segment(
                      left: inner,
                      right: states.contains(WidgetState.pressed) ? 16 : outer,
                    ),
                  ),
                ),
          ),
        ),
      ],
    );
  }

  List<Widget> _ctas(BuildContext context) {
    return switch (_ctrl.currentPageIndex) {
      0 => [
        _single(
          _getStartedButton(context, () {
            _ctrl.nextPage();
          }),
        ),
      ],
      1 => [
        _single(
          _ctrl.permissionGranted
              ? buildCta(context, 'Continue', () {
                  _ctrl.nextPage();
                })
              : buildCta(context, 'Find my books', () {
                  _analytics.permissionGranted();
                  _ctrl.grantAndProceed();
                }),
        ),
        const SizedBox(height: 10),
        _group(_fileFolderGroup(context)),
        const SizedBox(height: 4),
        _single(
          buildCta(context, 'set up later', _finish, variant: CtaVariant.text),
        ),
      ],
      2 => switch (_ctrl.scanStatus) {
        ScanStatus.running => [
          _single(
            buildCta(context, 'Browse library', () {
              _ctrl.handOffScanToLibrary();
              _finishOnce();
            }),
          ),
          const SizedBox(height: 6),
          _single(
            buildCta(context, 'Scanning…', null, variant: CtaVariant.text),
          ),
        ],
        ScanStatus.done || ScanStatus.error => [
          _single(
            buildCta(context, 'Continue', () {
              _ctrl.nextPage();
            }),
          ),
        ],
        ScanStatus.none => [
          _single(
            buildCta(context, 'Scan documents', () {
              _ctrl.startDeviceScan();
            }),
          ),
        ],
      },
      3 => [
        _single(
          buildCta(context, 'Next', () {
            _ctrl.nextPage();
          }),
        ),
      ],
      4 => switch (_ctrl.scanStatus) {
        ScanStatus.running => [
          _single(
            buildCta(context, 'Browse library', () {
              _ctrl.handOffScanToLibrary();
              // Scan callbacks can concurrently fire _finishOnce(); guard the
              // CTA the same way so onDone navigation never runs twice.
              _finishOnce();
            }),
          ),
          const SizedBox(height: 6),
          _single(
            buildCta(context, 'Scanning…', null, variant: CtaVariant.text),
          ),
        ],
        ScanStatus.done || ScanStatus.error => [
          _single(buildCta(context, 'Open your burrow', _finish)),
        ],
        ScanStatus.none => [
          _single(
            buildCta(context, 'Add your first book', () async {
              // Pick-file is not a scan: import, open the first book and
              // leave onboarding immediately.
              final opened = await _ctrl.pickAndImport();
              if (opened != null) _finishOnce(openBook: opened);
            }),
          ),
          const SizedBox(height: 6),
          _single(
            buildCta(
              context,
              'Open your burrow',
              _finish,
              variant: CtaVariant.text,
            ),
          ),
        ],
      },
      _ => [_single(buildCta(context, 'Open your burrow', _finish))],
    };
  }
}

/// A pill whose corners shrink briefly while pressed, with the ripple
/// clipped to the pill shape.
class _PressPill extends StatefulWidget {
  const _PressPill({
    required this.onTap,
    required this.color,
    required this.child,
  });

  final VoidCallback onTap;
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

/// Animates its child's height between the old and new content heights.
///
/// AnimatedSize cannot be used here: the child is rebuilt with different CTA
/// content on every step, and its measured size jumps in a single frame. This
/// measures the child after each build and tweens between the two heights.
class _AnimatedPanelHeight extends StatefulWidget {
  const _AnimatedPanelHeight({
    required this.duration,
    required this.child,
    required this.color,
    required this.borderRadius,
    this.panelKey,
  });

  final Duration duration;
  final Widget child;
  final Color color;
  final BorderRadius borderRadius;
  final Key? panelKey;

  @override
  State<_AnimatedPanelHeight> createState() => _AnimatedPanelHeightState();
}

class _AnimatedPanelHeightState extends State<_AnimatedPanelHeight>
    with TickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  /// Drives the cross-fade between the outgoing and incoming CTA content while
  /// the sheet changes height. Keeping it separate lets the fade start on the
  /// same frame the new height animation starts, after measurement.
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  late final Listenable _animations = Listenable.merge([_controller, _fade]);

  final GlobalKey _childKey = GlobalKey();
  double? _height;
  double _from = 0;
  double _to = 0;
  int _measureGeneration = 0;
  double _maxHeight = double.infinity;
  Widget? _outgoingChild;
  late BorderRadius _fromRadius;
  late BorderRadius _toRadius;

  BorderRadius get _currentRadius =>
      BorderRadius.lerp(
        _fromRadius,
        _toRadius,
        Curves.easeInOutCubic.transform(_controller.value),
      ) ??
      widget.borderRadius;

  @override
  void initState() {
    super.initState();
    _fromRadius = widget.borderRadius;
    _toRadius = widget.borderRadius;
    _fade.addStatusListener(_onFadeStatus);
    _measureForTransition();
  }

  void _onFadeStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _outgoingChild != null) {
      setState(() => _outgoingChild = null);
    }
  }

  @override
  void didUpdateWidget(covariant _AnimatedPanelHeight oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.duration = widget.duration;
    _fade.duration = widget.duration;
    if (widget.borderRadius != oldWidget.borderRadius) {
      _fromRadius = _currentRadius;
      _toRadius = widget.borderRadius;
    }
    if (!identical(oldWidget.child, widget.child)) {
      if (widget.duration == Duration.zero || _height == null) {
        _outgoingChild = null;
        _fade.value = 0;
      } else {
        _outgoingChild = oldWidget.child;
        _fade
          ..stop()
          ..value = 0;
      }
    }
    _measureForTransition();
  }

  /// The CTA content crossfades inside an AnimatedSwitcher, so its natural
  /// height changes over the switch. Keep measuring for a little longer than
  /// the switch duration so both directions (forward and back) are caught.
  void _measureForTransition() {
    final generation = ++_measureGeneration;
    var frames = 0;
    void tick() {
      if (!mounted || generation != _measureGeneration || frames++ > 30) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || generation != _measureGeneration) return;
        _applyMeasuredHeight();
        tick();
      });
    }

    tick();
  }

  void _applyMeasuredHeight() {
    final size = _childKey.currentContext?.size;
    if (size == null) return;
    final target = size.height.clamp(0.0, _maxHeight);
    if (_height == null) {
      setState(() {
        _height = target;
        _from = target;
        _to = target;
      });
      return;
    }
    if ((target - _to).abs() < 0.5) {
      if (_outgoingChild != null && !_fade.isAnimating) {
        _fade.forward();
      }
      return;
    }
    setState(() {
      _from = _currentHeight;
      _to = target;
      _controller
        ..reset()
        ..forward();
    });
    if (_outgoingChild != null && !_fade.isAnimating) {
      _fade.forward();
    }
  }

  double get _currentHeight =>
      _from +
      (_to - _from) * Curves.easeInOutCubic.transform(_controller.value);

  @override
  void dispose() {
    _controller.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final height = _height;
    // An offstage, unconstrained copy is used only to measure the natural
    // height. The real child keeps tight constraints so it never overflows.
    final measurer = LayoutBuilder(
      builder: (context, constraints) {
        _maxHeight = constraints.maxHeight;
        return Offstage(
          child: ExcludeSemantics(
            child: TickerMode(
              enabled: false,
              child: UnconstrainedBox(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                  child: SingleChildScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    child: KeyedSubtree(key: _childKey, child: widget.child),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    if (height == null || widget.duration == Duration.zero) {
      return Stack(
        children: [
          measurer,
          ClipRRect(
            borderRadius: widget.borderRadius,
            child: ColoredBox(
              color: widget.color,
              child: KeyedSubtree(key: widget.panelKey, child: widget.child),
            ),
          ),
        ],
      );
    }
    return Stack(
      children: [
        measurer,
        AnimatedBuilder(
          animation: _animations,
          builder: (context, _) {
            final t = Curves.easeInOutCubic.transform(_controller.value);
            final current = _from + (_to - _from) * t;
            final fade = Curves.easeInOutCubic.transform(_fade.value);
            final outgoing = _outgoingChild;
            Widget content = widget.child;
            if (outgoing != null) {
              content = Stack(
                fit: StackFit.passthrough,
                alignment: Alignment.topCenter,
                children: [
                  Opacity(
                    opacity: fade.clamp(0.0, 1.0),
                    child: IgnorePointer(
                      ignoring: _fade.isAnimating,
                      child: widget.child,
                    ),
                  ),
                  Opacity(
                    opacity: (1 - fade).clamp(0.0, 1.0),
                    child: ExcludeSemantics(
                      child: IgnorePointer(child: outgoing),
                    ),
                  ),
                ],
              );
            }
            final radius =
                BorderRadius.lerp(_fromRadius, _toRadius, t) ??
                widget.borderRadius;
            return ClipRect(
              child: Align(
                alignment: Alignment.bottomCenter,
                heightFactor: 1,
                child: ClipRRect(
                  borderRadius: radius,
                  child: ColoredBox(
                    color: widget.color,
                    child: SizedBox(
                      key: widget.panelKey,
                      height: current,
                      child: OverflowBox(
                        alignment: Alignment.topCenter,
                        minHeight: 0,
                        maxHeight: double.infinity,
                        child: content,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
