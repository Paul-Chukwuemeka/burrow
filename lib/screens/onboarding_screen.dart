import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/book.dart';
import '../theme/burrow_tokens.dart';
import '../theme/expressive_buttons.dart';
import '../theme/motion.dart';
import '../theme/onboarding_palette.dart';
import '../widgets/onboarding/cookie_shape.dart';
import '../widgets/press_morph.dart';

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

/// Shared onboarding column and tablet scaling tuning.
const double onboardingContentMaxWidth = 520;
const double onboardingContentHorizontalPadding = 24;
const double onboardingPhoneReferenceWidth = 412;
const double onboardingTabletMaxScale = 1.4;

double onboardingScaleForWidth(double width) =>
    (width / onboardingPhoneReferenceWidth).clamp(
      1.0,
      onboardingTabletMaxScale,
    );

/// Welcome screen tuning values.
const double welcomeWordmarkScale = 1.3;
const double welcomeHeadlineScale = welcomeWordmarkScale;
const double welcomeHeaderTopPadding = 56;

/// Vertical space reserved above and below the hero inside its Expanded region.
const double welcomeHeroTopGap = 32;
const double welcomeHeroBottomGap = 24;

/// Hero width relative to the available width.
const double welcomeHeroSizeFactor = 1.05;

/// Base upward anchor for the hero inside its Expanded region.
const Alignment welcomeHeroAlignment = Alignment(0, -0.35);

/// Largest layout gap allowed between the tagline and the outer cookie.
/// Slightly under 48 so the lobed visible edge also stays within ~48dp.
const double welcomeHeroMaxGap = 40;

/// Padding between the safe area and the fixed step progress ring.
const double onboardingRingTopPadding = 32;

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
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    alignment: Alignment.center,
                    children: [
                      KeyedSubtree(
                        key: const Key('onboarding-step-body'),
                        // The welcome page and the step stack swap with a
                        // staged fade. Reduced motion swaps them instantly.
                        child: shouldReduceMotion(context)
                            ? _pageBody(context)
                            : AnimatedSwitcher(
                                duration: motionDuration(
                                  context,
                                  const Duration(milliseconds: 260),
                                ),
                                switchInCurve: Curves.linear,
                                switchOutCurve: Curves.linear,
                                transitionBuilder: (child, animation) {
                                  final pageKey = ValueKey<String>(
                                    _ctrl.currentPageIndex == 0
                                        ? 'welcome'
                                        : 'steps',
                                  );
                                  return _stagedTransition(
                                    child,
                                    animation,
                                    isIncoming: child.key == pageKey,
                                    reduceMotion: false,
                                  );
                                },
                                child: _pageBody(context),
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

  Widget _pageBody(BuildContext context) {
    return KeyedSubtree(
      key: ValueKey<String>(_ctrl.currentPageIndex == 0 ? 'welcome' : 'steps'),
      child: _ctrl.currentPageIndex == 0
          ? _welcomePage(context)
          : _stepLayout(context),
    );
  }

  /// Outgoing content fades out over the first 40% of the transition, then
  /// incoming content fades in over the last 60% while rising 16dp. The two
  /// are never visible at the same time.
  Widget _stagedTransition(
    Widget child,
    Animation<double> animation, {
    required bool isIncoming,
    required bool reduceMotion,
  }) {
    if (reduceMotion) return child;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final raw = animation.value.clamp(0.0, 1.0);
        if (!isIncoming) {
          final fade = ((raw - 0.6) / 0.4).clamp(0.0, 1.0);
          return Opacity(
            opacity: Curves.easeInCubic.transform(fade),
            child: child,
          );
        }
        final fade = ((raw - 0.4) / 0.6).clamp(0.0, 1.0);
        final eased = Curves.easeOutCubic.transform(fade);
        return Opacity(
          opacity: eased,
          child: Transform.translate(
            offset: Offset(0, 16 * (1 - eased)),
            child: child,
          ),
        );
      },
    );
  }

  // -------------------------------------------------------------------------
  // Page bodies
  // -------------------------------------------------------------------------

  /// First screen: a top-pinned left-aligned header, with the slowly turning
  /// cookie hero centered in the remaining space above the bottom bar.
  Widget _welcomePage(BuildContext context) {
    final palette = OnboardingPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    return ColoredBox(
      color: palette.surface,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final medium = width >= 600;
          final expanded = width >= 840;
          final scale = textScale.clamp(1.0, 2.0);
          final headlineSize =
              (expanded
                  ? 29.0
                  : medium
                  ? 26.0
                  : 24.0) *
              welcomeHeadlineScale *
              scale;
          final wordmarkSize =
              (expanded
                  ? 54.0
                  : medium
                  ? 50.0
                  : 43.0) *
              welcomeWordmarkScale *
              scale;
          final title = Semantics(
            header: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Welcome to your',
                  textAlign: TextAlign.start,
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: headlineSize,
                    height: 1.12,
                    letterSpacing: -headlineSize * 0.006,
                  ),
                ),
                Text(
                  'burrow',
                  textAlign: TextAlign.start,
                  style: TextStyle(
                    fontFamily: 'Fraunces',
                    color: palette.ink,
                    fontSize: wordmarkSize,
                    height: 1.0,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -wordmarkSize * 0.014,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'a cozy den for all your books.',
                  textAlign: TextAlign.start,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: onboardingContentMaxWidth,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      onboardingContentHorizontalPadding,
                      welcomeHeaderTopPadding,
                      onboardingContentHorizontalPadding,
                      0,
                    ),
                    child: Align(alignment: Alignment.centerLeft, child: title),
                  ),
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, heroConstraints) {
                    final availableWidth = heroConstraints.maxWidth;
                    final availableHeight = heroConstraints.maxHeight;
                    final heroSize = math.max(
                      0.0,
                      math.min(
                        availableWidth * welcomeHeroSizeFactor,
                        availableHeight -
                            welcomeHeroTopGap -
                            welcomeHeroBottomGap,
                      ),
                    );
                    // Compensate for the outer cookie and its breathing scale
                    // so the largest painted outline fits inside heroSize.
                    final innerSize = heroSize / outerCookieMaxScale;
                    final free = math.max(0.0, availableHeight - heroSize);
                    final baseTopGap = free * (1 + welcomeHeroAlignment.y) / 2;
                    final maxTopGap = math.min(
                      welcomeHeroMaxGap,
                      math.max(welcomeHeroTopGap, free - welcomeHeroBottomGap),
                    );
                    final topGap = baseTopGap.clamp(
                      welcomeHeroTopGap,
                      maxTopGap,
                    );
                    final alignmentY = free <= 0
                        ? welcomeHeroAlignment.y
                        : 2 * topGap / free - 1;
                    return Align(
                      alignment: Alignment(0, alignmentY),
                      child: SizedBox(
                        width: heroSize,
                        height: heroSize,
                        child: Center(
                          child: AnimatedShapeMorph(
                            radii: onboardingShapes()[0],
                            icon: Icon(
                              Icons.menu_book_rounded,
                              size: innerSize * 0.30,
                            ),
                            size: innerSize,
                            motion: _cookieMotion,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// The progress ring for steps 1-3, anchored above the scrolling content so
  /// it stays put as the step body changes height.
  Widget _progressHeader(BuildContext context) {
    final i = _ctrl.currentPageIndex;
    if (i == 0) return const SizedBox.shrink();
    final compact = MediaQuery.sizeOf(context).height < 700;
    final ringSize = compact ? 144.0 : 202.0;
    return buildStage(
      context,
      progress: _stepProgress(i),
      active: false,
      isFinal: i == 3,
      showCompletion: i == 3 && _ctrl.scanStatus == ScanStatus.done,
      ringSize: ringSize,
      strokeWidth: onboardingRingStrokeWidth,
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
    final transitionDuration = motionDuration(
      context,
      const Duration(milliseconds: 360),
    );
    final reduceMotion = shouldReduceMotion(context);
    final content = reduceMotion
        ? _stepContent(context, i)
        : AnimatedSize(
            duration: transitionDuration,
            curve: Curves.easeInOutCubicEmphasized,
            alignment: Alignment.topCenter,
            clipBehavior: Clip.hardEdge,
            child: AnimatedSwitcher(
              duration: transitionDuration,
              reverseDuration: transitionDuration,
              switchInCurve: Curves.linear,
              switchOutCurve: Curves.linear,
              layoutBuilder: (currentChild, previousChildren) => Stack(
                alignment: Alignment.topCenter,
                children: [...previousChildren, ?currentChild],
              ),
              transitionBuilder: (child, animation) => _stagedTransition(
                child,
                animation,
                isIncoming: child.key == ValueKey<int>(i),
                reduceMotion: false,
              ),
              child: KeyedSubtree(
                key: ValueKey<int>(i),
                child: _stepContent(context, i),
              ),
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            onboardingContentHorizontalPadding,
            onboardingRingTopPadding,
            onboardingContentHorizontalPadding,
            0,
          ),
          child: Center(child: _progressHeader(context)),
        ),
        const SizedBox(height: 18),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: onboardingContentMaxWidth,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        onboardingContentHorizontalPadding,
                        0,
                        onboardingContentHorizontalPadding,
                        16,
                      ),
                      child: Column(
                        key: const Key('onboarding-step-group'),
                        mainAxisSize: MainAxisSize.min,
                        children: [content],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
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
      recentBooks: added.length <= 3 ? added : added.sublist(0, 3),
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
    final isFinal = _ctrl.currentPageIndex == 3;
    return _BottomControls(
      isWelcome: _ctrl.isFirstPage,
      isFinal: isFinal,
      canGoBack: !_ctrl.isFirstPage,
      primaryLabel: isFinal ? 'Open library' : primary.label,
      onPrimary: primary.onTap,
      onBack: _ctrl.goBack,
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
        const SizedBox(height: 10),
        _openFileButton(context),
        const SizedBox(height: 10),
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
    final palette = OnboardingPalette.of(context);
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size.fromHeight(ExpressiveButtons.smallHeight),
        foregroundColor: palette.accent,
        textStyle: const TextStyle(
          fontSize: 15,
          height: 1.25,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: Text(label),
    );
  }

  Widget _sourceSelector(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _sourceOption(
            context,
            _BookSource.device,
            'Full device',
            Icons.smartphone_rounded,
            leading: true,
          ),
        ),
        const SizedBox(width: 2),
        Expanded(
          child: _sourceOption(
            context,
            _BookSource.folder,
            'Folder',
            Icons.folder_rounded,
            leading: false,
          ),
        ),
      ],
    );
  }

  Widget _sourceOption(
    BuildContext context,
    _BookSource source,
    String label,
    IconData icon, {
    required bool leading,
  }) {
    final palette = OnboardingPalette.of(context);
    final selected = _bookSource == source;
    const outer = Burrow.shapeLg;
    const inner = 8.0;
    final restShape = RoundedSuperellipseBorder(
      borderRadius: BorderRadiusDirectional.horizontal(
        start: Radius.circular(leading ? outer : inner),
        end: Radius.circular(leading ? inner : outer),
      ),
    );

    return Semantics(
      selected: selected,
      child: FilledButton(
        onPressed: () {
          setState(() => _bookSource = source);
        },
        style: ExpressiveButtons.withPressMorph(
          context,
          FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(ExpressiveButtons.mediumHeight),
            backgroundColor: selected ? palette.accent : palette.card,
            foregroundColor: selected ? palette.onAccent : palette.ink,
            side: BorderSide(
              color: selected ? palette.accent : palette.cardBorder,
            ),
            textStyle: const TextStyle(
              fontSize: 15,
              height: 1.2,
              fontWeight: FontWeight.w700,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          rest: restShape,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(selected ? Icons.check_rounded : icon, size: 20),
            const SizedBox(width: 8),
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }

  Widget _openFileButton(BuildContext context) {
    final palette = OnboardingPalette.of(context);
    return FilledButton.icon(
      onPressed: _openFile,
      icon: const Icon(Icons.file_open_outlined, size: 20),
      label: const Text(
        'Open file',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      style: ExpressiveButtons.withPressMorph(
        context,
        FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(ExpressiveButtons.mediumHeight),
          backgroundColor: palette.card,
          foregroundColor: palette.accent,
          side: BorderSide(color: palette.cardBorder),
          textStyle: const TextStyle(
            fontSize: 15,
            height: 1.2,
            fontWeight: FontWeight.w700,
          ),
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
  @override
  Widget build(BuildContext context) {
    return PressMorphSurface(
      onTap: widget.onTap,
      color: widget.color,
      builder: (context, shape, pressed) => Center(child: widget.child),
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
    required this.isFinal,
    required this.canGoBack,
    required this.primaryLabel,
    required this.onPrimary,
    required this.onBack,
  });

  final bool isWelcome;
  final bool isFinal;
  final bool canGoBack;
  final String primaryLabel;
  final VoidCallback? onPrimary;
  final VoidCallback onBack;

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
    final scheme = Theme.of(context).colorScheme;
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
                0,
                vertical,
                0,
                vertical + bottomInset,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: onboardingContentMaxWidth,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: onboardingContentHorizontalPadding,
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        return TweenAnimationBuilder<double>(
                          tween: Tween<double>(
                            begin: 0,
                            end: widget.isFinal ? 1 : 0,
                          ),
                          duration: motionDuration(
                            context,
                            const Duration(milliseconds: 240),
                          ),
                          curve: Curves.easeOutCubic,
                          builder: (context, finalT, _) {
                            const diameter = 56.0;
                            final finalWidth = constraints.maxWidth < 196.0
                                ? constraints.maxWidth
                                : 196.0;
                            final basePillWidth = _lerp(
                              constraints.maxWidth,
                              diameter,
                              t,
                            );
                            final pillWidth = _lerp(
                              basePillWidth,
                              finalWidth,
                              finalT,
                            );
                            final enabled = widget.onPrimary != null;
                            final baseColor = enabled
                                ? palette.filledCta
                                : Color.lerp(
                                    palette.filledCta,
                                    palette.disabledCta,
                                    t,
                                  )!;
                            final baseInk = enabled
                                ? palette.filledCtaInk
                                : Color.lerp(
                                    palette.filledCtaInk,
                                    palette.disabledCtaInk,
                                    t,
                                  )!;
                            final pillColor = Color.lerp(
                              baseColor,
                              scheme.primary,
                              finalT,
                            )!;
                            final pillInk = Color.lerp(
                              baseInk,
                              scheme.onPrimary,
                              finalT,
                            )!;
                            final welcomeLabel = widget.isFinal
                                ? 0.0
                                : labelFactor * (1 - finalT);
                            final finalLabel = finalT;
                            final gapFactor = welcomeLabel > finalLabel
                                ? welcomeLabel
                                : finalLabel;
                            final forward = _PressPill(
                              onTap: widget.onPrimary,
                              color: pillColor,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (welcomeLabel > 0.001)
                                    ClipRect(
                                      child: Align(
                                        widthFactor: welcomeLabel,
                                        child: Opacity(
                                          opacity: welcomeLabel,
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
                                  if (finalLabel > 0.001)
                                    ClipRect(
                                      child: Align(
                                        widthFactor: finalLabel,
                                        child: Opacity(
                                          opacity: finalLabel,
                                          child: Text(
                                            'Open library',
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
                                  if (gapFactor > 0.001)
                                    SizedBox(width: 8 * gapFactor),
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
                                      key: const ValueKey<String>(
                                        'onboarding-back',
                                      ),
                                      left: 0,
                                      top: 0,
                                      width: diameter,
                                      height: diameter,
                                      child: IgnorePointer(
                                        ignoring: t < 0.5 || !widget.canGoBack,
                                        child: ExcludeSemantics(
                                          excluding: !widget.canGoBack,
                                          child: Opacity(
                                            opacity: widget.canGoBack
                                                ? backOpacity
                                                : 0,
                                            child: Transform.scale(
                                              scale: _lerp(
                                                0.85,
                                                1,
                                                widget.canGoBack
                                                    ? backOpacity
                                                    : 0,
                                              ),
                                              child: Semantics(
                                                button: true,
                                                label: 'Back',
                                                child: Tooltip(
                                                  message: 'Back',
                                                  excludeFromSemantics: true,
                                                  child: _PressPill(
                                                    onTap: widget.onBack,
                                                    color: palette.filledCta,
                                                    child: Icon(
                                                      Icons.arrow_back_rounded,
                                                      color:
                                                          palette.filledCtaInk,
                                                      size: 22,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  Positioned(
                                    key: const ValueKey<String>(
                                      'onboarding-forward',
                                    ),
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
                        );
                      },
                    ),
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
