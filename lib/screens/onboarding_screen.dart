import 'package:flutter/material.dart';

import '../models/book.dart';
import '../theme/burrow_tokens.dart';
import '../theme/expressive_buttons.dart';
import '../theme/motion.dart';

import '../services/library_service.dart';
import '../services/onboarding_analytics.dart';
import '../services/import_helper.dart';
import '../services/onboarding_flow_controller.dart';
import '../widgets/onboarding/book_stack_illustration.dart';
import '../widgets/onboarding/import_body.dart';
import '../widgets/onboarding/onboarding_stage.dart';
import '../widgets/onboarding/scan_status_bar.dart';
import '../widgets/onboarding/squishy_button.dart';
import '../widgets/onboarding/theme_picker.dart';

export '../services/onboarding_flow_controller.dart'
    show PickFilesFn, ScanFn, PermissionFn, ImportPathsFn;

/// Warm off-white surface behind the onboarding pages.
const Color _onboardingSurface = Color(0xFFF4F6F1);

/// First-run welcome flow. Establishes the app's personality, seeds reader
/// preferences (theme + typeface) and gets the user to their first book with
/// as little friction as possible. Skipping optional steps lands you on the
/// import screen; the whole flow can be completed in a few taps.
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

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  late final OnboardingFlowController _ctrl;
  int _shownPage = 0;
  final _analytics = OnboardingAnalytics.instance;
  DateTime? _flowStartedAt;

  @override
  void initState() {
    super.initState();
    _flowStartedAt = DateTime.now();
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
    super.dispose();
  }

  void _onControllerUpdate() {
    if (_shownPage != _ctrl.currentPageIndex) {
      _shownPage = _ctrl.currentPageIndex;
      _analytics.pageViewed(_shownPage, _pageName(_shownPage));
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
    return Scaffold(
      backgroundColor: _onboardingSurface,
      body: SafeArea(
        // The green action section paints into the bottom safe area; its
        // content adds the inset back so the buttons stay above the bar.
        bottom: false,
        child: Column(
          children: [
            _topBar(context),
            _progressHeader(context),
            Expanded(
              child: KeyedSubtree(
                key: const Key('onboarding-step-body'),
                child: AnimatedSwitcher(
                  duration: motionDuration(
                    context,
                    const Duration(milliseconds: 420),
                  ),
                  switchInCurve: Easing.emphasizedDecelerate,
                  switchOutCurve: Curves.easeOut,
                  // Fade only: the progress ring keeps its place while the
                  // headline, body and controls change around it.
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: child,
                  ),
                  child: KeyedSubtree(
                    key: ValueKey<int>(_ctrl.currentPageIndex),
                    child: _pageBody(context, _ctrl.currentPageIndex),
                  ),
                ),
              ),
            ),
            if (_ctrl.isScanRunning)
              ScanStatusBar(
                completed: _ctrl.scanProgress,
                total: _ctrl.scanTotal,
              ),
            _controls(context),
          ],
        ),
      ),
    );
  }

  String _pageName(int i) => switch (i) {
    0 => 'welcome',
    1 => 'permission',
    2 => 'scan',
    3 => 'theme',
    4 => 'import',
    _ => 'unknown',
  };

  Widget _topBar(BuildContext context) {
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
                    color: Colors.black,
                    onPressed: () {
                      _ctrl.goBack();
                    },
                  )
                : null,
          ),
          const Spacer(),
          if (!_ctrl.isFirstPage && !_ctrl.isLastPage)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.black),
              onPressed: () {
                _analytics.skippedFrom(_ctrl.currentPageIndex);
                _ctrl.skipToEnd();
              },
              child: const Text('Skip'),
            )
          else
            const SizedBox(width: 72),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Page bodies
  // -------------------------------------------------------------------------

  /// Off-white welcome: the wordmark starts centred, then rises to the
  /// upper fifth with its tagline underneath, above the book illustration.
  Widget _welcomePage(BuildContext context) {
    final duration = motionDuration(context, const Duration(milliseconds: 900));
    return ColoredBox(
      color: _onboardingSurface,
      child: Stack(
        children: [
          TweenAnimationBuilder<AlignmentGeometry>(
            tween: Tween<AlignmentGeometry>(
              begin: Alignment.center,
              end: const Alignment(0, -0.6),
            ),
            duration: duration,
            curve: Easing.emphasizedDecelerate,
            builder: (context, alignment, child) =>
                Align(alignment: alignment, child: child),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _title(0),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Fraunces',
                    fontSize: 64,
                    height: 1.0,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.5,
                    color: Colors.black,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  _subtitle(0),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xB3000000),
                    fontSize: 15,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          Align(
            alignment: const Alignment(0, 0.22),
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: 1),
              duration: duration,
              curve: const Interval(0.55, 1, curve: Curves.easeOut),
              builder: (context, opacity, child) =>
                  Opacity(opacity: opacity, child: child),
              child: const BookStackIllustration(
                key: Key('welcome-illustration'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The progress ring lives above the scrolling step body, so it keeps one
  /// fixed place and does not move when the headline or extras change.
  Widget _progressHeader(BuildContext context) {
    final i = _ctrl.currentPageIndex;
    if (i == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 12),
      child: buildStage(
        context,
        i,
        // Three milestones: permission, scanning, then the flow is complete.
        // The extra import page shares the final value.
        progress: (i > 3 ? 3 : i) / 3,
        showPermissionCheck: i == 1 && _ctrl.permissionGranted,
        showScanCheck: i == 2 && _ctrl.scanStatus == ScanStatus.done,
      ),
    );
  }

  Widget _pageBody(BuildContext context, int i) {
    if (i == 0) return _welcomePage(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        children: [
          const SizedBox(height: 12),
          _headline(context, i),
          const SizedBox(height: 12),
          _body(context, i),
          const SizedBox(height: 28),
          if (i == 2) _scanStatusBody(context),
          if (i == 3) _preferences(context),
          if (i == 4) _importBody(context),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  String _title(int i) => switch (i) {
    0 => 'burrow',
    1 => 'let burrow find your books',
    2 => switch (_ctrl.scanStatus) {
      ScanStatus.running => 'scanning your documents…',
      ScanStatus.done =>
        _ctrl.scanPaths.isEmpty
            ? 'no new documents found'
            : 'found ${_ctrl.scanPaths.length} documents',
      ScanStatus.error => 'scan interrupted',
      ScanStatus.none => 'find your documents',
    },
    3 => 'make it yours',
    4 => switch (_ctrl.scanStatus) {
      ScanStatus.running => 'settling in…',
      ScanStatus.done =>
        _ctrl.scanPaths.isEmpty
            ? 'no new books found'
            : 'found ${_ctrl.scanPaths.length} books',
      ScanStatus.error => 'something went wrong',
      ScanStatus.none => 'your den is waiting',
    },
    _ => '',
  };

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
      ScanStatus.done =>
        '${_ctrl.added} added${_ctrl.failed > 0 ? ' · ${_ctrl.failed} unreadable' : ''}.',
      ScanStatus.error => 'you can still add books one at a time.',
      ScanStatus.none => 'add one book and make it yours.',
    },
    _ => '',
  };

  Widget _headline(BuildContext context, int i) {
    return Text(
      _title(i),
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontSize: 34,
        height: 1.1,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        color: Colors.black,
      ),
    );
  }

  Widget _body(BuildContext context, int i) {
    return Text(
      _subtitle(i),
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: const Color(0xB3000000),
        fontSize: 15,
        height: 1.45,
      ),
    );
  }

  Widget _preferences(BuildContext context) {
    return ThemePicker(library: _lib, onChanged: () => setState(() {}));
  }

  Widget _importBody(BuildContext context) {
    return ImportBody(
      scanStatus: _ctrl.scanStatus,
      permissionDenied: _ctrl.permissionDenied,
    );
  }

  Widget _scanStatusBody(BuildContext context) {
    if (_ctrl.scanStatus == ScanStatus.none) return const SizedBox.shrink();
    final icon = switch (_ctrl.scanStatus) {
      ScanStatus.running => Icons.search_rounded,
      ScanStatus.done => Icons.check_circle_outline_rounded,
      ScanStatus.error => Icons.error_outline_rounded,
      _ => Icons.info_outline_rounded,
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Text(
          _subtitle(2),
          style: const TextStyle(fontSize: 13, color: Color(0xB3000000)),
        ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Controls
  // -------------------------------------------------------------------------

  /// Bottom third of the screen, in splash green, holding the page's CTA.
  Widget _controls(BuildContext context) {
    final height = MediaQuery.of(context).size.height / 3;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(Burrow.shapeXl),
      ),
      child: ColoredBox(
        color: Burrow.brandGreen,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: height),
          child: Center(
            child: Padding(
              padding: EdgeInsets.fromLTRB(0, 16, 0, 16 + bottomInset),
              child: AnimatedSwitcher(
                duration: motionDuration(
                  context,
                  const Duration(milliseconds: 300),
                ),
                switchInCurve: Easing.emphasizedDecelerate,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: child,
                ),
                child: KeyedSubtree(
                  key: ValueKey<int>(_ctrl.currentPageIndex),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: _ctas(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A lone action sits at three quarters of the screen width.
  Widget _single(Widget cta) =>
      FractionallySizedBox(widthFactor: 0.75, child: cta);

  /// M3 Expressive standard button group: related actions share the same
  /// three-quarter width as a lone action, with 8dp between them.
  Widget _group(Widget cta) =>
      FractionallySizedBox(widthFactor: 0.75, child: cta);

  Future<void> _openFile() async {
    final opened = await _ctrl.pickAndImport();
    if (opened != null) _finishOnce(openBook: opened);
  }

  /// Connected M3 Expressive group: a filled leading segment and a tonal
  /// sibling, 2dp apart. Outer corners stay pill-round, inner corners 8dp.
  Widget _fileFolderGroup(BuildContext context) {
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
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(
                ExpressiveButtons.mediumHeight,
              ),
              backgroundColor: Colors.white,
              foregroundColor: Burrow.brandGreen,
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
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(
                ExpressiveButtons.mediumHeight,
              ),
              backgroundColor: Colors.white.withValues(alpha: 0.22),
              foregroundColor: Colors.white,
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
          buildCta(context, 'Tuck in', () {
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
      ],
      2 => switch (_ctrl.scanStatus) {
        ScanStatus.running => [
          _single(
            buildCta(context, 'Scanning…', null, variant: CtaVariant.disabled),
          ),
        ],
        ScanStatus.done ||
        ScanStatus.error => [
          _single(
            buildCta(context, 'Continue', () {
              _ctrl.nextPage();
            }),
          ),
          const SizedBox(height: 6),
          _single(
            buildCta(
              context,
              'Browse library',
              _finish,
              variant: CtaVariant.text,
            ),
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
        ScanStatus.done ||
        ScanStatus.error => [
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
